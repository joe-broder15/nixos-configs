{
  description = "NixOS configurations for cyclops, homelab-proxmox, thinkpad, and desktop, plus the zircon Home Manager config";

  # Gufo's prebuilt package and its ROCm 10.1 / gfx1151 closure are not on
  # cache.nixos.org. Trust gufo's Cachix (the same substituter gufo's own
  # flake declares in its nixConfig) so `nixos-rebuild --flake .#cyclops`
  # fetches them instead of building the GPU stack from source. This is the
  # top-level flake's nixConfig, so it is applied while evaluating and building
  # this flake, which is what makes the first rebuild work before any of it is
  # in /etc/nix/nix.conf.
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
      # Pin home-manager's nixpkgs to ours so it evaluates against one shared
      # nixpkgs instead of pulling in its own copy.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix.url = "github:Mic92/sops-nix";
    # Same reasoning as above: avoid a second, independent nixpkgs evaluation.
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    # Grok Bot desktop agent (proprietary .deb, amd64 only).
    grok-bot = {
      url = "github:jordangarrison/grok-bot-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Last nixpkgs commit that still packaged brave (1.96.61, 2026-10-04).
    # Not followed to nixpkgs: unstable removed it on 2026-11-03. This pin
    # does not move on a normal flake update.
    nixpkgs-brave.url = "github:NixOS/nixpkgs/a322c65bf7233456788a9ebf03bc067db7dc090a";
    # Official OpenChamber server and NixOS module. Tag v2.8.2 is c7e4188.
    # Follows nixpkgs: this pin and OpenChamber's own nixpkgs both ship bun
    # 1.4.4 from the same upstream tarball (sha256-4ERutVmVdy65iUvrrppr42jZhai5Jx7hJEhvmUbu3XY=).
    # That is the bun that applies the @tanstack/virtual-core 3.19.11 patch
    # in the right place. The tag's OpenCode node_modules fixed-output hash
    # was recorded against that same bun, so the follow does not change it.
    openchamber = {
      url = "github:openchamber/openchamber/v2.8.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Gufo, the open-source Strix Halo inference engine (cyclops' model stack).
    # Tag v0.40.0 is the first release with the Qwen4 35B-A3B model. Gufo is
    # not in nixpkgs. Its own nixpkgs / nixpkgs-rocm10 / rust-overlay pins are
    # left as gufo defines them so its ROCm 10.1 build stays intact; the
    # prebuilt package and ROCm closure come from gufo.cachix.org (nixConfig
    # above), not cache.nixos.org.
    gufo.url = "github:gufo-org/gufo/v0.40.0";
    # Hermes Agent (cyclops), via its official flake's NixOS module. Tag
    # v0.23.6. Not followed to nixpkgs. This flake's nixpkgs (f13cc226,
    # 2026-12-06) does not build the messaging package: nodejs 26 pulls
    # ffmpeg, whose patchelf 0.15.2 patch fails to apply. Hermes keeps the
    # nixpkgs it was locked and tested with. Cyclops-only specialArg, below.
    hermes-agent.url = "github:NousResearch/hermes-agent/v0.23.6";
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
      # Only this package is taken from the pinned nixpkgs. The rest of the
      # system stays on unstable.
      brave =
        (import inputs.nixpkgs-brave {
          inherit system;
          config.allowUnfree = true;
        }).brave;
      homeExtraSpecialArgs = {
        inherit brave;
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
      # zircon's profile is only NixOS-integrated on the desktop-class hosts.
      # The servers are headless and have no zircon session to manage.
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
        # NixOS modules cannot see flake inputs, and this flake has no
        # existing specialArgs. Passing them here is external, so it does not
        # recurse the way _module.args does. Other hosts leave it empty.
        # openchamber: the OpenChamber server flake. gufo: the Strix Halo
        # inference engine (configurations/common/ai-stack.nix). hermesAgent:
        # the Hermes Agent flake (configurations/cyclops/hermes.nix); its
        # NixOS module and packages come from there.
        specialArgs.openchamber = inputs.openchamber;
        specialArgs.gufo = inputs.gufo;
        specialArgs.hermesAgent = inputs.hermes-agent;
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
