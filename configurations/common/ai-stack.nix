# Local model servers and SearXNG for a Strix Halo box (cyclops). Imported by
# cyclops only: the Proxmox homelab shares server.nix, proxy.nix, and homer.nix,
# so the vhosts and dashboard links live here.
#
# The model stack is gufo (github:gufo-org/gufo, passed in as the `gufo`
# specialArg on the cyclops host only), the open-source Strix Halo inference
# engine. gufo is not in nixpkgs; the package and its ROCm 10.1 / gfx1151
# closure come from gufo.cachix.org, trusted through the flake's nixConfig.
#
# gufo serves one model per process, so each model is its own `gufo serve`
# systemd unit on its own port. There is no multi-model router: a client picks
# the model by the port (and the served model name) it connects to. The LLM is
# the only unit that listens beyond loopback, because it is the one clients on
# the LAN reach; the rest stay on 127.0.0.1 for Open WebUI.
#
# Weights stay out of the Nix store. A oneshot unit (gufo-models.service) runs
# `gufo model install <id>` for each extension model into GUFO_MODELS_DIR
# (/var/lib/gufo/models) before the servers start. gufo pins each model's files
# by Hugging Face revision and sha256, downloads over parallel connections,
# resumes, and reuses files already present, so the unit is idempotent: it is a
# fast no-op once the weights are on disk. The serve units take the model id
# (not a path); gufo resolves it from GUFO_MODELS_DIR. The exception is text to
# speech: no extension offers the CustomVoice variant, so those weights are
# fetched at build time with sha256-pinned fetchurl and served from the Nix
# store (qwen3TtsCustomVoice).
#
# Optional Hugging Face token (public repos download without one):
#   services.aiStack.hfTokenKey = "huggingface/token";
# after that key exists in secrets/common.yaml. This module does not add it.
{
  config,
  lib,
  pkgs,
  baseDomain,
  gufo,
  ...
}:

let
  cfg = config.services.aiStack;

  # The release package is the shipped build with the official extensions
  # (extensionsFromLock), the one gufo's install docs point at. It is fetched
  # prebuilt from gufo.cachix.org rather than built against ROCm from source.
  gufoSystem = pkgs.stdenv.hostPlatform.system;
  gufoPkg = gufo.packages.${gufoSystem}.release;
  gufoBin = "${gufoPkg}/bin/gufo";

  gufoUser = "gufo";
  gufoGroup = "gufo";
  gufoStateDir = "/var/lib/gufo";
  gufoModelsDir = "${gufoStateDir}/models";

  # Ports. 8080 is the LLM (the port the old llama.cpp router used, and the one
  # the LAN iptables rule below allows). DDNS is 8081, qBittorrent 8082, Open
  # WebUI 8083, ComfyUI 8188, SearXNG 8888. The four auxiliary model servers
  # take 8090-8093; all are loopback-only.
  llmPort = 8080;
  embeddingPort = 8090;
  rerankPort = 8091;
  asrPort = 8092;
  ttsPort = 8093;
  openWebuiPort = 8083;
  searxPort = 8888;
  searxHost = "searxng.${baseDomain}";

  # Model ids offered by the gufo release package's built-in extensions.
  llmModel = "qwen4-35b-a3b-q4";
  embeddingModel = "embeddinggemma-2";
  rerankModel = "qwen3-reranker-0.6b";
  asrModel = "qwen3-asr";

  # The id clients send, i.e. what GET /v1/models lists and what Open WebUI,
  # OpenChamber and OpenCode name in their config. The LLM keeps the name the
  # llama.cpp router used so the clients' model strings do not have to change.
  llmServedName = "Qwen4-35B-A3B";
  embeddingServedName = "embeddinggemma-2";
  rerankServedName = "qwen3-reranker-0.6b";
  asrServedName = "qwen3-asr";
  ttsServedName = "qwen3-tts";

  # Qwen4-35B-A3B's GGUF context_length is 1048576; the stack has always run it
  # at half that, which is also the limit.context the OpenCode configs declare.
  llmContext = 524288;

  # Text to speech. The built-in qwen3-tts extension id only offers the Base
  # variant, which clones voices from a reference recording: every speech
  # request needs reference_audio and there is no default voice to pick. The
  # CustomVoice variant instead ships nine fixed speakers, so its weights come
  # straight from Hugging Face pinned to an immutable commit, and gufo serve
  # tts detects the variant from the directory. The served model id stays
  # qwen3-tts; gufo serves the speaker ids in lowercase (aiden, dylan, eric,
  # ono_anna, ryan, serena, sohee, uncle_fu, vivian) and Open WebUI's
  # AUDIO_TTS_VOICE names one of them.
  qwen3TtsRepo = "Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice";
  qwen3TtsRev = "0c0e3051f131929182e2c023b9537f8b1c68adfe";

  # Fetch one file of the pinned snapshot. The commit makes the URL immutable;
  # the sha256 pins the exact bytes.
  qwen3TtsFetch = path: sha256: pkgs.fetchurl {
    url = "https://huggingface.co/${qwen3TtsRepo}/resolve/${qwen3TtsRev}/${path}";
    inherit sha256;
    name = lib.last (lib.splitString "/" path);
  };

  # The repo assembled into one directory, which is what `gufo serve tts
  # --model` takes. README.md and .gitattributes are not needed to run.
  qwen3TtsCustomVoice =
    let
      files = {
        "config.json" = "sha256-F6B/UnocJeowtOAjoYRIKiPT4nnWl7HcgbG95JjSnPk=";
        "generation_config.json" = "sha256-8bkLRRPzs0xihRBJ4kkte0xZQNrxJ2+JyCuO8EEn86o=";
        "merges.txt" = "sha256-WZurVAdQiHdLFzP96GXVvXR8vMelR8W8EmEOh04m9eM=";
        "model.safetensors" = "sha256-OLHVlxvb2YK1YczOyYJmmlOwU3w89em9R3jtB7svUTc=";
        "preprocessor_config.json" = "sha256-793hAi6p12kov3qc1TE5E49bouRm6Dfwj2EFqxrxwRk=";
        "speech_tokenizer/config.json" = "sha256-7mW7kByHZmSrhwfEhxV6oabuV8ZZabKPteydwhHmgWc=";
        "speech_tokenizer/configuration.json" = "sha256-a8JtZOtQJLTR2rWlI3GVi0KSVtbJ1ZeH8fUpSlTgzr0=";
        "speech_tokenizer/model.safetensors" = "sha256-g2t7NX9epD6ImTajcJr2jf43UYgazv5Ozw29MLpXElg=";
        "speech_tokenizer/preprocessor_config.json" = "sha256-/LOAXll+eG1AZ3BuYC9miFJGQPjTOWeQ4uCbWUL8vfs=";
        "tokenizer_config.json" = "sha256-3Dwxw72u3VAWOCuzy+BzIwJnda1R9aT7VkUFmSrkpnA=";
        "vocab.json" = "sha256-yhDX6fs+0YV13R4neiV5wW0QjjLydDloSvoOELFECRA=";
      };
    in
    pkgs.runCommand "qwen3-tts-12hz-1.7b-customvoice" { } ''
      mkdir -p "$out/speech_tokenizer"
      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (path: sha: "ln -s ${qwen3TtsFetch path sha} \"$out/${path}\"") files
      )}
    '';

  # 105 GiB in 4 KiB pages. Caps how much system RAM the iGPU may map, so the
  # CPU keeps the other 23 GiB of this 128 GiB box. The cap is not a
  # reservation: unloaded models leave the RAM with the CPU. Leave the BIOS
  # UMA framebuffer at its minimum (512 MB). A large BIOS carveout is hidden
  # from the CPU even while every model is unloaded. gufo reads its GTT budget
  # from the kernel the same way; `gufo diagnose` warns if this is too low, and
  # 105 GiB is ample for these five models plus ComfyUI.
  # ttm, not amdttm: nixos-unstable's 6.18 kernel uses in-tree amdgpu.
  # amdttm is the Instinct DKMS module and is ignored on Strix Halo.
  gpuPages = 105 * 1024 * 1024 * 1024 / 4096;

  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";

  # Same TLS shape as common/proxy.nix's localProxy. Each vhost still proxies
  # to 127.0.0.1. The gufo LLM binds 0.0.0.0, so nginx can also reach it there,
  # but the vhost points at loopback like the others.
  #
  # proxy.nix sets services.nginx.recommendedProxySettings. These locations
  # leave that default on. proxyWebsockets adds Upgrade and Connection in the
  # location, and nginx then ignores proxy_set_header inherited from the http
  # block. The location's own recommended-proxy include is what sends Host,
  # X-Real-IP, and X-Forwarded-* exactly once. extraConfig does not repeat them.
  #
  # proxy_buffering off and the hour-long timeouts are for SSE. A generation or
  # a transcription must not be buffered or cut off at the http-level 60s.
  proxyLocation = port: {
    proxyPass = "http://127.0.0.1:${toString port}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };
  localProxy = port: {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation port;
  };
  # The nginx module's client_max_body_size is 10m. That rejects an Open WebUI
  # upload and a multimodal chat request with large images before the service
  # sees them. 1024m covers a long wav and a large document. Other vhosts stay
  # at 10m.
  largeUploadProxy =
    port:
    localProxy port
    // {
      extraConfig = ''
        client_max_body_size 1024m;
      '';
    };

  # One `gufo serve` unit. The command line follows gufo's documented shape
  # `gufo serve [server options] <modality> [model options]`: --host/--port
  # before the modality, --model/--served-model-name and the modality options
  # after it. modality is one of llm, embedding, rerank, asr, tts. extraArgs
  # carries the LLM-only flags (--speculative, --sessions, --context).
  gufoService =
    {
      port,
      modality,
      model,
      servedModelName,
      host ? "127.0.0.1",
      extraArgs ? [ ],
    }:
    {
      description = "gufo ${modality} server (${servedModelName})";
      # Wait for the weights to be on disk, but do not hard-require the unit:
      # once downloaded the models persist in /var/lib/gufo, so a server whose
      # weights already exist should start even if a later sync had a hiccup.
      after = [ "gufo-models.service" ];
      wants = [ "gufo-models.service" ];
      wantedBy = [ "multi-user.target" ];
      environment = {
        HOME = gufoStateDir;
        GUFO_MODELS_DIR = gufoModelsDir;
      };
      serviceConfig = {
        User = gufoUser;
        Group = gufoGroup;
        # /dev/dri (render) and /dev/kfd for the GPU.
        SupplementaryGroups = [
          "render"
          "video"
        ];
        # gufo exits 75 (device_lost) when the GPU driver resets, and
        # --stall-timeout-ms would turn a hung GPU into the same exit; either
        # way a supervisor must restart it. The docs recommend exactly this.
        Restart = "on-failure";
        RestartSec = 15;
        # Loading a model, especially from cold GTT, can take a while.
        TimeoutStartSec = "infinity";
        # gufo mlocks GPU buffers; the kernel default RLIMIT_MEMLOCK is 8 MiB.
        LimitMEMLOCK = "infinity";
        # ROCm, same W^X posture the llama.cpp unit needed on this GPU.
        MemoryDenyWriteExecute = false;
        # NixOS emits one ExecStart= line per list element, and systemd only
        # allows more than one for Type=oneshot ("Service has more than one
        # ExecStart= setting ... Refusing"). Escape the whole command into a
        # single string so the unit gets exactly one ExecStart= line.
        ExecStart = lib.escapeShellArgs (
          [
            gufoBin
            "serve"
            "--host"
            host
            "--port"
            (toString port)
            modality
            "--model"
            model
            "--served-model-name"
            servedModelName
          ]
          ++ extraArgs
        );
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
          assertion = config.networking.firewall.backend == "iptables";
          message = "ai-stack gufo LLM LAN rule is an iptables extraCommands rule";
        }
        {
          assertion = !(lib.elem llmPort config.networking.firewall.allowedTCPPorts);
          message = "ai-stack gufo LLM port must not be in allowedTCPPorts; the LAN rule below gates it";
        }
      ];

      boot.kernelParams = [
        "ttm.pages_limit=${toString gpuPages}"
        "ttm.page_pool_size=${toString gpuPages}"
      ];

      hardware.graphics.enable = true;

      # gufo's prebuilt package and its ROCm 10.1 / gfx1151 closure are not on
      # cache.nixos.org; they live on gufo.cachix.org. Trust that substituter
      # system-wide (it lands in the generated /etc/nix/nix.conf) so rebuilds
      # fetch gufo prebuilt instead of building the GPU stack from source. The
      # flake's nixConfig declares the same substituter; nix.conf does not exist
      # with these settings until the first rebuild that includes gufo, so that
      # one rebuild must trust the flake config:
      #   sudo nixos-rebuild switch --flake .#cyclops --accept-flake-config
      # After it activates, nix.conf carries the substituter and later rebuilds
      # (including scripts/rebuild.sh) need no flag. This mirrors gufo's own
      # install note: accept the flake config, or add the substituter system-wide.
      nix.settings = {
        extra-substituters = [ "https://gufo.cachix.org" ];
        extra-trusted-public-keys = [
          "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE="
        ];
      };

      # The gufo service account. It owns /var/lib/gufo (state and model
      # weights) and joins render/video through each unit's SupplementaryGroups.
      users.groups.${gufoGroup} = { };
      users.users.${gufoUser} = {
        isSystemUser = true;
        group = gufoGroup;
        home = gufoStateDir;
        createHome = true;
      };

      systemd.tmpfiles.rules = [
        "d ${gufoStateDir} 0750 ${gufoUser} ${gufoGroup} -"
        "d ${gufoModelsDir} 0750 ${gufoUser} ${gufoGroup} -"
      ];

      # Provision the weights before any server starts. Idempotent: gufo skips
      # files that are already present and pinned to the same revision.
      systemd.services.gufo-models = {
        description = "Install gufo model weights";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        before = [
          "gufo-llm.service"
          "gufo-embedding.service"
          "gufo-rerank.service"
          "gufo-asr.service"
          "gufo-tts.service"
        ];
        environment = {
          HOME = gufoStateDir;
          GUFO_MODELS_DIR = gufoModelsDir;
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          # The first run downloads ~26 GiB across the four extension models;
          # the TTS weights ship in the Nix store (qwen3TtsCustomVoice).
          TimeoutStartSec = "infinity";
        };
        script = ''
          set -eu
          mkdir -p "$GUFO_MODELS_DIR"
          ${gufoBin} model install ${llmModel}
          ${gufoBin} model install ${embeddingModel}
          ${gufoBin} model install ${rerankModel}
          ${gufoBin} model install ${asrModel}
        '';
      };

      # Chat, images, tools and structured output. The only unit bound beyond
      # loopback: the LAN iptables rule below is what limits who can reach it.
      systemd.services.gufo-llm = gufoService {
        port = llmPort;
        host = "0.0.0.0";
        modality = "llm";
        model = llmModel;
        servedModelName = llmServedName;
        # MTP drafting uses the head built into the Q4 weights, so no separate
        # draft file. Two sessions let Open WebUI and OpenCode run concurrently;
        # each reserves a full llmContext of KV cache.
        extraArgs = [
          "--speculative"
          "mtp"
          "--sessions"
          "2"
          "--context"
          (toString llmContext)
        ];
      };

      # Document RAG embeddings for Open WebUI.
      systemd.services.gufo-embedding = gufoService {
        port = embeddingPort;
        modality = "embedding";
        model = embeddingModel;
        servedModelName = embeddingServedName;
      };

      # Relevance re-ranking. Served for clients that speak the rerank API
      # (/v1/rerank and friends); Open WebUI does not call it by default.
      systemd.services.gufo-rerank = gufoService {
        port = rerankPort;
        modality = "rerank";
        model = rerankModel;
        servedModelName = rerankServedName;
      };

      # Speech to text for Open WebUI's microphone.
      systemd.services.gufo-asr = gufoService {
        port = asrPort;
        modality = "asr";
        model = asrModel;
        servedModelName = asrServedName;
      };

      # Text to speech for Open WebUI's speaker button. The model is the
      # CustomVoice directory in the Nix store (qwen3TtsCustomVoice), not a
      # downloaded extension model, so the weights are present before the
      # unit starts; the shared helper still orders it after the gufo-models
      # oneshot, which is harmless.
      systemd.services.gufo-tts = gufoService {
        port = ttsPort;
        modality = "tts";
        model = qwen3TtsCustomVoice;
        servedModelName = ttsServedName;
      };

      # Cyclops uses the iptables firewall (nftables is off). Loopback is a
      # trusted interface, so nginx on 127.0.0.1:8080 is accepted before this
      # rule. New connections to the LLM port are accepted from
      # 192.168.1.0/24 (not when they arrive on wg0) and from the tailnet on
      # tailscale0 (common/tailscale.nix): gufo has no api-key, so every
      # tailnet member can use it. IPv6 has no matching allow rule. The
      # auxiliary model servers are loopback-only and need no rule.
      networking.firewall.extraCommands = ''
        iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport ${toString llmPort} -j nixos-fw-accept
        iptables -A nixos-fw -i tailscale0 -p tcp --dport ${toString llmPort} -j nixos-fw-accept
      '';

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
          # Chat runs against the gufo LLM unit. gufo ignores API keys; the
          # firewall, not a key, limits who can connect.
          OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llmPort}/v1";
          OPENAI_API_KEY = "local";
          # Nix stays the source of truth. These are ConfigVars, so a saved
          # database row would otherwise ignore later changes to this file.
          ENABLE_PERSISTENT_CONFIG = "False";
          # Chat default and the model used for titles and other tasks. The
          # embedding, rerank, ASR and TTS servers are separate units and are
          # not chat models.
          DEFAULT_MODELS = llmServedName;
          TASK_MODEL = llmServedName;
          # Document RAG uses the gufo EmbeddingGemma 2 unit. Engine "openai"
          # skips the bundled sentence-transformers download. EmbeddingGemma 2
          # was trained with task prefixes; Open WebUI sends none, so retrieval
          # still works at slightly lower quality. Set
          # RAG_EMBEDDING_MODEL_AUTO_UPDATE to False to keep the id stable.
          RAG_EMBEDDING_ENGINE = "openai";
          RAG_EMBEDDING_MODEL = embeddingServedName;
          RAG_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString embeddingPort}/v1";
          RAG_OPENAI_API_KEY = "local";
          RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
          # Open WebUI 0.13.4 reads these names (backend/open_webui/config.py).
          # Speech to text posts multipart audio to the gufo ASR unit's
          # /v1/audio/transcriptions with this model id.
          AUDIO_STT_ENGINE = "openai";
          AUDIO_STT_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString asrPort}/v1";
          AUDIO_STT_OPENAI_API_KEY = "local";
          AUDIO_STT_MODEL = asrServedName;
          # Text to speech uses the gufo Qwen3-TTS unit serving the
          # CustomVoice variant (qwen3TtsCustomVoice). AUDIO_TTS_VOICE names
          # one of the checkpoint's nine speakers; gufo serves their ids in
          # lowercase. If speech fails, list what the server actually offers
          # with `curl http://127.0.0.1:${toString ttsPort}/v1/audio/voices`
          # and set this to one of those names.
          AUDIO_TTS_ENGINE = "openai";
          AUDIO_TTS_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString ttsPort}/v1";
          AUDIO_TTS_OPENAI_API_KEY = "local";
          AUDIO_TTS_MODEL = ttsServedName;
          AUDIO_TTS_VOICE = "ryan";
          # gufo serves wav and pcm, not mp3. The voice is pinned here too
          # because Open WebUI 0.13.4 cannot parse gufo's /v1/audio/voices
          # response (it expects a list of {id, name} objects, gufo answers
          # with a list of id strings, and the parse error falls back to
          # OpenAI's default voices). The Read-aloud panel therefore offers
          # voices gufo rejects, and its selection rides in the request
          # payload, which wins over AUDIO_TTS_VOICE. The params merge is
          # the last write into the payload, so pinning voice here is what
          # actually reaches gufo. Drop this once Open WebUI parses gufo's
          # shape; until then the panel's voice choice is cosmetic.
          AUDIO_TTS_OPENAI_PARAMS = builtins.toJSON {
            response_format = "wav";
            voice = "ryan";
          };
          # Open WebUI 0.13.4 (this nixpkgs pin) reads these names.
          # The query URL is the local server. This version still accepts
          # the <query> form: it strips the query string and sends format=json.
          ENABLE_WEB_SEARCH = "True";
          WEB_SEARCH_ENGINE = "searxng";
          SEARXNG_QUERY_URL = "http://127.0.0.1:${toString searxPort}/search?q=<query>";
          # Per-chat toggle. 0.13.4 has no env var that only flips it.
          # Chat.svelte sets webSearchEnabled when every selected model's
          # meta.defaultFeatureIds contains "web_search".
          # utils/models.py copies models.default_metadata onto a model
          # that does not already set that key. The key is persistent, but
          # ENABLE_PERSISTENT_CONFIG is False above, so this env is what the
          # process reads. A new chat is what picks this up.
          DEFAULT_MODEL_METADATA = builtins.toJSON {
            defaultFeatureIds = [ "web_search" ];
          };
        };
      };

      # Private SearXNG for Open WebUI and a browser on the LAN.
      # The built-in HTTP server is the module's LAN path. uWSGI stays off.
      # settings.yml in the Nix store contains the literal $SEARXNG_SECRET.
      # searx-init substitutes the sops value at activation. SearXNG also
      # overwrites server.secret_key from that same environment variable.
      #
      # The limiter stays off. Browsers reach this host through nginx, and
      # the limiter answered those with HTTP 429. Open WebUI calls
      # 127.0.0.1. Nothing here is public. redisCreateLocally and
      # limiterSettings existed only for that limiter. search.formats stays
      # html and json. Open WebUI requests format=json.
      services.searx = {
        enable = true;
        package = pkgs.searxng;
        openFirewall = false;
        environmentFile = config.sops.templates."searxng.env".path;
        settings = {
          server = {
            bind_address = "127.0.0.1";
            port = searxPort;
            base_url = "https://${searxHost}/";
            secret_key = "$SEARXNG_SECRET";
            limiter = false;
            public_instance = false;
          };
          search.formats = [
            "html"
            "json"
          ];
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
          "gufo-llm.service"
          "gufo-embedding.service"
          "gufo-asr.service"
          "gufo-tts.service"
          "searx.service"
        ];
        # pydub transcodes the TTS wav to mp3 and shells out to ffmpeg.
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        # The gufo LLM. Renamed from the old llama.* vhost; the wildcard cert
        # covers it. Only the LLM is proxied: the other model servers are
        # loopback-only and have no public vhost.
        "gufo.${baseDomain}" = largeUploadProxy llmPort;
        # /ws/socket.io is the socket.io path in Open WebUI 0.13.4
        # (src/routes/+layout.svelte). The same proxy location as / keeps the
        # upgrade, the SSE timeouts, and the forwarded headers.
        "openwebui.${baseDomain}" = lib.recursiveUpdate (largeUploadProxy openWebuiPort) {
          locations."/ws/socket.io" = proxyLocation openWebuiPort;
        };
        ${searxHost} = localProxy searxPort;
      };

      # settings.services is a YAML list, so this concatenates with common/homer.nix
      # instead of replacing the shared dashboard. This is the single AI group:
      # Homer renders each group entry separately and does not merge same-named
      # groups, so the ComfyUI and OpenChamber links live here too, even though
      # those services are configured by the cyclops host files.
      services.homer.settings.services = [
        {
          name = "AI";
          icon = "fas fa-brain";
          items = [
            {
              name = "Gufo";
              icon = "fas fa-robot";
              url = "https://gufo.${baseDomain}";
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
              name = "ComfyUI";
              logo = logo "comfyui";
              url = "https://comfyui.${baseDomain}";
            }
            {
              name = "OpenChamber";
              logo = "https://raw.githubusercontent.com/openchamber/openchamber/main/packages/web/public/pwa-512.png";
              url = "https://openchamber.${baseDomain}";
            }
            {
              name = "SillyTavern";
              logo = logo "sillytavern";
              url = "https://sillytavern.${baseDomain}";
            }
          ];
        }
      ];
    }
    (lib.mkIf (cfg.hfTokenKey != null) {
      sops.secrets.${cfg.hfTokenKey} = { };
      users.groups.gufo-hf = { };
      users.users.${gufoUser}.extraGroups = [ "gufo-hf" ];
      sops.templates."huggingface.env" = {
        group = "gufo-hf";
        mode = "0440";
        content = ''
          HF_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
          HUGGING_FACE_HUB_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
        '';
      };
      # gufo model install reads HF_TOKEN for gated files and higher rate
      # limits. The provisioning unit is the only one that downloads.
      systemd.services.gufo-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
    })
  ];
}
