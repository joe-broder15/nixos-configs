{
  description = "NixOS homelab configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      # Pin home-manager's nixpkgs to ours so it evaluates against one shared
      # nixpkgs instead of pulling in its own copy.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix.url = "github:Mic92/sops-nix";
    # Same reasoning as above: avoid a second, independent nixpkgs evaluation.
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    chatgpt-desktop = {
      # The Debian installer is stored in Git LFS and must be fetched with it.
      url = "git+https://github.com/joe-broder15/chatgpt-desktop-nix-flake.git?lfs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Grok Bot desktop agent (proprietary .deb, amd64 only).
    grok-bot = {
      url = "github:jordangarrison/grok-bot-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Last nixpkgs commit that still packaged brave (1.96.61, 2026-10-04).
    # Not followed to nixpkgs: unstable removed it on 2026-11-03. This pin
    # does not move on a normal flake update.
    nixpkgs-brave.url = "github:NixOS/nixpkgs/a322c65bf7233456788a9ebf03bc067db7dc090a";
  };

  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      sops-nix,
      chatgpt-desktop,
      grok-bot,
      ...
    }:
    let
      system = "x86_64-linux";
      # Only this package is taken from the pinned nixpkgs. The rest of the
      # system stays on unstable.
      brave = (import inputs.nixpkgs-brave {
        inherit system;
        config.allowUnfree = true;
      }).brave;
      homeExtraSpecialArgs = {
        inherit brave;
        chatgptDesktop = chatgpt-desktop.packages.${system}.default;
        grokBot = grok-bot.packages.${system}.default;
      };
      # Built explicitly because homeConfigurations.zircon (below) needs a pkgs
      # argument directly; nixosSystem builds its own internally from `system`.
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      # software and hardware are separate arguments so the same software
      # module can later be paired with a different hardware file.
      mkHost =
        {
          software,
          hardware,
          modules ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            hardware
            software
            sops-nix.nixosModules.sops
          ] ++ modules;
        };
    in
    {
      nixosConfigurations.homelab-proxmox = mkHost {
        software = ./configurations/homelab/configuration.nix;
        hardware = ./hardware/homelab-proxmox.nix;
      };

      nixosConfigurations.homelab-cyclops = mkHost {
        software = ./configurations/homelab-cyclops/configuration.nix;
        hardware = ./hardware/homelab-cyclops.nix;
      };

      nixosConfigurations.thinkpad = mkHost {
        software = ./configurations/thinkpad/configuration.nix;
        hardware = ./hardware/thinkpad.nix;
        modules = [
          # zircon's profile is only NixOS-integrated on the desktop-class hosts:
          # homelab is a headless server with no zircon session to manage.
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = homeExtraSpecialArgs;
            home-manager.users.zircon = ./home/zircon.nix;
          }
        ];
      };

      nixosConfigurations.desktop = mkHost {
        software = ./configurations/desktop/configuration.nix;
        hardware = ./hardware/desktop.nix;
        modules = [
          # Same desktop-class home-manager wiring as thinkpad, for this second machine.
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = homeExtraSpecialArgs;
            home-manager.users.zircon = ./home/zircon.nix;
          }
        ];
      };

      # Standalone Home Manager configuration. Usable on any machine with Nix
      # (not just NixOS) via:
      #   nix run home-manager/master -- switch --flake .#zircon
      #   home-manager switch --flake .#zircon
      homeConfigurations.zircon = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = homeExtraSpecialArgs;
        modules = [ ./home/zircon.nix ];
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
