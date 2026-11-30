# Ports and public URLs that the server profile, the reverse proxy, Homer,
# Resilio, and the DDNS updater share. Workstations keep Resilio on `listen`;
# the server profile sets `proxied`. ai-stack.nix keeps its own port bindings.
{ baseDomain, ... }:
let
  site = name: {
    host = "${name}.${baseDomain}";
    url = "https://${name}.${baseDomain}";
  };
in
{
  _module.args.ports = {
    qbittorrent = {
      port = 8082;
    }
    // site "qbittorrent";
    plex = {
      port = 32400;
    }
    // site "plex";
    resilio = {
      listen = 9000;
      proxied = 9999;
    }
    // site "resilio";
    ddns = {
      port = 8081;
    }
    // site "ddns";
    proxmox = rec {
      address = "192.168.1.100";
      port = 8006;
      upstream = "https://${address}:${toString port}";
      host = "proxmox.${baseDomain}";
      url = "https://${host}";
    };
    homer = site "homer";
  };
}
