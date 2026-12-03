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
      # Evaluating the Open WebUI speech params also fetches the pinned
      # speaker wav (under 1 MiB) and base64-encodes it. It does not download
      # GGUF weights or build the cyclops system closure.
      checks.${system}.cyclops-ai-stack =
        let
          cyclops = nixosConfigurations.cyclops;
          proxmox = nixosConfigurations.homelab-proxmox;
          params = cyclops.config.boot.kernelParams;
          ttsParams = builtins.fromJSON cyclops.config.services.open-webui.environment.AUDIO_TTS_OPENAI_PARAMS;
        in
        assert nixpkgs.lib.elem "ttm.pages_limit=27525120" params;
        assert nixpkgs.lib.elem "ttm.page_pool_size=27525120" params;
        assert cyclops.config.services.llama-cpp.settings.host == "0.0.0.0";
        assert cyclops.config.services.llama-cpp.settings.port == 8080;
        assert cyclops.config.services.llama-cpp.settings.models-max == 3;
        assert cyclops.config.services.llama-cpp.settings.path != null;
        assert !(cyclops.config.services.llama-cpp.settings ? "api-key");
        assert cyclops.config.services.llama-cpp.openFirewall == false;
        assert cyclops.config.networking.nftables.enable == false;
        assert cyclops.config.networking.firewall.backend == "iptables";
        assert nixpkgs.lib.elem "lo" cyclops.config.networking.firewall.trustedInterfaces;
        assert !(nixpkgs.lib.elem 8080 cyclops.config.networking.firewall.allowedTCPPorts);
        assert nixpkgs.lib.hasInfix
          "iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport 8080 -j nixos-fw-accept"
          cyclops.config.networking.firewall.extraCommands;
        assert
          !(nixpkgs.lib.any (
            line: nixpkgs.lib.hasInfix "ip6tables" line && nixpkgs.lib.hasInfix "8080" line
          ) (nixpkgs.lib.splitString "\n" cyclops.config.networking.firewall.extraCommands));
        assert
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".proxyPass
          == "http://127.0.0.1:8080";
        assert
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".proxyWebsockets;
        assert nixpkgs.lib.hasInfix "proxy_buffering off;"
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".extraConfig;
        assert nixpkgs.lib.hasInfix "proxy_read_timeout 3600s;"
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".extraConfig;
        assert nixpkgs.lib.hasInfix "proxy_send_timeout 3600s;"
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".extraConfig;
        assert
          !(nixpkgs.lib.hasInfix "proxy_set_header"
            cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".extraConfig
          );
        assert
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".locations."/".recommendedProxySettings;
        assert
          cyclops.config.services.nginx.virtualHosts."llama.local.clubtropicalexcellent.vip".extraConfig == ''
            client_max_body_size 1024m;
          '';
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/".proxyPass
          == "http://127.0.0.1:8083";
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".proxyPass
          == "http://127.0.0.1:8083";
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".proxyWebsockets;
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/".recommendedProxySettings;
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".recommendedProxySettings;
        assert nixpkgs.lib.hasInfix "proxy_buffering off;"
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".extraConfig;
        assert nixpkgs.lib.hasInfix "proxy_read_timeout 3600s;"
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/".extraConfig;
        assert nixpkgs.lib.hasInfix "proxy_send_timeout 3600s;"
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".extraConfig;
        assert
          !(nixpkgs.lib.hasInfix "proxy_set_header"
            cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/".extraConfig
          );
        assert
          !(nixpkgs.lib.hasInfix "proxy_set_header"
            cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".locations."/ws/socket.io".extraConfig
          );
        assert
          cyclops.config.services.nginx.virtualHosts."openwebui.local.clubtropicalexcellent.vip".extraConfig
          == ''
            client_max_body_size 1024m;
          '';
        assert cyclops.config.services.nginx.recommendedProxySettings;
        assert !(nixpkgs.lib.elem 8084 cyclops.config.networking.firewall.allowedTCPPorts);
        assert !(nixpkgs.lib.elem 8888 cyclops.config.networking.firewall.allowedTCPPorts);
        assert cyclops.config.services.searx.enable;
        assert cyclops.config.services.searx.package.pname == "searxng";
        assert cyclops.config.services.searx.openFirewall == false;
        assert cyclops.config.services.searx.redisCreateLocally == false;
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
        assert cyclops.config.services.searx.settings.server.limiter == false;
        assert cyclops.config.services.searx.settings.server.public_instance == false;
        assert
          cyclops.config.services.searx.settings.server.base_url
          == "https://searxng.local.clubtropicalexcellent.vip/";
        assert
          cyclops.config.services.searx.settings.search.formats == [
            "html"
            "json"
          ];
        assert cyclops.config.services.searx.limiterSettings == { };
        assert cyclops.config.services.searx.settings.valkey == { };
        assert !(cyclops.config.services.redis.servers ? searx);
        assert cyclops.config.services.open-webui.environment.AUDIO_STT_ENGINE == "openai";
        assert
          cyclops.config.services.open-webui.environment.AUDIO_STT_OPENAI_API_BASE_URL
          == "http://127.0.0.1:8080/v1";
        assert cyclops.config.services.open-webui.environment.AUDIO_STT_MODEL == "Qwen3-ASR-1.7B";
        assert cyclops.config.services.open-webui.environment.AUDIO_TTS_ENGINE == "openai";
        assert
          cyclops.config.services.open-webui.environment.AUDIO_TTS_OPENAI_API_BASE_URL
          == "http://127.0.0.1:8080/v1";
        assert cyclops.config.services.open-webui.environment.AUDIO_TTS_MODEL == "Qwen3-TTS";
        assert cyclops.config.services.open-webui.environment.AUDIO_TTS_VOICE == "reference";
        assert ttsParams.response_format == "wav";
        assert ttsParams.lang == "en";
        assert
          ttsParams.speaker_ref_text
          == "Okay. Yeah. I resent you. I love you. I respect you. But you know what? You blew it! And thanks to you.";
        assert nixpkgs.lib.hasPrefix "UklG" ttsParams.speaker_ref_b64;
        assert builtins.stringLength ttsParams.speaker_ref_b64 == 1034320;
        assert nixpkgs.lib.all (
          value: !(nixpkgs.lib.hasInfix "Kokoro" value) && !(nixpkgs.lib.hasInfix "af_heart" value)
        ) (nixpkgs.lib.attrValues cyclops.config.services.open-webui.environment);
        assert cyclops.config.services.open-webui.environment.ENABLE_WEB_SEARCH == "True";
        assert cyclops.config.services.open-webui.environment.WEB_SEARCH_ENGINE == "searxng";
        assert
          cyclops.config.services.open-webui.environment.SEARXNG_QUERY_URL
          == "http://127.0.0.1:8888/search?q=<query>";
        assert cyclops.config.services.open-webui.environment.ENABLE_PERSISTENT_CONFIG == "False";
        assert
          cyclops.config.services.open-webui.environment.DEFAULT_MODEL_METADATA
          == builtins.toJSON { defaultFeatureIds = [ "web_search" ]; };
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
        assert !(cyclops.config.systemd.services ? ai-models-fetch);
        assert !(cyclops.config.systemd.services ? whisper-cpp);
        assert !(cyclops.config.users.users ? whisper);
        assert !(cyclops.config.services.nginx.virtualHosts ? "whisper.local.clubtropicalexcellent.vip");
        assert
          !(nixpkgs.lib.any (
            rule: nixpkgs.lib.hasInfix "/var/lib/models" rule
          ) cyclops.config.systemd.tmpfiles.rules);
        assert
          !(nixpkgs.lib.any (
            group: nixpkgs.lib.any (item: item.name == "Whisper") (group.items or [ ])
          ) cyclops.config.services.homer.settings.services);
        assert nixpkgs.lib.elem "LLAMA_CACHE=/var/cache/llama-cpp"
          cyclops.config.systemd.services.llama-cpp.serviceConfig.Environment;
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.LimitMEMLOCK == "infinity";
        assert nixpkgs.lib.hasInfix "LimitMEMLOCK=infinity"
          cyclops.config.systemd.units."llama-cpp.service".text;
        # Hardening that must stay out of the way of mlock. Empty bounding
        # set means no CAP_IPC_LOCK; infinity rlimit does not need it.
        # @system-service allows @memlock and ~@privileged does not deny it.
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.CapabilityBoundingSet == [ "" ];
        assert nixpkgs.lib.elem "@system-service"
          cyclops.config.systemd.services.llama-cpp.serviceConfig.SystemCallFilter;
        assert nixpkgs.lib.elem "~@privileged"
          cyclops.config.systemd.services.llama-cpp.serviceConfig.SystemCallFilter;
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.MemoryDenyWriteExecute == false;
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.PrivateUsers == false;
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.PrivateDevices == false;
        assert cyclops.config.systemd.services.llama-cpp.serviceConfig.DynamicUser == true;
        pkgs.runCommand "cyclops-ai-stack-check"
          {
            preset = cyclops.config.services.llama-cpp.settings.models-preset;
          }
          ''
            set -euo pipefail
            awk '
              /^\[/ { section = $0 }
              section == "[*]" && $0 == "dedup-cache-models=true" { dedup = 1 }
              $0 == "cache-ram=0" { cache_ram++ }
              section == "[Inkling-2-Mini]" && $0 == "cache-ram=0" { inkling_cache_ram = 1 }
              END {
                if (!dedup) {
                  print "global preset is missing dedup-cache-models=true" > "/dev/stderr"
                  exit 1
                }
                if (!inkling_cache_ram || cache_ram != 1) {
                  print "cache-ram=0 must be set once, on Inkling-2-Mini" > "/dev/stderr"
                  exit 1
                }
              }
            ' "$preset"
            grep -F 'hf-repo=ggml-org/Inkling-2-Mini-GGUF' "$preset"
            grep -F 'hf-file=Inkling-2-Mini-IQ4_NL.gguf' "$preset"
            grep -F 'mmproj-url=https://huggingface.co/ggml-org/Inkling-2-Mini-GGUF/resolve/main/mmproj-Inkling-2-Mini-Q8_0.gguf' "$preset"
            grep -F 'hf-repo=ggml-org/Clef-GGUF' "$preset"
            grep -F 'hf-file=Clef-Q4_K_M.gguf' "$preset"
            grep -F 'mmproj-url=https://huggingface.co/ggml-org/Clef-GGUF/resolve/main/mmproj-Clef-Q8_0.gguf' "$preset"
            grep -F 'hf-repo=Qwen/Qwen3-Embedding-4B-GGUF' "$preset"
            grep -F 'hf-file=Qwen3-Embedding-4B-Q8_0.gguf' "$preset"
            grep -F 'hf-repo=ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF' "$preset"
            grep -F 'hf-file=Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf' "$preset"
            grep -F 'mmproj-url=https://huggingface.co/ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF/resolve/main/mmproj-Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf' "$preset"
            if grep -q -F 'Kokoro' "$preset" || grep -q -F 'af_heart' "$preset"; then
              echo "Kokoro preset was reintroduced" >&2
              exit 1
            fi
            grep -F 'hf-repo=ggml-org/Qwen3-ASR-1.7B-GGUF' "$preset"
            grep -F 'hf-file=Qwen3-ASR-1.7B-Q8_0.gguf' "$preset"
            grep -F 'mmproj-url=https://huggingface.co/ggml-org/Qwen3-ASR-1.7B-GGUF/resolve/main/mmproj-Qwen3-ASR-1.7B-Q8_0.gguf' "$preset"
            awk '
              /^\[/ { section = $0 }
              section == "[Qwen3-ASR-1.7B]" && $0 == "ctx-size=65536" { ctx = 1 }
              section == "[Qwen3-ASR-1.7B]" && $0 == "cache-type-k=q8_0" { ck = 1 }
              section == "[Qwen3-ASR-1.7B]" && $0 == "cache-type-v=q8_0" { cv = 1 }
              section == "[Qwen3-ASR-1.7B]" && $0 == "flash-attn=on" { fa = 1 }
              section == "[Qwen3-ASR-1.7B]" && $0 == "jinja=true" { jinja = 1 }
              END {
                if (!ctx || !ck || !cv || !fa || !jinja) {
                  print "Qwen3-ASR-1.7B preset is missing ctx-size, q8_0 KV, flash-attn, or jinja" > "/dev/stderr"
                  exit 1
                }
              }
            ' "$preset"
            grep -F 'pooling=last' "$preset"
            grep -F 'embedding=true' "$preset"
            grep -F 'no-mmproj=true' "$preset"
            test "$(grep -c -F 'cache-type-k=q8_0' "$preset")" = 4
            test "$(grep -c -F 'cache-type-v=q8_0' "$preset")" = 4
            awk '
              /^\[/ { section = $0 }
              section == "[Qwen3-TTS]" && $0 == "ctx-size=32768" { ctx = 1 }
              section == "[Qwen3-TTS]" && $0 == "cache-type-k=q8_0" { ck = 1 }
              section == "[Qwen3-TTS]" && $0 == "cache-type-v=q8_0" { cv = 1 }
              section == "[Qwen3-TTS]" && $0 == "flash-attn=on" { fa = 1 }
              section == "[Qwen3-TTS]" && $0 == "tts-lang=en" { lang = 1 }
              END {
                if (!ctx || !ck || !cv || !fa || !lang) {
                  print "Qwen3-TTS preset is missing ctx-size, q8_0 KV, flash-attn, or tts-lang" > "/dev/stderr"
                  exit 1
                }
              }
            ' "$preset"
            awk '
              /^\[/ { section = $0 }
              section == "[Inkling-2-Mini]" && $0 == "ctx-size=524288" { ctx = 1 }
              section == "[Inkling-2-Mini]" && $0 == "cache-type-k=q8_0" { ck = 1 }
              section == "[Inkling-2-Mini]" && $0 == "cache-type-v=q8_0" { cv = 1 }
              END {
                if (!ctx || !ck || !cv) {
                  print "Inkling-2-Mini preset is missing ctx-size=524288 or q8_0 KV" > "/dev/stderr"
                  exit 1
                }
              }
            ' "$preset"
            if grep -q -F 'ctx-size=1048576' "$preset"; then
              echo "ctx-size=1048576 is still in the preset" >&2
              exit 1
            fi
            grep -F 'ctx-size=262144' "$preset"
            grep -F 'ctx-size=40960' "$preset"
            grep -F 'ctx-size=32768' "$preset"
            grep -F 'batch-size=262144' "$preset"
            grep -F 'ubatch-size=262144' "$preset"
            grep -F 'batch-size=8192' "$preset"
            grep -F 'ubatch-size=8192' "$preset"
            if grep -q -F 'Qwen3.8-Flash-Next' "$preset"; then
              echo "Qwen3.8-Flash-Next preset was reintroduced" >&2
              exit 1
            fi
            touch "$out"
          '';
    };
}
