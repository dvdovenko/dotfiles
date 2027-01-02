#!/usr/bin/env bash
set -euo pipefail

# Activate the slim Nix profile and these dotfiles in a git secure-clone sandbox.
cd "$(dirname "$0")/.."
project=${1:-}
[[ -n $project ]] || { echo 'usage: make secure-nix NAME=demo' >&2; exit 2; }

# Enter the guest only through secure-shell, from this checkout: it keeps the
# host environment and SSH agent out and checks the sandbox every time.
bin=$(mktemp -d)
trap 'rm -rf "$bin"' EXIT
ln -s "$PWD/home/dot_local/bin/executable_git-secure-clone" "$bin/secure-shell"
guest() { bash "$bin/secure-shell" "$project" "$@"; }
guest true </dev/null

# Applies to this sandbox only and stays until the sandbox is removed.
env -i HOME="$HOME" USER="$USER" PATH="$PATH" sbx --no-input policy allow network \
  cache.nixos.org:443,install.determinate.systems:443 --sandbox "secure-$project" >/dev/null

# Tracked files only: untrusted code will be able to read them.
# Git still lists files whose deletion is not committed yet; tar would fail on them.
git ls-files -z |
  while IFS= read -r -d '' file; do [[ ! -e $file && ! -L $file ]] || printf '%s\0' "$file"; done |
  COPYFILE_DISABLE=1 tar --no-xattrs --null -T - -cf - |
  guest sh -c 'mkdir -p ~/dotfiles && tar -xf - -C ~/dotfiles'

guest bash -euo pipefail -c '
  export USER=agent NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
  cd ~/dotfiles && git init -q . && git add -A
  if [ ! -e /nix/var/nix/profiles/default/bin/nix-daemon ]; then
    curl -sSfL https://install.determinate.systems/nix |
      sudo -E sh -s -- install linux --init none --no-confirm
  fi
  # install.sh would start the daemon without the sandbox proxy settings.
  sudo -E sh -c "exec /nix/var/nix/profiles/default/bin/nix-daemon" >/tmp/nix-daemon.log 2>&1 &
  sleep 2
  bash install.sh --profile slim --yes
  sudo pkill nix-daemon
  # The sandbox PATH has ~/.local/bin but not the Nix profile.
  mkdir -p ~/.local/bin && ln -sf ~/.nix-profile/bin/zsh ~/.local/bin/zsh
' </dev/null
echo "Ready: secure-shell $project zsh"
