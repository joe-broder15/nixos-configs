{
  description = "NixOS configurations for cyclops, homelab-proxmox, thinkpad, and desktop, plus the zircon Home Manager config";

  nixConfig = {
    extra-substituters = [ "https://gufo.cachix.org" ];
    extra-trusted-public-keys = [
      "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    grok-bot = {
      url = "github:jordangarrison/grok-bot-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs-brave.url = "github:NixOS/nixpkgs/a322c65bf7233456788a9ebf03bc067db7dc090a";
    openchamber = {
      url = "github:openchamber/openchamber/v2.8.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    gufo.url = "github:gufo-org/gufo/bbb547b639095ae6a9ea8368950bafd4ad7efba6";
    gufo-glimmer = {
      url = "github:gufo-org/gufo/e9410e0c75839786e7c9e194cc5f345b473b94ec";
      inputs.audio-cpp.follows = "gufo/audio-cpp";
      inputs.donnerkeule.follows = "gufo/donnerkeule";
      inputs.nixpkgs.follows = "gufo/nixpkgs";
      inputs.nixpkgs-rocm10.follows = "gufo/nixpkgs-rocm10";
      inputs.rust-overlay.follows = "gufo/rust-overlay";
    };
    muse-glimmer = {
      url = "github:mecattaf/muse-glimmer-gufo-extension/0d2c869a340f5b42c1cb808a8da3defaa659b69a";
      flake = false;
    };
    hermes-agent.url = "github:NousResearch/hermes-agent/v1.0.8";
  };

  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      sops-nix,
      grok-bot,
      ...
    }:
    let
      system = "x86_64-linux";
      brave =
        (import inputs.nixpkgs-brave {
          inherit system;
          config.allowUnfree = true;
        }).brave;
      homeExtraSpecialArgs = {
        inherit brave;
        grokBot = grok-bot.packages.${system}.default;
        hermesAgent = inputs.hermes-agent;
      };
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      homeManager = [
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = homeExtraSpecialArgs;
          home-manager.users.zircon = ./home/zircon.nix;
        }
      ];
      mkHost =
        {
          software,
          hardware,
          modules ? [ ],
          specialArgs ? { },
        }:
        nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = [
            hardware
            software
            sops-nix.nixosModules.sops
          ]
          ++ modules;
        };
    in
    rec {
      nixosConfigurations.homelab-proxmox = mkHost {
        software = ./configurations/homelab/configuration.nix;
        hardware = ./hardware/homelab-proxmox.nix;
      };

      nixosConfigurations.cyclops = mkHost {
        software = ./configurations/cyclops/configuration.nix;
        hardware = ./hardware/cyclops.nix;
        modules = [
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
          }
        ];
        specialArgs.openchamber = inputs.openchamber;
        specialArgs.gufo = inputs.gufo;
        specialArgs.hermesAgent = inputs.hermes-agent;
        specialArgs.glimmer = {
          host = inputs.gufo-glimmer;
          source = inputs.muse-glimmer;
        };
      };

      nixosConfigurations.thinkpad = mkHost {
        software = ./configurations/thinkpad/configuration.nix;
        hardware = ./hardware/thinkpad.nix;
        modules = homeManager;
      };

      nixosConfigurations.desktop = mkHost {
        software = ./configurations/desktop/configuration.nix;
        hardware = ./hardware/desktop.nix;
        modules = homeManager;
      };

      homeConfigurations.zircon = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = homeExtraSpecialArgs;
        modules = [ ./home/zircon.nix ];
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
