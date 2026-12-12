{
  config,
  pkgs,
  baseDomain,
  ...
}:
let
  sillytavernPort = 8000;

  configFile = "${pkgs.sillytavern}/lib/node_modules/sillytavern/default/config.yaml";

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
    listenAddressIPv4 = "127.0.0.1";
    configFile = configFile;
  };

  sops.secrets."sillytavern/basic_auth_password" = { };
  sops.templates."sillytavern.env" = {
    restartUnits = [ "sillytavern.service" ];
    content = ''
      SILLYTAVERN_BASICAUTHUSER_PASSWORD=${config.sops.placeholder."sillytavern/basic_auth_password"}
    '';
  };

  systemd.services.sillytavern = {
    environment = {
      SILLYTAVERN_LISTEN = "true";
      SILLYTAVERN_WHITELISTMODE = "false";
      SILLYTAVERN_BASICAUTHMODE = "true";
      SILLYTAVERN_BASICAUTHUSER_USERNAME = "user";
      SILLYTAVERN_BROWSERLAUNCH_ENABLED = "false";
    };
    serviceConfig.EnvironmentFile = [ config.sops.templates."sillytavern.env".path ];
  };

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
