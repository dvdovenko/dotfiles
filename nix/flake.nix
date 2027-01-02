{
  description = "Danylo's NixOS + nix-darwin + home-manager config";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ nixpkgs, nix-darwin, home-manager, disko, sops-nix, ... }:
  let
    inherit (nixpkgs) lib;
    hostname = "danylo-mbp";
    username = "danylo";
    system = "aarch64-darwin";

    # Standalone home-manager for any Linux box (VPS or otherwise) that has
    # Nix installed but isn't NixOS/nix-darwin-managed — just packages +
    # the same dotfile symlinks as the Mac, no system-level config.
    #
    # Username/home dir come from $USER/$HOME at build time (needs --impure)
    # instead of being hardcoded, so the same "vps@<system>" target works
    # for whichever user Ansible runs home-manager as.
    mkVpsHome = profile: linuxSystem: home-manager.lib.homeManagerConfiguration {
      pkgs = import nixpkgs {
        system = linuxSystem;
        config.allowUnfree = true;
      };
      extraSpecialArgs = {
        inherit profile;
        username = builtins.getEnv "USER";
        homeDirectory = builtins.getEnv "HOME";
      };
      modules = [ ./home/home-linux.nix ];
    };
    mkDarwin = profile: nix-darwin.lib.darwinSystem {
      inherit system;
      specialArgs = { inherit username profile; };
      modules = [
        ./darwin/configuration.nix
        home-manager.darwinModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = { inherit username; };
          home-manager.users.${username} = import ./home/home.nix;
        }
      ];
    };

    # NixOS servers: every ./hosts/<name>.nix becomes nixosConfigurations.<name>.
    # `inputs` lets a host run an application straight from its own flake.
    nixosArgs = { inherit inputs username; };
    nixosModules = [
      disko.nixosModules.disko
      sops-nix.nixosModules.sops
      ./nixos
    ];
    hosts = map (lib.removeSuffix ".nix")
      (lib.filter (lib.hasSuffix ".nix") (lib.attrNames (builtins.readDir ./hosts)));
    mkNixos = name: lib.nixosSystem {
      specialArgs = nixosArgs;
      modules = nixosModules ++ [ ./hosts/${name}.nix { networking.hostName = name; } ];
    };

  in
  {
    nixosConfigurations = lib.genAttrs hosts mkNixos;

    checks = lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: {
      server = import ./tests/server.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        specialArgs = nixosArgs;
        modules = nixosModules;
      };
    });

    darwinConfigurations = {
      ${hostname} = mkDarwin "core";
      "${hostname}-full" = mkDarwin "full";
    };

    homeConfigurations = {
      "vps@x86_64-linux" = mkVpsHome "core" "x86_64-linux";
      "vps@aarch64-linux" = mkVpsHome "core" "aarch64-linux";
      "vps@x86_64-linux-slim" = mkVpsHome "slim" "x86_64-linux";
      "vps@aarch64-linux-slim" = mkVpsHome "slim" "aarch64-linux";
    };
  };
}
