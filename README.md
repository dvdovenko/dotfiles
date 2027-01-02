# dotfiles

One repository for every machine: NixOS servers, macOS, and Ubuntu/Debian.
Nix installs packages and system settings. [chezmoi](https://www.chezmoi.io/)
installs the files in `home/` into `$HOME`.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/dvdovenko/dotfiles/main/install.sh | bash
```

With an existing checkout, run `./install.sh`. A menu offers what fits the machine:

| Machine | What it gets | Without the menu |
| --- | --- | --- |
| macOS (`danylo-mbp`) | nix-darwin, Homebrew, dotfiles | `./install.sh --profile core` or `full` |
| Ubuntu/Debian | Home Manager, dotfiles; `core` adds Linuxbrew | `./install.sh --profile slim` or `core` |
| New server over SSH | NixOS, **erases the server's disk** | `./install.sh --host web1 --target root@IP` |
| NixOS from this repository | its own host configuration | `./install.sh --yes` |

`--yes` takes the defaults without questions (`slim` on Linux, `core` on macOS),
`--nix-only` skips dotfiles and plugins. `DOTFILES_PROFILE` also selects the profile;
`DOTFILES_DIR` (default `~/dotfiles`) and `DOTFILES_REPO` select the checkout.
`scripts/bootstrap.sh` still works and equals `install.sh --yes`.

## NixOS servers

```sh
./install.sh --host web1 --target root@IP   # Once. Run it from the Mac.
make secrets HOST=web1 TARGET=danylo@IP     # Optional: create or edit encrypted secrets
make deploy HOST=web1 TARGET=danylo@IP      # After every change
make rollback HOST=web1 TARGET=danylo@IP    # Return to the previous generation
```

With a `Host web1` entry in `~/.ssh/config`, or Tailscale, `TARGET` is not needed.

The installer reads the architecture and disk from the server, creates
`nix/hosts/web1.nix`, and checks the configuration. It erases the disk only after you
type the host name. The server needs 1.5 GB of RAM for the installation. Its addresses
must come from DHCP; otherwise add them to the host file first.

Each server has key-only SSH, a firewall, weekly garbage collection and the same
packages and dotfiles as the other machines. Applications run as sandboxed systemd
services, without Docker. Add the application's flake to `inputs` in `nix/flake.nix`:

```nix
# nix/hosts/web1.nix
{ inputs, lib, ... }:
{
  # ...generated settings...
  services.tailscale.enable = true;
  dotfiles.cloudflareTunnel = "<tunnel UUID>";
  dotfiles.apps.blog = {
    command = lib.getExe inputs.blog.packages.x86_64-linux.default;
    port = 3000;                 # The app must listen on $HOST:$PORT.
    domain = "blog.example.com"; # Public, through the tunnel.
    secretEnv = true;            # Variables from the `blog-env` secret.
  };
}
```

To release a new version: `nix flake update blog --flake ./nix`, then `make deploy`.
See [nix/README.md](nix/README.md#nixos-servers) for secrets, Tailscale and DNS.

## Layout

- `install.sh`: the installer for all machines.
- `nix/`: NixOS, nix-darwin, Home Manager, and shared CLI packages.
- `nix/hosts/`: one file per NixOS server.
- `home/`: chezmoi source for zsh, tmux, Starship, Git, and Neovim.

chezmoi copies tracked config files into `$HOME`. oh-my-zsh, the zsh plugin
loader, TPM, and Neovim keep their existing plugin managers. The installer runs
`scripts/install-plugins.sh`; shell startup never installs
tools or clones repositories. Neovim plugins install on the first `nvim` launch
through lazy.nvim; use `make nvim-plugins-install` to install them in advance. Local Git
identities in `~/.config/git/conf.d/*.gitconfig`, plugin clones, histories, and
caches stay outside chezmoi's source state.

## Profiles

| Profile | Packages |
| --- | --- |
| `slim` | `gitMinimal openssh curl less zsh tmux starship chezmoi coreutils gnumake gnused nano ripgrep fd fzf jq` |
| `core` | Current CLI tools, Neovim/NvChad, Git LFS and Devbox |
| `full` | Core plus credential tools, standalone runtimes and build tools |

Use `./install.sh --profile core` or
`make vps-switch DOTFILES_PROFILE=core` for a Linux development environment with Linuxbrew and its Brewfile packages.
On macOS, use `./install.sh --profile full` or
`make darwin-build DOTFILES_PROFILE=full` for the full setup.
Unsupported profiles fail before bootstrap installs packages or updates the checkout.
Projects can supply runtimes through Devbox or devcontainers.
On `danylo-mbp` (core/full), Homebrew installs Codex and Claude Code (`latest` channel).
Linux core installs them from the root `Brewfile`; slim does not. Automatic updates
remain deferred; update them with `brew upgrade --cask codex claude-code@latest`.
The macOS zsh wrappers prefer Brew binaries while older Nix installs remain active.

Shell and Git use `nvim` when available, otherwise `nano`; Git uses `delta`
when available, otherwise `less`/`cat`. File previews use `bat` or `cat`,
and the tmux Git popup uses `lazygit` or a Git log in `less`.
`slim` omits Git LFS but keeps the required LFS filter: an LFS checkout
without `git-lfs` fails explicitly. Existing personal `.vimrc` and
`.vim_runtime` are left untouched; this repository no longer manages amix/vimrc.

Install the stages separately from the repository root:

```sh
./install.sh --yes --nix-only    # First install: Nix and its configuration
make nix-install                 # Activate Nix with Nix already installed
make dotfiles-apply              # Apply config files with chezmoi installed
make plugins-install            # Install shell and tmux plugins explicitly
```

On Linux, `--nix-only` skips Homebrew, chezmoi application and plugin installation.
On macOS, Nix activation also applies the existing system settings and declarative
Homebrew packages; first bootstrap still prepares Homebrew for that configuration.
The default bootstrap continues to install both Nix and dotfiles.

Install editor tools explicitly with `:MasonInstall <tool>` and parsers with
`:TSInstall <language>`; neither is installed in bulk at startup.

## Neovim

NvChad provides LSP completion, snippets, Telescope, Git signs, Neo-tree and Harpoon.
Mason tools load before LSP and are appended to `PATH`, preserving project tools.
Install the configured web and dotfiles tools once inside Neovim:

```vim
:MasonInstall typescript-language-server html-lsp css-lsp json-lsp yaml-language-server tailwindcss-language-server eslint-lsp graphql-language-service-cli prisma-language-server bash-language-server lua-language-server prettier stylua
:TSInstall lua luadoc vim vimdoc javascript typescript tsx jsdoc html css json yaml graphql prisma bash nix markdown markdown_inline
```

Rust, Go and Docker LSP are also configured; install `rust-analyzer`, `gopls` and
`dockerfile-language-server` with Mason when needed. Servers may need project
configuration (for example ESLint, Tailwind or GraphQL). Node-based tools need
Node.js on `PATH`; launch Neovim from the project's Devbox environment if required.
On macOS, Tree-sitter uses Apple's compiler and the SDK selected by `xcrun`,
avoiding conflicts with an inherited `SDKROOT` or older Nix compiler.

[Copilot](https://github.com/zbirenbaum/copilot.lua) supplies automatic inline AI
suggestions. Run `:Copilot auth` once and complete GitHub sign-in. It requires
Copilot access and sends code context to GitHub. The native language server is
downloaded on first use. Use `:Copilot disable` to turn it off for the session.

| Key | Action |
| --- | --- |
| `Ctrl+Space` | Open completion |
| `Tab` / `Shift+Tab` | Navigate completion or jump through snippets |
| `Enter` | Confirm an explicitly selected completion |
| `Alt+l` | Accept Copilot suggestion |
| `Alt+]` / `Alt+[` | Next / previous AI suggestion |
| `Ctrl+]` | Dismiss AI suggestion |
| `gd` / `grr` / `K` | Definition / references / hover |
| `Space ra` / `gra` | Rename / code action |
| `Space fm` | Format with project-local Prettier when available, otherwise Mason |
| `Space ff` / `Space fw` | Find files / search project text |
| `Space ha` / `Ctrl+e` | Pin file / open Harpoon |

`Space` is the leader key. Formatting runs manually; completion hides AI ghost
text while its menu is open. On macOS, configure the terminal's Option key as
Alt/Esc+ if `Alt` shortcuts insert special characters.

Run focused checks with the applied config and installed plugins:

```sh
nvim --headless -n -i NONE '+luafile home/dot_config/nvim/tests/completion.lua' +qa!
nvim --headless -n -i NONE '+luafile home/dot_config/nvim/tests/package_hover.lua' +qa!
```

## Homebrew and Linuxbrew

macOS bootstrap installs [Homebrew](https://docs.brew.sh/Installation) before Nix
activation. Linux core bootstrap installs Homebrew and the Linux Brewfile; slim skips it.
The manual commands below remain available. Linuxbrew is Homebrew on Linux, with its standard prefix at
`/home/linuxbrew/.linuxbrew`; macOS uses `/opt/homebrew` on Apple Silicon or
`/usr/local` on Intel. Run as a non-root user with sudo access. macOS needs
Xcode Command Line Tools; Linux needs a compiler/build tools, procps, curl,
file, and Git (on Ubuntu: `sudo apt-get install build-essential procps curl file git`).
The installer runs noninteractively, so fresh installations need available sudo
credentials. Setup reuses an existing `brew`, including one outside `PATH`.
If Nix is installed but `curl` is missing from `PATH`, setup supplies it from
the pinned nixpkgs input before Home Manager activation.

```sh
make brew-install  # Install Homebrew only
make brew-bundle   # Install optional packages from this checkout's Brewfile
make brew-check    # Check Brewfile packages without installing or upgrading
```

macOS packages remain managed by `nix/darwin/homebrew.nix`, including casks.
The root `Brewfile` lists the Linux development tools, including Node.js, uv,
Claude Code and Codex; core bootstrap installs them. Homebrew packages are separate from the Nix CLI profiles.
Bundle installation disables automatic updates and upgrades, and never runs
cleanup. [Brewfile](https://docs.brew.sh/Brew-Bundle-and-Brewfile) does not pin
versions. Login zsh initializes an existing Homebrew installation while keeping
inherited paths, including Nix, first; shell startup never installs packages.

## Codex environment

Keep local secrets in `~/.codex/.env` with permissions `0600`; do not add the
file to this repository. Use trusted, shell-compatible `NAME=value` assignments.
The zsh `codex` function exports these values only for the CLI and its children
when invoked. It respects `CODEX_HOME` and works without an `.env` file.

Codex desktop reads `~/.codex/.env` directly. Fully quit and reopen the app after
changing it; the zsh function is only for CLI launches. MCP forwarding still
depends on each server's `config.toml` settings. See the
[official desktop environment guidance](https://help.openai.com/en/articles/20001253-configure-codex-with-amazon-bedrock).

## Security checks of your own servers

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

## Isolated repositories on macOS

Use [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/usage/) for a
networked development microVM per project. Tested with `docker/tap/sbx` 0.56.0
on Apple Silicon. On a new Mac, follow the [Docker install and sign-in steps](https://docs.docker.com/ai/sandboxes/install/)
including Homebrew tap trust. chezmoi installs the commands in `~/.local/bin`.

```sh
git secure-clone https://github.com/octocat/Hello-World.git demo
secure-audit demo         # report on install hooks, hidden code and dependencies
make secure-nix NAME=demo # optional: slim Nix profile and dotfiles, about a minute
secure-shell demo git status
secure-shell demo         # interactive Bash in /home/agent/workspace/repo
secure-codex demo         # interactive Codex in the same checkout
secure-stop demo          # keeps the checkout and guest home for the next session
```

Omit `demo` to derive the name from the repository, replacing dots and
underscores with hyphens. Use a distinct name for each clone. The sandbox
is called `secure-demo` in `sbx ls`. Inspect it with `sbx inspect secure-demo`
and check egress rules with `sbx policy ls secure-demo --wide`. A failed clone
can leave a sandbox behind. Removing it with `sbx rm secure-demo` permanently
deletes guest files, including unpushed changes.

`make secure-nix` copies the tracked dotfiles into the guest and activates the
`slim` profile there; use `secure-shell demo zsh` afterwards. Secrets, hosts and
SSH keys are not copied. That sandbox keeps access to the Nix cache and installer.

`secure-audit` reads the checkout and executes nothing from it. It lists code
that runs on install or when an editor opens the folder, off-screen and
obfuscated code, dynamic execution, compiled files, unusual dependency sources,
and known malicious or vulnerable dependencies. A clean report does not prove
that a repository is safe: open and run it only in the sandbox.

The sandbox suits unknown repositories. Do not run known malware in it: use a
separate disposable server without Tailscale, credentials or access to your network.

The wrapper creates a Docker Codex kit with 2 CPUs and 4 GiB, without a host
workspace, shared skills or MCP servers. Git clones over HTTPS in the guest
without credential helpers, redirects or recursive submodules. It never
runs the repository's Dev Container configuration. The wrapper clears the
host environment except for HOME, USER, PATH and TERM, checks mounts and
SSH forwarding, and rejects other services' credentials in the global and
project scopes. Use the wrappers on resume too. A direct sbx session can
forward your SSH agent.

This is a **networked** environment. The existing sbx policy applies.
Guest code can make allowed requests, use authorized services, and interact
with enabled host integrations such as the browser and clipboard. Review
project instructions before trusting them. Avoid entering secrets in the guest.

For [Codex authentication](https://docs.docker.com/ai/sandboxes/agents/codex/),
prefer `sbx secret set openai --sandbox secure-demo` on the Mac after creation
for a project-specific API key. The ChatGPT alternative
`sbx secret set openai --oauth` is global. Use it before creating sandboxes
only if you want to share that authorization. The wrapper uses
`workspace-write` with `on-request` approvals and skips the host Codex
configuration, including `~/.codex/.env` and `auth.json`.

The tested kit has Python and a private Docker Engine. For Node.js, run
this **inside** `secure-shell demo`. The bind mount refers to the guest checkout.

```sh
docker run --rm -it -v "$PWD:/app" -w /app node:24-alpine sh
```

## Update

After pulling the repository, run `make darwin-switch` on this Mac or
`make vps-switch` on Ubuntu/Debian. NixOS servers use `make deploy`. The first two commands switch Nix first, then apply chezmoi.
For config-only changes, use `make dotfiles-apply`. Preview with `chezmoi diff`
and check pending changes with `chezmoi status`.

On the first migration from Stow or Home Manager symlinks,
`scripts/apply-dotfiles.sh` saves the previous links and their contents under
`~/.local/state/dotfiles-migration.*` before replacing them. It keeps local
plugin clones and Git identities in the new real directories. Existing regular
files are left for chezmoi to compare; conflicts require a decision.

See [nix/README.md](nix/README.md) for Nix prerequisites, build-only commands,
and devcontainer details.

## Validation

The 2026-10-08 checks built Linux slim/core on aarch64 and x86_64 in isolated
Nix 2.35.1 containers, and macOS core/full on Apple Silicon, without activation.
The x86_64 container used QEMU with Nix `filter-syscalls = false` for compatibility;
the repository configuration keeps its existing builder settings.
Profile/default selection, package boundaries, shell fallbacks, Git editor/pager,
required LFS failure, fzf previews and isolated tmux config checks passed.
The nixpkgs, Home Manager and nix-darwin locks are unchanged.

Measured runtime closures (sum of recursive `narSize`; Linux `config.home.path`,
macOS `config.system.path`):

| System | slim | core | full |
| --- | ---: | ---: | ---: |
| x86_64-linux | 542.7 MiB | 2020.6 MiB | — |
| aarch64-linux | 567.7 MiB | 2059.7 MiB | — |
| aarch64-darwin | — | 2702.3 MiB | 3309.0 MiB |

These include the requested `gnused` addition. Package download/build inputs,
total `/nix/store`, plugin downloads and user data are separate measurements.
CI builds Linux slim/core for both architectures and macOS core/full.
A fresh VPS bootstrap, activation and old-generation cleanup remain separate;
these checks do not establish deployed-host disk savings.
