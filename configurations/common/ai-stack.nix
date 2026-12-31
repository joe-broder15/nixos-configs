{
  config,
  lib,
  pkgs,
  baseDomain,
  gufo,
  longLivedProxy,
  longLivedProxyLocation,
  ...
}:

let
  cfg = config.services.aiStack;

  gufoSystem = pkgs.stdenv.hostPlatform.system;
  gufoPkg = gufo.packages.${gufoSystem}.release;
  gufoBin = "${gufoPkg}/bin/gufo";

  gufoUser = "gufo";
  gufoGroup = "gufo";
  gufoStateDir = "/var/lib/gufo";
  gufoModelsDir = "${gufoStateDir}/models";

  llmPort = 8080;
  openWebuiPort = 8083;
  searxPort = 8888;
  searxHost = "searxng.${baseDomain}";

  gufoKeepModelIds = [
    "qwen4-35b-a3b-q4"
    "embeddinggemma-2"
    "qwen3-reranker-0.6b"
    "qwen3-asr"
    "nemochonk-nano-95b-a7b-q4"
  ];
  gufoKeepCustomDirs = [
    "qwen4-35b-a3b-abliterated"
    uncensoredDirName
    epigon.name
  ];

  llmModel = builtins.elemAt gufoKeepModelIds 0;
  embeddingModel = builtins.elemAt gufoKeepModelIds 1;
  rerankModel = builtins.elemAt gufoKeepModelIds 2;
  asrModel = builtins.elemAt gufoKeepModelIds 3;

  llmServedName = "Qwen4-35B-A3B";
  embeddingServedName = "embeddinggemma-2";
  rerankServedName = "qwen3-reranker-0.6b";
  asrServedName = "qwen3-asr";
  ttsServedName = "qwen3-tts";

  llmContext = 262144;

  abliteratedRepo = "SC117/Qwen4-35B-A3B-abliterated-UD-GGUF";
  abliteratedRev = "adc42b50ad912f36717a5c8836bd1922a18caac7";
  abliteratedDirName = builtins.head gufoKeepCustomDirs;
  abliteratedDir = "${gufoModelsDir}/${abliteratedDirName}";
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
  llmAbliteratedSessions = 2;

  nemochonkModelId = "nemochonk-nano-95b-a7b-q4";
  nemochonkServedName = "NemoChonk-Nano-95B-A7B";
  nemochonkDir = "${gufoModelsDir}/${nemochonkModelId}";
  nemochonkMtpModel = "${nemochonkDir}/mtp-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf";
  nemochonkMmproj = "${nemochonkDir}/mmproj-BF16.gguf";
  llmNemochonkContext = 262144;
  llmNemochonkSessions = 2;

  uncensoredRepo = "kicer/NemoChonk-Nano-95B-A7B-Uncensored-GGUF";
  uncensoredRev = "8b05984018c4058451ada37a25559f5e2b11d89c";
  uncensoredDirName = "nemochonk-nano-95b-a7b-uncensored";
  uncensoredDir = "${gufoModelsDir}/${uncensoredDirName}";
  uncensoredQuantDir = "${uncensoredDir}/MXFP4_MOE";
  uncensoredShard1 = "NemoChonk-Nano-95B-A7B-Uncensored-MXFP4_MOE-00001-of-00002.gguf";
  uncensoredShard2 = "NemoChonk-Nano-95B-A7B-Uncensored-MXFP4_MOE-00002-of-00002.gguf";
  uncensoredShard1Sha = "ac20673d594b3139ae133272423008e298b027753bc77cff3fdb0be362a0db9f";
  uncensoredShard1Bytes = 49524184896;
  uncensoredShard2Sha = "79c371fa0b853d3408fab815687a6bc615da4191cddc5a739574fd5d90725e66";
  uncensoredShard2Bytes = 3858659584;
  uncensoredMtpSha = "634a6f417421b99bc16e02e1844e55b352406de3adbbd84e4df6fbb536ba69ce";
  uncensoredMmprojSha = "6bbdcc3e5c69bc909d19fbd9f7eaaf35096018354398ec723198d932b0b1087b";
  uncensoredServedName = "nemochonk-nano-95b-a7b-uncensored-mxfp4";

  epigon = import ./epigon {
    inherit pkgs gufoBin;
    modelsDir = gufoModelsDir;
    inherit (cfg.epigon) outputSha256;
  };

  glimmerSource = pkgs.fetchFromGitHub {
    owner = "franzmoca";
    repo = "muse-glimmer-gufo-extension";
    rev = "d13081140a96c32a291b989871da3e7aee9a6361";
    hash = "sha256-OZ0dMuFsXsKAAK7cO/2NqslbCmaWSwsKGNPTIrhnB4A=";
  };
  glimmerPkg = gufo.lib.${gufoSystem}.withExtensionModules {
    gufo = gufoPkg;
    extensions = [ glimmerSource ];
  };
  glimmerServedName = "Muse-Glimmer-1.5-30B";
  glimmerContext = 262144;
  glimmerSessions = 1;
  glimmerTargetRev = "a40eef960bfbb0afd41ced4ba1fc168f46d968bf";
  glimmerDraftRev = "1966a87abdb368b106ae19d1382667ecf6d0b928";
  glimmerDir = "${gufoStateDir}/glimmer";
  glimmerTargetDir = "${glimmerDir}/${glimmerTargetRev}";
  glimmerDraftDir = "${glimmerDir}/${glimmerDraftRev}";
  glimmerReady = "${glimmerDir}/${glimmerTargetRev}-${glimmerDraftRev}.ready";

  glimmerTargetFiles = {
    "LICENSE" = "git:d645695673349e3947e8e5ae42332d0ac3164cd7";
    "USAGE_POLICY.md" = "git:10bbe6ff834157c48f0edfefa68ce29a50a95e88";
    "chat_template.jinja" = "git:57cf3bfd886ecc129d2a8e529c76fb7c83942915";
    "config.json" = "git:761caf017c1822703fb12cd5a18948b240772804";
    "generation_config.json" = "git:6ab3d6ecf5717aa6b54ba392fdbf2b3cba78ea3f";
    "model-00001-of-00004.safetensors" = "sha256:86f1da0b23f94cb766313474d805bf10638b0e6fe5506bc3a3562404023b84c5";
    "model-00002-of-00004.safetensors" = "sha256:2c2ada974242d0d6b67197770fcbe385422a58d6cd1aaa1277f98f2827b3d926";
    "model-00003-of-00004.safetensors" = "sha256:f2e095e0014e501e72918e99f9c3dbd87198326778285f4b4df0ee9c051a0b03";
    "model-00004-of-00004.safetensors" = "sha256:6508c18bc571cbda27c20d9108741641b9ac0cf4bc180efc1cf032512650acd5";
    "model.safetensors.index.json" = "git:b9e12e1bcd4803d35a3094658d95508805c0e052";
    "packed_quant_config.json" = "git:f8146729fd6a1c01e131a9cafd2c60a9b5dfdb21";
    "processor_config.json" = "git:07d1d8f85c3e7c4539bf8b4ac2f410a68aeaf48c";
    "qat_quantization_spec.json" = "git:6b8017b56f3143d736daa96006ee776e90dca121";
    "tokenizer.json" = "sha256:c9dbee66967b58f31a7c27f723c3760da3526ccd0427578e8905b0abb0031c4d";
    "tokenizer_config.json" = "git:1423a32f774322ffa8d7158c45783a7f3c2bc66a";
  };
  glimmerDraftFiles = {
    "LICENSE" = "git:d645695673349e3947e8e5ae42332d0ac3164cd7";
    "USAGE_POLICY.md" = "git:10bbe6ff834157c48f0edfefa68ce29a50a95e88";
    "config.json" = "git:2138641eac2082a5c7c18bb4a49d4df313ef273f";
    "model.safetensors" = "sha256:65247c973f2469b9766c89d3792a57f58977aef0231b0509dab86810ba5d962e";
    "model.safetensors.index.json" = "git:1e71677bce458d3b0ada570f098f186ce81e774a";
    "packed_quant_config.json" = "git:8fdd2621c52c1477578177edc10650b0e9c94a4b";
  };

  glimmerRequiredFiles =
    map (name: "${glimmerTargetDir}/${name}") (builtins.attrNames glimmerTargetFiles)
    ++ map (name: "${glimmerDraftDir}/${name}") (builtins.attrNames glimmerDraftFiles)
    ++ [ glimmerReady ];

  glimmerFetch = pkgs.writeShellScript "gufo-glimmer-fetch" ''
    set -euo pipefail
    PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.git ]}:$PATH
    mkdir -p "${glimmerTargetDir}" "${glimmerDraftDir}"
    rm -f "${glimmerReady}"

    verify() {
      local expected="$1" file="$2"
      case "$expected" in
        sha256:*) echo "''${expected#sha256:}  $file" | sha256sum -c --status ;;
        git:*) [[ "$(git hash-object --no-filters -- "$file")" == "''${expected#git:}" ]] ;;
        *) return 1 ;;
      esac
    }

    fetch() {
      local repo="$1" rev="$2" dir="$3" name="$4" expected="$5"
      local final="$dir/$name" partial="$dir/$name.partial"
      if [[ -f "$final" ]] && verify "$expected" "$final"; then
        rm -f "$partial"
        return
      fi
      rm -f "$final"
      local url="https://huggingface.co/$repo/resolve/$rev/$name"
      local -a hdr=()
      if [[ -n "''${HF_TOKEN-}" ]]; then
        hdr=(-H "Authorization: Bearer $HF_TOKEN")
      fi
      if [[ -s "$partial" ]] && verify "$expected" "$partial"; then
        mv -f "$partial" "$final"
        return
      fi
      if [[ -s "$partial" ]]; then
        if ! curl -fL --retry 3 --retry-delay 5 -C - "''${hdr[@]}" -o "$partial" "$url"; then
          rm -f "$partial"
        fi
      fi
      if [[ ! -s "$partial" ]]; then
        curl -fL --retry 8 --retry-delay 5 --retry-all-errors "''${hdr[@]}" -o "$partial" "$url"
      fi
      if ! verify "$expected" "$partial"; then
        rm -f "$partial"
        echo "checksum mismatch: $name" >&2
        return 1
      fi
      mv -f "$partial" "$final"
    }

    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (
      name: hash: "fetch meta-models/Muse-Glimmer-1.5-30B-INT4 ${glimmerTargetRev} ${lib.escapeShellArg glimmerTargetDir} ${lib.escapeShellArg name} ${lib.escapeShellArg hash}"
    ) glimmerTargetFiles)}
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (
      name: hash: "fetch meta-models/Muse-Glimmer-1.5-30B-INT4-assistant ${glimmerDraftRev} ${lib.escapeShellArg glimmerDraftDir} ${lib.escapeShellArg name} ${lib.escapeShellArg hash}"
    ) glimmerDraftFiles)}
    touch "${glimmerReady}"
  '';

  glimmerSwap = pkgs.writeShellScript "gufo-glimmer-swap" ''
    set -eu
    for file in ${bashArgs glimmerRequiredFiles}; do
      if [[ ! -f "$file" ]]; then
        echo "Glimmer weights not ready; see gufo-glimmer-models.service" >&2
        exit 1
      fi
    done
    exec ${glimmerPkg}/bin/gufo serve --host 127.0.0.1 --port "$1" llm \
      --model "${glimmerTargetDir}" --served-model-name "${glimmerServedName}" \
      --sessions ${toString glimmerSessions} --context ${toString glimmerContext} \
      --speculative dflash2 --dflash-model "${glimmerDraftDir}" \
      --reasoning-effort xhigh
  '';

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

  uncensoredFetch = pkgs.writeShellScript "gufo-nemochonk-uncensored-fetch" ''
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

    require_sidecar() {
      local sha="$1" file="$2"
      if [[ -f "$file" ]] && verify "$sha" "$file"; then
        return 0
      fi
      echo "missing or mismatched sidecar: $file" >&2
      exit 1
    }

    require_sidecar "${uncensoredMtpSha}" "${nemochonkMtpModel}"
    require_sidecar "${uncensoredMmprojSha}" "${nemochonkMmproj}"

    base="https://huggingface.co/${uncensoredRepo}/resolve/${uncensoredRev}"
    fetch \
      "${uncensoredShard1}" \
      "${uncensoredShard1Sha}" \
      "${toString uncensoredShard1Bytes}" \
      "$base/MXFP4_MOE/${uncensoredShard1}" \
      "${uncensoredQuantDir}"
    fetch \
      "${uncensoredShard2}" \
      "${uncensoredShard2Sha}" \
      "${toString uncensoredShard2Bytes}" \
      "$base/MXFP4_MOE/${uncensoredShard2}" \
      "${uncensoredQuantDir}"
  '';

  bashArgs = values: lib.concatMapStringsSep " " lib.escapeShellArg values;

  gufoModelsPrune = pkgs.writeShellScript "gufo-models-prune" ''
    set -u
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.jq
        pkgs.findutils
      ]
    }:$PATH
    models_dir="''${GUFO_MODELS_DIR:-${gufoModelsDir}}"
    gufo_bin="''${GUFO_BIN:-${gufoBin}}"
    keep_models=(${bashArgs gufoKeepModelIds})
    keep_custom=(${bashArgs gufoKeepCustomDirs})
    reserved=(blobs downloads installed.json)

    listed() {
      local needle="$1"
      shift
      local item
      for item in "$@"; do
        if [[ "$item" == "$needle" ]]; then
          return 0
        fi
      done
      return 1
    }

    keep_entry() {
      local name="$1"
      if listed "$name" "''${reserved[@]}"; then
        return 0
      fi
      if [[ ''${#keep_models[@]} -gt 0 ]] && listed "$name" "''${keep_models[@]}"; then
        return 0
      fi
      if [[ ''${#keep_custom[@]} -gt 0 ]] && listed "$name" "''${keep_custom[@]}"; then
        return 0
      fi
      if [[ "$name" == .* ]]; then
        return 0
      fi
      return 1
    }

    drop_installed_id() {
      local id="$1"
      local json="$models_dir/installed.json"
      local tmp="$json.tmp"
      if [[ ! -f "$json" ]]; then
        return 0
      fi
      if jq --arg id "$id" '.models = [(.models // [])[] | select(.id != $id)]' "$json" >"$tmp"; then
        mv -f "$tmp" "$json"
      else
        rm -f "$tmp"
      fi
    }

    installed_ids() {
      local json="$models_dir/installed.json"
      if [[ -f "$json" ]]; then
        jq -r '.models[]?.id // empty' "$json" 2>/dev/null || true
        return 0
      fi
      if command -v "$gufo_bin" >/dev/null 2>&1 || [[ -x "$gufo_bin" ]]; then
        "$gufo_bin" model list --json 2>/dev/null | jq -r '.models[]? | select(.installed == true or .status == "installed" or .status == "update available" or .status == "installed, no loaded extension offers it") | .id' 2>/dev/null || true
      fi
    }

    remove_unlisted_id() {
      local id="$1"
      if [[ -z "$id" ]]; then
        return 0
      fi
      if listed "$id" "''${reserved[@]}"; then
        return 0
      fi
      if [[ ''${#keep_models[@]} -gt 0 ]] && listed "$id" "''${keep_models[@]}"; then
        return 0
      fi
      if ! "$gufo_bin" model remove "$id"; then
        rm -rf -- "$models_dir/$id"
        drop_installed_id "$id"
      elif [[ -f "$models_dir/installed.json" ]] && jq -e --arg id "$id" '(.models // [])[] | select(.id == $id)' "$models_dir/installed.json" >/dev/null 2>&1; then
        rm -rf -- "$models_dir/$id"
        drop_installed_id "$id"
      fi
    }

    gc_blobs() {
      local json="$models_dir/installed.json"
      local blobs="$models_dir/blobs"
      local blob name
      declare -A referenced=()
      [[ -d "$blobs" ]] || return 0
      if [[ -f "$json" ]]; then
        while IFS= read -r sha; do
          if [[ -n "$sha" ]]; then
            referenced["$sha"]=1
          fi
        done < <(jq -r '.models[]?.components[]?.files[]?.sha256 // empty' "$json" 2>/dev/null || true)
      fi
      shopt -s nullglob
      for blob in "$blobs"/*; do
        name="''${blob##*/}"
        if [[ -z "''${referenced[$name]:-}" ]]; then
          rm -rf -- "$blob"
        fi
      done
      shopt -u nullglob
    }

    run_clean() {
      local -a args=(model clean --delete)
      local id
      if [[ ''${#keep_models[@]} -gt 0 ]]; then
        for id in "''${keep_models[@]}"; do
          args+=(--keep "$id")
        done
      fi
      "$gufo_bin" "''${args[@]}"
    }

    if [[ ! -d "$models_dir" ]]; then
      mkdir -p "$models_dir" 2>/dev/null || exit 0
    fi

    mapfile -t ids < <(installed_ids)
    if [[ ''${#ids[@]} -gt 0 ]]; then
      for id in "''${ids[@]}"; do
        remove_unlisted_id "$id"
      done
    fi

    shopt -s nullglob
    for path in "$models_dir"/* "$models_dir"/.[!.]* "$models_dir"/..?*; do
      if [[ ! -e "$path" && ! -L "$path" ]]; then
        continue
      fi
      name="''${path##*/}"
      if keep_entry "$name"; then
        continue
      fi
      rm -rf -- "$path"
    done
    shopt -u nullglob

    if [[ -f "$models_dir/installed.json" ]]; then
      mapfile -t ids < <(installed_ids)
      if [[ ''${#ids[@]} -gt 0 ]]; then
        for id in "''${ids[@]}"; do
          if [[ -n "$id" ]] && ! listed "$id" "''${reserved[@]}" && { [[ ''${#keep_models[@]} -eq 0 ]] || ! listed "$id" "''${keep_models[@]}"; }; then
            rm -rf -- "$models_dir/$id"
            drop_installed_id "$id"
          fi
        done
      fi
    fi

    if ! run_clean; then
      if [[ -f "$models_dir/installed.json" ]]; then
        mapfile -t ids < <(installed_ids)
        if [[ ''${#ids[@]} -gt 0 ]]; then
          for id in "''${ids[@]}"; do
            if [[ -n "$id" ]] && ! listed "$id" "''${reserved[@]}" && { [[ ''${#keep_models[@]} -eq 0 ]] || ! listed "$id" "''${keep_models[@]}"; }; then
              rm -rf -- "$models_dir/$id"
              drop_installed_id "$id"
            fi
          done
        fi
      fi
      if ! "$gufo_bin" model clean --delete; then
        gc_blobs
      fi
    fi

    exit 0
  '';

  gufoSwapCmd =
    {
      model,
      servedName,
      sessions,
      context,
      mtpModel ? null,
      mmproj ? null,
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
      ]
      ++ lib.optionals (mtpModel != null) [
        "--mtp-model"
        mtpModel
      ]
      ++ lib.optionals (mmproj != null) [
        "--mmproj"
        mmproj
      ]
      ++ [
        "--sessions"
        (toString sessions)
        "--context"
        (toString context)
        "--reasoning-effort"
        "xhigh"
      ]
    );
  gufoAuxCmd =
    {
      modality,
      model,
      servedName,
    }:
    lib.concatStringsSep " " [
      gufoBin
      "serve"
      "--host"
      "127.0.0.1"
      "--port"
      "\${PORT}"
      modality
      "--model"
      model
      "--served-model-name"
      servedName
    ];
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

  options.services.aiStack.glimmer.enable = lib.mkEnableOption "Muse Glimmer 1.5 on llama-swap";

  options.services.aiStack.epigon = {
    enable = lib.mkEnableOption "the manually prepared Epigon Alpha model on llama-swap";
    outputSha256 = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[a-f0-9]{64}");
      default = null;
      description = "Expected SHA-256 of the converted model, once validated on Cyclops.";
    };
  };

  config = lib.mkMerge [
    {
      _module.args.aiStack = {
        llmPort = llmPort;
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
        "d ${uncensoredDir} 0750 ${gufoUser} ${gufoGroup} -"
        "d ${uncensoredQuantDir} 0750 ${gufoUser} ${gufoGroup} -"
      ];

      systemd.services.gufo-models = {
        description = "Install gufo model weights";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        before = [
          "gufo-models-prune.service"
          "llama-swap.service"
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
          ${lib.concatMapStringsSep "\n" (
            id: "${gufoBin} model install ${lib.escapeShellArg id}"
          ) gufoKeepModelIds}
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
        before = [
          "gufo-models-prune.service"
          "llama-swap.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          TimeoutStartSec = "infinity";
          ExecStart = lib.escapeShellArgs [ abliteratedFetch ];
        };
      };

      systemd.services.gufo-nemochonk-uncensored-models = {
        description = "Fetch uncensored NemoChonk MXFP4 GGUF weights";
        after = [
          "network-online.target"
          "gufo-models.service"
        ];
        wants = [
          "network-online.target"
          "gufo-models.service"
        ];
        wantedBy = [ "multi-user.target" ];
        before = [
          "gufo-models-prune.service"
          "llama-swap.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          TimeoutStartSec = "infinity";
          ExecStart = lib.escapeShellArgs [ uncensoredFetch ];
        };
      };

      systemd.services.gufo-models-prune = {
        description = "Prune unused gufo model weights";
        after = [
          "gufo-models.service"
          "gufo-abliterated-models.service"
          "gufo-nemochonk-uncensored-models.service"
        ];
        wants = [ "gufo-models.service" ];
        wantedBy = [ "multi-user.target" ];
        before = [
          "llama-swap.service"
        ];
        restartTriggers = [
          (builtins.toJSON gufoKeepModelIds)
          (builtins.toJSON gufoKeepCustomDirs)
        ];
        environment = {
          HOME = gufoStateDir;
          GUFO_MODELS_DIR = gufoModelsDir;
          GUFO_BIN = gufoBin;
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = gufoUser;
          Group = gufoGroup;
          TimeoutStartSec = "infinity";
          ExecStart = lib.escapeShellArgs [ gufoModelsPrune ];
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
            ${nemochonkServedName} = {
              cmd = gufoSwapCmd {
                model = nemochonkModelId;
                servedName = nemochonkServedName;
                sessions = llmNemochonkSessions;
                context = llmNemochonkContext;
                mtpModel = nemochonkMtpModel;
                mmproj = nemochonkMmproj;
              };
              checkEndpoint = "/ready";
            };
            ${uncensoredServedName} = {
              cmd = gufoSwapCmd {
                model = "${uncensoredQuantDir}/${uncensoredShard1}";
                servedName = uncensoredServedName;
                sessions = llmNemochonkSessions;
                context = llmNemochonkContext;
                mtpModel = nemochonkMtpModel;
                mmproj = nemochonkMmproj;
              };
              checkEndpoint = "/ready";
            };
            ${embeddingServedName} = {
              cmd = gufoAuxCmd {
                modality = "embedding";
                model = embeddingModel;
                servedName = embeddingServedName;
              };
              checkEndpoint = "/ready";
              ttl = 0;
            };
            ${rerankServedName} = {
              cmd = gufoAuxCmd {
                modality = "rerank";
                model = rerankModel;
                servedName = rerankServedName;
              };
              checkEndpoint = "/ready";
              ttl = 0;
            };
            ${asrServedName} = {
              cmd = gufoAuxCmd {
                modality = "asr";
                model = asrModel;
                servedName = asrServedName;
              };
              checkEndpoint = "/ready";
              ttl = 0;
            };
            ${ttsServedName} = {
              cmd = gufoAuxCmd {
                modality = "tts";
                model = "${qwen3TtsCustomVoice}";
                servedName = ttsServedName;
              };
              checkEndpoint = "/ready";
              ttl = 0;
            };
          } // lib.optionalAttrs cfg.glimmer.enable {
            ${glimmerServedName} = {
              cmd = "${glimmerSwap} \${PORT}";
              checkEndpoint = "/ready";
              capabilities.context = glimmerContext;
            };
          } // lib.optionalAttrs cfg.epigon.enable {
            ${epigon.name} = {
              cmd = "${epigon.serve} \${PORT}";
              checkEndpoint = "/ready";
              capabilities.context = epigon.context;
            };
          };
          routing = {
            router = {
              use = "group";
              settings.groups = {
                llm = {
                  swap = true;
                  exclusive = true;
                  members = [
                    llmServedName
                    abliteratedServedName
                    nemochonkServedName
                    uncensoredServedName
                  ] ++ lib.optional cfg.epigon.enable epigon.name ++ lib.optional cfg.glimmer.enable glimmerServedName;
                };
                aux = {
                  swap = false;
                  exclusive = false;
                  persistent = true;
                  members = [
                    embeddingServedName
                    rerankServedName
                    asrServedName
                    ttsServedName
                  ];
                };
              };
            };
          };
          hooks.on_startup.preload = [
            embeddingServedName
            rerankServedName
            asrServedName
            ttsServedName
          ];
        };
      };

      systemd.services.llama-swap = {
        after = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
          "gufo-nemochonk-uncensored-models.service"
          "gufo-models-prune.service"
        ];
        wants = [
          "network-online.target"
          "gufo-models.service"
          "gufo-abliterated-models.service"
          "gufo-nemochonk-uncensored-models.service"
          "gufo-models-prune.service"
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

      networking.firewall.extraCommands = lib.concatStringsSep "\n" [
        "iptables -A nixos-fw -p tcp -s 192.168.1.0/24 ! -i wg0 --dport ${toString llmPort} -j nixos-fw-accept"
        "iptables -A nixos-fw -i tailscale0 -p tcp --dport ${toString llmPort} -j nixos-fw-accept"
      ];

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
          DEFAULT_MODEL_PARAMS = builtins.toJSON { reasoning_effort = "xhigh"; };
          TASK_MODEL = llmServedName;
          RAG_EMBEDDING_ENGINE = "openai";
          RAG_EMBEDDING_MODEL = embeddingServedName;
          RAG_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llmPort}/v1";
          RAG_OPENAI_API_KEY = "local";
          RAG_EMBEDDING_MODEL_AUTO_UPDATE = "False";
          AUDIO_STT_ENGINE = "openai";
          AUDIO_STT_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llmPort}/v1";
          AUDIO_STT_OPENAI_API_KEY = "local";
          AUDIO_STT_MODEL = asrServedName;
          AUDIO_TTS_ENGINE = "openai";
          AUDIO_TTS_OPENAI_API_BASE_URL = "http://127.0.0.1:${toString llmPort}/v1";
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
          "searx.service"
        ];
        path = [ pkgs.ffmpeg-headless ];
      };

      services.nginx.virtualHosts = {
        "llama-swap.${baseDomain}" = largeUploadProxy llmPort;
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
              name = "llama swap";
              logo = "https://raw.githubusercontent.com/mostlygeek/llama-swap/main/ui/public/web-app-manifest-512x512.png";
              url = "https://llama-swap.${baseDomain}";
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
              logo = "https://raw.githubusercontent.com/SillyTavern/SillyTavern/release/public/img/apple-icon-512x512.png";
              url = "https://sillytavern.${baseDomain}";
            }
            {
              name = "Hermes";
              logo = "https://cdn.jsdelivr.net/gh/NousResearch/hermes-agent@v1.0.8/apps/desktop/assets/icon.png";
              url = "https://hermes.${baseDomain}";
            }
          ];
        }
      ];
    }
    (lib.mkIf cfg.glimmer.enable {
      systemd.timers.gufo-glimmer-models = {
        description = "Fetch Muse Glimmer weights in the background";
        wantedBy = [ "timers.target" ];
        unitConfig.ConditionPathExists = map (path: "|!${path}") glimmerRequiredFiles;
        timerConfig = {
          OnActiveSec = "15s";
          Unit = "gufo-glimmer-models.service";
        };
      };

      systemd.services.gufo-glimmer-models = {
        description = "Download and verify Muse Glimmer INT4 and DFlash2 weights";
        after = [ "network-online.target" "systemd-tmpfiles-setup.service" ];
        wants = [ "network-online.target" ];
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          User = gufoUser;
          Group = gufoGroup;
          UMask = "0027";
          TimeoutStartSec = "infinity";
          ExecStart = toString glimmerFetch;
        };
      };
    })

    (lib.mkIf cfg.epigon.enable {
      systemd.timers.gufo-epigon-model = {
        description = "Prepare Epigon Alpha in the background when weights are missing";
        wantedBy = [ "timers.target" ];
        unitConfig.ConditionPathExists = [
          "|!${epigon.release}/model.gguf"
          "|!${epigon.release}/model.sha256"
        ];
        timerConfig = {
          OnActiveSec = "15s";
          Unit = "gufo-epigon-model.service";
        };
      };

      systemd.services.gufo-epigon-model = {
        description = "Download and convert Epigon Alpha for Gufo";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          User = gufoUser;
          Group = gufoGroup;
          UMask = "0027";
          TimeoutStartSec = "infinity";
          ExecStart = lib.getExe epigon.prepare;
        };
      };
    })

    (lib.mkIf (cfg.glimmer.enable && cfg.hfTokenKey != null) {
      systemd.services.gufo-glimmer-models.serviceConfig.EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
    })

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
      systemd.services.gufo-nemochonk-uncensored-models = {
        EnvironmentFile = [ config.sops.templates."huggingface.env".path ];
      };
    })
  ];
}
