# Template for a server: `install.sh --host NAME --target root@IP` copies this
# file to $DOTFILES_PRIVATE/hosts/NAME.nix and fills in the values marked (*).
# Never add real hosts to this directory: the repository is public.
{ ... }:

{
  nixpkgs.hostPlatform = "x86_64-linux"; # (*)
  system.stateVersion = "26.11"; # Release of the first installation; keep it.

  # (*) ERASED by the installation. Find the name with `ls -l /dev/disk/by-id`.
  dotfiles.disk = "/dev/sda";
  dotfiles.profile = "slim"; # (*) slim | core
  dotfiles.user = "admin"; # (*) Logs in with a key from ../authorized_keys.

  # Addresses come from DHCP. Providers with static addresses need
  # networking.interfaces / networking.defaultGateway here BEFORE installing.

  services.tailscale.enable = true;
  # Close public SSH once `ssh NAME` works over Tailscale:
  # services.openssh.openFirewall = false;

  # dotfiles.cloudflareTunnel = "00000000-0000-0000-0000-000000000000";
  # dotfiles.apps.blog = { ... }; # See nix/nixos/apps.nix.
}
