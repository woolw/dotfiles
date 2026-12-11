{
  description = "woolw's system configurations";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Home Manager for user-level configuration
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nix-darwin for macOS system management
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nix-homebrew for declarative Homebrew management
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    # plasma-manager for declarative KDE Plasma configuration
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # my ani-cli fork/patches
    ani-cli-woolw = {
      url = "github:woolw/ani-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # my Rust Syncplay client (ani-cli's -s uses it)
    syncplay-rs = {
      url = "github:woolw/syncplay-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # declarative Flatpak remotes/packages
    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # Secure Boot: signs the kernel and boot loader with our own keys. Pinned
    # to a release tag; bump deliberately (modules/secure-boot.nix)
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nix-darwin,
      nix-homebrew,
      nix-flatpak,
      lanzaboote,
      ...
    }@inputs:
    let
      # The login user on every host: NixOS and nix-darwin accounts, Home
      # Manager and Homebrew all take it from here (passed to every module as
      # `username`).
      username = "woolw";
    in
    {
      # Reusable Home Manager modules (e.g. `inputs.dotfiles.homeModules.neovim`)
      homeModules.neovim = ./home/modules/neovim.nix;

      # Every folder in hosts/ with a hardware-configuration.nix is a NixOS
      # host, named after the folder; `nix run .#setup` creates one for a new
      # machine. hosts/<name>/configuration.nix holds what's specific to it,
      # the rest comes from the modules below.
      nixosConfigurations =
        let
          inherit (nixpkgs) lib;
          isHost =
            name: type: type == "directory" && builtins.pathExists ./hosts/${name}/hardware-configuration.nix;
          hosts = lib.filterAttrs isHost (builtins.readDir ./hosts);
        in
        lib.mapAttrs (
          name: _:
          lib.nixosSystem {
            specialArgs = { inherit inputs username; };
            modules = [
              ./hosts/${name}/configuration.nix
              ./hosts/${name}/hardware-configuration.nix
              ./modules/base.nix
              ./modules/disk-layout.nix
              ./modules/secure-boot.nix
              nix-flatpak.nixosModules.nix-flatpak
              lanzaboote.nixosModules.lanzaboote

              # Home Manager integration
              home-manager.nixosModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.extraSpecialArgs = { inherit inputs username; };
                home-manager.backupFileExtension = "bak";
                home-manager.users.${username} = import ./home/nixos/home.nix;
              }
            ];
          }
        ) hosts;

      darwinConfigurations = {
        darwin = nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit inputs username; };
          modules = [
            ./hosts/darwin/configuration.nix
            nix-homebrew.darwinModules.nix-homebrew
            {
              nix-homebrew = {
                enable = true;
                enableRosetta = true;
                user = username;
                autoMigrate = true;
              };
            }
            home-manager.darwinModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = { inherit inputs username; };
              home-manager.backupFileExtension = "bak";
              home-manager.users.${username} = import ./home/darwin/home.nix;
            }
          ];
        };
      };

      # `nix run github:woolw/dotfiles#setup`: install and finish a host,
      # idempotently (scripts/setup.sh)
      packages.x86_64-linux.setup =
        nixpkgs.legacyPackages.x86_64-linux.callPackage ./scripts/setup.nix
          { };
      apps.x86_64-linux.setup = {
        type = "app";
        program = "${self.packages.x86_64-linux.setup}/bin/setup";
        meta.description = "Install and finish a NixOS host from this flake";
      };
      checks.x86_64-linux.setup = nixpkgs.legacyPackages.x86_64-linux.callPackage ./tests/setup.nix {
        inherit (self.packages.x86_64-linux) setup;
      };

      # Formatters
      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
      formatter.aarch64-darwin = nixpkgs.legacyPackages.aarch64-darwin.nixfmt-tree;
    };
}
