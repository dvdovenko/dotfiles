#!/usr/bin/env bash
#
# One installer for every machine. Run without options for a menu:
#   curl -fsSL https://raw.githubusercontent.com/dvdovenko/dotfiles/main/install.sh | bash
#   ./install.sh
#
# It installs Nix if needed, gets this repository, then activates:
#   macOS            nix-darwin + Homebrew + chezmoi        --profile core|full
#   Ubuntu/Debian    Home Manager + chezmoi                 --profile slim|core
#   NixOS            the host's own configuration           [--host NAME]
#   remote server    NixOS over SSH, ERASES its disk        --host NAME --target root@IP
#
# Safe to run again, except --target. Runs on macOS's bash 3.2.
# Env: DOTFILES_DIR (default ~/dotfiles), DOTFILES_REPO, DOTFILES_PROFILE.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: install.sh [options]
  --profile NAME   slim|core on Linux, core|full on macOS
  --nix-only       skip dotfiles, plugins and Linux Homebrew
  --host NAME      NixOS host from nix/hosts
  --target SSH     install NixOS on this server; ERASES its disk
  --yes            no menu, use the defaults (never skips the erase prompt)
EOF
}
die() { echo "install: $*" >&2; exit 1; }
step() { echo "==> $*"; }

# `curl | bash` occupies stdin, so questions use the terminal directly.
has_tty() { [ -t 1 ] && { : </dev/tty; } 2>/dev/null; }

# choose PROMPT OPTION... -> $choice
choose() {
  local PS3="$1 "
  shift
  select choice in "$@"; do
    [ -z "$choice" ] || return 0
  done </dev/tty
  die 'nothing selected'
}

ask() { # ask PROMPT -> $answer
  printf '%s ' "$1" >/dev/tty
  IFS= read -r answer </dev/tty || die 'no answer'
}

nix_cmd() { nix --extra-experimental-features 'nix-command flakes' "$@"; }

source_nix() {
  local profile
  for profile in /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
    # shellcheck disable=SC1090
    [[ ! -e "$profile" ]] || . "$profile"
  done
}

ensure_nix() {
  # Without systemd (containers) the installer must not register a service,
  # and nix-daemon has to be started by hand.
  local no_systemd=false
  if [ "$os" = Linux ] && [ ! -d /run/systemd/system ]; then no_systemd=true; fi

  source_nix
  if command -v nix >/dev/null 2>&1; then
    step "Nix already installed ($(nix --version))"
  else
    step 'Installing Nix (Determinate Systems installer)'
    set -- install
    if [ "$no_systemd" = true ]; then set -- install linux --init none; fi
    curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
      | sh -s -- "$@" --no-confirm
    source_nix
  fi

  if [ "$no_systemd" = true ] && ! nix_cmd store ping >/dev/null 2>&1; then
    step 'Starting nix-daemon manually (no systemd to supervise it)'
    # Absolute path: sudo resets PATH to one without the Nix profile.
    sudo /nix/var/nix/profiles/default/bin/nix-daemon >/tmp/nix-daemon.log 2>&1 &
    disown
    sleep 1
  fi
}

ensure_checkout() {
  # Minimal Debian images have no git; Nix can lend one.
  if ! command -v git >/dev/null 2>&1; then
    git() { nix_cmd run nixpkgs#git -- "$@"; }
  fi
  if [ -d "$DOTFILES_DIR/.git" ]; then
    step "$DOTFILES_DIR already cloned, pulling latest (fast-forward only)"
    git -C "$DOTFILES_DIR" pull --ff-only \
      || step "pull skipped (local changes or diverged), continuing with what's on disk"
  else
    step "Cloning $DOTFILES_REPO to $DOTFILES_DIR"
    git clone "$DOTFILES_REPO" "$DOTFILES_DIR"
  fi
  cd "$DOTFILES_DIR"
}

install_darwin() {
  local suffix=''
  [ "$profile" != full ] || suffix=-full
  # nix-darwin also owns the declarative Homebrew packages.
  bash scripts/setup-homebrew.sh
  step "Activating nix-darwin (danylo-mbp$suffix)"
  sudo -H "$(command -v nix)" run --inputs-from "path:$DOTFILES_DIR/nix" \
    nix-darwin -- switch --flake "path:$DOTFILES_DIR/nix#danylo-mbp$suffix"
}

install_home_manager() {
  local suffix=''
  [ "$profile" != slim ] || suffix=-slim
  step "Activating Home Manager (vps@$arch-linux$suffix)"
  nix_cmd run --inputs-from "path:$DOTFILES_DIR/nix" home-manager -- \
    switch --flake "./nix#vps@$arch-linux$suffix" --impure
  if [ "$profile" = core ] && [ "$nix_only" = false ]; then
    bash scripts/setup-homebrew.sh bundle
  fi
}

# This machine already runs NixOS.
install_nixos() {
  host="${host:-$(uname -n)}"
  [ -f "nix/hosts/$host.nix" ] \
    || die "nix/hosts/$host.nix not found. Run install.sh --host $host --target root@THIS_SERVER from another machine."
  # Another partition layout would leave the next boot without a root disk.
  [ -e "${DOTFILES_ROOT_PARTITION:-/dev/disk/by-partlabel/disk-main-root}" ] \
    || die 'this NixOS was not partitioned by this repository (nix/nixos/disk.nix); reinstall it with --target.'
  step "Activating NixOS ($host)"
  nix_cmd run --inputs-from "path:$DOTFILES_DIR/nix" nixpkgs#nixos-rebuild-ng -- \
    switch --flake "$DOTFILES_DIR/nix#$host" --elevate sudo
}

# Writes the chosen public key without its comment: this repository is public.
ensure_authorized_key() {
  [ ! -s nix/authorized_keys ] || return 0
  local file files=()
  for file in "$HOME"/.ssh/*.pub; do [ ! -f "$file" ] || files+=("$file"); done
  [ "${#files[@]}" -gt 0 ] || die 'no ~/.ssh/*.pub found; add a public key to nix/authorized_keys.'
  echo 'This key will be the only way to log in to your NixOS servers.'
  choose 'Public key:' "${files[@]}"
  awk '{ print $1, $2 }' "$choice" > nix/authorized_keys
}

# Install NixOS on another machine over SSH.
install_remote() {
  local facts remote_arch remote_disk dhcp disk
  has_tty || die '--target needs a terminal to confirm erasing the disk.'

  step "Inspecting $target"
  facts="$(ssh "$target" '
    uname -m
    lsblk -slno NAME,TYPE "$(findmnt -nvo SOURCE /)" | while read -r name type; do
      if [ "$type" = disk ]; then echo "/dev/$name"; break; fi
    done
    if ip -4 route show default | grep -q "proto dhcp"; then echo yes; else echo no; fi
  ')"
  { read -r remote_arch; read -r remote_disk; read -r dhcp; } <<< "$facts" || true
  case "$remote_arch" in
    x86_64|aarch64) ;;
    *) die "unsupported server architecture '$remote_arch'" ;;
  esac

  if [ ! -f "nix/hosts/$host.nix" ]; then
    case "$remote_disk" in
      /dev/?*) ;;
      *) die "could not find the root disk; copy nix/hosts/example.nix to nix/hosts/$host.nix and set dotfiles.disk." ;;
    esac
    sed -e "s|\"x86_64-linux\"|\"$remote_arch-linux\"|" -e "s|\"/dev/sda\"|\"$remote_disk\"|" \
      -e '/^# Template/,/^# file/d' nix/hosts/example.nix > "nix/hosts/$host.nix"
    step "Created nix/hosts/$host.nix"
  fi
  ensure_authorized_key
  # Flakes only see files known to Git.
  git add -N nix/hosts nix/authorized_keys

  step 'Checking the configuration before touching the server'
  nix_cmd eval --raw "./nix#nixosConfigurations.$host.config.system.build.toplevel.drvPath" >/dev/null
  disk="$(nix_cmd eval --raw "./nix#nixosConfigurations.$host.config.dotfiles.disk")"

  echo
  ssh "$target" "hostname; lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS '$disk'" \
    || die "$disk does not exist on $target; fix dotfiles.disk in nix/hosts/$host.nix."
  echo
  if [ "$dhcp" = no ]; then
    echo "WARNING: $target does not seem to use DHCP. Without static addresses in"
    echo "nix/hosts/$host.nix it may stay unreachable after the installation."
  fi
  echo "ALL DATA on $disk of $target will be ERASED and replaced by NixOS."
  ask "Type '$host' to continue:"
  [ "$answer" = "$host" ] || die 'cancelled, the server was not changed.'

  nix_cmd run --inputs-from "path:$DOTFILES_DIR/nix" nixpkgs#nixos-anywhere -- \
    --flake "$DOTFILES_DIR/nix#$host" --copy-host-keys --target-host "$target"

  cat <<EOF
==> NixOS installed; $target reboots now. Commit nix/hosts/$host.nix.
    Root login is closed. Log in as danylo@${target#*@}, then later:
      make deploy  HOST=$host TARGET=danylo@${target#*@}
      make secrets HOST=$host TARGET=danylo@${target#*@}
EOF
}

menu() {
  local remote='NixOS on a remote server over SSH (erases its disk)'
  echo "dotfiles installer: $os $arch"
  case "$platform" in
    Darwin) choose 'Install:' 'this Mac: core' 'this Mac: full (adds credential and build tools)' "$remote" ;;
    Linux) choose 'Install:' 'this machine: slim (shell basics)' 'this machine: core (development tools, Homebrew)' "$remote" ;;
    NixOS) choose 'Install:' 'this NixOS machine' "$remote" ;;
  esac
  case "$choice" in
    "$remote")
      ask 'SSH address (root@IP):'; target="$answer"
      ask 'Host name:'; host="$answer"
      ;;
    *': slim'*) profile=slim ;;
    *': core'*) profile=core ;;
    *': full'*) profile=full ;;
  esac
}

main() {
  nix_only=false
  host='' target='' choice='' answer=''
  profile="${DOTFILES_PROFILE:-}"
  local interactive=false
  if [ "$#" -eq 0 ] && [ -z "$profile" ]; then interactive=true; fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --nix-only) nix_only=true ;;
      --yes) ;;
      --profile|--host|--target)
        [ -n "${2:-}" ] || { usage >&2; exit 2; }
        case "$1" in
          --profile) profile="$2" ;;
          --host) host="$2" ;;
          --target) target="$2" ;;
        esac
        shift
        ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
    shift
  done

  # Bare `docker exec`, cron and some Ansible setups do not export these.
  export USER="${USER:-$(id -un)}"
  if [ -z "${HOME:-}" ]; then
    HOME="$(getent passwd "$USER" 2>/dev/null | cut -d: -f6)"
    [ -n "$HOME" ] || die 'HOME is not set'
    export HOME
  fi
  DOTFILES_REPO="${DOTFILES_REPO:-https://github.com/dvdovenko/dotfiles.git}"
  DOTFILES_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"

  os="$(uname -s)"
  arch="$(uname -m)"
  case "$arch" in
    x86_64) ;;
    aarch64|arm64) arch=aarch64 ;;
    *) die "unsupported architecture '$arch'" ;;
  esac
  platform="$os"
  if [ "$os" = Linux ] && [ -e "${DOTFILES_NIXOS_MARKER:-/etc/NIXOS}" ]; then platform=NixOS; fi
  case "$platform" in Darwin|Linux|NixOS) ;; *) die "unsupported OS '$os'" ;; esac

  if [ "$interactive" = true ] && has_tty; then menu; fi

  # Reject bad input before installing or changing anything.
  if [ -n "$target" ]; then
    [ -n "$host" ] || die '--target requires --host NAME'
    case "$target" in -*) die "invalid target '$target'" ;; esac
  elif [ -n "$host" ] && [ "$platform" != NixOS ]; then
    die '--host without --target works only on NixOS'
  fi
  if [ -n "$host" ]; then
    [[ "$host" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ && "$host" != example ]] \
      || die "invalid host name '$host': use lowercase letters, digits and hyphens"
  fi
  if [ -z "$target" ]; then
    case "$platform:$profile" in
      NixOS:*) ;;
      Linux:) profile=slim ;;
      Darwin:) profile=core ;;
      Linux:slim|Linux:core|Darwin:core|Darwin:full) ;;
      Linux:*) die 'Linux supports only DOTFILES_PROFILE=slim|core' ;;
      Darwin:*) die 'Darwin supports only DOTFILES_PROFILE=core|full' ;;
    esac
  fi

  ensure_nix
  ensure_checkout
  if [ -n "$target" ]; then
    install_remote
    return
  fi
  case "$platform" in
    Darwin) install_darwin ;;
    Linux) install_home_manager ;;
    NixOS) install_nixos; return ;; # Its services apply the dotfiles.
  esac
  if [ "$nix_only" = false ]; then
    scripts/apply-dotfiles.sh
    scripts/install-plugins.sh
  fi
  step 'Done. Open a new terminal to use the new shell.'
}

# Called last, so an interrupted download runs nothing.
main "$@"
