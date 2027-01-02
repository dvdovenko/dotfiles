# Template for a server: `install.sh --host NAME --target root@IP` copies this
# file to NAME.nix and fills in the platform and disk it finds on the machine.
{ ... }:

{
  nixpkgs.hostPlatform = "x86_64-linux";
  system.stateVersion = "26.11"; # Release of the first installation; keep it.

  dotfiles.disk = "/dev/sda"; # ERASED by the installation.
  dotfiles.profile = "slim"; # slim | core

  # Addresses come from DHCP. Providers with static addresses need
  # networking.interfaces / networking.defaultGateway here BEFORE installing.

  services.tailscale.enable = true;
  # Close public SSH once `ssh NAME` works over Tailscale:
  # services.openssh.openFirewall = false;

  # dotfiles.cloudflareTunnel = "00000000-0000-0000-0000-000000000000";
  # dotfiles.apps.blog = { ... }; # See ../nixos/apps.nix.
}
