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
  qwenTtsRev = "f8f029fab458f7ef09142edd23a6c678856b4850";
  qwenTtsSrc = pkgs.fetchFromGitHub {
    owner = "flybirdxx";
    repo = "ComfyUI-Qwen-TTS";
    rev = qwenTtsRev;
    hash = "sha256-/OrXZqzB6xA4lQuSsKnEVPEEHsj4LeF+bM3agmiSAag=";
  };
  qwenTts = pkgs.runCommand "comfyui-qwen-tts-${builtins.substring 0 12 qwenTtsRev}" { } ''
    cp -R ${qwenTtsSrc} "$out"
    chmod -R u+w "$out"
    substituteInPlace "$out/nodes.py" \
      --replace-fail 'if device == "cuda" and torch.cuda.get_device_capability()[0] < 8:' \
      'if device == "cuda" and getattr(torch.version, "hip", None) is None and torch.cuda.get_device_capability()[0] < 8:' \
      --replace-fail '"attention": (ATTENTION_OPTIONS, {"default": "auto", "tooltip": "Attention implementation"}),' \
      '"attention": (ATTENTION_OPTIONS, {"default": "sdpa", "tooltip": "Attention implementation. sdpa on ROCm."}),'
  '';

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

  pySox = rocmPkgs.python3.pkgs.buildPythonPackage (finalAttrs: {
    pname = "sox";
    version = "1.5.0";
    pyproject = true;
    src = rocmPkgs.fetchPypi {
      inherit (finalAttrs) pname version;
      hash = "sha256-Ese+W7H1SNiR/hHoLAjPXxoddOIlKY9gCC5a6yRpraA=";
    };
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

  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString comfyPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };
in
{
  services.comfyui = {
    enable = true;
    package = rocmPkgs.comfyui;
    listen = [ "127.0.0.1" ];
    port = comfyPort;
    extraArgs = [
      "--use-pytorch-cross-attention"
      "--disable-mmap"
      "--cache-none"
      "--reserve-vram"
      "81"
      "--enable-manager"
    ];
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

  systemd.services.comfyui = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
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
      MemoryMax = "32G";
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

  services.nginx.virtualHosts."comfyui.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      client_max_body_size 8192m;
    '';
  };

  environment.systemPackages = [ rocmPkgs.rocmPackages.rocminfo ];
}
