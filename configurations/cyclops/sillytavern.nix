{
  config,
  pkgs,
  baseDomain,
  longLivedProxy,
  ...
}:
let
  sillytavernPort = 8000;

  configFile = "${pkgs.sillytavern}/lib/node_modules/sillytavern/default/config.yaml";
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

  services.nginx.virtualHosts."sillytavern.${baseDomain}" = longLivedProxy sillytavernPort // {
    extraConfig = ''
      # Character cards, lorebooks, backgrounds and avatars upload through ST.
      client_max_body_size 1024m;
    '';
  };
}
