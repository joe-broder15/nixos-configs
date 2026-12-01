{
  description = "NixOS configurations for cyclops, homelab-proxmox, thinkpad, and desktop, plus the zircon Home Manager config";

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
        }:
        nixpkgs.lib.nixosSystem {
          inherit system;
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

      # The script and the router preset are cheap store paths. Building them
      # checks that the pinned filenames and LFS oids survived into the units.
      # It does not download weights or build the cyclops system closure.
      checks.${system}.cyclops-ai-stack =
        let
          cyclops = nixosConfigurations.cyclops;
          proxmox = nixosConfigurations.homelab-proxmox;
          params = cyclops.config.boot.kernelParams;
        in
        assert nixpkgs.lib.elem "ttm.pages_limit=27525120" params;
        assert nixpkgs.lib.elem "ttm.page_pool_size=27525120" params;
        assert cyclops.config.services.llama-cpp.settings.host == "127.0.0.1";
        assert cyclops.config.services.llama-cpp.settings.port == 8080;
        assert cyclops.config.services.llama-cpp.settings.models-max == 3;
        assert cyclops.config.services.llama-cpp.settings.path != null;
        assert cyclops.config.services.llama-cpp.openFirewall == false;
        assert !(nixpkgs.lib.elem 8080 cyclops.config.networking.firewall.allowedTCPPorts);
        assert !(nixpkgs.lib.elem 8084 cyclops.config.networking.firewall.allowedTCPPorts);
        assert !(nixpkgs.lib.elem 8888 cyclops.config.networking.firewall.allowedTCPPorts);
        assert cyclops.config.services.searx.enable;
        assert cyclops.config.services.searx.package.pname == "searxng";
        assert cyclops.config.services.searx.openFirewall == false;
        assert cyclops.config.services.searx.redisCreateLocally;
        assert cyclops.config.services.searx.configureUwsgi == false;
        assert cyclops.config.services.searx.configureNginx == false;
        assert
          cyclops.config.services.searx.environmentFile == cyclops.config.sops.templates."searxng.env".path;
        assert nixpkgs.lib.hasInfix "SEARXNG_SECRET=" cyclops.config.sops.templates."searxng.env".content;
        assert cyclops.config.sops.secrets ? "searxng/secret";
        assert cyclops.config.sops.validateSopsFiles == true;
        assert proxmox.config.sops.validateSopsFiles == true;
        assert cyclops.config.services.searx.settings.server.bind_address == "127.0.0.1";
        assert cyclops.config.services.searx.settings.server.port == 8888;
        assert cyclops.config.services.searx.settings.server.secret_key == "$SEARXNG_SECRET";
        assert cyclops.config.services.searx.settings.server.limiter == true;
        assert cyclops.config.services.searx.settings.server.public_instance == false;
        assert
          cyclops.config.services.searx.settings.server.base_url
          == "https://searxng.local.clubtropicalexcellent.vip/";
        assert
          cyclops.config.services.searx.settings.search.formats == [
            "html"
            "json"
          ];
        assert
          cyclops.config.services.searx.limiterSettings.botdetection.ip_lists.pass_ip == [ "127.0.0.1" ];
        assert cyclops.config.services.redis.servers.searx.enable;
        assert cyclops.config.services.redis.servers.searx.port == 0;
        assert
          cyclops.config.services.searx.settings.valkey.url
          == "unix://${cyclops.config.services.redis.servers.searx.unixSocket}";
        assert cyclops.config.services.open-webui.environment.ENABLE_WEB_SEARCH == "True";
        assert cyclops.config.services.open-webui.environment.WEB_SEARCH_ENGINE == "searxng";
        assert
          cyclops.config.services.open-webui.environment.SEARXNG_QUERY_URL
          == "http://127.0.0.1:8888/search?q=<query>";
        assert
          cyclops.config.services.nginx.virtualHosts."searxng.local.clubtropicalexcellent.vip".forceSSL;
        assert
          cyclops.config.services.nginx.virtualHosts."searxng.local.clubtropicalexcellent.vip".useACMEHost
          == "local.clubtropicalexcellent.vip";
        assert
          cyclops.config.services.nginx.virtualHosts."searxng.local.clubtropicalexcellent.vip".locations."/".proxyPass
          == "http://127.0.0.1:8888";
        assert nixpkgs.lib.any (
          group:
          nixpkgs.lib.any (
            item: item.name == "SearXNG" && item.url == "https://searxng.local.clubtropicalexcellent.vip"
          ) (group.items or [ ])
        ) cyclops.config.services.homer.settings.services;
        assert proxmox.config.services.llama-cpp.enable == false;
        assert proxmox.config.services.searx.enable == false;
        assert !(proxmox.config.services.nginx.virtualHosts ? "searxng.local.clubtropicalexcellent.vip");
        pkgs.runCommand "cyclops-ai-stack-check"
          {
            fetch = cyclops.config.environment.etc."ai-stack/fetch-models".source;
            preset = cyclops.config.services.llama-cpp.settings.models-preset;
          }
          ''
            set -euo pipefail
            grep -F 'Inkling-2-Mini-IQ4_NL.gguf' "$fetch"
            grep -F 'mmproj-Inkling-2-Mini-Q8_0.gguf' "$fetch"
            grep -F '233287272ec5ac39b4168677aba54a4c024f202410f5629fac1830e1059f8abb' "$fetch"
            grep -F 'mmproj-Clef-Q8_0.gguf' "$fetch"
            grep -F '744ad2db24c336fc9120dd5ba06344c0601b9efd365fe96be01ce5c4e6ab64cf' "$fetch"
            grep -F 'cbdf3fa9dc50a4124977980f37da4f1fa764b0cfe800d275cd43d26ce2a81af4' "$fetch"
            grep -F 'Clef-Q4_K_M.gguf' "$fetch"
            grep -F '06a819954debafc9664ac6bf3898818185d21d7efe36d0f01009d9958bf6e1fd' "$fetch"
            grep -F 'Qwen3-Embedding-4B-Q8_0.gguf' "$fetch"
            grep -F 'b60ae5ce2dd6a0b77f82cadf21def1f310a3e10cde380ad0081b07a9d416949d' "$fetch"
            grep -F 'ggml-large-v3-turbo.bin' "$fetch"
            grep -F '1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69' "$fetch"
            grep -F 'Kokoro-82M-F32.gguf' "$fetch"
            grep -F 'be19298184f1a2577eb20e4689f1e2b315cbf474c39e113f192991fef3c85c6e' "$fetch"
            grep -F 'mmproj-Kokoro-82M-F16.gguf' "$fetch"
            grep -F '071d20f53b7c5d64b08a24bff5dfb77c2ea0df843a7c6c2356998a735ec6929d' "$fetch"
            grep -F 'model=/var/lib/models/inkling/Inkling-2-Mini-IQ4_NL.gguf' "$preset"
            grep -F 'mmproj=/var/lib/models/inkling/mmproj-Inkling-2-Mini-Q8_0.gguf' "$preset"
            grep -F 'mmproj=/var/lib/models/clef/mmproj-Clef-Q8_0.gguf' "$preset"
            grep -F 'model=/var/lib/models/clef/Clef-Q4_K_M.gguf' "$preset"
            grep -F 'model=/var/lib/models/qwen3-embedding-4b/Qwen3-Embedding-4B-Q8_0.gguf' "$preset"
            grep -F 'pooling=last' "$preset"
            grep -F 'embedding=true' "$preset"
            grep -F 'mmproj=/var/lib/models/kokoro/mmproj-Kokoro-82M-F16.gguf' "$preset"
            grep -F 'tts-voice=af_heart' "$preset"
            test "$(grep -c -F 'cache-type-k=q8_0' "$preset")" = 2
            test "$(grep -c -F 'cache-type-v=q8_0' "$preset")" = 2
            grep -F 'ctx-size=1048576' "$preset"
            grep -F 'ctx-size=262144' "$preset"
            grep -F 'ctx-size=40960' "$preset"
            grep -F 'ctx-size=512' "$preset"
            grep -F 'batch-size=262144' "$preset"
            grep -F 'ubatch-size=262144' "$preset"
            grep -F 'batch-size=8192' "$preset"
            grep -F 'ubatch-size=8192' "$preset"
            grep -F 'batch-size=512' "$preset"
            grep -F 'ubatch-size=512' "$preset"
            if grep -q -F 'Qwen3.8-Flash-Next' "$preset"; then
              echo "Qwen3.8-Flash-Next preset was reintroduced" >&2
              exit 1
            fi
            touch "$out"
          '';
    };
}
