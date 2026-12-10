# Local model servers and SearXNG for a Strix Halo box (cyclops). Imported by
# cyclops only: the Proxmox homelab shares server.nix, proxy.nix, and homer.nix,
# so the vhosts and dashboard links live here.
#
# The model stack is gufo (github:gufo-org/gufo, passed in as the `gufo`
# specialArg on the cyclops host only), the open-source Strix Halo inference
# engine. gufo is not in nixpkgs; the package and its ROCm 10.1 / gfx1151
# closure come from gufo.cachix.org, trusted through the flake's nixConfig.
#
# gufo serves one model per process. The chat models share one URL: llama-swap
# (nixpkgs services.llama-swap) listens on 8080 and starts one `gufo serve llm`
# child at a time. A client picks the model by the served model name. The
# embedding, rerank, ASR and TTS units bind 0.0.0.0 on their own ports and are
# reachable from the LAN and the tailnet; the firewall rules below gate them.
# Open WebUI keeps using them over loopback.
#
# Weights stay out of the Nix store. A oneshot unit (gufo-models.service) runs
# `gufo model install <id>` for each extension model into GUFO_MODELS_DIR
# (/var/lib/gufo/models) before the servers start. gufo pins each model's files
# by Hugging Face revision and sha256, downloads over parallel connections,
# resumes, and reuses files already present, so the unit is idempotent: it is a
# fast no-op once the weights are on disk. Those serve units take the model id
# (not a path); gufo resolves it from GUFO_MODELS_DIR. Two weights are not
# extension ids. Text to speech has no CustomVoice extension, so those weights
# (~4.5 GB) are fetched at build time with sha256-pinned fetchurl and served
# from the Nix store (qwen3TtsCustomVoice). The abliterated Qwen4 GGUF is not
# an extension id either, and it is ~36 GB, so gufo-abliterated-models.service
# downloads it at runtime (the same choice as the official LLM, not fetchurl)
# and llama-swap's command for that model passes the first shard's path.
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

  # Ports. 8080 is llama-swap (the port the old llama.cpp router and the gufo
  # LLM used). Nothing else in this repo binds it (8081 DDNS, 8082
  # qBittorrent, 8083 Open WebUI, 8090-8093 the auxiliary model servers, 8188
  # ComfyUI, 8888 SearXNG, 3000 OpenChamber). The iptables rules below allow
  # 8080 and 8090-8093 from the LAN and the tailnet. Each llama-swap gufo
  # child binds 127.0.0.1 on the port llama-swap substitutes for ${PORT}.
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

  # Abliterated Qwen4-35B-A3B, side by side with the official unit. Not a gufo
  # extension id (extensions.json only offers qwen4-35b-a3b-q4, pinned to
  # unsloth revision 85a51187d937d87d799be9a10fa30732ee31432c), so gufo model
  # install cannot fetch it. The bytes are pinned here instead.
  #
  # SC117/Qwen4-35B-A3B-abliterated-UD-GGUF @ adc42b50ad912f36717a5c8836bd1922a18caac7
  # (the full SHA the HF API returns for revision adc42b50). That commit is the
  # 2026-12-07 docs tip, which already contains the MTP weight sync. Shard 1 at
  # the parent of that sync (1aa7559edd9098463ecada34b069d152121e2dc1) is a
  # different file (sha256 aeb7f031…); the URL below is the full commit, so a
  # later main does not change the download. Shard 2 and mmproj-BF16.gguf are
  # byte-identical to unsloth at the revision gufo pins (same sha256 and size).
  #
  # This model has not been loaded in gufo. What was checked, at these
  # revisions, is the GGUF header: all 70 metadata keys match unsloth's shard
  # 1, and all 911 tensor names and types in shard 1 match, including blk.40
  # (the built-in MTP block; qwen4exp.nextn_predict_layers = 1,
  # block_count = 41). Shard 2 is the one remaining tensor and is the same
  # bytes. gufo opens a sharded GGUF from the first shard's path and looks for
  # mmproj-BF16.gguf in that shard's directory and the directory above it
  # (Encoder::Open, two levels).
  abliteratedRepo = "SC117/Qwen4-35B-A3B-abliterated-UD-GGUF";
  abliteratedRev = "adc42b50ad912f36717a5c8836bd1922a18caac7";
  abliteratedDir = "${gufoModelsDir}/qwen4-35b-a3b-abliterated";
  abliteratedQuantDir = "${abliteratedDir}/UD-Q4_K_XL";
  abliteratedShard1 = "Qwen4-35B-A3B-abliterated-UD-Q4_K_XL-00001-of-00002.gguf";
  abliteratedShard2 = "Qwen4-35B-A3B-abliterated-UD-Q4_K_XL-00002-of-00002.gguf";
  abliteratedShard1Sha = "a61b69570bf33ed81ba1b6c43e634df5c3c89bcb9ac954b3b2c5f81b2060eb7d";
  abliteratedShard1Bytes = 24719106144;
  abliteratedShard2Sha = "419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4";
  abliteratedShard2Bytes = 11520258240;
  abliteratedMmprojSha = "db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e";
  abliteratedMmprojBytes = 902822144;
  abliteratedServedName = "qwen4-35b-a3b-abliterated-q4";
  # One session, 262144 tokens: a quarter of the GGUF's 1048576 context_length,
  # and half of the official unit's 524288. The arithmetic is in the unit
  # comment below. --speculative mtp stays on.
  llmAbliteratedContext = 262144;
  llmAbliteratedSessions = 1;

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
  # from the kernel the same way; `gufo diagnose` warns if this is too low.
  # 105 GiB covers the original five models plus ComfyUI. The abliterated LLM
  # is a second copy of the same-size weights; its unit comment is the budget
  # with both.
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

  # Runtime fetch of the abliterated GGUF. fetchurl would put ~36 GB in the
  # Nix store; the official LLM is already a runtime download, and this is the
  # same choice. Shard 2 and mmproj are hardlinked from the official install
  # when their sha256 matches (gufo stores that file once under the model id).
  # The oneshot waits for gufo-models so those links exist before we fall back
  # to downloading them. Shard 1 is unique to this revision and is always
  # fetched. A later `gufo model` gc only removes blobs no installed model
  # lists; this tree is not a blob, and the hardlinks keep their own names.
  abliteratedFetch = pkgs.writeShellScript "gufo-abliterated-fetch" ''
    set -euo pipefail
    PATH=${pkgs.coreutils}/bin:${pkgs.curl}/bin:$PATH

    verify() {
      local sha="$1" file="$2"
      echo "$sha  $file" | sha256sum -c --status
    }

    fetch() {
      local name="$1" sha="$2" size="$3" url="$4" dest="$5"
      local final="$dest/$name" partial="$dest/$name.partial"
      mkdir -p "$dest"
      if [[ -f "$final" ]] && verify "$sha" "$final"; then
        rm -f "$partial"
        return 0
      fi
      rm -f "$final"
      local -a resume=()
      if [[ -f "$partial" ]]; then
        local have
        have=$(stat -c %s "$partial")
        if (( have > size )); then
          rm -f "$partial"
        elif (( have > 0 )); then
          resume=(-C -)
        fi
      fi
      local -a hdr=()
      local token="''${HF_TOKEN-}"
      if [[ -n "$token" ]]; then
        hdr=(-H "Authorization: Bearer $token")
      fi
      echo "downloading $name"
      curl -fL --retry 8 --retry-delay 5 --retry-all-errors \
        "''${resume[@]}" "''${hdr[@]}" -o "$partial" "$url"
      if ! verify "$sha" "$partial"; then
        rm -f "$partial"
        echo "sha256 mismatch: $name" >&2
        exit 1
      fi
      mv -f "$partial" "$final"
    }

    # Prefer a hardlink to a file that already has this sha256. ln -L follows
    # a symlink so the new name shares the target inode. A cross-device link
    # fails and the file is downloaded instead.
    link_or_fetch() {
      local name="$1" sha="$2" size="$3" url="$4" dest="$5" src="$6"
      local final="$dest/$name"
      mkdir -p "$dest"
      if [[ -f "$final" ]] && verify "$sha" "$final"; then
        return 0
      fi
      rm -f "$final"
      if [[ -n "$src" && -f "$src" ]] && verify "$sha" "$src"; then
        if ln -fL -- "$src" "$final" && verify "$sha" "$final"; then
          echo "linked $name"
          return 0
        fi
        rm -f "$final"
      fi
      fetch "$name" "$sha" "$size" "$url" "$dest"
    }

    base="https://huggingface.co/${abliteratedRepo}/resolve/${abliteratedRev}"
    official="${gufoModelsDir}/${llmModel}"
    link_or_fetch \
      "${abliteratedShard1}" \
      "${abliteratedShard1Sha}" \
      "${toString abliteratedShard1Bytes}" \
      "$base/UD-Q4_K_XL/${abliteratedShard1}" \
      "${abliteratedQuantDir}" \
      ""
    link_or_fetch \
      "${abliteratedShard2}" \
      "${abliteratedShard2Sha}" \
      "${toString abliteratedShard2Bytes}" \
      "$base/UD-Q4_K_XL/${abliteratedShard2}" \
      "${abliteratedQuantDir}" \
      "$official/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf"
    link_or_fetch \
      "mmproj-BF16.gguf" \
      "${abliteratedMmprojSha}" \
      "${toString abliteratedMmprojBytes}" \
      "$base/mmproj-BF16.gguf" \
      "${abliteratedDir}" \
      "$official/mmproj-BF16.gguf"
  '';

  # One `gufo serve` unit. The command line follows gufo's documented shape
  # `gufo serve [server options] <modality> [model options]`: --host/--port
  # before the modality, --model/--served-model-name and the modality options
  # after it. modality is one of llm, embedding, rerank, asr, tts. extraArgs
  # carries the LLM-only flags (--speculative, --sessions, --context).
  # `after` / `wants` default to the extension-model oneshot.
  # Command line llama-swap runs. ${PORT} is llama-swap's placeholder, not a
  # Nix interpolation. The model key is the id clients send; --served-model-name
  # repeats it so gufo accepts that id (gufo docs/server.md, llama-swap).
  gufoSwapCmd =
    {
      model,
      servedName,
      sessions,
      context,
    }:
    lib.concatStringsSep " " [
      gufoBin
      "serve"
      "--host"
      "127.0.0.1"
      "--port"
      "\${PORT}"
      "llm"
      "--model"
      model
      "--served-model-name"
      servedName
      "--speculative"
      "mtp"
      "--sessions"
      (toString sessions)
      "--context"
      (toString context)
    ];
  gufoService =
    {
      port,
      modality,
      model,
      servedModelName,
      host ? "127.0.0.1",
      extraArgs ? [ ],
      after ? [ "gufo-models.service" ],
      wants ? [ "gufo-models.service" ],
    }:
    {
      description = "gufo ${modality} server (${servedModelName})";
      # Wait for the weights to be on disk, but do not hard-require the unit:
      # once downloaded the models persist in /var/lib/gufo, so a server whose
      # weights already exist should start even if a later sync had a hiccup.
      inherit after wants;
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
        "d ${abliteratedDir} 0750 ${gufoUser} ${gufoGroup} -"
        "d ${abliteratedQuantDir} 0750 ${gufoUser} ${gufoGroup} -"
      ];

      # Provision the weights before any server starts. Idempotent: gufo skips
      # files that are already present and pinned to the same revision.
      systemd.services.gufo-models = {
        description = "Install gufo model weights";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        before = [
          "llama-swap.service"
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

      # Shard 1 is ~24.7 GB and is not on disk until this finishes. It runs
      # after gufo-models so shard 2 and mmproj can be hardlinked instead of
      # downloaded again. RemainAfterExit keeps a successful run from hashing
      # ~36 GB every time the serve unit restarts; a reboot runs it again.
      systemd.services.gufo-abliterated-models = {
        description = "Fetch abliterated Qwen4 GGUF weights";
        after = [
          "network-online.target"
          "gufo-models.service"
        ];
        wants = [
          "network-online.target"
          "gufo-models.service"
        ];
        wantedBy = [ "multi-user.target" ];
        before = [ "llama-swap.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          TimeoutStartSec = "infinity";
          # One ExecStart= line, same reason as gufoService.
          ExecStart = lib.escapeShellArgs [ abliteratedFetch ];
        };
      };

      # One public chat URL. llama-swap (nixpkgs, v268 at this pin) listens on
      # 8080 and starts one gufo child. The other model is not loaded. There
      # is no ttl: the default keeps the active model until a request names
      # the other one. A ttl would unload ~35 GiB after idle and the next
      # chat would pay the full load. llama-swap's own note for a single GPU
      # is that swapping already evicts the previous model.
      #
      # healthCheckTimeout is 600s. This llama-swap restarts that countdown
      # when the readiness body reports progress, so 600s is how long one
      # load stage may go quiet, not the whole load. The child binds
      # 127.0.0.1:${PORT}; llama-swap fills PORT. checkEndpoint is /ready,
      # which gufo's serve docs require (503 until the model is up).
      #
      # The model key is the id clients already send. --served-model-name
      # repeats it. The official key is Qwen4-35B-A3B. The abliterated key is
      # qwen4-35b-a3b-abliterated-q4. Neither model has been loaded in gufo.
      #
      # Memory, one Qwen4 at a time, in GiB (1024^3), against the 105 GiB GTT
      # cap. One Q4 GGUF is 33.749 GiB on disk. The upload re-encode adds
      # 1.690 GiB, so the resident weights are about 35.439 GiB, plus one
      # mmproj of 0.841 GiB. KV is 22528 bytes/token (10 full-attention layers
      # plus the MTP K and V, fp16, 2 kv heads, head dim 256). The official
      # model is the larger cache: 2 sessions at 524288 is 22 GiB of KV plus
      # 0.688 GiB of pooled indexer keys. The abliterated model is 1 session
      # at 262144: 5.5 GiB of KV plus 0.172 GiB of pooled keys. The other
      # resident gufo weights are about 11.1 GiB. ComfyUI's working set is
      # 24 GiB (--reserve-vram 81); its MemoryMax is "32G" (29.8 GiB).
      #
      # Official model loaded, plus auxiliary models, plus ComfyUI: about
      # 94 GiB, about 11 GiB under the cap. That is the peak, because its KV
      # is the larger one. Abliterated model loaded, plus the same neighbours:
      # about 77 GiB. Counting the abliterated weights at file size instead
      # of the re-encoded GPU size is about 76 GiB.
      services.llama-swap = {
        enable = true;
        listenAddress = "0.0.0.0";
        port = llmPort;
        # The LAN rule below gates 8080. openFirewall would put it in
        # allowedTCPPorts, which the assertion forbids.
        openFirewall = false;
        settings = {
          healthCheckTimeout = 600;
          models = {
            ${llmServedName} = {
              cmd = gufoSwapCmd {
                model = llmModel;
                servedName = llmServedName;
                sessions = 2;
                context = llmContext;
              };
              checkEndpoint = "/ready";
            };
            ${abliteratedServedName} = {
              cmd = gufoSwapCmd {
                model = "${abliteratedQuantDir}/${abliteratedShard1}";
                servedName = abliteratedServedName;
                sessions = llmAbliteratedSessions;
                context = llmAbliteratedContext;
              };
              checkEndpoint = "/ready";
            };
          };
        };
      };

      # gufo is llama-swap's child, so the GPU limits and the model directory
      # have to be on this unit. The module's defaults that would block that
      # are forced off: DynamicUser (the weights are owned by gufo),
      # PrivateUsers (a user namespace hides /dev/kfd and /dev/dri), and
      # MemoryDenyWriteExecute (ROCm). PrivateDevices is already false.
      # ProtectSystem=strict stays; ReadWritePaths opens /var/lib/gufo, which
      # is HOME and where gufo writes its cache. LimitMEMLOCK is inherited
      # across the exec of the child.
      systemd.services.llama-swap = {
        after = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
        ];
        wants = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
        ];
        environment = {
          HOME = gufoStateDir;
          GUFO_MODELS_DIR = gufoModelsDir;
        };
        serviceConfig = {
          User = gufoUser;
          Group = gufoGroup;
          DynamicUser = lib.mkForce false;
          SupplementaryGroups = [
            "render"
            "video"
          ];
          PrivateUsers = lib.mkForce false;
          MemoryDenyWriteExecute = lib.mkForce false;
          LimitMEMLOCK = "infinity";
          Restart = lib.mkForce "on-failure";
          RestartSec = lib.mkForce 15;
          ReadWritePaths = [ gufoStateDir ];
        };
      };

      # Document RAG embeddings for Open WebUI. Binds 0.0.0.0 like the other
      # auxiliary units; the firewall rules below gate who may connect.
      systemd.services.gufo-embedding = gufoService {
        port = embeddingPort;
        modality = "embedding";
        model = embeddingModel;
        servedModelName = embeddingServedName;
        host = "0.0.0.0";
      };

      # Relevance re-ranking. Served for clients that speak the rerank API
      # (/v1/rerank and friends); Open WebUI does not call it by default.
      systemd.services.gufo-rerank = gufoService {
        port = rerankPort;
        modality = "rerank";
        model = rerankModel;
        servedModelName = rerankServedName;
        host = "0.0.0.0";
      };

      # Speech to text for Open WebUI's microphone.
      systemd.services.gufo-asr = gufoService {
        port = asrPort;
        modality = "asr";
        model = asrModel;
        servedModelName = asrServedName;
        host = "0.0.0.0";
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
        host = "0.0.0.0";
      };

      # Cyclops uses the iptables firewall (nftables is off). Loopback is a
      # trusted interface, so nginx on 127.0.0.1:8080 and Open WebUI are
      # accepted before this rule. New connections to llama-swap and to the
      # auxiliary model servers are accepted from 192.168.1.0/24 (not when
      # they arrive on wg0) and from the tailnet on tailscale0
      # (common/tailscale.nix): gufo has no api-key, so every LAN and tailnet
      # client can use every model. IPv6 has no matching allow rule. The
      # llama-swap gufo children bind 127.0.0.1 on the port llama-swap
      # substitutes for ${PORT} and need no rule; only llama-swap itself is
      # reachable from outside.
      networking.firewall.extraCommands = lib.concatStringsSep "\n" (
        lib.flatten (
          map (
            port: [
              "iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport ${toString port} -j nixos-fw-accept"
              "iptables -A nixos-fw -i tailscale0 -p tcp --dport ${toString port} -j nixos-fw-accept"
            ]
          ) [
            llmPort
            embeddingPort
            rerankPort
            asrPort
            ttsPort
          ]
        )
      );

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
          # Chat runs against llama-swap. GET /v1/models lists both model ids,
          # loaded or not, so the abliterated model appears on this one base
          # URL. DEFAULT_MODELS below stays the official name. gufo ignores
          # API keys; the firewall, not a key, limits who can connect.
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
          "llama-swap.service"
          "gufo-embedding.service"
          "gufo-asr.service"
          "gufo-tts.service"
          "searx.service"
        ];
        # pydub transcodes the TTS wav to mp3 and shells out to ffmpeg.
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        # llama-swap, both chat models. Renamed from the old llama.* vhost; the
        # wildcard cert covers it. Only this port is proxied: the auxiliary
        # model servers have no public vhost and are reached on their own ports
        # (the firewall rules above gate them).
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
      # groups, so the ComfyUI, OpenChamber, and Hermes links live here too,
      # even though those services are configured by the cyclops host files.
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
            {
              # configurations/cyclops/hermes.nix configures the service; the
              # Webapp portal sits behind nginx at this name. Self-hosted
              # tiles use a homarr logo when that asset is the service
              # (PRs #72/#73). The CDN file named hermes is a different mark,
              # so this tile uses an icon, the same way Gufo does.
              name = "Hermes";
              icon = "fas fa-robot";
              url = "https://hermes.${baseDomain}";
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
      # limits. The abliterated fetch reads the same variable. These two
      # units are the ones that download.
      systemd.services.gufo-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
      systemd.services.gufo-abliterated-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
    })
  ];
}
