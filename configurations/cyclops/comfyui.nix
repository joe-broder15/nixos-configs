# ComfyUI on cyclops, in front of nginx the same way Open WebUI is.
# Imported by configurations/cyclops/configuration.nix only.
#
# ComfyUI-Manager rides along: --enable-manager loads nixpkgs'
# python3Packages.comfyui-manager from the ROCm Python env, the shape the
# nixpkgs module's extraPackages example documents. --enable-manager-legacy-ui
# keeps the legacy Manager menu, because the new frontend's Manager dialog
# manages nodes only: the model registry (Model Manager) lives in the legacy
# menu and downloads models server-side into models/. The flag switches the
# frontend to that menu; the new dialog is replaced, not added to. What
# Manager installs at runtime stays out of Nix (custom nodes clone into the
# writable custom_nodes dir, models into models/); pin anything worth keeping
# the way ComfyUI-Qwen-TTS is pinned below.
#
# nixpkgs at this flake's pin already has pkgs.comfyui 0.45.4 and
# services.comfyui (nixos/modules/services/misc/comfyui.nix). That module
# binds 127.0.0.1, keeps state in /var/lib/comfyui, and passes extra Python
# packages through. A second nixpkgs evaluation turns rocmSupport on for
# this package only, and limits the ROCm build to gfx1151. The system
# nixpkgs, including llama-cpp-vulkan, stays as it is. No flake input.
#
# ROCm here is rocmPackages 7.2.4. pkgs/development/rocm-modules/clr/default.nix
# lists gfx1151 as "Strix Halo" in clr.gpuTargets. The host kernel at this
# pin is 6.18.65, which is past the 6.18.4 KFD fixes AMD documents for
# Strix Halo (ROCm 7.2 system optimization guide). HSA_OVERRIDE_GFX_VERSION
# is not set. 11.0.0 would load gfx1100 kernels. 11.5.1 was a detection
# workaround for runtimes that did not know gfx1151. This runtime does.
{
  config,
  lib,
  pkgs,
  baseDomain,
  ...
}:

let
  comfyPort = 8188;
  dataDir = "/var/lib/comfyui";
  # ComfyUI-Qwen-TTS 1.0.7. This commit is the transformers >=5.21 voice-clone
  # fix (flybirdxx/ComfyUI-Qwen-TTS PR 115). The tree already contains the v5
  # shims (pad_token_id, ROPE, causal-mask adapters) and applies
  # qwen_tts/_transformers5_fixup.py on import. nixpkgs transformers is 5.22.1,
  # which is the version ComfyUI 0.45.4 is built with (requirements: >=4.50.3).
  # pyproject.toml still says transformers<5, which is older than this code.
  qwenTtsRev = "f8f029fab458f7ef09142edd23a6c678856b4850";
  qwenTtsSrc = pkgs.fetchFromGitHub {
    owner = "flybirdxx";
    repo = "ComfyUI-Qwen-TTS";
    rev = qwenTtsRev;
    hash = "sha256-/OrXZqzB6xA4lQuSsKnEVPEEHsj4LeF+bM3agmiSAag=";
  };
  # Widget default is sdpa, and the pre-Ampere CUDA branch does not run on
  # HIP. torch.cuda.get_device_capability() is a CUDA compute capability.
  # On ROCm it is not that number, and a value under 8 forces eager.
  qwenTts = pkgs.runCommand "comfyui-qwen-tts-${builtins.substring 0 12 qwenTtsRev}" { } ''
    cp -R ${qwenTtsSrc} "$out"
    chmod -R u+w "$out"
    substituteInPlace "$out/nodes.py" \
      --replace-fail 'if device == "cuda" and torch.cuda.get_device_capability()[0] < 8:' \
      'if device == "cuda" and getattr(torch.version, "hip", None) is None and torch.cuda.get_device_capability()[0] < 8:' \
      --replace-fail '"attention": (ATTENTION_OPTIONS, {"default": "auto", "tooltip": "Attention implementation"}),' \
      '"attention": (ATTENTION_OPTIONS, {"default": "sdpa", "tooltip": "Attention implementation. sdpa on ROCm."}),'
  '';

  # Torch's ROCm arch list comes from clr.localGpuTargets. gfx1151 alone
  # makes magma 2.9.0 throw: its supported list stops at gfx1033
  # (pkgs/by-name/ma/magma/package.nix). gfx1030 is in that list, so magma
  # has a target and does not throw. Torch still compiles gfx1151. There is
  # no MFMA arch here, so torch vendors composable_kernel instead of building
  # nixpkgs' CK, which is marked broken unless a gfx9 target is present.
  rocmPkgs = import pkgs.path {
    system = pkgs.stdenv.hostPlatform.system;
    config = {
      allowUnfree = true;
      cudaSupport = false;
      rocmSupport = true;
    };
    overlays = [
      (final: prev: {
        rocmPackages = prev.rocmPackages.overrideScope (
          _final: rocmPrev: {
            clr = rocmPrev.clr.override {
              localGpuTargets = [
                "gfx1030"
                "gfx1151"
              ];
            };
          }
        );
      })
    ];
  };

  # speech_vq.py imports sox and onnxruntime at import time, and qwen_tts's
  # package init imports that module. The 25 Hz xvector session asks for
  # CPUExecutionProvider. nixpkgs has no python3Packages.sox. This is PyPI
  # sox 1.5.0, a wrapper around the sox binary.
  pySox = rocmPkgs.python3.pkgs.buildPythonPackage (finalAttrs: {
    pname = "sox";
    version = "1.5.0";
    pyproject = true;
    src = rocmPkgs.fetchPypi {
      inherit (finalAttrs) pname version;
      hash = "sha256-Ese+W7H1SNiR/hHoLAjPXxoddOIlKY9gCC5a6yRpraA=";
    };
    # The sdist has setup.py and no pyproject.toml. setuptools still builds it.
    postPatch = ''
      cat > pyproject.toml <<'EOF'
      [build-system]
      requires = ["setuptools"]
      build-backend = "setuptools.build_meta"
      EOF
    '';
    build-system = [ rocmPkgs.python3.pkgs.setuptools ];
    dependencies = with rocmPkgs.python3.pkgs; [
      numpy
      typing-extensions
    ];
    doCheck = false;
    pythonImportsCheck = [ "sox" ];
  });

  # Same shape as the Open WebUI vhost in ai-stack.nix. recommendedProxySettings
  # is already on. proxyWebsockets writes Upgrade in the location, so
  # extraConfig does not repeat proxy_set_header.
  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString comfyPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };

  # Pulls icons from an external CDN at render time — no local asset caching.
  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";
in
{
  services.comfyui = {
    enable = true;
    package = rocmPkgs.comfyui;
    listen = [ "127.0.0.1" ];
    port = comfyPort;
    # --lowvram does nothing while dynamic VRAM is on, which is the default
    # (comfy/cli_args.py enables_dynamic_vram). --reserve-vram is the knob.
    # The llama.cpp resident weights are Qwen4-35B-A3B split Q4_K_M plus its
    # Q8_0 projector, Qwen3-Embedding-4B, and Kokoro, 38061923680 bytes
    # (35.4 GiB). Qwen4's preset ctx is 524288. That q8_0 full-attention and
    # indexer cache plus the linear state is 7394951168 bytes (6.89 GiB). The
    # embedding cache is 3208642560 bytes (2.99 GiB). The fit-target keeps 4 GiB.
    # README's memory section adds the 1.83 GiB compute-graph bound and this
    # unit's 24G (24000000000 bytes): 78928661856 bytes, 73.51 GiB of the
    # 105 GiB cap, leaving 33814229664 bytes (31.49 GiB).
    # --reserve-vram 81 leaves 24 GB when the device reports about 105 GB,
    # matching MemoryMax. One Qwen3-TTS 1.7B job is about 8-12 GiB and fits.
    # Three 1.7B checkpoints together are about 16-20 GiB and still fit.
    # A 14B bf16 video checkpoint is about 28 GiB before activations and does not.
    # --disable-mmap avoids the gfx1151 mmap stall above 64 GiB.
    # --cache-none drops weights after a run so they are not held inside the
    # 24 GiB cap. --use-pytorch-cross-attention is PyTorch SDPA.
    extraArgs = [
      "--use-pytorch-cross-attention"
      "--disable-mmap"
      "--cache-none"
      "--reserve-vram"
      "81"
      # ComfyUI 0.45.4 loads the comfyui_manager Python package (extraPackages
      # below) and serves the Manager UI. The package is the intended shape:
      # Manager 4.2 disables a legacy git clone under custom_nodes itself when
      # this flag is on. Nodes installed from the UI clone into the writable
      # custom_nodes dir; their pip dependencies cannot land in the read-only
      # store env, so those belong in extraPackages.
      "--enable-manager"
      # The legacy menu carries the Model Manager, which downloads models into
      # the server's models/ dir; the new frontend dialog has no model
      # registry. Frontend picks one UI: this flag replaces the new dialog
      # with the legacy menu.
      "--enable-manager-legacy-ui"
    ];
    # comfyui-manager is nixpkgs' Python packaging of ComfyUI-Manager (4.2 at
    # this pin), with its own dependencies (GitPython, PyGithub, typer, rich,
    # toml, chardet, uv, ...) declared in the derivation.
    extraPackages =
      ps:
      with ps;
      [
        torchaudio
        librosa
        soundfile
        accelerate
        onnxruntime
        comfyui-manager
      ]
      ++ [ pySox ];
  };

  # The module copies custom_nodes only when that directory is missing, then
  # leaves it. Refresh the pinned node every start. Models, voices, and
  # uploads stay under dataDir, which is writable. The node tree is a store
  # path. PYTHONDONTWRITEBYTECODE skips __pycache__ writes there.
  systemd.services.comfyui = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # git: ComfyUI-Manager clones and updates custom nodes at runtime, and
    # its GitPython backend shells out to the git binary.
    path = [
      pkgs.sox
      pkgs.git
      rocmPkgs.rocmPackages.rocminfo
    ];
    environment = {
      PYTHONDONTWRITEBYTECODE = "1";
      PYTHONUNBUFFERED = "1";
      HOME = dataDir;
      XDG_CACHE_HOME = "${dataDir}/cache";
      HF_HOME = "${dataDir}/cache/huggingface";
      HUGGINGFACE_HUB_CACHE = "${dataDir}/cache/huggingface";
      MIOPEN_USER_DB_PATH = "${dataDir}/miopen";
      MIOPEN_CUSTOM_CACHE_DIR = "${dataDir}/miopen";
    };
    serviceConfig = {
      PrivateUsers = lib.mkForce false;
      SupplementaryGroups = [
        "render"
        "video"
      ];
      # GTT is system RAM, so the cgroup counts PyTorch's GPU allocations.
      # 24G is 24000000000 bytes, the budget README already uses. It matches
      # --reserve-vram 81 when the device reports about 105 GB.
      # A video model past this has to raise MemoryMax, lower --reserve-vram
      # by the same amount, and not run beside Qwen4-35B-A3B's 524288-token cache.
      # OOMScoreAdjust stays 500. MemorySwapMax stays 0.
      MemoryMax = "24G";
      MemorySwapMax = "0";
      OOMScoreAdjust = 500;
      LimitMEMLOCK = "infinity";
      TimeoutStartSec = "300";
    };
    preStart = ''
      mkdir -p \
        ${dataDir}/custom_nodes \
        ${dataDir}/models \
        ${dataDir}/input \
        ${dataDir}/output \
        ${dataDir}/user \
        ${dataDir}/miopen \
        ${dataDir}/cache
      node=${dataDir}/custom_nodes/ComfyUI-Qwen-TTS
      if [[ -e $node || -L $node ]]; then
        rm -rf "$node"
      fi
      ln -s ${qwenTts} "$node"
    '';
  };

  users.users.comfyui.extraGroups = [
    "render"
    "video"
  ];

  # 8188 is not in allowedTCPPorts. Loopback is already a trusted interface,
  # which is how nginx reaches Open WebUI. The wildcard cert covers this name.
  # 8192m is the upload cap. Open WebUI's vhost is 1024m. A video file is larger.
  services.nginx.virtualHosts."comfyui.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      client_max_body_size 8192m;
    '';
  };

  services.homer.settings.services = [
    {
      name = "ComfyUI";
      icon = "fas fa-diagram-project";
      items = [
        {
          name = "ComfyUI";
          logo = logo "comfyui";
          url = "https://comfyui.${baseDomain}";
        }
      ];
    }
  ];

  environment.systemPackages = [ rocmPkgs.rocmPackages.rocminfo ];
}
