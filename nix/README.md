# Nix configuration

Nix owns packages and system settings. [chezmoi](https://www.chezmoi.io/) owns the files in
[`home/`](../home). `make` in the repository root lists every command.

| Directory | Machine | Outputs |
| --- | --- | --- |
| [`darwin/`](darwin) | macOS, with nix-darwin | `mac`, `mac-full` |
| [`linux/`](linux) | Ubuntu/Debian, with Home Manager | `vps@<system>`, `vps@<system>-slim` |
| [`nixos/`](nixos) | NixOS servers | one for each file in `$DOTFILES_PRIVATE/hosts` |
| [`shared/`](shared) | The CLI package list for all of them | |
| [`tests/`](tests) | A VM test of the server modules | `checks.<system>.server` |

Servers use the stable release `nixos-26.11`; the other machines follow `nixpkgs-unstable`, so the same tool
can be a little older on a server. A release gets security fixes for about seven months. To move to the next
one, change `nixpkgs-stable` in `flake.nix` and `stateVersion` in `hosts/example.nix`. Existing servers keep
their own `stateVersion`.

`make update` raises `flake.lock` and the commits of the zsh and tmux plugins. Dependabot also opens a monthly
pull request for `flake.lock`. Servers get these security fixes only after `make deploy`.

The outputs read `$USER`, `$HOME` and `$DOTFILES_PRIVATE`, so they need `--impure`. The Makefile
and `install.sh` pass it.

## Profiles

| Profile | Systems | Packages |
| --- | --- | --- |
| `slim` | Linux (default), NixOS (default) | Shell basics: Git, zsh, tmux, Starship, ripgrep, fd, fzf, jq |
| `core` | Linux, NixOS, macOS (default) | `slim` plus Neovim, Git LFS, Devbox, lazygit, bat, eza and other CLI tools |
| `full` | macOS | `core` plus credential and build tools |

The exact lists are in [`shared/cli-packages.nix`](shared/cli-packages.nix). Select one with
`DOTFILES_PROFILE=core make vps-switch` or `./install.sh --profile core`. An unsupported profile
fails before anything is installed. Projects bring their own runtimes through Devbox or devcontainers.

Config files work with every profile: Git uses `delta` or `less`, the editor is `nvim` or `nano`,
previews use `bat` or `cat`. The one exception is deliberate: without `git-lfs`, the checkout of an LFS
file fails instead of leaving a pointer file.

## macOS

The Determinate Systems installer manages Nix itself, so `nix.enable = false` keeps nix-darwin away from
its daemon. Homebrew packages are declared in [`darwin/homebrew.nix`](darwin/homebrew.nix); a switch adds
missing ones and never upgrades or removes any. Update Codex and Claude Code with
`brew upgrade --cask codex claude-code@latest`. `make check-mac-packages` finds packages that Homebrew has removed.

## Ubuntu and Debian

`core` also installs [Homebrew](https://docs.brew.sh/Homebrew-on-Linux) and the packages of the root
[`Brewfile`](../Brewfile), including Node.js, uv, Claude Code and Codex; `slim` and `--nix-only` skip it.
Homebrew needs a user with sudo and `build-essential procps curl file git`. A login shell puts Homebrew
after Nix in `PATH` and ignores an installation that another account owns.

Without systemd, as in a container, `install.sh` starts `nix-daemon` itself. The
[devcontainer](../.devcontainer/devcontainer.json) uses this to test the installation on a clean Ubuntu.

## NixOS servers

```sh
./install.sh --host web1 --target root@IP # Once. Run it from the Mac.
make secrets HOST=web1 TARGET=USER@IP     # Optional: create or edit encrypted secrets
make deploy HOST=web1 TARGET=USER@IP      # After every change
make rollback HOST=web1 TARGET=USER@IP    # Return to the previous generation
```

With a `Host web1` entry in `~/.ssh/config`, or Tailscale, `TARGET` is not needed. `USER` is
`dotfiles.user` from the host file, your own user name by default.

The server builds its own system. If it has too little memory for that, add `BUILDER=USER@ADDRESS`
to `make deploy`: a Linux machine with Nix and the same architecture.

The installer reads the architecture and disk from the server, creates `hosts/web1.nix` in the
private directory, and checks the configuration. It erases the disk only after you type the host
name. `--profile core` adds the development tools. The server needs 1.5 GB of RAM for the
installation. Its addresses must come from DHCP; otherwise add them to the host file first.

Each server has key-only SSH, a firewall, weekly garbage collection and the same
packages and dotfiles as the other machines. Applications run as sandboxed systemd
services, without Docker. Refer to the application's flake by its commit:

```nix
# ~/.config/dotfiles-private/hosts/web1.nix
{ lib, ... }:
let
  blog = builtins.getFlake "github:you/blog/<full commit hash>";
in
{
  # ...generated settings...
  services.tailscale.enable = true;
  dotfiles.cloudflareTunnel = "<tunnel UUID>";
  dotfiles.apps.blog = {
    command = lib.getExe blog.packages.x86_64-linux.default;
    port = 3000;                 # The app must listen on $HOST:$PORT.
    domain = "blog.example.com"; # Public, through the tunnel.
    secretEnv = true;            # Variables from the `blog-env` secret.
  };
}
```

To release a new version, change the commit, then run `make deploy`.

**After a kernel update**, reboot the server: a deployment switches everything except the running kernel.

**Data has no backup.** `make rollback` returns the system, not `/var/lib/app-<name>`. Before an application
stores something valuable, add a backup to the host file, for example with `services.restic.backups`.

Hosts, public keys and secrets live outside this public repository, in `DOTFILES_PRIVATE`
(default `~/.config/dotfiles-private`); see [Private data](../README.md#private-data).
Paths below are relative to it. Nix reads it from the environment, so these targets need
`--impure`; the Makefile and installer set both.

Every `hosts/<name>.nix` becomes `nixosConfigurations.<name>` and sets the host name.
`nix/hosts/example.nix` is the template. `nix/nixos/default.nix` is the common base,
`nix/nixos/disk.nix` the disk layout (BIOS and UEFI), and `nix/nixos/apps.nix` the application
module. Public keys in `authorized_keys` can log in as `dotfiles.user` on every server.
That user has `sudo` without a password, so a key gives root access.

**Secrets.** `make secrets HOST=web1` needs an installed server: it encrypts
`secrets/web1.yaml` for your key in `~/.config/sops/age/keys.txt` and for the server's SSH
host key. Back up your key. A reinstallation that changes the host key needs a new file.
A missing secret fails the build, before the server changes.

| Secret | Used by |
| --- | --- |
| `tailscale-auth-key` | `services.tailscale.enable`; without it, run `sudo tailscale up` once |
| `cloudflare-tunnel` | `dotfiles.cloudflareTunnel`: the tunnel's credentials JSON |
| `<app>-env` | `dotfiles.apps.<app>.secretEnv`: `NAME=value` lines |

**Cloudflare Tunnel.** Create it on the Mac with `cloudflared tunnel create web1`; the
credentials JSON is in `~/.cloudflared/`. Create each DNS record once with
`cloudflared tunnel route dns web1 blog.example.com`.

**Tailscale.** SSH and the ports of apps with `tailnet = true` are open to the tailnet.
To close public SSH, first check `ssh web1` over Tailscale, then set
`services.openssh.openFirewall = false`.

**Applications.** An app runs as `app-<name>` under a temporary user and can write only to
`/var/lib/app-<name>`. Read its log with `journalctl -u app-<name>`.

**Dotfiles.** `dotfiles.service` applies `home/` on every deployment and overwrites
edits made on the server to those files.

### Security checks of your own servers

Scan only servers you own, and start with a test environment. The checks run at
a low rate and do not exploit, load or guess passwords. They need Nix, and `web`
needs Docker.

```sh
scripts/security-scan.sh ports 203.0.113.10        # repeat with the Tailscale address
scripts/security-scan.sh web https://qa.example.com
scripts/security-scan.sh image traefik:v3.7.23
scripts/security-scan.sh deps ~/Developer/project
```

UDP ports, logged-in pages and access between users need a manual check.
