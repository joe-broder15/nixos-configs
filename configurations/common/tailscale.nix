{
  config,
  lib,
  ...
}:
let
  cfg = config.services.tailscaleRoutes;
in
{
  options.services.tailscaleRoutes.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    example = true;
    description = ''
      Advertise 192.168.1.184/32 as a Tailscale subnet route and enable
      server routing features. Enable only on the host that owns that address.
    '';
  };

  config = {
    sops.secrets."tailscale/auth_key" = { };

    services.tailscale = {
      enable = true;
      authKeyFile = config.sops.secrets."tailscale/auth_key".path;
      useRoutingFeatures = lib.mkIf cfg.enable "server";
      extraSetFlags = lib.mkIf cfg.enable [ "--advertise-routes=192.168.1.184/32" ];
    };
  };
}
