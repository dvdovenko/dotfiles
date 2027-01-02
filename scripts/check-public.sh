#!/usr/bin/env bash
# This repository is public: fail on private files and on credentials in any commit.
set -euo pipefail
cd "$(dirname "$0")/.."
private="$(git ls-files | grep -E '^nix/(hosts|secrets)/|(^|/)(authorized_keys|\.env|id_[a-z0-9_]+|keys\.txt)$|\.(pem|key|age)$' |
  grep -vx 'nix/hosts/example.nix' || true)"
[[ -z $private ]] || { printf 'belongs in $DOTFILES_PRIVATE:\n%s\n' "$private" >&2; exit 1; }
nix --extra-experimental-features 'nix-command flakes' run --inputs-from "path:$PWD/nix" \
  nixpkgs#gitleaks -- git --redact --no-banner .
echo 'public repository: no private files or credentials'
