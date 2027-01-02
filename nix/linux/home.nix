# Home Manager on a Linux that is not NixOS. It installs packages only; chezmoi
# owns the config files. `slim` also skips everything that Home Manager adds.
{
  pkgs,
  username,
  homeDirectory,
  profile,
  ...
}:

let
  slim = profile == "slim";
in
{
  home.username = username;
  home.homeDirectory = homeDirectory;
  home.stateVersion = "24.11";

  home.packages =
    (import ../shared/cli-packages.nix { inherit pkgs profile; })
    ++ pkgs.lib.optionals (!slim) [ pkgs.zsh ];

  programs.home-manager.enable = !slim;
  manual = pkgs.lib.mkIf slim {
    html.enable = false;
    manpages.enable = false;
    json.enable = false;
  };
  systemd.user.enable = !slim;

  # Standalone home-manager on a non-NixOS Linux box (plain Ubuntu/Debian
  # VPS with just Nix installed) needs this so things like fontconfig and
  # XDG paths resolve the way packages expect on a "real" NixOS.
  targets.genericLinux.enable = !slim;
  targets.genericLinux.gpu.enable = false;
  xdg.mime.enable = false;
  xdg.mimeApps.enable = false;
}
