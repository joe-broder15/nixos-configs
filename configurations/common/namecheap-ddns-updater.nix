{ domain }:
{
  config,
  pkgs,
  ports,
  ...
}:

{
  environment.systemPackages = [ pkgs.ddns-updater ];

  sops.secrets."ddns_updater_secrets/password" = { };

  sops.templates."ddns-updater-config" = {
    mode = "0444";
    content = builtins.toJSON {
      settings = [
        {
          provider = "namecheap";
          inherit domain;
          password = config.sops.placeholder."ddns_updater_secrets/password";
        }
      ];
    };
  };

  services.ddns-updater = {
    enable = true;
    environment = {
      SERVER_ENABLED = "yes";
      CONFIG_FILEPATH = config.sops.templates."ddns-updater-config".path;
      PERIOD = "1m";
      LOG_LEVEL = "debug";
      LISTENING_ADDRESS = ":${toString ports.ddns.port}";
    };
  };
}
