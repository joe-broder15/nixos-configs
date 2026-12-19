{
  config,
  lib,
  pkgs,
  baseDomain,
  gufo,
  nemochonk,
  longLivedProxy,
  longLivedProxyLocation,
  ...
}:

let
  cfg = config.services.aiStack;

  gufoSystem = pkgs.stdenv.hostPlatform.system;
  gufoPkg = gufo.lib.${gufoSystem}.withExtensionModules {
    gufo = gufo.packages.${gufoSystem}.release;
    extensions = [ nemochonk ];
  };
  gufoBin = "${gufoPkg}/bin/gufo";

  gufoUser = "gufo";
  gufoGroup = "gufo";
  gufoStateDir = "/var/lib/gufo";
  gufoModelsDir = "${gufoStateDir}/models";

  llmPort = 8080;
  embeddingPort = 8090;
  rerankPort = 8091;
  asrPort = 8092;
  ttsPort = 8093;
  openWebuiPort = 8083;
  searxPort = 8888;
  searxHost = "searxng.${baseDomain}";

  llmModel = "qwen4-35b-a3b-q4";
  embeddingModel = "embeddinggemma-2";
  rerankModel = "qwen3-reranker-0.6b";
  asrModel = "qwen3-asr";

  llmServedName = "Qwen4-35B-A3B";
  embeddingServedName = "embeddinggemma-2";
  rerankServedName = "qwen3-reranker-0.6b";
  asrServedName = "qwen3-asr";
  ttsServedName = "qwen3-tts";

  llmContext = 524288;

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
  llmAbliteratedContext = 262144;
  llmAbliteratedSessions = 1;

  nemoModelId = "nemochonk-nano-95b";
  nemoServedName = "NemoChonk-Nano-95B-A7B";
  nemoContext = 524288;
  nemoSessions = 1;
  nemoDir = "${gufoModelsDir}/${nemoModelId}";
  nemoQ8Dir = "${gufoModelsDir}/nemochonk-nano-95b-q8";
  nemoSrcName = "NemoChonk-Nano-95B-A7B-Preview-MXFP4-MTP.gguf";
  nemoQ8Name = "NemoChonk-Nano-95B-A7B-Preview-MXFP4-Q8_0-MTP.gguf";
  nemoMmprojName = "mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf";
  nemoSrcSha = "a033d2ac3eb7b4a82fd0a6ebc9f93af69e94db5f82da407a18b051b92af5b97b";
  nemoQ8Sha = "82a31db2fbbd435ba9dcf74ba75975c3dc2a5f202cbb6d9f6b7941defba185b3";
  nemoMmprojSha = "ebee84979a8702cc1ae89ec99b68bd1e21ae43a39217625f34205e643f7a2872";

  qwen3TtsRepo = "Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice";
  qwen3TtsRev = "0c0e3051f131929182e2c023b9537f8b1c68adfe";

  qwen3TtsFetch =
    path: sha256:
    pkgs.fetchurl {
      url = "https://huggingface.co/${qwen3TtsRepo}/resolve/${qwen3TtsRev}/${path}";
      inherit sha256;
      name = lib.last (lib.splitString "/" path);
    };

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

  nemochonkQuantize = pkgs.stdenv.mkDerivation {
    pname = "nemochonk-quantize-q8_0";
    version = "0.3.0";
    src = nemochonk;
    nativeBuildInputs = [
      pkgs.cmake
      pkgs.ninja
    ];
    preConfigure = ''
      cd tools
    '';
    cmakeBuildFlags = [
      "--target"
      "nemochonk-quantize-q8_0"
    ];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin"
      if [[ -x nemochonk-quantize-q8_0 ]]; then
        bin=nemochonk-quantize-q8_0
      elif [[ -x "$cmakeBuildDir/nemochonk-quantize-q8_0" ]]; then
        bin="$cmakeBuildDir/nemochonk-quantize-q8_0"
      else
        echo "nemochonk-quantize-q8_0 was not produced" >&2
        find . -name nemochonk-quantize-q8_0 -type f >&2 || true
        exit 1
      fi
      install -m755 "$bin" "$out/bin/nemochonk-quantize-q8_0"
      runHook postInstall
    '';
  };

  gpuPages = 105 * 1024 * 1024 * 1024 / 4096;

  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";

  largeUploadProxy =
    port:
    longLivedProxy port
    // {
      extraConfig = ''
        client_max_body_size 1024m;
      '';
    };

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

  nemochonkPrepare = pkgs.writeShellScript "gufo-nemochonk-prepare" ''
    set -euo pipefail
    PATH=${pkgs.coreutils}/bin:$PATH

    verify() {
      local sha="$1" file="$2"
      echo "$sha  $file" | sha256sum -c --status
    }

    ${gufoBin} model install ${nemoModelId}

    src="${nemoDir}/${nemoSrcName}"
    mmproj="${nemoDir}/${nemoMmprojName}"
    final="${nemoQ8Dir}/${nemoQ8Name}"
    partial="$final.partial"

    if ! verify "${nemoSrcSha}" "$src"; then
      echo "sha256 mismatch: ${nemoSrcName}" >&2
      exit 1
    fi
    if ! verify "${nemoMmprojSha}" "$mmproj"; then
      echo "sha256 mismatch: ${nemoMmprojName}" >&2
      exit 1
    fi
    if [[ -f "$final" ]] && verify "${nemoQ8Sha}" "$final"; then
      rm -f "$partial"
      exit 0
    fi
    rm -f "$final" "$partial"
    mkdir -p "${nemoQ8Dir}"
    ${nemochonkQuantize}/bin/nemochonk-quantize-q8_0 "$src" "$partial" --threads 32
    if ! verify "${nemoQ8Sha}" "$partial"; then
      rm -f "$partial"
      echo "sha256 mismatch: ${nemoQ8Name}" >&2
      exit 1
    fi
    mv -f "$partial" "$final"
  '';

  gufoSwapCmd =
    {
      model,
      servedName,
      sessions,
      context,
      mmproj ? null,
      kvType ? null,
    }:
    lib.concatStringsSep " " (
      [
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
      ]
      ++ lib.optionals (mmproj != null) [
        "--mmproj"
        mmproj
      ]
      ++ lib.optionals (kvType != null) [
        "--kv-type"
        kvType
      ]
    );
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
      inherit after wants;
      wantedBy = [ "multi-user.target" ];
      environment = {
        HOME = gufoStateDir;
        GUFO_MODELS_DIR = gufoModelsDir;
      };
      serviceConfig = {
        User = gufoUser;
        Group = gufoGroup;
        SupplementaryGroups = [
          "render"
          "video"
        ];
        Restart = "on-failure";
        RestartSec = 15;
        TimeoutStartSec = "infinity";
        LimitMEMLOCK = "infinity";
        MemoryDenyWriteExecute = false;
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
      _module.args.aiStack = {
        llmPort = llmPort;
        embeddingPort = embeddingPort;
        asrPort = asrPort;
        ttsPort = ttsPort;
        searxPort = searxPort;
        llmModel = llmServedName;
        llmContext = llmContext;
      };

      boot.kernelParams = [
        "ttm.pages_limit=${toString gpuPages}"
        "ttm.page_pool_size=${toString gpuPages}"
      ];

      hardware.graphics.enable = true;

      nix.settings = {
        extra-substituters = [ "https://gufo.cachix.org" ];
        extra-trusted-public-keys = [
          "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE="
        ];
      };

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
        "d ${nemoQ8Dir} 0750 ${gufoUser} ${gufoGroup} -"
      ];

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
          ExecStart = lib.escapeShellArgs [ abliteratedFetch ];
        };
      };

      systemd.services.gufo-nemochonk-models = {
        description = "Install NemoChonk weights and derive the Q8_0 GGUF";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        before = [ "llama-swap.service" ];
        environment = {
          HOME = gufoStateDir;
          GUFO_MODELS_DIR = gufoModelsDir;
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          TimeoutStartSec = "infinity";
          ExecStart = lib.escapeShellArgs [ nemochonkPrepare ];
        };
      };

      services.llama-swap = {
        enable = true;
        listenAddress = "0.0.0.0";
        port = llmPort;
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
            ${nemoServedName} = {
              cmd = gufoSwapCmd {
                model = "${nemoQ8Dir}/${nemoQ8Name}";
                servedName = nemoServedName;
                sessions = nemoSessions;
                context = nemoContext;
                mmproj = "${nemoDir}/${nemoMmprojName}";
                kvType = "q8_0";
              };
              checkEndpoint = "/ready";
            };
          };
        };
      };

      systemd.services.llama-swap = {
        after = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
          "gufo-nemochonk-models.service"
        ];
        wants = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
          "gufo-nemochonk-models.service"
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

      systemd.services.gufo-embedding = gufoService {
        port = embeddingPort;
        modality = "embedding";
        model = embeddingModel;
        servedModelName = embeddingServedName;
        host = "0.0.0.0";
      };

      systemd.services.gufo-rerank = gufoService {
        port = rerankPort;
        modality = "rerank";
        model = rerankModel;
        servedModelName = rerankServedName;
        host = "0.0.0.0";
      };

      systemd.services.gufo-asr = gufoService {
        port = asrPort;
        modality = "asr";
        model = asrModel;
        servedModelName = asrServedName;
        host = "0.0.0.0";
      };

      systemd.services.gufo-tts = gufoService {
        port = ttsPort;
        modality = "tts";
        model = qwen3TtsCustomVoice;
        servedModelName = ttsServedName;
        host = "0.0.0.0";
      };

      networking.firewall.extraCommands = lib.concatStringsSep "\n" (
        lib.flatten (
          map
            (port: [
              "iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport ${toString port} -j nixos-fw-accept"
              "iptables -A nixos-fw -i tailscale0 -p tcp --dport ${toString port} -j nixos-fw-accept"
            ])
            [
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
          SCARF_NO_ANALYTICS = "True";
          DO_NOT_TRACK = "True";
          ANONYMIZED_TELEMETRY = "False";
          WEBUI_URL = "https://openwebui.${baseDomain}";
          WEBUI_AUTH_COOKIE_SECURE = "True";
          WEBUI_SESSION_COOKIE_SECURE = "True";
          ENABLE_OLLAMA_API = "False";
          ENABLE_OPENAI_API = "True";
          OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llmPort}/v1";
          OPENAI_API_KEY = "local";
          ENABLE_PERSISTENT_CONFIG = "False";
          DEFAULT_MODELS = llmServedName;
          TASK_MODEL = llmServedName;
          RAG_EMBEDDING_ENGINE = "openai";
          RAG_EMBEDDING_MODEL = embeddingServedName;
          RAG_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString embeddingPort}/v1";
          RAG_OPENAI_API_KEY = "local";
          RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
          AUDIO_STT_ENGINE = "openai";
          AUDIO_STT_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString asrPort}/v1";
          AUDIO_STT_OPENAI_API_KEY = "local";
          AUDIO_STT_MODEL = asrServedName;
          AUDIO_TTS_ENGINE = "openai";
          AUDIO_TTS_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString ttsPort}/v1";
          AUDIO_TTS_OPENAI_API_KEY = "local";
          AUDIO_TTS_MODEL = ttsServedName;
          AUDIO_TTS_VOICE = "ryan";
          AUDIO_TTS_OPENAI_PARAMS = builtins.toJSON {
            response_format = "wav";
            voice = "ryan";
          };
          ENABLE_WEB_SEARCH = "True";
          WEB_SEARCH_ENGINE = "searxng";
          SEARXNG_QUERY_URL = "http://127.0.0.1:${toString searxPort}/search?q=<query>";
          DEFAULT_MODEL_METADATA = builtins.toJSON {
            defaultFeatureIds = [ "web_search" ];
          };
        };
      };

      services.searx = {
        enable = true;
        package = pkgs.searxng;
        openFirewall = false;
        environmentFile = config.sops.templates."searxng.env".path;
        settings = {
          server = {
            bind_address = "0.0.0.0";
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
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        "gufo.${baseDomain}" = largeUploadProxy llmPort;
        "openwebui.${baseDomain}" = lib.recursiveUpdate (largeUploadProxy openWebuiPort) {
          locations."/ws/socket.io" = longLivedProxyLocation openWebuiPort;
        };
        ${searxHost} = longLivedProxy searxPort;
      };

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
      systemd.services.gufo-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
      systemd.services.gufo-abliterated-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
      systemd.services.gufo-nemochonk-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
    })
  ];
}
