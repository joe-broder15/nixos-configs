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
  modelContext = 524288;
  modelId = "Qwen4-35B-A3B";
  abliteratedModelId = "qwen4-35b-a3b-abliterated-q4";
  abliteratedContext = 262144;
  system = pkgs.stdenv.hostPlatform.system;

  opencodeConfig = pkgs.writeText "openchamber-opencode.json" (
    builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      model = "gufo/${modelId}";
      providers.gufo = {
        name = "gufo";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://127.0.0.1:8080/v1";
        models.${modelId} = {
          name = modelId;
          limit.context = modelContext;
        };
        models.${abliteratedModelId} = {
          name = abliteratedModelId;
          limit.context = abliteratedContext;
        };
      };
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
  imports = [
    openchamber.nixosModules.openchamber
    (import ../common/github-cli.nix { user = "openchamber"; })
  ];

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

  environment.systemPackages = [ pkgs.gh ];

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
      "llama-swap.service"
      "searx.service"
    ];
    wants = [ "network-online.target" ];
    environment = {
      XDG_CONFIG_HOME = "${stateDir}/.config";
      XDG_DATA_HOME = "${stateDir}/.local/share";
      XDG_STATE_HOME = "${stateDir}/.local/state";
      OPENCHAMBER_DATA_DIR = "${stateDir}/.config/openchamber";
      OPENCODE_CONFIG = "${opencodeConfig}";
      DO_NOT_TRACK = "1";
      SEARXNG_URL = "http://127.0.0.1:8888";
      SHELL = "${pkgs.bashInteractive}/bin/bash";
      GIT_AUTHOR_NAME = "joe-broder15";
      GIT_AUTHOR_EMAIL = "20146000+joe-broder15@users.noreply.github.com";
      GIT_COMMITTER_NAME = "joe-broder15";
      GIT_COMMITTER_EMAIL = "20146000+joe-broder15@users.noreply.github.com";
    };
    serviceConfig = hardenedService // {
      WorkingDirectory = "${stateDir}/workspaces";
    };
  };

  services.nginx.virtualHosts."openchamber.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      client_max_body_size 1024m;
    '';
  };
}
