#!/usr/bin/env bash
# Static checks with the locked nixpkgs' tools: lint.sh [--fix]
# shfmt is absent on purpose: it would only make the short one-line guards longer.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DOTFILES_LINT_SHELL:-}" ]]; then
  DOTFILES_LINT_SHELL=1 exec nix --extra-experimental-features 'nix-command flakes' shell \
    --inputs-from "path:$PWD/nix" nixpkgs#{nixfmt,deadnix,shellcheck,stylua,actionlint,zsh} \
    --command bash scripts/lint.sh "$@"
fi

# read, not mapfile: macOS has bash 3.2.
list() { files=(); while IFS= read -r file; do files+=("$file"); done; }
stylua=(stylua --config-path home/dot_config/nvim/dot_stylua.toml home/dot_config/nvim)
list < <(git ls-files --cached --others --exclude-standard '*.nix' | while read -r f; do [[ ! -e $f ]] || echo "$f"; done)

if [[ "${1:-}" = --fix ]]; then
  nixfmt "${files[@]}"
  "${stylua[@]}"
  exit
fi

status=0
run() { "$@" || { echo "lint: $1 failed" >&2; status=1; }; }
run nixfmt --check "${files[@]}"
run deadnix --fail "${files[@]}"
run "${stylua[@]}" --check
run actionlint
# Everything with a sh or bash shebang, whatever its name.
list < <(git grep -lIE --untracked '^#!.*[/ ](ba)?sh$' -- ':!*.md' ':!*.py' |
  while read -r f; do if head -1 "$f" | grep -qE '^#!.*[/ ](ba)?sh$'; then echo "$f"; fi; done)
run shellcheck "${files[@]}"
# zsh is unknown to shellcheck; at least the syntax must be valid.
for file in home/dot_zshenv home/dot_config/zsh/*; do run zsh -n "$file"; done
[[ $status != 0 ]] || echo 'lint: nixfmt, deadnix, stylua, actionlint, shellcheck and zsh syntax passed'
exit "$status"
