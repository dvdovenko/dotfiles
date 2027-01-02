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
# Env: DOTFILES_DIR (default ~/dotfiles), DOTFILES_REPO, DOTFILES_PROFILE, and
# DOTFILES_PRIVATE (default ~/.config/dotfiles-private): NixOS hosts, public keys
# and encrypted secrets, kept outside the public repository.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: install.sh [options]
  --profile NAME   slim|core on Linux and NixOS, core|full on macOS
  --nix-only       skip dotfiles, plugins and Linux Homebrew
  --host NAME      NixOS host from $DOTFILES_PRIVATE/hosts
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
    # shellcheck disable=SC2024 # The log belongs to this user, not to root.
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
  step "Activating nix-darwin (mac$suffix)"
  sudo -H "$(command -v nix)" run --inputs-from "path:$DOTFILES_DIR/nix" \
    nix-darwin -- switch --flake "path:$DOTFILES_DIR/nix#mac$suffix" --impure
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

# Evaluates the whole host, so mistakes stop here -> $disk $system $host_profile $user
read_host() {
  local values
  values="$(nix_cmd eval --impure --raw "$DOTFILES_DIR/nix#nixosConfigurations.$host.config" --apply '
    c: builtins.seq c.system.build.toplevel.drvPath
      "${c.dotfiles.disk} ${c.nixpkgs.hostPlatform.system} ${c.dotfiles.profile} ${c.dotfiles.user}"')"
  read -r disk system host_profile user <<< "$values"
  # The host file decides; do not ignore a different choice silently.
  [ -z "$profile" ] || [ "$profile" = "$host_profile" ] \
    || die "$host_file uses the '$host_profile' profile; change dotfiles.profile there instead of passing '$profile'."
}

# This machine already runs NixOS.
install_nixos() {
  local disk system host_profile user host_file
  host="${host:-$(uname -n)}"
  host_file="$DOTFILES_PRIVATE/hosts/$host.nix"
  [ -f "$host_file" ] \
    || die "$host_file not found. Copy your private directory here, or run install.sh --host $host --target root@THIS_SERVER from another machine."
  # Another partition layout would leave the next boot without a root disk.
  [ -e "${DOTFILES_ROOT_PARTITION:-/dev/disk/by-partlabel/disk-main-root}" ] \
    || die 'this NixOS was not partitioned by this repository (nix/nixos/disk.nix); reinstall it with --target.'
  read_host
  step "Activating NixOS ($host)"
  nix_cmd run --inputs-from "path:$DOTFILES_DIR/nix" nixpkgs#nixos-rebuild-ng -- \
    switch --impure --flake "$DOTFILES_DIR/nix#$host" --elevate sudo
}

ensure_authorized_key() {
  local keys="$DOTFILES_PRIVATE/authorized_keys" file files=()
  [ ! -s "$keys" ] || return 0
  # Plain keys only: sshd does not accept certificates (*-cert.pub) here.
  for file in "$HOME"/.ssh/*.pub; do
    if grep -qsE '^(ssh-(ed25519|rsa)|ecdsa-sha2-[a-z0-9-]+|sk-(ssh-ed25519|ecdsa-sha2-[a-z0-9-]+)@openssh\.com) ' "$file"; then
      files+=("$file")
    fi
  done
  [ "${#files[@]}" -gt 0 ] || die "no usable ~/.ssh/*.pub found; add a public key to $keys."
  echo 'This key will be the only way to log in to your NixOS servers.'
  choose 'Public key:' "${files[@]}"
  awk '{ print $1, $2 }' "$choice" > "$keys"
}

# Runs on the server. Every fact has a name, so a missing one cannot shift the others.
remote_facts() {
  cat <<'EOF'
echo "arch=$(uname -m)"
disk=$(lsblk -slno NAME,TYPE "$(findmnt -nvo SOURCE /)" | while read -r name type; do
  if [ "$type" = disk ]; then echo "/dev/$name"; break; fi
done)
# The installer boots another kernel, which can swap /dev/sda and /dev/sdb.
for link in /dev/disk/by-id/wwn-* /dev/disk/by-id/nvme-* /dev/disk/by-id/ata-* \
  /dev/disk/by-id/virtio-* /dev/disk/by-id/scsi-*; do
  if [ -n "$disk" ] && [ "$(readlink -f "$link")" = "$disk" ]; then disk=$link; break; fi
done
echo "disk=$disk"
echo "disks=$(lsblk -dno NAME,TYPE | grep -v '^\(zram\|ram\|fd\|nbd\)' | grep -c 'disk$')"
if ip -4 route show default | grep -q 'proto dhcp'; then echo dhcp=yes; else echo dhcp=no; fi
EOF
}

# Install NixOS on another machine over SSH.
install_remote() {
  local facts key value remote_arch='' remote_disk='' dhcp='' disks=''
  local disk system host_profile user host_file="$DOTFILES_PRIVATE/hosts/$host.nix"
  has_tty || die '--target needs a terminal to confirm erasing the disk.'

  step "Inspecting $target"
  facts="$(remote_facts | ssh "$target" sh -s)"
  while IFS='=' read -r key value; do
    case "$key" in
      arch) remote_arch="$value" ;;
      disk) remote_disk="$value" ;;
      disks) disks="$value" ;;
      dhcp) dhcp="$value" ;;
    esac
  done <<< "$facts"
  case "$remote_arch" in
    x86_64|aarch64) ;;
    *) die "unsupported server architecture '$remote_arch'" ;;
  esac

  mkdir -p "$DOTFILES_PRIVATE/hosts"
  chmod 700 "$DOTFILES_PRIVATE"
  if [ ! -f "$host_file" ]; then
    case "$remote_disk" in
      /dev/?*) ;;
      *) die "could not find the root disk; copy $DOTFILES_DIR/nix/hosts/example.nix to $host_file and set the values marked (*)." ;;
    esac
    # The same login as here, so that `ssh HOST` needs no user name.
    user='admin'
    if [ "$USER" != root ] && [[ "$USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then user="$USER"; fi
    sed -e "s|\"x86_64-linux\"|\"$remote_arch-linux\"|" -e "s|\"/dev/sda\"|\"$remote_disk\"|" \
      -e "s|\"slim\"|\"${profile:-slim}\"|" -e "s|\"admin\"|\"$user\"|" -e 's| # (\*)$||; s|# (\*) |# |' \
      -e '/^# Template/,/^# Never/d' nix/hosts/example.nix > "$host_file"
    step "Created $host_file"
  fi
  ensure_authorized_key

  step 'Checking the configuration before touching the server'
  read_host
  [ "$system" = "$remote_arch-linux" ] \
    || die "$host_file is for $system, but $target is $remote_arch-linux; fix nixpkgs.hostPlatform."
  case "$disk" in
    /dev/disk/*) ;;
    *) [ "$disks" = 1 ] || die "$target has several disks and the name $disk can change between boots; set dotfiles.disk in $host_file to a path from /dev/disk/by-id." ;;
  esac

  echo
  # shellcheck disable=SC2029 # $disk comes from here on purpose.
  ssh "$target" "hostname; lsblk -o NAME,SIZE,TYPE,MOUNTPOINT '$disk'" \
    || die "$disk does not exist on $target; fix dotfiles.disk in $host_file."
  echo
  if [ "$dhcp" = no ]; then
    echo "WARNING: $target does not seem to use DHCP. Without static addresses in"
    echo "$host_file it may stay unreachable after the installation."
  fi
  echo "ALL DATA on $disk of $target will be ERASED and replaced by NixOS."
  ask "Type '$host' to continue:"
  [ "$answer" = "$host" ] || die 'cancelled, the server was not changed.'

  nix_cmd run --inputs-from "path:$DOTFILES_DIR/nix" nixpkgs#nixos-anywhere -- \
    --option pure-eval false --flake "$DOTFILES_DIR/nix#$host" --copy-host-keys --target-host "$target"

  cat <<EOF
==> NixOS installed; $target reboots now. Back up $DOTFILES_PRIVATE.
    Root login is closed. Log in as $user@${target#*@}, then later:
      make deploy  HOST=$host TARGET=$user@${target#*@}
      make secrets HOST=$host TARGET=$user@${target#*@}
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
  export DOTFILES_PRIVATE="${DOTFILES_PRIVATE:-$HOME/.config/dotfiles-private}" # Read by nix/flake.nix.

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
  local system_type="$platform"
  [ -z "$target" ] || system_type=NixOS
  case "$system_type:$profile" in
    NixOS:) ;; # The host file decides.
    Linux:) profile=slim ;;
    Darwin:) profile=core ;;
    NixOS:slim|NixOS:core|Linux:slim|Linux:core|Darwin:core|Darwin:full) ;;
    Darwin:*) die 'Darwin supports only DOTFILES_PROFILE=core|full' ;;
    *) die "$system_type supports only DOTFILES_PROFILE=slim|core" ;;
  esac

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
