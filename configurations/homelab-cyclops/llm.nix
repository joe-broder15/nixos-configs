# Cyclops-only llama.cpp and Open WebUI. Not imported by the Proxmox homelab:
# that host shares common/server.nix, common/proxy.nix, and common/homer.nix,
# so the vhosts and dashboard links live here rather than in those files.
{
  lib,
  pkgs,
  baseDomain,
  ...
}:

let
  llamaPort = 8080;
  openWebuiPort = 8083;

  # 96 GiB in 4 KiB pages. Caps how much system RAM the iGPU may map, so the
  # CPU keeps the other 32 GiB of this 128 GiB box. Leave the BIOS UMA
  # framebuffer at its minimum (512 MB): a 96 GB BIOS carveout plus this cap
  # would hide RAM from the CPU even while the model is unloaded.
  # ttm, not amdttm: nixos-unstable's 6.18 kernel uses in-tree amdgpu.
  # amdttm is the Instinct DKMS module and is ignored on Strix Halo.
  gpuPages = 96 * 1024 * 1024 * 1024 / 4096;

  # dashboard-icons has open-webui; it has no llama.cpp logo.
  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";

  # nixpkgs llama-cpp 1.1.0 (build 12359) ships without embedded UI assets, so
  # GET / is llama-server's JSON 404. Serve the matching prebuilt Llama Chat.
  # Bump the tag if a flake update changes LLAMA_BUILD_NUMBER in the package.
  llamaUi = pkgs.fetchzip {
    url = "https://huggingface.co/buckets/ggml-org/llama-ui/resolve/b12359/dist.tar.gz";
    hash = "sha256-Zs9zXIYP2/r4vJQWoKokbRsLj3FfOKmdPn4LK8/Qaes=";
    stripRoot = false;
  };

  # Same TLS shape as common/proxy.nix's localProxy, plus a long read timeout
  # so a generation is not cut off. Both backends stay on localhost.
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

  # Unstable dropped services.llama-cpp.modelsPreset. The wiki's server setup
  # is now an INI file at settings.models-preset, which starts llama-server in
  # router mode. load-on-startup pulls the shards into /var/cache/llama-cpp
  # (about 84 GiB) without blocking the router from listening.
  modelsPreset = (pkgs.formats.ini { }).generate "llama-cpp-models-preset.ini" {
    "Qwen3.8-Flash-Next" = {
      hf-repo = "boxrunner/Qwen3.8-Flash-Next-IQ3_S-GGUF";
      # First shard. llama-server fetches the sibling shard itself.
      hf-file = "Qwen3.8-Flash-Next-IQ3_S-00001-of-00002.gguf";
      alias = "Qwen3.8-Flash-Next";
      load-on-startup = true;
      # The repo also ships an mmproj. Skip it: this host is text-only, and
      # -hf would otherwise download the projector.
      no-mmproj = true;
      # Thinking-mode sampling from the Qwen3.8-Flash-Next card. min-p must be
      # set: llama-server's default is 0.05.
      temp = "1.0";
      top-p = "0.95";
      top-k = 20;
      min-p = "0.0";
      presence-penalty = "0.0";
      repeat-penalty = "1.0";
      # Pinned so --fit cannot grow toward the model's 256k context and crowd
      # the 96 GiB GPU cap. The weights are about 84 GiB.
      ctx-size = 16384;
      n-gpu-layers = 99;
      fit = "on";
      fit-target = 4096;
      flash-attn = "on";
      jinja = true;
    };
  };
in
{
  boot.kernelParams = [
    "ttm.pages_limit=${toString gpuPages}"
    "ttm.page_pool_size=${toString gpuPages}"
  ];

  # RADV for llama-cpp-vulkan. No ROCm: on this chip Vulkan is the backend
  # that runs Qwen3.8-Flash-Next without pulling the n-gram table into a
  # small GPU window.
  hardware.graphics.enable = true;

  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp-vulkan;
    openFirewall = false;
    settings = {
      host = "127.0.0.1";
      port = llamaPort;
      models-max = 1;
      models-preset = modelsPreset;
      path = llamaUi;
    };
  };

  systemd.services.llama-cpp = {
    # The first start downloads the shards. network.target can be reached
    # before NetworkManager has an address.
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = {
      # Wiki workaround for the Mesa shader cache under DynamicUser.
      XDG_CACHE_HOME = "/var/cache/llama-cpp";
      MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
    };
    serviceConfig = {
      SupplementaryGroups = [
        "render"
        "video"
      ];
      # The module denies W^X and remaps users. RADV needs both to compile
      # shaders and open /dev/dri.
      MemoryDenyWriteExecute = lib.mkForce false;
      PrivateUsers = lib.mkForce false;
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
      # Nix stays the source of truth. These are ConfigVars, so a saved
      # database row would otherwise ignore later changes to this file.
      # Admin-UI edits, including turning signup off, do not survive a restart.
      ENABLE_PERSISTENT_CONFIG = "False";
      # Dropped if /v1/models reports a different id. The preset section name
      # and the HF repo are the two ids llama-server may advertise.
      DEFAULT_MODELS = "Qwen3.8-Flash-Next,boxrunner/Qwen3.8-Flash-Next-IQ3_S-GGUF";
    };
  };

  systemd.services.open-webui.after = [ "llama-cpp.service" ];

  services.nginx.virtualHosts = {
    "llama.${baseDomain}" = localProxy llamaPort;
    "openwebui.${baseDomain}" = localProxy openWebuiPort;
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
      ];
    }
  ];
}
