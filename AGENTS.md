# Instructions for coding agents

Claude Code, Codex and others read this file. It holds only what the code does not show.

## Verify

- `make check` runs every fast check in parallel, in about 20 seconds. Run it before you call a change done.
- `make fmt` formats Nix and Lua. Do not run shfmt.
- After a change in `nix/`, also build what it affects: `make darwin-build` on macOS,
  `make vps-build` on Linux. `make check-nixos` boots a VM and needs Linux; CI runs it.
- A Nix refactor must not change the result. Compare `nix eval --impure --raw ./nix#<output>.drvPath` before and after.
- The targets `*-switch`, `deploy`, `dotfiles-apply` and `install` change a real machine.
  Run them only when the user asks.

## Ownership: one tool per thing

- Nix: packages and system settings. chezmoi: files in `$HOME`, from `home/`. Homebrew: Mac apps, and tools
  that Nix packages badly. Never let two of them manage the same file or package.
- Shell startup never installs, clones or downloads. Explicit `make` targets do.
- Every optional tool needs a fallback, because `slim` has few tools. `check-shell` tests both cases.

## Invariants

- The repository is public. Hosts, keys and secrets belong in `$DOTFILES_PRIVATE`. `check-public` scans the history too.
- Nix reads `$USER`, `$HOME` and `$DOTFILES_PRIVATE` from the environment, so these outputs need `--impure`.
- Flakes see only files that Git tracks: `git add -N` a new Nix file before you evaluate it.
- `install.sh` and `setup-homebrew.sh` run on macOS's bash 3.2: no `mapfile`, `declare -A` or `${x,,}`.
- `install.sh` erases a disk only after the user types the host name. Nothing may bypass that, `--yes` included.
- `install.sh` fills in `nix/hosts/example.nix` with sed. Keep its quoted default values, the `(*)` marks and the
  header from `# Template` to `# Never`.
- The Makefile must not export `DOTFILES_PROFILE`, or `make install` loses its menu.
- In a check script, `! grep ...` never fails, because `set -e` ignores it. Use `if grep ...; then exit 1; fi`.

## Misleading places

- `.codex/AGENTS.md` is the owner's personal Codex configuration (`~/.codex/AGENTS.md` links to it), not the
  instructions for this repository. Tools rewrite parts of it.
- `home/` uses chezmoi names: `dot_zshrc` is `.zshrc`, `executable_x` is `x` with mode 755.

## Style

- Comments explain why, not what. Plain, short sentences.
- Prefer deleting to adding. No option without a second use, no dependency for a few lines of code.
- A bug fix comes with a check that fails without it.
