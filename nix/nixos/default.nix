# Base for every NixOS server: key-only SSH, firewall, the same CLI packages as
# the other targets, and the chezmoi dotfiles. Hosts live in $DOTFILES_PRIVATE.
{
  config,
  lib,
  pkgs,
  modulesPath,
  privateDir,
  ...
}:

let
  cfg = config.dotfiles;
  keysFile = privateDir + "/authorized_keys";
  secretsFile = privateDir + "/secrets/${config.networking.hostName}.yaml";
  # sops leaves key names in clear text, so a missing secret can fail the build
  # instead of the activation on the server.
  secretLines = lib.optionals (builtins.pathExists secretsFile) (
    lib.splitString "\n" (builtins.readFile secretsFile)
  );
  hasSecret = name: lib.any (lib.hasPrefix "${name}:") secretLines;
in
{
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
    ./disk.nix
    ./apps.nix
  ];

  options.dotfiles = {
    user = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "Login user with passwordless sudo.";
    };
    profile = lib.mkOption {
      type = lib.types.enum [
        "slim"
        "core"
      ];
      default = "slim";
      description = "CLI package set from ../shared/cli-packages.nix.";
    };
  };

  config = {
    assertions = [
      {
        assertion =
          config.users.users.${cfg.user}.openssh.authorizedKeys.keys != [ ]
          || lib.any (
            file: lib.trim (builtins.readFile file) != ""
          ) config.users.users.${cfg.user}.openssh.authorizedKeys.keyFiles;
        message = "authorized_keys in DOTFILES_PRIVATE is missing or empty: nobody could log in to ${config.networking.hostName}.";
      }
      {
        assertion = config.services.openssh.openFirewall || config.services.tailscale.enable;
        message = "Closing public SSH requires services.tailscale.enable, otherwise the host is unreachable.";
      }
    ]
    ++ map (name: {
      assertion = hasSecret name;
      message = "Secret '${name}' is missing; run: make secrets HOST=${config.networking.hostName}";
    }) (lib.attrNames config.sops.secrets);

    # --- Access -----------------------------------------------------------
    users.users.${cfg.user} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      shell = pkgs.zsh;
      openssh.authorizedKeys.keyFiles = lib.optional (builtins.pathExists keysFile) keysFile;
    };
    # No password exists on the host; the SSH key is the only credential.
    security.sudo.wheelNeedsPassword = false;
    services.openssh = {
      enable = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };
    networking.firewall.enable = true;
    networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts =
      lib.mkIf config.services.tailscale.enable config.services.openssh.ports;

    # --- Secrets and Tailscale --------------------------------------------
    # Decrypted on the server with its own SSH host key.
    sops.defaultSopsFile = secretsFile;
    # Without the secret Tailscale still runs; log in once with `tailscale up`.
    sops.secrets = lib.mkIf (config.services.tailscale.enable && hasSecret "tailscale-auth-key") {
      tailscale-auth-key.restartUnits = [ "tailscaled-autoconnect.service" ];
    };
    # Direct connections instead of relays; WireGuard ignores unknown peers.
    services.tailscale.openFirewall = true;
    services.tailscale.authKeyFile = lib.mkIf (
      config.sops.secrets ? tailscale-auth-key
    ) config.sops.secrets.tailscale-auth-key.path;

    # --- Packages ---------------------------------------------------------
    nixpkgs.config.allowUnfree = true;
    environment.systemPackages =
      import ../shared/cli-packages.nix {
        inherit pkgs;
        inherit (cfg) profile;
      }
      # The root Brewfile's counterpart: NixOS has no Linuxbrew.
      ++ lib.optionals (cfg.profile == "core") (
        with pkgs;
        [
          nodejs
          uv
          btop
          lazydocker
          claude-code
          codex
        ]
      );
    programs.zsh = {
      enable = true;
      # oh-my-zsh and starship do both of these from the user's own config.
      enableGlobalCompInit = false;
      promptInit = "";
    };
    # Lets prebuilt binaries run, such as Mason's language servers.
    programs.nix-ld.enable = cfg.profile == "core";

    # --- Dotfiles ---------------------------------------------------------
    # Same chezmoi source as every other machine, shipped with the system, so a
    # server needs no checkout. --force: the repository wins over local edits.
    systemd.services.dotfiles = {
      description = "Apply chezmoi dotfiles";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user;
        ExecStart = "${lib.getExe pkgs.chezmoi} --source ${../../home} apply --force --no-tty";
      };
    };
    systemd.services.dotfiles-plugins = {
      description = "Install zsh and tmux plugins at fixed commits";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "dotfiles.service"
      ];
      path = with pkgs; [
        coreutils
        git
      ];
      serviceConfig = {
        # Not oneshot: cloning must neither block nor fail a deployment.
        Type = "exec";
        User = cfg.user;
        ExecStart = "${lib.getExe pkgs.bash} ${../../scripts/install-plugins.sh}";
        Restart = "on-failure";
        RestartSec = 60;
      };
    };

    # --- Nix and housekeeping ---------------------------------------------
    nix.settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = [ "@wheel" ];
      auto-optimise-store = true;
    };
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    boot.loader.grub.configurationLimit = 10;
    zramSwap.enable = true;
  };
}
