{
  config,
  lib,
  baseDomain,
  ports,
  ...
}:

let
  mkProxy = proxyPass: {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = {
      inherit proxyPass;
      proxyWebsockets = true;
    };
  };

  localProxy = port: mkProxy "http://127.0.0.1:${toString port}";

  simplePorts = {
    ${ports.plex.host} = ports.plex.port;
    ${ports.resilio.host} = ports.resilio.proxied;
    ${ports.ddns.host} = ports.ddns.port;
  };

  longLivedProxyLocation = port: {
    proxyPass = "http://127.0.0.1:${toString port}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };

  longLivedProxy = port: {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = longLivedProxyLocation port;
  };
in
{
  _module.args.longLivedProxyLocation = longLivedProxyLocation;
  _module.args.longLivedProxy = longLivedProxy;

  sops.secrets."namecheap_secrets/namecheap_api_user" = { };
  sops.secrets."namecheap_secrets/namecheap_api_key" = { };

  sops.templates."namecheap.env" = {
    owner = "acme";
    content = ''
      NAMECHEAP_API_USER=${config.sops.placeholder."namecheap_secrets/namecheap_api_user"}
      NAMECHEAP_API_KEY=${config.sops.placeholder."namecheap_secrets/namecheap_api_key"}
    '';
  };

  services.nginx.enable = true;
  services.nginx.recommendedProxySettings = true;

  security.acme = {
    acceptTerms = true;
    defaults.email = "joe.broder@proton.me";

    certs."${baseDomain}" = {
      domain = "*.${baseDomain}";
      extraDomainNames = [ baseDomain ];
      dnsProvider = "namecheap";
      environmentFile = config.sops.templates."namecheap.env".path;

      group = config.services.nginx.group;
    };
  };

  services.nginx.virtualHosts = lib.mapAttrs (_: localProxy) simplePorts // {
    ${ports.homer.host} = {
      useACMEHost = baseDomain;
      forceSSL = true;
    };

    ${ports.qbittorrent.host} = lib.recursiveUpdate (localProxy ports.qbittorrent.port) {
      locations."/".extraConfig = ''
        # If you see timeouts on large responses:
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
      '';
    };

    ${ports.proxmox.host} = lib.recursiveUpdate (mkProxy ports.proxmox.upstream) {
      locations."/".extraConfig = ''
        # Proxmox upstream commonly uses a self-signed TLS certificate.
        proxy_ssl_verify off;
      '';
    };
  };
}
