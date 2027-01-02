#!/usr/bin/env bash
# Homebrew removes old packages, and one missing name stops the setup of a new Mac.
# Looks up every declared tap, formula and cask; installs no package.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
export HOMEBREW_NO_AUTO_UPDATE=1
names() {
  nix --extra-experimental-features 'nix-command flakes' eval --impure --raw \
    "path:$repo/nix#darwinConfigurations.mac-full.config.homebrew.$1" \
    --apply 'items: builtins.concatStringsSep "\n" (map (item: item.name) items)'
}
status=0
taps="$(names taps)" brews="$(names brews)" casks="$(names casks)"
for name in $taps; do
  brew tap "$name" >/dev/null || { echo "missing tap: $name" >&2; status=1; }
  # brew reads formulae only from trusted taps. Trust nothing on a real machine.
  [[ -z "${CI:-}" ]] || brew trust --tap "$name"
done
for name in $brews; do brew info --formula "$name" >/dev/null || { echo "missing formula: $name" >&2; status=1; }; done
for name in $casks; do brew info --cask "$name" >/dev/null || { echo "missing cask: $name" >&2; status=1; }; done
[[ $status != 0 ]] || echo 'mac packages: every tap, formula and cask exists'
exit "$status"
