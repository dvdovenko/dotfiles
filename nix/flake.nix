{
  description = "NixOS, nix-darwin and Home Manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # NixOS servers: a tested release with security fixes. Raise it every six months,
    # together with stateVersion in hosts/example.nix.
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.11";

    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs-stable";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs-stable";
  };

  # Where to change things:
  #   a CLI package for every machine  shared/cli-packages.nix
  #   a Mac app or macOS setting       darwin/homebrew.nix, darwin/macos.nix
  #   something for every server       nixos/default.nix
  #   one server                       $DOTFILES_PRIVATE/hosts/<name>.nix
  outputs =
    inputs@{
      nixpkgs,
      nixpkgs-stable,
      nix-darwin,
      home-manager,
      disko,
      sops-nix,
      ...
    }:
    let
      inherit (nixpkgs) lib;
      linuxSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      # macOS: packages, Homebrew and system settings. The account comes from the
      # environment (needs --impure); activation runs under sudo, where USER is root.
      sudoUser = builtins.getEnv "SUDO_USER";
      user = builtins.getEnv "USER";
      macUser =
        if sudoUser != "" then
          sudoUser
        else if user != "" then
          user
        else
          throw "The macOS configuration reads $USER: pass --impure.";
      mkDarwin =
        profile:
        nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = {
            inherit profile;
            username = macUser;
          };
          modules = [ ./darwin/configuration.nix ];
        };

      # Any other Linux with Nix, such as an Ubuntu VPS: packages only, for the
      # user who runs it ($USER and $HOME, needs --impure).
      mkHome =
        system: profile:
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          extraSpecialArgs = {
            inherit profile;
            username = builtins.getEnv "USER";
            homeDirectory = builtins.getEnv "HOME";
          };
          modules = [ ./linux/home.nix ];
        };

      # NixOS servers. Their host files, public keys and encrypted secrets live in
      # a private directory outside this public repository (needs --impure):
      #   $DOTFILES_PRIVATE/hosts/<name>.nix -> nixosConfigurations.<name>
      private = builtins.getEnv "DOTFILES_PRIVATE";
      privateDir = /. + private;
      nixosModules = [
        disko.nixosModules.disko
        sops-nix.nixosModules.sops
        ./nixos
      ];
      hosts = map (lib.removeSuffix ".nix") (
        lib.filter (lib.hasSuffix ".nix") (lib.attrNames (builtins.readDir (privateDir + "/hosts")))
      );
      mkNixos =
        name:
        nixpkgs-stable.lib.nixosSystem {
          specialArgs = { inherit inputs privateDir; };
          modules = nixosModules ++ [
            (privateDir + "/hosts/${name}.nix")
            { networking.hostName = name; }
          ];
        };
    in
    {
      darwinConfigurations = {
        mac = mkDarwin "core";
        mac-full = mkDarwin "full";
      };

      # vps@<system> is core, vps@<system>-slim is slim.
      homeConfigurations = lib.mergeAttrsList (
        map (system: {
          "vps@${system}" = mkHome system "core";
          "vps@${system}-slim" = mkHome system "slim";
        }) linuxSystems
      );

      nixosConfigurations = lib.optionalAttrs (private != "") (lib.genAttrs hosts mkNixos);

      checks = lib.genAttrs linuxSystems (system: {
        server = import ./tests/server.nix {
          pkgs = nixpkgs-stable.legacyPackages.${system};
          specialArgs = {
            inherit inputs;
            privateDir = ./tests; # A directory without keys or secrets.
          };
          modules = nixosModules;
        };
      });
    };
}
