# Local model servers and SearXNG for a Strix Halo box (cyclops). Imported by
# cyclops only: the Proxmox homelab shares server.nix, proxy.nix,
# and homer.nix, so the vhosts and dashboard links live here.
#
# Weights stay out of the Nix store. llama-server downloads each router
# model from Hugging Face into LLAMA_CACHE (the NixOS module sets that to
# /var/cache/llama-cpp). The preset names the file with hf-file and the
# projector with mmproj-url. The server is the b12973 override below.
# Hugging Face downloads still follow the repo's main branch; the repo spec
# has no commit. Speech to text is the Qwen3-ASR-1.7B preset on
# this same router. Text to speech is the Kokoro-82M preset. Its voices
# are in the mmproj, so Open WebUI sends a voice name and no speaker clip.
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

  # TEMPORARY, remove when nixpkgs packages llama.cpp >= b12969
  # (ggml-org/llama.cpp#33626). nixpkgs llama-cpp 1.1.0 is tag v1.1.0,
  # commit 171527522610996f5f0acf12334e185156ca8f44. src/llama-vocab.cpp
  # in that commit has no qwen4 pre-tokenizer, so loading this GGUF
  # (tokenizer.ggml.pre = qwen4) throws "unknown pre-tokenizer type:
  # 'qwen4'". Its converter does not register
  # Qwen4MoeForConditionalGeneration. The package bakes build number
  # 12774. b12973 is the newest ggml-org build tag that contains that
  # pull request.
  #
  # Only cyclops imports this module, so only cyclops' router uses the
  # override. homelab-proxmox, thinkpad, and desktop keep nixpkgs llama.cpp.
  # Vulkan is the Strix Halo path. The nixpkgs package bakes the build
  # number into preConfigure and the LLAMA_BUILD_* cmake flags, and those
  # do not follow version, so both are rewritten here. There are no patches.
  #
  # npmDeps is the package's own fetchNpmDeps. It follows finalAttrs.src
  # and finalAttrs.npmRoot, which on this pin is ui/apps/chat (ui/lib/ui
  # on e713fda). The hash below is that directory of the b12973 src.
  llamaCppRev = "59b716523f1ba73be12a9f0f51eb4c072b7fa523";
  llamaCppBuild = "12973";
  llamaPkg = pkgs.llama-cpp-vulkan.overrideAttrs (old: {
    version = "b${llamaCppBuild}";
    src = pkgs.fetchFromGitHub {
      owner = "ggml-org";
      repo = "llama.cpp";
      rev = llamaCppRev;
      hash = "sha256-sgTY3x8G5wCiMdUd33k+OYpYAS4Z6Z3jnHBx0GTHZrc=";
    };
    npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
    # Rewrite whichever build number nixpkgs interpolated. A literal
    # 12359 matched e713fda and misses 12774 on c555305.
    preConfigure = lib.concatMapStringsSep "\n" (
      line:
      let
        matched = builtins.match "^(.*)LLAMA_BUILD_NUMBER=[0-9]+(.*)$" line;
      in
      if matched == null then
        line
      else
        "${builtins.elemAt matched 0}LLAMA_BUILD_NUMBER=${llamaCppBuild}${builtins.elemAt matched 1}"
    ) (lib.splitString "\n" old.preConfigure);
    cmakeFlags = map (
      flag:
      if lib.hasInfix "LLAMA_BUILD_NUMBER" flag then
        "-DLLAMA_BUILD_NUMBER=${llamaCppBuild}"
      else if lib.hasInfix "LLAMA_BUILD_COMMIT" flag then
        "-DLLAMA_BUILD_COMMIT=${lib.substring 0 7 llamaCppRev}"
      else
        flag
    ) old.cmakeFlags;
  });
  # That package ships without embedded UI assets, so GET / is
  # llama-server's JSON 404. Serve the prebuilt Llama Chat for this build.
  llamaUi = pkgs.fetchzip {
    url = "https://huggingface.co/buckets/ggml-org/llama-ui/resolve/b${llamaCppBuild}/dist.tar.gz";
    hash = "sha256-829CdaI9hlP+GGahqomBjIaGwLfKP+p/QPzirou2qpw=";
    stripRoot = false;
  };
  # Clef's weights are the one exception to "weights stay out of the Nix
  # store": they are fetched statically through the nix configs, pinned to
  # exact bytes. nixos-rebuild fetches them once (the store is keyed by
  # hash), so no ~7 GB download lands on a first Jev call. The sha256
  # values are the LFS hashes of the files in ggml-org/Clef-Flash-GGUF at
  # the time of writing; a repo re-conversion fails the build here rather
  # than drifting silently the way a main-branch download would.
  clefFlashGguf = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/Clef-Flash-GGUF/resolve/main/Clef-Flash-Q4_K_M.gguf";
    hash = "sha256-7vKWjCOKgNSdNAQw8iQQ6j25k0rRxv2yM6UDy/mptU4=";
  };
  clefFlashMmproj = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/Clef-Flash-GGUF/resolve/main/mmproj-Clef-Flash-Q8_0.gguf";
    hash = "sha256-ndi8J59X0zsGl9TQ/pAP51GiTJ49MKuQlp1HFP/Aci0=";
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
  # cache at LLAMA_CACHE. load_from_cache names each cached model
  # "<user>/<repo>:<quant>". A split GGUF is one row: common_list_cached_models
  # keeps a file only when its split index is 1 (is_listed_model) and tags it
  # from the filename. Later shards are not rows. A section name such as
  # Qwen4-35B-A3B does not match that, so both rows stay until dedup. Llama
  # Chat shows "Qwen4-35B-A3B" and "ggml-org/Qwen4-35B-A3B-GGUF" with tag Q4_K_M.
  #
  # dedup-cache-models is a preset key, not a llama-server flag
  # (is_preset_only, added only by common_params_add_preset_options).
  # The [*] section is copied onto every preset. load_models then hides a
  # cache row from GET /models and GET /v1/models when that row's resolved
  # file is the preset's hf-file. For a split, both sides are the first
  # shard: the preset names it, and the cache row's find_best_model skips
  # every later shard. The preset id stays. Downloads still use LLAMA_CACHE.
  # A hidden id still loads if a client asks for it.
  #
  # A missing hf-file does not remove the preset. get_hf_plan requires an
  # exact path in the repo tree, logs that the file is not there, and
  # returns no files. The child then exits with an empty model path. The
  # preset stays on GET /models and the load fails.
  modelsPreset = (pkgs.formats.ini { }).generate "llama-cpp-models-preset.ini" {
    "*" = {
      dedup-cache-models = true;
    };
    # hf-file selects the weight name. The colon tag on hf-repo is a quant
    # name, not a git commit, so these lines follow the repo's main branch.
    # The repo was recreated on 2026-12-04. The single-file Q4_K_M is gone.
    # The weights are three shards from --no-tensor-first-split (the first
    # shard is metadata only). b12973 common/download.cpp get_hf_plan matches
    # hf-file exactly, then get_split_files downloads every shard with that
    # prefix and count. The primary path has to be the first shard:
    # llama-model-loader.cpp rejects a split whose split.no is not 0, and
    # opens the siblings next to that file. Naming a later shard, or the
    # old unsplit name, does not load this model.
    # mmproj-url is the Q8_0 projector published with that conversion.
    # Auto-download would not select a file we have not named. MTP is a
    # separate sidecar (--no-mtp on the trunk). This preset does not load it.
    "Qwen4-35B-A3B" = gpu // {
      hf-repo = "ggml-org/Qwen4-35B-A3B-GGUF";
      hf-file = "Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/main/mmproj-Qwen4-35B-A3B-Q8_0.gguf";
      # Chat template from the GGUF. The Q8_0 projector is what accepts images.
      jinja = true;
      # RAM prompt cache. b12973 still copies slot state in prompt_save
      # through llama_state_seq_get_data_ext. On Vulkan in v1.1.0 that
      # reached ggml_backend_tensor_get with a KV view whose data is NULL
      # and aborted. cache-ram 0 does not create the cache, and init then
      # disables cache-idle-slots, which requires cache-ram. The slot still
      # reuses its own KV prefix.
      cache-ram = 0;
      # GGUF qwen4exp.context_length is 1048576. The preset does not use it.
      # 30 of 40 layers are Gated DeltaNet (fixed F32 state). The other 10
      # are full attention (2 KV heads, head dim 256) plus a QSA indexer
      # key cache (1 head, 128 * 2). q8_0 is 34 bytes per 32 values.
      # At 524288 that attention cache plus 4 sequences of linear state is
      # 7394951168 bytes. The reserved compute graph is one ubatch (512),
      # not this context: flash attention and QSA do not build an n_ctx
      # score matrix. An explicit ctx-size is not reduced by --fit.
      # The child server still uses llama.cpp's auto slot count: n_parallel
      # -1 becomes 4 slots with kv-unified, one shared KV pool of this size.
      # The GGUF already stores the thinking-mode sampling metadata
      # (temp 1.0, top_p 0.95, top_k 20). This preset does not override it.
      ctx-size = 524288;
      # q8_0 V requires Flash Attention. flash-attn is already on.
      # Head dim 256 divides the q8_0 block size of 32.
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
    # Clef answers /v1/systemone. A clef child does not serve chat completions.
    # No KV cache: the whole prompt is one forward pass and cannot be chunked
    # (can_split is false for a non-causal decision task), so the prompt has
    # to fit in a single ubatch. There are no RoPE scaling keys.
    # The projector is what accepts images on that endpoint.
    #
    # batch-size and ubatch-size stay at 4096, not at clef.context_length.
    # An earlier preset matched both to the context length (262144) on the
    # theory that the whole prompt is one forward pass; that is what broke
    # every Clef load: the compute graph for a 262144-token ubatch reserves
    # about 4.75 TiB (ggml_gallocr_reserve_n_impl: failed to allocate
    # Vulkan_Host buffer of size 5218382229504, then graph_reserve: failed
    # to allocate compute buffers) and the child exits before serving, which
    # the router reports as "model name=Clef failed to load". 4096 was
    # verified on this machine with the router's own flags: the child loads
    # in a few seconds, answers the /v1/systemone probe in well under the
    # 4 s Jev timeout, and sits next to Qwen4 at about 41 GiB of the 105 GiB
    # GTT cap. A prompt larger than the ubatch fails fast with HTTP 500
    # "input ... is too large to process" instead of hanging, and
    # OpenChamber then falls back to asking the user. The image token budget
    # is capped at ubatch/2 (2048 here); Jev requests carry images as text,
    # so that does not matter in practice.
    #
    # The section stays named "Clef": OpenChamber pins its Jev decision model
    # to this id (OPENCHAMBER_JEV_URL and OPENCHAMBER_JEV_MODEL in
    # configurations/cyclops/openchamber.nix) and the router keys a
    # /v1/systemone request by the preset name. Renaming would break the pin.
    #
    # The weights are Clef-Flash (Cloudflare/clef-flash, ~9B, Q4_K_M is
    # 6.7 GB) rather than full Clef (ggml-org/Clef-GGUF, ~27B, Q4_K_M is
    # 19.5 GB): the smaller model leaves room under the 4 s Jev budget, and
    # it is the variant the operator chose to run. Both repos publish the
    # same decision_type (clef) and context_length (262144). Unlike the
    # other presets, these files are not downloaded on first use: the
    # clefFlashGguf/clefFlashMmproj fetchurl derivations fetch them at
    # build time (pinned sha256) and model/mmproj name the store paths, so
    # the first Clef call only waits for the model to load, not for ~7 GB
    # to download.
    Clef = gpu // {
      model = "${clefFlashGguf}";
      mmproj = "${clefFlashMmproj}";
      ctx-size = 262144;
      batch-size = 4096;
      ubatch-size = 4096;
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
      # Same q8_0 KV cache as Qwen4-35B-A3B. Head dim 128 divides the block size.
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
    # Voices ship inside the mmproj. Default voice is the model's own default.
    # GGUF kokoro.context_length. The position table has this many rows.
    # Attention is non-causal and there is no KV cache, so one segment
    # has to fit in the ubatch. Text above 510 phonemes is split.
    # tts-voice is a llama-server flag (LLAMA_EXAMPLE_SERVER). The mmproj
    # stores the voices, so /v1/audio/speech selects one by name and does
    # not need a speaker clip.
    "Kokoro-82M" = {
      hf-repo = "ggml-org/Kokoro-82M-GGUF";
      hf-file = "Kokoro-82M-F32.gguf";
      mmproj-url = "https://huggingface.co/ggml-org/Kokoro-82M-GGUF/resolve/main/mmproj-Kokoro-82M-F16.gguf";
      tts-voice = "af_heart";
      n-gpu-layers = 99;
      fit = "off";
      ctx-size = 512;
      batch-size = 512;
      ubatch-size = 512;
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
          # Keep Qwen4-35B-A3B (chat, with its mmproj), Qwen3-Embedding-4B, and
          # Kokoro loaded together. Clef and Qwen3-ASR-1.7B are the other
          # presets. A request for either one unloads the idle model with the
          # oldest last_used. Speech to text waits for that load when
          # Qwen3-ASR-1.7B is not already resident.
          #
          # llama.cpp b12973 (this router's llama-cpp) does not refuse a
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
          # Chat default and the model used for titles and other tasks.
          # Clef, the embedding model, Kokoro, and Qwen3-ASR are also
          # listed by the router. They are not chat models.
          DEFAULT_MODELS = "Qwen4-35B-A3B";
          TASK_MODEL = "Qwen4-35B-A3B";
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
        # pydub transcodes Kokoro's wav to mp3 and shells out to ffmpeg.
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
              name = "llama.cpp";
              logo = "https://cdn.jsdelivr.net/gh/selfhst/icons/png/llama-cpp-light.png";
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
              name = "ComfyUI";
              logo = logo "comfyui";
              url = "https://comfyui.${baseDomain}";
            }
            {
              name = "OpenChamber";
              logo = "https://raw.githubusercontent.com/openchamber/openchamber/main/packages/web/public/pwa-512.png";
              url = "https://openchamber.${baseDomain}";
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
