# OpenChamber on cyclops, in front of nginx the same way Open WebUI and ComfyUI are.
# Imported by configurations/cyclops/configuration.nix only.
#
# The package and the service module come from the official OpenChamber flake
# (github:openchamber/openchamber/v2.8.2, passed in as the openchamber
# specialArg on the cyclops host only). packages.${system}.openchamber bundles OpenCode 2.4.3 and
# starts that CLI itself. nixosModules.openchamber is the service: loopback
# bind, a dynamic or named user, and the UI password through LoadCredential.
# This host keeps the named openchamber user and /var/lib/openchamber.
#
# OpenCode 2.4.3 still reads OPENCODE_CONFIG (packages/cli/src/server-process.ts
# passes it as config.file) and still accepts providers.<id>.package,
# settings.baseURL, and models.<id>.limit.context. OpenChamber's managed
# spawn keeps that file and adds plugins through OPENCODE_CONFIG_CONTENT,
# which does not replace the provider entry. A key that OPENCODE_CONFIG_CONTENT
# sets wins over this file, so a managed plugins array it ever injects would
# shadow the static one below; the post-rebuild web search check is what
# catches that.
#
# The static config also wires up web search and the decision model.
# SearXNG is not one of OpenCode's built-in websearch providers, so
# @openchamber/opencode-search-providers is named in plugins with
# websearch.provider searxng; the plugin reads SEARXNG_URL from the
# environment for the local SearXNG (configurations/common/ai-stack.nix,
# json format on, limiter off). Clef answers the router's /v1/systemone,
# and OPENCHAMBER_JEV_URL plus OPENCHAMBER_JEV_MODEL pin it as the Jev
# (decision) endpoint; without enterprise mode classification defaults to
# off, so the custom endpoint must be picked once in Settings for Clef to
# answer. The router has no API key.
{
  config,
  pkgs,
  baseDomain,
  openchamber,
  ...
}:

let
  openchamberPort = 3000;
  stateDir = "/var/lib/openchamber";
  # Chat preset ctx-size in configurations/common/ai-stack.nix. The GGUF
  # context_length is 1048576. The running preset uses half of that.
  modelContext = 524288;
  modelId = "Qwen4-35B-A3B";
  system = pkgs.stdenv.hostPlatform.system;

  # The preset section name is the id GET /v1/models keeps. limit.context is
  # the preset ctx-size; OpenCode's default window is smaller.
  opencodeConfig = pkgs.writeText "openchamber-opencode.json" (
    builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      model = "llama-cpp/${modelId}";
      providers."llama-cpp" = {
        name = "llama.cpp";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://127.0.0.1:8080/v1";
        models.${modelId} = {
          name = modelId;
          limit.context = modelContext;
        };
      };
      # SearXNG is not one of OpenCode's built-in websearch providers; the
      # plugin registers it and reads SEARXNG_URL from the environment. It is
      # named here instead of installed from the integrations catalog, and a
      # provider set in config also skips the first-use consent prompt; the
      # permission rule keeps searches from stopping for an ask.
      plugins = [ "@openchamber/opencode-search-providers" ];
      websearch.provider = "searxng";
      permissions = [
        {
          action = "websearch";
          resource = "*";
          effect = "allow";
        }
      ];
    }
  );

  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString openchamberPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };

  # The service runs git, ssh, node, and a shell. It must reach llama.cpp
  # on 127.0.0.1:8080, so the network stays open. State is /var/lib, which
  # ProtectSystem=full still allows. /home is not the workspace.
  hardenedService = {
    NoNewPrivileges = true;
    PrivateTmp = true;
    ProtectSystem = "full";
    ProtectHome = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    RestrictRealtime = true;
  };
in
{
  imports = [ openchamber.nixosModules.openchamber ];

  # The official module runs as this user when services.openchamber.user is
  # set. It does not create the account. Home stays the state directory, so
  # HOME and the default data dir remain /var/lib/openchamber.
  users.groups.openchamber = { };
  users.users.openchamber = {
    isSystemUser = true;
    group = "openchamber";
    home = stateDir;
    createHome = true;
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir} 0750 openchamber openchamber -"
    "d ${stateDir}/.config 0750 openchamber openchamber -"
    "d ${stateDir}/.config/openchamber 0750 openchamber openchamber -"
    "d ${stateDir}/.config/opencode 0750 openchamber openchamber -"
    "d ${stateDir}/.local 0750 openchamber openchamber -"
    "d ${stateDir}/.local/share 0750 openchamber openchamber -"
    "d ${stateDir}/.local/share/opencode 0750 openchamber openchamber -"
    "d ${stateDir}/.local/state 0750 openchamber openchamber -"
    "d ${stateDir}/.local/state/opencode 0750 openchamber openchamber -"
    "d ${stateDir}/.ssh 0700 openchamber openchamber -"
    "d ${stateDir}/workspaces 0750 openchamber openchamber -"
  ];

  # 443 is open for the other vhosts. With no UI password, OpenChamber's
  # auth middleware allows every request. The password is loaded through
  # systemd credentials and never enters the Nix store.
  sops.secrets."openchamber/ui_password" = {
    restartUnits = [ "openchamber.service" ];
  };

  services.openchamber = {
    enable = true;
    package = openchamber.packages.${system}.openchamber;
    user = "openchamber";
    host = "127.0.0.1";
    port = openchamberPort;
    openFirewall = false;
    uiPasswordFile = config.sops.secrets."openchamber/ui_password".path;
  };

  systemd.services.openchamber = {
    after = [
      "network-online.target"
      "llama-cpp.service"
      "searx.service"
    ];
    wants = [ "network-online.target" ];
    environment = {
      XDG_CONFIG_HOME = "${stateDir}/.config";
      XDG_DATA_HOME = "${stateDir}/.local/share";
      XDG_STATE_HOME = "${stateDir}/.local/state";
      OPENCHAMBER_DATA_DIR = "${stateDir}/.config/openchamber";
      OPENCODE_CONFIG = "${opencodeConfig}";
      # Enterprise mode is off so the private relay is available and devices
      # can pair for "Anywhere" access. DO_NOT_TRACK keeps the update check
      # anonymous (no install id) now that enterprise mode no longer blocks it.
      DO_NOT_TRACK = "1";
      # Clef from configurations/common/ai-stack.nix answers the router's
      # /v1/systemone, the System One API OpenChamber's classification
      # requests speak. The pin still resolves outside enterprise mode, but
      # there classification is off by default: pick the custom endpoint once
      # in Settings -> Classification providers and the choice sticks. The
      # model id must be the router preset name; the jev-latest default is
      # not one here. The router has no API key, so OPENCHAMBER_JEV_API_KEY
      # stays unset.
      OPENCHAMBER_JEV_URL = "http://127.0.0.1:8080/v1/systemone";
      OPENCHAMBER_JEV_MODEL = "Clef";
      # The search plugin reads this for the SearXNG server URL. That
      # instance already allows format=json and runs without the limiter.
      SEARXNG_URL = "http://127.0.0.1:8888";
      SHELL = "${pkgs.bashInteractive}/bin/bash";
    };
    serviceConfig = hardenedService // {
      WorkingDirectory = "${stateDir}/workspaces";
    };
  };

  # 3000 is not in allowedTCPPorts. Loopback is already trusted, which is
  # how nginx reaches Open WebUI. The wildcard cert covers this name.
  services.nginx.virtualHosts."openchamber.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      client_max_body_size 1024m;
    '';
  };

  services.homer.settings.services = [
    {
      name = "OpenChamber";
      icon = "fas fa-comments";
      items = [
        {
          name = "OpenChamber";
          logo = "https://raw.githubusercontent.com/openchamber/openchamber/main/packages/web/public/pwa-512.png";
          url = "https://openchamber.${baseDomain}";
        }
      ];
    }
  ];
}
