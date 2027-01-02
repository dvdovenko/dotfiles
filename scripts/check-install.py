#!/usr/bin/env python3
"""Drive install.sh through a pseudo-terminal with stubbed nix, ssh and sudo.

Covers the menu, NixOS detection and, above all, that a remote disk is erased
only after the host name is typed. Nothing is installed.
"""
import os, pty, select, shutil, subprocess, sys, tempfile, time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STUBS = {
    "uname": 'case "$1" in -s) echo "$T_OS";; -m) echo x86_64;; -n) echo web1;; esac',
    "nix": 'echo "nix $*" >> "$T_LOG"; [ "${T_EVAL_FAIL:-}" = "" ] || case "$*" in *" eval "*) exit 1;; esac\n'
           'case "$*" in *config.dotfiles.disk*) echo /dev/vda;; esac',
    "sudo": 'echo "sudo $*" >> "$T_LOG"',
    "ssh": 'case "$*" in *findmnt*) printf "aarch64\\n/dev/vda\\n${T_DHCP:-yes}\\n";; *) echo "vda 20G disk";; esac',
}


def run(args, answers=(), os_name="Linux", tty=True, **env):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        dots, home = tmp / "dots", tmp / "home"
        (tmp / "bin").mkdir()
        (home / ".ssh").mkdir(parents=True)
        (home / ".ssh/id_a.pub").write_text("ssh-ed25519 AAAA me@private.example\n")
        for name, body in STUBS.items():
            (tmp / "bin" / name).write_text(f"#!/bin/sh\n{body}\n")
            (tmp / "bin" / name).chmod(0o755)
        # source_nix may prepend the real Nix; put the stubs first again.
        profile = home / ".nix-profile/etc/profile.d/nix.sh"
        profile.parent.mkdir(parents=True)
        profile.write_text(f'export PATH="{tmp}/bin:$PATH"\n')
        (dots / "nix/hosts").mkdir(parents=True)
        (dots / "scripts").mkdir()
        shutil.copy(REPO / "nix/hosts/example.nix", dots / "nix/hosts")
        (dots / "nix/authorized_keys").touch()
        for script in ("setup-homebrew", "apply-dotfiles", "install-plugins"):
            path = dots / f"scripts/{script}.sh"
            path.write_text(f'#!/bin/sh\necho {script} >> "$T_LOG"\n')
            path.chmod(0o755)
        subprocess.run(["git", "init", "-q", str(dots)], check=True)
        log = tmp / "log"
        log.touch()
        full_env = {
            "PATH": f"{tmp}/bin:{os.environ['PATH']}", "HOME": str(home), "USER": "test", "TERM": "dumb",
            "DOTFILES_DIR": str(dots), "DOTFILES_NIXOS_MARKER": str(tmp / "no"),
            "T_OS": os_name, "T_LOG": str(log),
        }
        full_env.update({k: v.format(tmp=tmp) for k, v in env.items()})
        cmd = ["/bin/bash", str(REPO / "install.sh"), *args]
        if tty:
            code, out = drive(cmd, full_env, list(answers))
        else:
            p = subprocess.run(cmd, env=full_env, stdin=subprocess.DEVNULL, capture_output=True,
                               text=True, start_new_session=True, timeout=30)
            code, out = p.returncode, p.stdout + p.stderr
        host = dots / "nix/hosts/web1.nix"
        return code, out, log.read_text(), host.read_text() if host.exists() else "", \
            (dots / "nix/authorized_keys").read_text()


def drive(cmd, env, answers):
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(cmd[0], cmd, env)
    out, seen, deadline = "", 0, time.time() + 30
    while time.time() < deadline:
        if select.select([fd], [], [], 0.2)[0]:
            try:
                data = os.read(fd, 4096)
            except OSError:
                break
            if not data:
                break
            out += data.decode(errors="replace")
        elif answers and len(out) > seen and out.rstrip(" ").endswith(":"):
            seen = len(out)
            os.write(fd, answers.pop(0).encode() + b"\n")
    else:
        os.kill(pid, 9)
        sys.exit(f"timed out:\n{out}")
    return os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]), out


REMOTE = ["--host", "web1", "--target", "root@192.0.2.1"]

code, out, log, host, keys = run(REMOTE, ["1", "web1"])
assert code == 0 and "nixos-anywhere" in log and "--target-host root@192.0.2.1" in log, out
assert '"aarch64-linux"' in host and '"/dev/vda"' in host and "Template" not in host, host
assert keys == "ssh-ed25519 AAAA\n", keys  # The comment must not reach the public repository.
assert "WARNING" not in out

for wrong in ("yes", "", "web2"):
    code, out, log, *_ = run(REMOTE, ["1", wrong])
    assert code != 0 and "nixos-anywhere" not in log, out
code, out, log, *_ = run(["--yes", *REMOTE], tty=False)
assert code != 0 and "nixos-anywhere" not in log, out
code, out, log, *_ = run(REMOTE, ["1", "web1"], T_EVAL_FAIL="1")
assert code != 0 and "ERASED" not in out and "nixos-anywhere" not in log, out
assert "WARNING" in run(REMOTE, ["1", "no"], T_DHCP="no")[1]
print("remote NixOS: host file, key, DHCP warning; erased only after the exact host name")

for bad in (["--host", "example", "--target", "root@x"], ["--host", "../x", "--target", "root@x"],
            ["--target", "root@x"], ["--host", "web1"], ["--host", "web1", "--target", "-oProxyCommand=x"],
            ["--profile", "full"], ["--profile"], ["--unknown"]):
    code, out, log, *_ = run(bad)
    assert code != 0 and log == "", (bad, out)
print("invalid options: rejected before any change")

for os_name, answer, expected in (("Linux", "1", "vps@x86_64-linux-slim"), ("Linux", "2", "vps@x86_64-linux --impure"),
                                  ("Darwin", "1", "#danylo-mbp\n"), ("Darwin", "2", "#danylo-mbp-full\n")):
    code, out, log, *_ = run([], [answer], os_name)
    assert code == 0 and expected in log and "apply-dotfiles" in log, out + log
code, out, log, *_ = run([], ["3", "root@192.0.2.1", "web1", "1", "web1"])
assert code == 0 and "nixos-anywhere" in log, out
print("menu: Linux slim/core, macOS core/full, remote NixOS")

nixos = {"DOTFILES_NIXOS_MARKER": "{tmp}/log"}
code, out, log, *_ = run(["--yes"], **nixos)
assert code != 0 and "web1.nix not found" in out, out
code, out, log, *_ = run(["--yes", "--host", "web2"], **nixos)
assert code != 0 and "nixos-rebuild" not in log, out
print("local NixOS: unknown hosts rejected")
