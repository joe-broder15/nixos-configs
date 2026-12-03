# Local model servers and SearXNG for a Strix Halo box (cyclops). Imported by
# cyclops only: the Proxmox homelab shares server.nix, proxy.nix,
# and homer.nix, so the vhosts and dashboard links live here.
#
# Weights stay out of the Nix store. llama-server downloads each router
# model from Hugging Face into LLAMA_CACHE (the NixOS module sets that to
# /var/cache/llama-cpp). The preset names the file with hf-file and the
# projector with mmproj-url. llama.cpp 1.1.0 follows the main branch; the
# repo spec has no commit. Speech to text is the Qwen3-ASR-1.7B preset on
# this same router. Text to speech is the Qwen3-TTS preset. Open WebUI posts
# the pinned speaker clip on /v1/audio/speech.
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
  # Upstream SearXNG default. llama.cpp is 8080, DDNS is 8081, qBittorrent
  # is 8082, and Open WebUI is 8083.
  searxPort = 8888;
  searxHost = "searxng.${baseDomain}";

  # 105 GiB in 4 KiB pages. Caps how much system RAM the iGPU may map, so the
  # CPU keeps the other 23 GiB of this 128 GiB box. The cap is not a
  # reservation: unloaded models leave the RAM with the CPU. Leave the BIOS
  # UMA framebuffer at its minimum (512 MB). A large BIOS carveout is hidden
  # from the CPU even while every model is unloaded.
  # ttm, not amdttm: nixos-unstable's 6.18 kernel uses in-tree amdgpu.
  # amdttm is the Instinct DKMS module and is ignored on Strix Halo.
  gpuPages = 105 * 1024 * 1024 * 1024 / 4096;

  # Qwen's published clone clip, the ref_audio in
  # Qwen/Qwen3-TTS-12Hz-1.7B-Base's README. 24 kHz mono IEEE-float, 8.08 s.
  # The hash pins those bytes. The full file base64 is 1034320 characters.
  # Open WebUI copies AUDIO_TTS_OPENAI_PARAMS into the service environment.
  # execve returns E2BIG when one string is at least MAX_ARG_STRLEN
  # (131072 bytes, the name included). open-webui-pre-start then fails
  # with status 203/EXEC. An EnvironmentFile still reaches execve.
  #
  # v1.1.0 does not offer another place for the clip. docs/multimodal/tts.md
  # lists --tts-speaker-file for the model, then says llama-server sets
  # --tts-lang and --tts-voice, or takes them per request. common/arg.cpp
  # registers those two for LLAMA_EXAMPLE_SERVER and registers
  # --tts-speaker-file and --tts-speaker-text for LLAMA_EXAMPLE_TTS only.
  # tools/tts/tts.cpp is the only reader of tts_speaker_file. The router
  # parses the preset with LLAMA_EXAMPLE_SERVER and ignore_unknown_keys
  # false (common/preset.h), so a tts-speaker-file key is rejected in
  # load_from_ini. handle_tts_impl reads params.tts_lang and params.tts_voice
  # only. The qwen3tts loader does not fill gen_voices, so a CustomVoice
  # GGUF does not make the voice field select a speaker.
  #
  # handle_tts_impl base64-decodes speaker_ref_b64 and passes the bytes to
  # mtmd_helper_bitmap_init_from_buf. is_audio_file accepts WAV, MP3, and
  # FLAC. decode_audio_from_buf is miniaudio (WAV, MP3, and FLAC compiled
  # in; Opus is not). It resamples to the speaker encoder rate, 24 kHz.
  # PCM16 of the whole clip does not fit. FLAC of it does not either.
  # 64 kbps mono MP3 at 24 kHz does, so the full 8.08 s clip and its full
  # transcript stay. No ID3 or Xing tag, so the file starts with the MPEG
  # sync word that is_audio_file checks.
  qwen3TtsCloneWav = pkgs.fetchurl {
    url = "https://qianwen-res.oss-cn-beijing.aliyuncs.com/Qwen3-TTS-Repo/clone.wav";
    hash = "sha256-SA9V9Bxxw9ecKprMSPC/s8WkYiLm6evz4oiOk1Aaa1w=";
  };
  qwen3TtsSpeakerText = "Okay. Yeah. I resent you. I love you. I respect you. But you know what? You blew it! And thanks to you.";
  qwen3TtsSpeakerMp3 =
    pkgs.runCommand "qwen3-tts-speaker.mp3"
      {
        nativeBuildInputs = [ pkgs.ffmpeg-headless ];
      }
      ''
        ffmpeg -nostdin -hide_banner -loglevel error -y \
          -i ${qwen3TtsCloneWav} -ac 1 -ar 24000 \
          -c:a libmp3lame -b:a 64k \
          -map_metadata -1 -write_xing 0 -id3v2_version 0 \
          "$out"
      '';
  qwen3TtsSpeakerB64 = lib.removeSuffix "\n" (
    builtins.readFile (
      pkgs.runCommand "qwen3-tts-speaker.b64" { } ''
        base64 -w0 ${qwen3TtsSpeakerMp3} > "$out"
      ''
    )
  );

  # nixpkgs llama-cpp 1.1.0 is ggml-org/llama.cpp v1.1.0, which has
  # inkling2_loop, clef, and Qwen3-TTS. Vulkan is the Strix Halo path.
  llamaPkg = pkgs.llama-cpp-vulkan;
  # That package (build 12359) ships without embedded UI assets, so GET / is
  # llama-server's JSON 404. Serve the matching prebuilt Llama Chat. Bump the
  # tag if a flake update changes LLAMA_BUILD_NUMBER in the package.
  llamaUi = pkgs.fetchzip {
    url = "https://huggingface.co/buckets/ggml-org/llama-ui/resolve/b12359/dist.tar.gz";
    hash = "sha256-Zs9zXIYP2/r4vJQWoKokbRsLj3FfOKmdPn4LK8/Qaes=";
    stripRoot = false;
  };
  # Router children inherit nothing we don't want them to share, so context
  # and modality flags are per section. Section names are the model ids.
  gpu = {
    n-gpu-layers = 99;
    flash-attn = "on";
    fit = "on";
    # Leave 4 GiB of device memory for the desktop compositor and RADV.
    fit-target = 4096;
  };

  # Router mode lists three sources (server_models::load_models). This host
  # sets no --models-dir. The other two are this file and the Hugging Face
  # cache at LLAMA_CACHE. load_from_cache names each cached GGUF
  # "<user>/<repo>:<quant>". A section name such as Inkling-2-Mini does not
  # match that, so both rows stay. Llama Chat shows "Inkling-2-Mini" and
  # "ggml-org/Inkling-2-Mini" with tag IQ4_NL.
  #
  # dedup-cache-models is a preset key, not a llama-server flag
  # (is_preset_only, added only by common_params_add_preset_options).
  # The [*] section is copied onto every preset. load_models then hides a
  # cache row from GET /models and GET /v1/models when that row's file is
  # the preset's hf-repo plus hf-file. The preset id stays. Downloads still
  # use LLAMA_CACHE. A hidden id still loads if a client asks for it.
  modelsPreset = (pkgs.formats.ini { }).generate "llama-cpp-models-preset.ini" {
    "*" = {
      dedup-cache-models = true;
    };
    # hf-file selects the weight name. The colon tag on hf-repo is a quant
    # name, not a git commit, so these lines follow the repo's main branch.
    # mmproj-url names the Q8_0 projector. Auto-download would pick the
    # closest quant instead, and this repo also publishes a BF16 projector.
    "Inkling-2-Mini" = gpu // {
      hf-repo = "ggml-org/Inkling-2-Mini-GGUF";
      hf-file = "Inkling-2-Mini-IQ4_NL.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Inkling-2-Mini-GGUF/resolve/main/mmproj-Inkling-2-Mini-Q8_0.gguf";
      # Chat template. The Q8_0 projector is what accepts images.
      jinja = true;
      # RAM prompt cache. v1.1.0 server_slot::prompt_save copies slot KV
      # through llama_context::state_seq_get_data. On Vulkan that reaches
      # ggml_backend_tensor_get_n with a KV view whose data is NULL and
      # aborts (ggml/src/ggml-backend.cpp). cache_idle_slots does this for
      # every idle slot when a task starts. update_prompt_cache does it for
      # the selected slot when f_keep is below 0.5. cache-ram 0 does not
      # create the cache (server_context_impl::load_model). init() then
      # disables cache-idle-slots, which requires cache-ram. The slot still
      # reuses its own KV prefix. --no-cache-idle-slots leaves
      # update_prompt_cache. Issue 33325 is this assert on Inkling-2-Mini
      # with Vulkan, still open after v1.1.0. PR 25584 is unmerged.
      cache-ram = 0;
      # GGUF inkling2_loop.context_length is 1048576. rope.dimension_count
      # is 0. There are no YaRN keys. An explicit ctx-size is not reduced
      # by --fit. Half of the GGUF length. q8_0 KV and cache-ram=0 stay.
      # The child server still uses llama.cpp's auto slot count: n_parallel
      # -1 becomes 4 slots with kv-unified, one shared KV pool of this size.
      ctx-size = 524288;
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
      hf-repo = "ggml-org/Clef-GGUF";
      hf-file = "Clef-Q4_K_M.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Clef-GGUF/resolve/main/mmproj-Clef-Q8_0.gguf";
      ctx-size = 262144;
      batch-size = 262144;
      ubatch-size = 262144;
    };
    # Qwen's llama.cpp example: --embedding --pooling last -ub 8192.
    # GGUF qwen3.context_length is 40960. rope_scaling is null and there
    # is no sliding window. The ubatch stays 8192; the KV cache holds the rest.
    "Qwen3-Embedding-4B" = gpu // {
      hf-repo = "Qwen/Qwen3-Embedding-4B-GGUF";
      hf-file = "Qwen3-Embedding-4B-Q8_0.gguf";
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
    # ggml-org publishes one Qwen3-TTS repo, Qwen3-TTS-12Hz-1.7B-Base-GGUF:
    # Q4_K_M, Q8_0, and bf16, plus Q8_0 and bf16 mmprojs. No 0.6B repo and
    # no CustomVoice repo. Base has no named voices. Qwen's config.json
    # spk_id is empty, and this GGUF has no voice metadata, so n_voices is 0.
    # PROJECTOR_TYPE_QWEN3TTS_GEN does not load voice tensors, so a
    # community CustomVoice GGUF would not make voice select a speaker.
    #
    # --tts-speaker-file is registered for llama-tts only
    # (common/arg.cpp, set_examples LLAMA_EXAMPLE_TTS). llama-server rejects
    # it, so the preset cannot name a wav. /v1/audio/speech copies every
    # field, including speaker_ref_b64, into the /tts body
    # (convert_speech_to_tts). Open WebUI merges AUDIO_TTS_OPENAI_PARAMS
    # into that JSON. The voice string is ignored when n_voices is 0, and
    # this GGUF has no tts chat template, so the voice is not spoken.
    #
    # Q8_0 plus the Q8_0 mmproj is 2294297312 bytes (about 2.3 GB). The
    # mmproj sets clip.has_audio_encoder and
    # clip.audio.projector_type=qwen3tts_spkenc, so the transcript uses the
    # reference codes. Without the transcript the encoder still supplies the
    # speaker embedding, which the Qwen README describes as a weaker clone.
    #
    # qwen3tts.context_length in Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf is 32768.
    # Head dim is 128 (qwen3tts.attention.key_length), so q8_0 KV is valid
    # with flash-attn. The talker has a KV cache. A request that omits
    # n_predict stops at the model cap of 512 frames, about 43 s at 12 Hz.
    "Qwen3-TTS" = gpu // {
      hf-repo = "ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF";
      hf-file = "Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF/resolve/main/mmproj-Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf";
      tts-lang = "en";
      ctx-size = 32768;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
    # qwen3vl.context_length in Qwen3-ASR-1.7B-Q8_0.gguf is 65536.
    # That file has no rope.scaling key. Head dim is 128, so q8_0 KV is
    # valid with flash-attn (set in gpu above). jinja applies the GGUF chat
    # template from llama.cpp v1.1.0, which includes PR 32571.
    "Qwen3-ASR-1.7B" = gpu // {
      hf-repo = "ggml-org/Qwen3-ASR-1.7B-GGUF";
      hf-file = "Qwen3-ASR-1.7B-Q8_0.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Qwen3-ASR-1.7B-GGUF/resolve/main/mmproj-Qwen3-ASR-1.7B-Q8_0.gguf";
      jinja = true;
      ctx-size = 65536;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
  };

  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";

  # Same TLS shape as common/proxy.nix's localProxy. Each vhost still
  # proxies to 127.0.0.1. llama-server answers there because it binds 0.0.0.0.
  #
  # proxy.nix sets services.nginx.recommendedProxySettings. These locations
  # leave that default on. proxyWebsockets adds Upgrade and Connection in
  # the location, and nginx then ignores proxy_set_header inherited from
  # the http block. The location's own recommended-proxy include is what
  # sends Host, X-Real-IP, and X-Forwarded-* exactly once. extraConfig does
  # not repeat them.
  #
  # proxy_buffering off and the hour-long timeouts are for SSE. A generation
  # or a transcription must not be buffered or cut off at the http-level 60s.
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
  # The nginx module's client_max_body_size is 10m. That rejects an Open
  # WebUI upload and a llama.cpp transcription before the service sees them.
  # 1024m covers a long wav (48 kHz stereo 16-bit is about 576 MB per hour)
  # and a large document. Other vhosts stay at 10m.
  largeUploadProxy =
    port:
    localProxy port
    // {
      extraConfig = ''
        client_max_body_size 1024m;
      '';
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
          assertion = config.services.llama-cpp.settings.host == "0.0.0.0";
          message = "ai-stack llama.cpp must listen on 0.0.0.0 so the LAN and the nginx localhost proxy can both reach it";
        }
        {
          assertion = config.services.llama-cpp.openFirewall == false;
          message = "ai-stack llama.cpp must not open its port on every interface";
        }
        {
          assertion = !(lib.elem llamaPort config.networking.firewall.allowedTCPPorts);
          message = "ai-stack llama.cpp port must not be in allowedTCPPorts";
        }
        {
          assertion = config.networking.firewall.backend == "iptables";
          message = "ai-stack llama.cpp LAN rule is an iptables extraCommands rule";
        }
      ];

      boot.kernelParams = [
        "ttm.pages_limit=${toString gpuPages}"
        "ttm.page_pool_size=${toString gpuPages}"
      ];

      hardware.graphics.enable = true;

      services.llama-cpp = {
        enable = true;
        package = llamaPkg;
        # 0.0.0.0 keeps 127.0.0.1 working for nginx and Open WebUI.
        # No api-key. The firewall, not the server, limits who can connect.
        # openFirewall would accept 8080 on every interface, including wg0.
        openFirewall = false;
        settings = {
          host = "0.0.0.0";
          port = llamaPort;
          # Keep Inkling (chat, with its mmproj), Qwen3-Embedding-4B, and
          # Qwen3-TTS loaded together. Clef and Qwen3-ASR-1.7B are the other
          # presets. A request for either one unloads the idle model with the
          # oldest last_used. Speech to text waits for that load when
          # Qwen3-ASR-1.7B is not already resident.
          #
          # Qwen3-TTS is that third resident preset. The Q8_0 pair is
          # 2294297312 bytes, and the talker context is 32768 with q8_0 KV.
          # That set still fits under the 105 GiB ttm cap, so models-max
          # stays 3.
          #
          # llama.cpp v1.1.0 (this flake's llama-cpp) does not refuse a
          # preset past models-max. server_models_sched::tick calls pick_victim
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

      # Cyclops uses the iptables firewall (nftables is off). Loopback is a
      # trusted interface, so nginx on 127.0.0.1:8080 is accepted before this
      # rule. New connections to 8080 are accepted only from 192.168.1.0/24
      # and not when they arrive on wg0. IPv6 has no matching allow rule.
      networking.firewall.extraCommands = ''
        iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport ${toString llamaPort} -j nixos-fw-accept
      '';

      systemd.services.llama-cpp = {
        # The router downloads a model on first use. Wait until the network
        # can resolve Hugging Face. The NixOS module already sets
        # LLAMA_CACHE=/var/cache/llama-cpp and CacheDirectory=llama-cpp.
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        environment = {
          # Wiki workaround for the Mesa shader cache under DynamicUser.
          XDG_CACHE_HOME = "/var/cache/llama-cpp";
          MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
        };
        serviceConfig = {
          RestartSec = lib.mkForce 15;
          TimeoutStartSec = "infinity";
          SupplementaryGroups = [
            "render"
            "video"
          ];
          # The module denies W^X and remaps users. RADV needs both to compile
          # shaders and open /dev/dri.
          MemoryDenyWriteExecute = lib.mkForce false;
          PrivateUsers = lib.mkForce false;
          # ggml_vk_host_malloc asks Vulkan for host-visible, host-coherent
          # memory. On one device, a failed vkAllocateMemory is the log line
          # "ggml_vulkan: Failed to allocate pinned memory", and llama.cpp
          # then copies through an unpinned CPU buffer (prompt processing
          # around 16 tok/s). RADV pins that host memory with mlock. The
          # kernel default RLIMIT_MEMLOCK is 8 MiB (MLOCK_LIMIT). The nixpkgs
          # module does not set LimitMEMLOCK, so a plain assignment is enough
          # (no mkForce). infinity does not need CAP_IPC_LOCK, and the
          # module's empty CapabilityBoundingSet stays empty.
          #
          # systemd 262's SystemCallFilter @system-service includes @memlock
          # (mlock, mlock2, mlockall). ~@privileged does not list those, so
          # the syscall is already allowed. PrivateDevices is false in the
          # module. DynamicUser stays; it does not clear this rlimit, and a
          # router child inherits it. PrivateUsers is already off above, so
          # this is not a user namespace with its own memlock ceiling.
          LimitMEMLOCK = "infinity";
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
          # Chat default. Clef, the embedding model, Qwen3-TTS, and Qwen3-ASR
          # are also listed by the router. They are not chat models.
          DEFAULT_MODELS = "Inkling-2-Mini";
          # Document RAG uses the same router. Engine "openai" skips the
          # bundled sentence-transformers download.
          RAG_EMBEDDING_ENGINE = "openai";
          RAG_EMBEDDING_MODEL = "Qwen3-Embedding-4B";
          RAG_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          RAG_OPENAI_API_KEY = "local";
          RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
          # Open WebUI 0.13.4 reads these names (backend/open_webui/config.py).
          # The default request format is multipart. It posts to
          # {base}/audio/transcriptions with a model field and a file field.
          # The model value is the router preset name.
          AUDIO_STT_ENGINE = "openai";
          AUDIO_STT_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          AUDIO_STT_OPENAI_API_KEY = "local";
          AUDIO_STT_MODEL = "Qwen3-ASR-1.7B";
          AUDIO_TTS_ENGINE = "openai";
          AUDIO_TTS_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llamaPort}/v1";
          AUDIO_TTS_OPENAI_API_KEY = "local";
          AUDIO_TTS_MODEL = "Qwen3-TTS";
          # Not a built-in voice. v1.1.0 ignores this string when n_voices
          # is 0. The clip below is the speaker.
          AUDIO_TTS_VOICE = "reference";
          # llama.cpp serves wav and pcm, not mp3. Open WebUI 0.13.4 copies
          # this object onto the speech JSON after model and voice
          # (routers/audio/__init__.py, _tts_openai). speaker_ref_b64 is the
          # full clip as 64 kbps mono MP3. speaker_ref_text is that clip's
          # transcript, which selects ICL on the Q8_0 mmproj. lang is the
          # Qwen3-TTS code for
          # English; the preset's tts-lang is the same default for a curl
          # that omits it.
          AUDIO_TTS_OPENAI_PARAMS = builtins.toJSON {
            response_format = "wav";
            lang = "en";
            speaker_ref_b64 = qwen3TtsSpeakerB64;
            speaker_ref_text = qwen3TtsSpeakerText;
          };
          # Open WebUI 0.13.4 (this nixpkgs pin) reads these names.
          # The query URL is the local server. This version still accepts
          # the <query> form: it strips the query string and sends format=json.
          ENABLE_WEB_SEARCH = "True";
          WEB_SEARCH_ENGINE = "searxng";
          SEARXNG_QUERY_URL = "http://127.0.0.1:${toString searxPort}/search?q=<query>";
          # Per-chat toggle. 0.13.4 has no env var that only flips it.
          # Chat.svelte sets webSearchEnabled when every selected model's
          # meta.defaultFeatureIds contains "web_search"
          # (src/lib/components/chat/Chat.svelte, defaultFeature).
          # utils/models.py copies models.default_metadata onto a model
          # that does not already set that key (config.py DEFAULT_CONFIG).
          # The key is persistent: a config-table row overrides the env
          # while ENABLE_PERSISTENT_CONFIG stays at its default of True.
          # It is False above, so this env is what the process reads.
          # A workspace model that saved its own defaultFeatureIds keeps
          # that list. A new chat is what picks this up.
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
      # limiterSettings existed only for that limiter: the NixOS module
      # starts Redis and sets valkey.url when redisCreateLocally is true
      # (nixos/modules/services/networking/searx.nix). SearXNG's own
      # default valkey.url is false, and limiter.initialize returns before
      # it requires Valkey when limiter and public_instance are both false.
      # search.formats stays html and json. Open WebUI requests format=json.
      # That list is not a limiter setting.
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
          "llama-cpp.service"
          "searx.service"
        ];
        # pydub transcodes the TTS wav to mp3 and shells out to ffmpeg.
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        "llama.${baseDomain}" = largeUploadProxy llamaPort;
        # /ws/socket.io is the socket.io path in Open WebUI 0.13.4
        # (src/routes/+layout.svelte). The same proxy location as /
        # keeps the upgrade, the SSE timeouts, and the forwarded headers.
        "openwebui.${baseDomain}" = lib.recursiveUpdate (largeUploadProxy openWebuiPort) {
          locations."/ws/socket.io" = proxyLocation openWebuiPort;
        };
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
          ];
        }
      ];
    }
    (lib.mkIf (cfg.hfTokenKey != null) {
      sops.secrets.${cfg.hfTokenKey} = { };
      users.groups.llama-hf = { };
      sops.templates."huggingface.env" = {
        group = "llama-hf";
        mode = "0440";
        content = ''
          HF_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
          HUGGING_FACE_HUB_TOKEN=${config.sops.placeholder.${cfg.hfTokenKey}}
        '';
      };
      # DynamicUser can read the file through this group. llama.cpp reads
      # HF_TOKEN. Every router model, including Qwen3-ASR-1.7B, uses that path.
      systemd.services.llama-cpp.serviceConfig = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
        SupplementaryGroups = lib.mkForce [
          "render"
          "video"
          "llama-hf"
        ];
      };
    })
  ];
}
