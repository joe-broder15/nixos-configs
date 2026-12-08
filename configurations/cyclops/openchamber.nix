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
# The static config also wires up web search. SearXNG is not one of
# OpenCode's built-in websearch providers, so @openchamber/opencode-search-
# providers is named in plugins with websearch.provider searxng; the plugin
# reads SEARXNG_URL from the environment for the local SearXNG
# (configurations/common/ai-stack.nix, json format on, limiter off).
#
# The chat model is gufo's Qwen4-35B-A3B unit (configurations/common/
# ai-stack.nix) at http://127.0.0.1:8080/v1. gufo has no API key. The old
# Clef decision model is gone, so OPENCHAMBER_JEV_URL/OPENCHAMBER_JEV_MODEL
# are no longer set: without enterprise mode, classification defaults to off
# and there is no custom decision endpoint to pin.
#
# Opening PRs: gh is on the system PATH, authenticated as joe-broder15 by
# common/github-cli.nix (which renders the openchamber user's hosts.yml from
# the shared sops PAT), and the GIT_AUTHOR_*/GIT_COMMITTER_* env vars on the
# unit give its commits the joe-broder15 noreply identity.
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
  # The gufo LLM unit's --context in configurations/common/ai-stack.nix. The
  # GGUF context_length is 1048576; the server runs it at half of that.
  modelContext = 524288;
  modelId = "Qwen4-35B-A3B";
  # The abliterated unit (gufo-llm-abliterated, port 8084, context 262144).
  # Selectable beside the default model. Not the model OpenChamber starts on.
  abliteratedModelId = "qwen4-35b-a3b-abliterated-q4";
  abliteratedContext = 262144;
  system = pkgs.stdenv.hostPlatform.system;

  # The served model name is the id GET /v1/models keeps (gufo's
  # --served-model-name). limit.context is the gufo LLM unit's --context;
  # OpenCode's default window is smaller.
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
      };
      providers.gufo-abliterated = {
        name = "gufo abliterated";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://127.0.0.1:8084/v1";
        models.${abliteratedModelId} = {
          name = abliteratedModelId;
          limit.context = abliteratedContext;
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

  # The service runs git, gh, ssh, node, and a shell. It must reach the gufo
  # LLM on 127.0.0.1:8080 and github.com over the WAN, so the network stays
  # open. State is /var/lib, which ProtectSystem=full still allows. /home is
  # not the workspace.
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
    # Renders the openchamber user's gh login store from the shared sops PAT
    # (github_secrets/gh_token) so OpenChamber can open PRs as joe-broder15.
    (import ../common/github-cli.nix { user = "openchamber"; })
  ];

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

  # gh for the OpenChamber unit (the service PATH includes systemPackages)
  # and for manual use on this host. Auth comes from the github-cli.nix
  # import above, which renders hosts.yml for the openchamber user.
  environment.systemPackages = [ pkgs.gh ];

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
      "gufo-llm.service"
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
      # The search plugin reads this for the SearXNG server URL. That
      # instance already allows format=json and runs without the limiter.
      SEARXNG_URL = "http://127.0.0.1:8888";
      SHELL = "${pkgs.bashInteractive}/bin/bash";
      # OpenChamber commits and opens PRs as joe-broder15. The numeric-prefix
      # noreply address is the one GitHub links commits to the account; env
      # vars beat git config and inherit into every child OpenCode spawns.
      GIT_AUTHOR_NAME = "joe-broder15";
      GIT_AUTHOR_EMAIL = "20146000+joe-broder15@users.noreply.github.com";
      GIT_COMMITTER_NAME = "joe-broder15";
      GIT_COMMITTER_EMAIL = "20146000+joe-broder15@users.noreply.github.com";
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
}
