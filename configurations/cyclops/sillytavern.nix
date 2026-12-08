# SillyTavern on cyclops: the chat/roleplay frontend, in front of nginx the
# same way Open WebUI, ComfyUI and OpenChamber are, talking to the gufo LLM
# (configurations/common/ai-stack.nix) over its OpenAI-compatible API.
#
# nixpkgs ships both the package and the services.sillytavern module; the
# module is in nixos/modules/module-list.nix, so every nixosSystem (cyclops
# included) already knows the option and no import is needed here.
#
# Three things the stock module gets wrong or leaves to the operator are handled
# below. Each was verified against the packaged 1.19.1 server, not assumed.
#
# 1. config.yaml. The module symlinks /var/lib/SillyTavern/config.yaml at
#    ${cfg.package}/lib/node_modules/sillytavern/config.yaml, but that file is
#    gitignored upstream and is not in the package: only default/config.yaml
#    ships. The symlink would dangle, ST (global mode — the bin is
#    server-global.js, so configPath is $XDG_DATA_HOME/SillyTavern/config.yaml,
#    and the module sets XDG_DATA_HOME=%S=/var/lib) would fail to create it on
#    the read-only store and exit with "No config file found". So configFile
#    points at the shipped default instead.
#
# 2. Boolean flags. The module renders booleans with Nix toString, so
#    listen=true becomes --listen=1 and whitelist=false becomes --whitelist=
#    (empty). ST's yargs does not read those as booleans: --listen=1 leaves
#    listen falsy, so the basic-auth middleware (gated on listen &&
#    basicAuthMode) never registers. The module's listen and whitelist options
#    are therefore left unset, and listen/whitelistMode are driven through
#    SILLYTAVERN_LISTEN / SILLYTAVERN_WHITELISTMODE on the unit below, which
#    ST's getConfigValue reads ahead of config.yaml. port and
#    listenAddressIPv4 are numbers/strings and survive toString, so they stay on
#    the module.
#
# 3. Login. ST has no accounts by default; its only built-in gate is optional
#    basic auth, and this vhost is public. Basic auth is switched on through the
#    environment (SILLYTAVERN_BASICAUTH* below) rather than a config.yaml we
#    would have to own: the password comes from sops via an EnvironmentFile and
#    never enters the Nix store, and the env value wins over the "password"
#    placeholder in the shipped default.
#
# ST reaches gufo from its own server process, not the browser: the Chat
# Completion "Custom" (OpenAI-compatible) source dials custom_url verbatim and
# appends /chat/completions and /models, so the operator enters
# http://127.0.0.1:8080/v1 with model Qwen4-35B-A3B. gufo is never exposed for
# ST's sake and there is no CORS involved.
{
  config,
  pkgs,
  baseDomain,
  ...
}:
let
  sillytavernPort = 8000;

  # The upstream default config the package does ship. See note 1 above.
  configFile = "${pkgs.sillytavern}/lib/node_modules/sillytavern/default/config.yaml";

  # Same shape as openchamber.nix and ai-stack.nix: websockets on, buffering
  # off and hour-long timeouts so a streamed generation is not cut at the
  # http-level 60s.
  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString sillytavernPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };
in
{
  services.sillytavern = {
    enable = true;
    port = sillytavernPort;
    # With listen on (env var below) the bind uses this address, keeping ST on
    # loopback so only nginx — and ST's own gufo calls — reach it. listen and
    # whitelist are deliberately NOT set here: see note 2 above.
    listenAddressIPv4 = "127.0.0.1";
    configFile = configFile;
  };

  # The basic-auth password, from sops, rendered into an EnvironmentFile so it
  # never enters the Nix store. Add this key to secrets/common.yaml before the
  # first rebuild (sops secrets/common.yaml):
  #
  #   sillytavern/basic_auth_password: <the login password>
  #
  # The username is not a secret and is set on the unit below.
  sops.secrets."sillytavern/basic_auth_password" = { };
  sops.templates."sillytavern.env" = {
    restartUnits = [ "sillytavern.service" ];
    content = ''
      SILLYTAVERN_BASICAUTHUSER_PASSWORD=${config.sops.placeholder."sillytavern/basic_auth_password"}
    '';
  };

  systemd.services.sillytavern = {
    environment = {
      # keyToEnv() maps these config keys to SILLYTAVERN_* names and
      # getConfigValue() reads the environment before config.yaml, so everything
      # ST needs to differ lives here rather than in a config.yaml we would own.
      #
      # LISTEN turns the bind on and is the other half of basic auth's gate.
      # WHITELISTMODE off is required behind nginx: nginx sets X-Real-IP /
      # X-Forwarded-For, and ST's default whitelistMode (with
      # enableForwardedWhitelist) also checks that forwarded real-client IP,
      # which is never in the loopback-only whitelist, so every proxied request
      # would 403. The firewall (8000 is not in allowedTCPPorts) plus the
      # loopback bind are the network boundary; basic auth is the application
      # boundary.
      #
      # BASICAUTHMODE turns the login on; the username matches the shipped
      # default but is set explicitly so it does not depend on that, and the
      # password comes from the EnvironmentFile below.
      SILLYTAVERN_LISTEN = "true";
      SILLYTAVERN_WHITELISTMODE = "false";
      SILLYTAVERN_BASICAUTHMODE = "true";
      SILLYTAVERN_BASICAUTHUSER_USERNAME = "user";
      # Headless service: never try to open a browser on start.
      SILLYTAVERN_BROWSERLAUNCH_ENABLED = "false";
    };
    serviceConfig.EnvironmentFile = [ config.sops.templates."sillytavern.env".path ];
  };

  # 8000 is not in allowedTCPPorts and the module never opens it, so only nginx
  # on loopback reaches ST. The wildcard cert covers this name.
  services.nginx.virtualHosts."sillytavern.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      # Character cards, lorebooks, backgrounds and avatars upload through ST.
      client_max_body_size 1024m;
    '';
  };
}
