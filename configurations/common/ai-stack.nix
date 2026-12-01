# Local model servers and SearXNG for a Strix Halo box (cyclops). Imported by
# cyclops only: the Proxmox homelab shares server.nix, proxy.nix,
# and homer.nix, so the vhosts and dashboard links live here.
#
# Weights stay out of the Nix store. ai-models-fetch.service downloads them
# to /var/lib/models and skips a file whose size and sha256 stamp already
# match. Every sha256 is the Hugging Face Git LFS oid of that exact file.
#
# Optional Hugging Face token (public repos download without one):
#   services.aiStack.hfTokenKey = "huggingface/token";
# after that key exists in secrets/common.yaml. This module does not add it.
{
  config,
  lib,
  pkgs,
  baseDomain,
  ...
}:

let
  cfg = config.services.aiStack;

  llamaPort = 8080;
  openWebuiPort = 8083;
  whisperPort = 8084;
  # Upstream SearXNG default. 8080-8084 are llama.cpp, DDNS, qBittorrent,
  # Open WebUI, and whisper.cpp.
  searxPort = 8888;
  searxHost = "searxng.${baseDomain}";

  modelsRoot = "/var/lib/models";

  # 105 GiB in 4 KiB pages. Caps how much system RAM the iGPU may map, so the
  # CPU keeps the other 23 GiB of this 128 GiB box. The cap is not a
  # reservation: unloaded models leave the RAM with the CPU. Leave the BIOS
  # UMA framebuffer at its minimum (512 MB). A large BIOS carveout is hidden
  # from the CPU even while every model is unloaded.
  # ttm, not amdttm: nixos-unstable's 6.18 kernel uses in-tree amdgpu.
  # amdttm is the Instinct DKMS module and is ignored on Strix Halo.
  gpuPages = 105 * 1024 * 1024 * 1024 / 4096;

  # nixpkgs llama-cpp 1.1.0 is ggml-org/llama.cpp v1.1.0, which has
  # inkling2_loop, clef, and Kokoro. Vulkan is the Strix Halo path.
  llamaPkg = pkgs.llama-cpp-vulkan;
  # That package (build 12359) ships without embedded UI assets, so GET / is
  # llama-server's JSON 404. Serve the matching prebuilt Llama Chat. Bump the
  # tag if a flake update changes LLAMA_BUILD_NUMBER in the package.
  llamaUi = pkgs.fetchzip {
    url = "https://huggingface.co/buckets/ggml-org/llama-ui/resolve/b12359/dist.tar.gz";
    hash = "sha256-Zs9zXIYP2/r4vJQWoKokbRsLj3FfOKmdPn4LK8/Qaes=";
    stripRoot = false;
  };
  # whisper-cpp links the system ggml. The vulkan override is what puts
  # RADV behind whisper-server; the CPU package would not.
  whisperPkg = pkgs.whisper-cpp.override { vulkanSupport = true; };
  hfPkg = pkgs.python3.withPackages (ps: [ ps.huggingface-hub ]);

  # Destinations are <modelsRoot>/<id>/<file>. Kokoro's two files share an id.
  models = [
    {
      # https://huggingface.co/ggml-org/Inkling-2-Mini-GGUF
      # Source checkpoint: thinkingmachines/Inkling-2-Mini.
      # The Q8_0 projector is the next entry.
      id = "inkling";
      repo = "ggml-org/Inkling-2-Mini-GGUF";
      file = "Inkling-2-Mini-IQ4_NL.gguf";
      size = 17627940768;
      sha256 = "cbdf3fa9dc50a4124977980f37da4f1fa764b0cfe800d275cd43d26ce2a81af4";
    }
    {
      # Q8_0 vision encoder from the same repo. BF16 (mmproj-Inkling-2-Mini-BF16.gguf)
      # is also published; this stack uses the smaller Q8_0 projector.
      id = "inkling";
      repo = "ggml-org/Inkling-2-Mini-GGUF";
      file = "mmproj-Inkling-2-Mini-Q8_0.gguf";
      size = 345910944;
      sha256 = "233287272ec5ac39b4168677aba54a4c024f202410f5629fac1830e1059f8abb";
    }
    {
      # https://huggingface.co/ggml-org/Clef-GGUF
      # Source checkpoint: Cloudflare/clef. Decision model, not a chat model.
      id = "clef";
      repo = "ggml-org/Clef-GGUF";
      file = "Clef-Q4_K_M.gguf";
      size = 19540136096;
      sha256 = "06a819954debafc9664ac6bf3898818185d21d7efe36d0f01009d9958bf6e1fd";
    }
    {
      # Q8_0 vision projector from the same repo. BF16 (mmproj-Clef-BF16.gguf)
      # is also published; this stack uses the smaller Q8_0 projector.
      id = "clef";
      repo = "ggml-org/Clef-GGUF";
      file = "mmproj-Clef-Q8_0.gguf";
      size = 629247456;
      sha256 = "744ad2db24c336fc9120dd5ba06344c0601b9efd365fe96be01ce5c4e6ab64cf";
    }
    {
      # https://huggingface.co/Qwen/Qwen3-Embedding-4B-GGUF
      id = "qwen3-embedding-4b";
      repo = "Qwen/Qwen3-Embedding-4B-GGUF";
      file = "Qwen3-Embedding-4B-Q8_0.gguf";
      size = 4279660224;
      sha256 = "b60ae5ce2dd6a0b77f82cadf21def1f310a3e10cde380ad0081b07a9d416949d";
    }
    {
      # https://huggingface.co/ggerganov/whisper.cpp
      # GGML conversion of OpenAI whisper large-v3-turbo.
      id = "whisper";
      repo = "ggerganov/whisper.cpp";
      file = "ggml-large-v3-turbo.bin";
      size = 1624555275;
      sha256 = "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69";
    }
    {
      # https://huggingface.co/ggml-org/Kokoro-82M-GGUF
      # Source checkpoint: hexgrad/Kokoro-82M. Voices are in the mmproj.
      # The published llama.cpp conversion is F32, not a smaller quant.
      id = "kokoro";
      repo = "ggml-org/Kokoro-82M-GGUF";
      file = "Kokoro-82M-F32.gguf";
      size = 61774240;
      sha256 = "be19298184f1a2577eb20e4689f1e2b315cbf474c39e113f192991fef3c85c6e";
    }
    {
      id = "kokoro";
      repo = "ggml-org/Kokoro-82M-GGUF";
      file = "mmproj-Kokoro-82M-F16.gguf";
      size = 208456512;
      sha256 = "071d20f53b7c5d64b08a24bff5dfb77c2ea0df843a7c6c2356998a735ec6929d";
    }
  ];

  destOf = m: "${modelsRoot}/${m.id}/${m.file}";
  model =
    id: file:
    lib.findFirst (m: m.id == id && m.file == file) (throw "ai-stack: missing ${id} ${file}") models;

  fetchScript = pkgs.writeShellScript "ai-models-fetch" ''
    set -euo pipefail
    export HOME=${modelsRoot}
    export HF_HOME=${modelsRoot}/hf-home
    export HF_HUB_DISABLE_TELEMETRY=1
    umask 0027

    download() {
      local repo="$1"
      local file="$2"
      local dest="$3"
      local size="$4"
      local sha="$5"
      local dir stamp actual
      dir="$(dirname "$dest")"
      stamp="''${dest}.sha256"
      mkdir -p "$dir"
      if [[ -f "$stamp" && "$(cat "$stamp")" == "$sha" && -f "$dest" && "$(stat -c %s "$dest")" == "$size" ]]; then
        echo "present $dest"
        return 0
      fi
      rm -f "$dest" "$stamp"
      echo "fetch $repo/$file"
      ${hfPkg}/bin/hf download "$repo" "$file" --local-dir "$dir"
      if [[ ! -f "$dir/$file" ]]; then
        echo "hf download did not write $dir/$file" >&2
        exit 1
      fi
      actual="$(stat -c %s "$dir/$file")"
      if [[ "$actual" != "$size" ]]; then
        echo "size mismatch for $file: got $actual want $size" >&2
        exit 1
      fi
      actual="$(sha256sum "$dir/$file" | cut -d ' ' -f 1)"
      if [[ "$actual" != "$sha" ]]; then
        echo "sha256 mismatch for $file: got $actual want $sha" >&2
        exit 1
      fi
      printf '%s\n' "$sha" > "$stamp"
      chmod -R u+rwX,g+rX,o-rwx "$dir"
    }

    ${lib.concatMapStringsSep "\n" (m: ''
      download ${
        lib.escapeShellArgs [
          m.repo
          m.file
          (destOf m)
          (toString m.size)
          m.sha256
        ]
      }
    '') models}
  '';

  # Router children inherit nothing we don't want them to share, so context
  # and modality flags are per section. Section names are the model ids.
  gpu = {
    n-gpu-layers = 99;
    flash-attn = "on";
    fit = "on";
    # Leave 4 GiB of device memory for the desktop compositor and RADV.
    fit-target = 4096;
  };

  modelsPreset = (pkgs.formats.ini { }).generate "llama-cpp-models-preset.ini" {
    "Inkling-2-Mini" = gpu // {
      model = destOf (model "inkling" "Inkling-2-Mini-IQ4_NL.gguf");
      mmproj = destOf (model "inkling" "mmproj-Inkling-2-Mini-Q8_0.gguf");
      # Chat template. The Q8_0 projector is what accepts images.
      jinja = true;
      # GGUF inkling2_loop.context_length. rope.dimension_count is 0.
      # There are no YaRN keys. An explicit ctx-size is not reduced by --fit.
      ctx-size = 1048576;
      # q8_0 V requires Flash Attention. flash-attn is already on.
      # Head dim 128 divides the q8_0 block size of 32.
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
    # Clef answers /v1/systemone. A clef child does not serve chat completions.
    # No KV cache: the whole prompt is one forward pass, so the batch and
    # the ubatch match clef.context_length. There are no RoPE scaling keys.
    # The projector is what accepts images on that endpoint.
    Clef = gpu // {
      model = destOf (model "clef" "Clef-Q4_K_M.gguf");
      mmproj = destOf (model "clef" "mmproj-Clef-Q8_0.gguf");
      ctx-size = 262144;
      batch-size = 262144;
      ubatch-size = 262144;
    };
    # Qwen's llama.cpp example: --embedding --pooling last -ub 8192.
    # GGUF qwen3.context_length is 40960. rope_scaling is null and there
    # is no sliding window. The ubatch stays 8192; the KV cache holds the rest.
    "Qwen3-Embedding-4B" = gpu // {
      model = destOf (model "qwen3-embedding-4b" "Qwen3-Embedding-4B-Q8_0.gguf");
      embedding = true;
      pooling = "last";
      no-mmproj = true;
      ctx-size = 40960;
      batch-size = 8192;
      ubatch-size = 8192;
      # Same q8_0 KV cache as Inkling. Head dim 128 divides the block size.
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
    # Voices ship inside the mmproj. Default voice is the model's own default.
    # GGUF kokoro.context_length. The position table has this many rows.
    # Attention is non-causal and there is no KV cache, so one segment
    # has to fit in the ubatch. Text above 510 phonemes is split.
    "Kokoro-82M" = {
      model = destOf (model "kokoro" "Kokoro-82M-F32.gguf");
      mmproj = destOf (model "kokoro" "mmproj-Kokoro-82M-F16.gguf");
      tts-voice = "af_heart";
      n-gpu-layers = 99;
      fit = "off";
      ctx-size = 512;
      batch-size = 512;
      ubatch-size = 512;
    };
  };

  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";

  # Same TLS shape as common/proxy.nix's localProxy, plus a long read timeout
  # so a generation or a transcription is not cut off. Backends stay on localhost.
  localProxy = port: {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      proxyWebsockets = true;
      extraConfig = ''
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
      '';
    };
  };
in
{
  options.services.aiStack.hfTokenKey = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "huggingface/token";
    description = ''
      sops key, relative to secrets/common.yaml, whose value is a Hugging
      Face access token. Null downloads the public model repos anonymously.
      The key is not created by this module.
    '';
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = config.services.llama-cpp.settings.host == "127.0.0.1";
          message = "ai-stack llama.cpp must listen on localhost";
        }
        {
          assertion = config.services.llama-cpp.openFirewall == false;
          message = "ai-stack llama.cpp must not open a firewall port";
        }
      ];

      boot.kernelParams = [
        "ttm.pages_limit=${toString gpuPages}"
        "ttm.page_pool_size=${toString gpuPages}"
      ];

      hardware.graphics.enable = true;

      users.users.models = {
        isSystemUser = true;
        group = "models";
        home = modelsRoot;
      };
      users.groups.models = { };

      users.users.whisper = {
        isSystemUser = true;
        group = "whisper";
        extraGroups = [
          "render"
          "video"
          "models"
        ];
      };
      users.groups.whisper = { };

      environment.etc."ai-stack/fetch-models".source = fetchScript;

      systemd.services.ai-models-fetch = {
        description = "Download local model weights into /var/lib/models";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        unitConfig = {
          StartLimitIntervalSec = 86400;
          StartLimitBurst = 30;
        };
        path = [ pkgs.coreutils ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = fetchScript;
          User = "models";
          Group = "models";
          UMask = "0027";
          StateDirectory = "models";
          StateDirectoryMode = "0750";
          WorkingDirectory = modelsRoot;
          TimeoutStartSec = "infinity";
          Restart = "on-failure";
          RestartSec = 30;
        };
      };

      services.llama-cpp = {
        enable = true;
        package = llamaPkg;
        openFirewall = false;
        settings = {
          host = "127.0.0.1";
          port = llamaPort;
          # Keep Inkling (chat, with its mmproj), Qwen3-Embedding-4B, and
          # Kokoro loaded together. Clef is the fourth preset. Whisper is a
          # separate process and is not one of these slots.
          #
          # llama.cpp v1.1.0 (this flake's llama-cpp) does not refuse the
          # fourth model. server_models_sched::tick calls pick_victim
          # (tools/server/server-models-sched.cpp) and unloads the idle model
          # with the oldest last_used, which is LRU. pick_victim skips a
          # model whose req_count is not 0, so an in-flight proxied request
          # is not unloaded. ensure_model_ready waits on the queue until a
          # request ends and tick runs again. models-memory-margin stays at
          # its default of 0, so only this count applies.
          models-max = 3;
          models-preset = modelsPreset;
          path = llamaUi;
        };
      };

      systemd.services.llama-cpp = {
        after = [ "ai-models-fetch.service" ];
        requires = [ "ai-models-fetch.service" ];
        environment = {
          # Wiki workaround for the Mesa shader cache under DynamicUser.
          XDG_CACHE_HOME = "/var/cache/llama-cpp";
          MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
        };
        serviceConfig = {
          RestartSec = lib.mkForce 15;
          SupplementaryGroups = [
            "render"
            "video"
            "models"
          ];
          BindReadOnlyPaths = [ modelsRoot ];
          # The module denies W^X and remaps users. RADV needs both to compile
          # shaders and open /dev/dri.
          MemoryDenyWriteExecute = lib.mkForce false;
          PrivateUsers = lib.mkForce false;
        };
      };

      systemd.services.whisper-cpp = {
        description = "whisper.cpp speech-to-text server";
        wantedBy = [ "multi-user.target" ];
        after = [ "ai-models-fetch.service" ];
        requires = [ "ai-models-fetch.service" ];
        environment = {
          XDG_CACHE_HOME = "/var/lib/whisper-cpp";
          MESA_SHADER_CACHE_DIR = "/var/lib/whisper-cpp";
        };
        serviceConfig = {
          ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p /var/lib/whisper-cpp/public";
          ExecStart = lib.concatStringsSep " " [
            (lib.getExe' whisperPkg "whisper-server")
            "--model"
            (destOf (model "whisper" "ggml-large-v3-turbo.bin"))
            "--host"
            "127.0.0.1"
            "--port"
            (toString whisperPort)
            # Browsers upload WebM. ffmpeg is on whisper-server's wrapper PATH.
            "--convert"
            "--language"
            "auto"
            "--flash-attn"
            "--public"
            "/var/lib/whisper-cpp/public"
            # Open WebUI posts to {base}/audio/transcriptions.
            "--inference-path"
            "/v1/audio/transcriptions"
          ];
          Restart = "on-failure";
          RestartSec = 5;
          User = "whisper";
          Group = "whisper";
          StateDirectory = "whisper-cpp";
          StateDirectoryMode = "0750";
          WorkingDirectory = "/var/lib/whisper-cpp";
          BindReadOnlyPaths = [ modelsRoot ];
          PrivateDevices = false;
          MemoryDenyWriteExecute = false;
          PrivateUsers = false;
          NoNewPrivileges = true;
        };
      };

      services.open-webui = {
        enable = true;
        host = "127.0.0.1";
        port = openWebuiPort;
        openFirewall = false;
        environment = {
          # The module's defaults. Setting this option replaces them.
          SCARF_NO_ANALYTICS = "True";
          DO_NOT_TRACK = "True";
          ANONYMIZED_TELEMETRY = "False";
          WEBUI_URL = "https://openwebui.${baseDomain}";
          ENABLE_OLLAMA_API = "False";
          ENABLE_OPENAI_API = "True";
          OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          OPENAI_API_KEY = "local";
          # Nix stays the source of truth. These are ConfigVars, so a saved
          # database row would otherwise ignore later changes to this file.
          ENABLE_PERSISTENT_CONFIG = "False";
          # Chat default. Clef, the embedding model, and Kokoro are also
          # listed by the router; they are not chat models.
          DEFAULT_MODELS = "Inkling-2-Mini";
          # Document RAG uses the same router. Engine "openai" skips the
          # bundled sentence-transformers download.
          RAG_EMBEDDING_ENGINE = "openai";
          RAG_EMBEDDING_MODEL = "Qwen3-Embedding-4B";
          RAG_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          RAG_OPENAI_API_KEY = "local";
          RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
          AUDIO_STT_ENGINE = "openai";
          AUDIO_STT_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString whisperPort}/v1";
          AUDIO_STT_OPENAI_API_KEY = "local";
          AUDIO_STT_MODEL = "whisper-large-v3-turbo";
          AUDIO_TTS_ENGINE = "openai";
          AUDIO_TTS_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          AUDIO_TTS_OPENAI_API_KEY = "local";
          AUDIO_TTS_MODEL = "Kokoro-82M";
          # Kokoro rejects OpenAI voice names such as alloy.
          AUDIO_TTS_VOICE = "af_heart";
          # llama.cpp serves wav and pcm, not mp3.
          AUDIO_TTS_OPENAI_PARAMS = builtins.toJSON {
            response_format = "wav";
          };
          # Open WebUI 0.13.4 (this nixpkgs pin) reads these names.
          # The query URL is the local server. This version still accepts
          # the <query> form: it strips the query string and sends format=json.
          ENABLE_WEB_SEARCH = "True";
          WEB_SEARCH_ENGINE = "searxng";
          SEARXNG_QUERY_URL = "http://127.0.0.1:${toString searxPort}/search?q=<query>";
        };
      };

      # Private SearXNG for Open WebUI and a browser on the LAN.
      # The built-in HTTP server is the module's LAN path. uWSGI stays off.
      # settings.yml in the Nix store contains the literal $SEARXNG_SECRET.
      # searx-init substitutes the sops value at activation. SearXNG also
      # overwrites server.secret_key from that same environment variable.
      services.searx = {
        enable = true;
        package = pkgs.searxng;
        openFirewall = false;
        redisCreateLocally = true;
        environmentFile = config.sops.templates."searxng.env".path;
        settings = {
          server = {
            bind_address = "127.0.0.1";
            port = searxPort;
            base_url = "https://${searxHost}/";
            secret_key = "$SEARXNG_SECRET";
            limiter = true;
            public_instance = false;
          };
          search.formats = [
            "html"
            "json"
          ];
        };
        # JSON requests are capped at 4 per hour per IP (API_MAX in this
        # SearXNG). Open WebUI calls 127.0.0.1 directly, so that address is
        # on the pass list and is not counted. Browsers arrive through nginx.
        # The default trusted proxy list already includes 127.0.0.0/8, so the
        # limiter sees the browser address. link_token stays at its default
        # (false). A link token rejects a client that did not load the HTML
        # page, and that would block the Open WebUI API.
        limiterSettings = {
          botdetection.ip_lists.pass_ip = [ "127.0.0.1" ];
        };
      };

      # searxng/secret is in secrets/common.yaml. The store copy of this
      # file keeps the sops placeholder. Activation writes the real value.
      sops.secrets."searxng/secret" = { };
      sops.templates."searxng.env" = {
        restartUnits = [ "searx.service" ];
        content = ''
          SEARXNG_SECRET=${config.sops.placeholder."searxng/secret"}
        '';
      };

      systemd.services.open-webui = {
        after = [
          "llama-cpp.service"
          "whisper-cpp.service"
          "searx.service"
        ];
        # pydub transcodes Kokoro's wav to mp3 and shells out to ffmpeg.
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        "llama.${baseDomain}" = localProxy llamaPort;
        "openwebui.${baseDomain}" = localProxy openWebuiPort;
        "whisper.${baseDomain}" = localProxy whisperPort;
        ${searxHost} = localProxy searxPort;
      };

      # settings.services is a YAML list, so this concatenates with common/homer.nix
      # instead of replacing the shared dashboard.
      services.homer.settings.services = [
        {
          name = "AI";
          icon = "fas fa-brain";
          items = [
            {
              name = "llama.cpp";
              icon = "fas fa-microchip";
              url = "https://llama.${baseDomain}";
            }
            {
              name = "Open WebUI";
              logo = logo "open-webui";
              url = "https://openwebui.${baseDomain}";
            }
            {
              name = "SearXNG";
              logo = logo "searxng";
              url = "https://${searxHost}";
            }
            {
              name = "Whisper";
              icon = "fas fa-microphone";
              url = "https://whisper.${baseDomain}";
            }
          ];
        }
      ];
    }
    (lib.mkIf (cfg.hfTokenKey != null) {
      sops.secrets.${cfg.hfTokenKey} = { };
      sops.templates."huggingface.env" = {
        owner = "models";
        content = ''
          HF_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
          HUGGING_FACE_HUB_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
        '';
      };
      systemd.services.ai-models-fetch.serviceConfig.EnvironmentFile = [
        config.sops.templates."huggingface.env".path
      ];
    })
  ];
}
