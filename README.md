# dotfiles

[![checks](https://github.com/dvdovenko/dotfiles/actions/workflows/checks.yml/badge.svg)](https://github.com/dvdovenko/dotfiles/actions/workflows/checks.yml)

One repository and one command for every machine I use: macOS, Ubuntu/Debian, and NixOS servers.
[Nix](https://nixos.org) installs packages and system settings,
[chezmoi](https://www.chezmoi.io/) installs the config files.

```sh
curl -fsSL https://raw.githubusercontent.com/dvdovenko/dotfiles/main/install.sh | bash
```

```mermaid
flowchart LR
  I[install.sh] --> M[macOS] --> D[nix-darwin + Homebrew]
  I --> U[Ubuntu / Debian] --> H[Home Manager]
  I -- over SSH --> S[NixOS server]
  P[(private directory<br>hosts, keys, secrets)] --> S
  D & H & S --> C[chezmoi: zsh, tmux, Neovim, Git]
```

## What is interesting here

- **A bare server becomes a configured one with one command.** `install.sh --host web1 --target root@IP` finds
  the disk and architecture over SSH, evaluates the whole configuration first, and erases the disk only after
  you type the host name.
- **Applications run without Docker.** A [NixOS module](nix/nixos/apps.nix) turns five lines into a sandboxed
  systemd service behind a Cloudflare Tunnel. Mistakes such as a shared port or a missing secret fail the build,
  not the server.
- **Public code, private data.** Hosts, keys and encrypted secrets live outside this repository. CI scans every
  commit for leaks.
- **The setup is tested.** CI builds every profile on x86 and ARM, boots the server in a VM and checks its
  firewall, SSH and sandbox. The [installer test](scripts/check-install.py) drives the real script through a
  terminal with fake `nix` and `ssh`.
- **Untrusted code stays in a box.** [`git secure-clone`](docs/sandbox.md) opens an unknown repository in a
  microVM without host files, keys or the SSH agent, and audits it without running it.

## Install

Run `./install.sh` for a menu, or choose directly:

| Machine | What it gets | Command |
| --- | --- | --- |
| macOS | nix-darwin, Homebrew, config files | `./install.sh --profile core` or `full` |
| Ubuntu/Debian | Home Manager, config files; `core` adds Homebrew | `./install.sh --profile slim` or `core` |
| New server over SSH | NixOS, **erases the server's disk** | `./install.sh --host web1 --target root@IP` |
| NixOS from this repository | its own host configuration | `./install.sh --yes` |

`--yes` takes the defaults without questions and `--nix-only` skips the config files. It is safe to run again,
except with `--target`. `./install.sh --help` lists everything.
[Profiles](nix/README.md#profiles) explains `slim`, `core` and `full`.

## Daily use

`make` lists all commands. The usual ones:

| Command | Effect |
| --- | --- |
| `make darwin-switch` / `make vps-switch` | Apply everything on this Mac / Ubuntu machine |
| `make dotfiles-apply` | Apply the config files only; `chezmoi diff` shows them first |
| `make deploy HOST=web1` | Build and switch a server; `make rollback HOST=web1` undoes it |
| `make update` | Raise the versions of Nix inputs and shell plugins; applies nothing |
| `make check` | All fast checks, in about 20 seconds |

## Layout

```
install.sh     one installer for every machine
Makefile       every other command
home/          config files: zsh, tmux, Neovim, Git, Starship (chezmoi source)
nix/           packages and systems: darwin/, linux/, nixos/, shared/
scripts/       what the Makefile calls; check-* are the tests
docs/          coding agents and the sandbox for untrusted code
AGENTS.md      rules and invariants for coding agents
```

To change something:

| Goal | Place |
| --- | --- |
| Add a CLI tool to every machine | [`nix/shared/cli-packages.nix`](nix/shared/cli-packages.nix) |
| Add a Mac app or a macOS setting | [`nix/darwin/`](nix/darwin) |
| Add a shell alias or function | [`home/dot_config/zsh/`](home/dot_config/zsh) |
| Change Neovim | [`home/dot_config/nvim/`](home/dot_config/nvim) |
| Add a server or an application | a file in the private directory; see [NixOS servers](nix/README.md#nixos-servers) |

## Private data

Everything about my own machines lives in `~/.config/dotfiles-private` (or `$DOTFILES_PRIVATE`), which the
installer creates and Git here never sees:

```
hosts/web1.nix      # NixOS servers: disk, addresses, domains, applications
authorized_keys     # public SSH keys that can log in
secrets/web1.yaml   # secrets, encrypted with sops
```

Back it up, for example as a separate **private** Git repository. Keep the age key from
`~/.config/sops/age/keys.txt` in a password manager. Git identities stay in
[`~/.config/git/conf.d`](home/dot_config/git/conf.d/README.md).

## Design decisions

- **Nix for packages, chezmoi for config files.** Home Manager can do both, but then every edit of an alias needs a
  Nix build, and machines without Nix get nothing.
- **Shell startup never installs anything.** It stays fast and works offline. Plugins have an explicit command.
- **Every optional tool has a fallback**, so one set of config files works on a laptop and on a minimal server.
- **Homebrew stays for Mac apps** and for tools that Nix packages badly. Nothing is managed twice.

## License

[MIT](LICENSE)
