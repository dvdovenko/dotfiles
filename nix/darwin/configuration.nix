{ username, ... }:

{
  imports = [
    ./packages.nix
    ./homebrew.nix
    ./macos.nix
  ];

  # Nix itself (daemon, nix.conf, GC) is managed by the Determinate Systems
  # installer already present on this machine, not by nix-darwin.
  nix.enable = false;

  nixpkgs.config.allowUnfree = true;

  system.primaryUser = username;

  users.users.${username}.home = "/Users/${username}";

  # Lets macOS's /etc/zshenv pick up the nix-installed environment.
  # chezmoi installs ~/.zshenv, which sets ZDOTDIR=~/.config/zsh.
  programs.zsh.enable = true;

  system.stateVersion = 6;
}
