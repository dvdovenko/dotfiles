{ ... }:

{
  # Homebrew stays declarative but non-destructive: cleanup = "none" means
  # `darwin-rebuild switch` only ever adds what's listed here, it never
  # uninstalls anything you install by hand with `brew install`.
  homebrew = {
    enable = true;
    onActivation = {
      cleanup = "none";
      autoUpdate = false;
      upgrade = false;
    };

    # Only taps that a formula or cask below comes from.
    taps = [
      "docker/tap"
      "dopplerhq/doppler"
    ];

    # Formulae that are tap-based, versioned/pinned, or otherwise stay on
    # Homebrew rather than nixpkgs (see ./packages.nix for what moved to Nix).
    brews = [
      "ansible"
      "ansible-lint"
      "bazel"
      "doppler"
      "ffmpeg"
      "jpeg"
      "minikube"
      "mole"
      "podman"
      "rclone"
      "rsync"
      "zsh"

      "go"
      "fnm"
      "node"

      "tmux"
      "neovim"
      "starship"

      "uv"
      "pass"
      "sshpass"
      "mkcert"
    ];

    casks = [
      "claude-code@latest"
      "codex"
      "font-jetbrains-mono-nerd-font"
      "ghostty"
      "kap"
      "obsidian"
      "orbstack"
      "podman-desktop"
      "redis-insight"
      "docker/tap/sbx"
      "spotify"
      "vlc"
    ];
  };
}
