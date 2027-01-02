#!/usr/bin/env python3
"""Drive install.sh through a pseudo-terminal with stubbed nix, ssh and sudo.

Covers the menu, NixOS detection and, above all, that a remote disk is erased
only after the host name is typed. Nothing is installed.
"""
import os, pty, select, shutil, subprocess, sys, tempfile, time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STUBS = {
    "uname": 'case "$1" in -s) echo "$T_OS";; -m) echo "${T_REMOTE:-x86_64}";; -n) echo web1;; esac',
    "nix": 'echo "nix $*" >> "$T_LOG"; [ "${T_EVAL_FAIL:-}" = "" ] || case "$*" in *" eval "*) exit 1;; esac\n'
           'case "$*" in *" eval "*) echo "${T_HOST:-/dev/tvda aarch64-linux ${T_PROFILE:-slim} test}";; esac',
    "sudo": 'echo "sudo $*" >> "$T_LOG"',
    # Runs the real facts script against a fake server.
    "ssh": 'case "$*" in *"sh -s"*) T_REMOTE=aarch64 exec sh -s;; *) echo "tvda 20G disk";; esac',
    "findmnt": 'echo /dev/tvda1',
    "lsblk": 'case "$*" in -s*) [ -n "${T_NO_DISK:-}" ] || printf "tvda1 part\\ntvda disk\\n";;\n'
             '*) printf "tvda disk\\nzram0 disk\\nsr0 rom\\n${T_DISK2:-}";; esac',
    "ip": '[ "${T_DHCP:-yes}" = no ] || echo "default via 192.0.2.1 proto dhcp"',
}


def run(args, answers=(), os_name="Linux", tty=True, host_file=None, **env):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        dots, home = tmp / "dots", tmp / "home"
        (tmp / "bin").mkdir()
        (home / ".ssh").mkdir(parents=True)
        (home / ".ssh/id_a.pub").write_text("ssh-ed25519 AAAA me@private.example\n")
        (home / ".ssh/id_a-cert.pub").write_text("ssh-ed25519-cert-v01@openssh.com BBBB me\n")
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
        private = home / ".config/dotfiles-private"
        if host_file is not None:
            (private / "hosts").mkdir(parents=True)
            (private / "hosts/web1.nix").write_text(host_file)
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
        status = subprocess.run(["git", "-C", str(dots), "status", "--porcelain", "nix"], capture_output=True, text=True)
        assert "web1" not in status.stdout and "authorized_keys" not in status.stdout, status.stdout
        host, keys = private / "hosts/web1.nix", private / "authorized_keys"
        return code, out, log.read_text(), host.read_text() if host.exists() else "", \
            keys.read_text() if keys.exists() else ""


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
for value in ('"aarch64-linux"', '"/dev/tvda"', '"slim"', 'user = "test"'):
    assert value in host, host
assert "Template" not in host and "(*)" not in host and "public" not in host.split("{", 1)[0], host
assert keys == "ssh-ed25519 AAAA\n" and "-cert.pub" not in out, keys
assert "WARNING" not in out

for wrong in ("yes", "", "web2"):
    code, out, log, *_ = run(REMOTE, ["1", wrong])
    assert code != 0 and "nixos-anywhere" not in log, out
code, out, log, *_ = run(["--yes", *REMOTE], tty=False)
assert code != 0 and "nixos-anywhere" not in log, out
code, out, log, *_ = run(REMOTE, ["1", "web1"], T_EVAL_FAIL="1")
assert code != 0 and "ERASED" not in out and "nixos-anywhere" not in log, out
assert "WARNING" in run(REMOTE, ["1", "no"], T_DHCP="no")[1]
# Rescue system: no root disk, so the user writes the host file. The DHCP answer must survive.
code, out, log, *_ = run(REMOTE, T_NO_DISK="1")
assert code != 0 and "could not find the root disk" in out, out
code, out, log, *_ = run(REMOTE, ["1", "no"], host_file="{ }", T_NO_DISK="1", T_DHCP="no")
assert "WARNING" in out and "ERASED" in out, out
# Another architecture, or a name that can point to another disk after the reboot.
code, out, log, *_ = run(REMOTE, ["1", "web1"], host_file="{ }", T_HOST="/dev/tvda x86_64-linux slim test")
assert code != 0 and "ERASED" not in out and "hostPlatform" in out, out
code, out, log, *_ = run(REMOTE, ["1", "web1"], T_DISK2="tvdb disk\\n")
assert code != 0 and "ERASED" not in out and "by-id" in out, out
code, out, log, *_ = run(REMOTE, ["1", "web1"], T_DISK2="tvdb disk\\n", T_HOST="/dev/disk/by-id/wwn-1 aarch64-linux slim test")
assert code == 0 and "nixos-anywhere" in log, out
# The chosen profile reaches the new host; an existing host file wins loudly.
code, out, log, host, _ = run(["--profile", "core", *REMOTE], ["1", "web1"], T_PROFILE="core")
assert code == 0 and '"core"' in host and '"slim"' not in host, out + host
code, out, log, *_ = run(["--profile", "core", *REMOTE], ["1", "web1"], host_file="{ }")
assert code != 0 and "ERASED" not in out and "dotfiles.profile" in out, out
print("remote NixOS: private host file, key, disk, platform, profile, DHCP; erased only after the exact host name")

for bad in (["--host", "example", "--target", "root@x"], ["--host", "../x", "--target", "root@x"],
            ["--target", "root@x"], ["--host", "web1"], ["--host", "web1", "--target", "-oProxyCommand=x"],
            ["--profile", "full"], ["--profile", "full", *REMOTE], ["--profile", "bogus", *REMOTE], ["--profile"], ["--unknown"]):
    code, out, log, *_ = run(bad)
    assert code != 0 and log == "", (bad, out)
print("invalid options: rejected before any change")

for os_name, answer, expected in (("Linux", "1", "vps@x86_64-linux-slim"), ("Linux", "2", "vps@x86_64-linux --impure"),
                                  ("Darwin", "1", "#mac --impure\n"), ("Darwin", "2", "#mac-full --impure\n")):
    code, out, log, *_ = run([], [answer], os_name)
    assert code == 0 and expected in log and "apply-dotfiles" in log, out + log
code, out, log, *_ = run([], ["3", "root@192.0.2.1", "web1", "1", "web1"])
assert code == 0 and "nixos-anywhere" in log, out
# `make install` must keep the menu.
make = subprocess.run(["make", "-s", "-C", str(REPO), "-f", "-", "probe"], capture_output=True, text=True,
                      input='include Makefile\nprobe:\n\t@echo "[$$DOTFILES_PROFILE]"\n',
                      env={k: v for k, v in os.environ.items() if k not in ("DOTFILES_PROFILE", "MAKEFLAGS", "MAKELEVEL")})
assert make.stdout == "[]\n", make
print("menu: Linux slim/core, macOS core/full, remote NixOS")

nixos = {"DOTFILES_NIXOS_MARKER": "{tmp}/log"}
code, out, log, *_ = run(["--yes"], **nixos)
assert code != 0 and "web1.nix not found" in out, out
code, out, log, *_ = run(["--yes", "--host", "web2"], **nixos)
assert code != 0 and "nixos-rebuild" not in log, out
code, out, log, *_ = run(["--yes", "--profile", "core"], host_file="{ }", DOTFILES_ROOT_PARTITION="{tmp}", **nixos)
assert code != 0 and "nixos-rebuild" not in log and "dotfiles.profile" in out, out
code, out, log, *_ = run(["--yes"], host_file="{ }", DOTFILES_ROOT_PARTITION="{tmp}", **nixos)
assert code == 0 and "switch --impure" in log, out
print("local NixOS: unknown hosts and ignored profiles rejected")
