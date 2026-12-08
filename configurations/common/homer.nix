{ ports, ... }: # service URLs from ports.nix; baseDomain is applied there

let
  # Pulls icons from an external CDN at render time — no local asset caching.
  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";
in
{
  services.homer = {
    enable = true;
    virtualHost = {
      domain = ports.homer.host;
      nginx.enable = true; # generates the vhost's serving config; proxy.nix only layers TLS on top
    };
    settings = {
      title = "Club Tropical Excellent";
      subtitle = "Now on NixOS!";
      columns = "1";
      services = [
        {
          name = "Services";
          icon = "fas fa-server";
          items = [
            {
              name = "Plex";
              logo = logo "plex";
              url = ports.plex.url;
            }
            {
              name = "qBittorrent";
              logo = logo "qbittorrent";
              url = ports.qbittorrent.url;
            }
            {
              name = "Resilio Sync";
              logo = logo "resiliosync";
              url = ports.resilio.url;
            }
            {
              name = "DDNS Updater";
              logo = logo "ddns-updater";
              url = ports.ddns.url;
            }
            {
              # proxy.nix reverse-proxies this to the LAN address in ports.nix.
              name = "Proxmox";
              logo = logo "proxmox";
              url = ports.proxmox.url;
            }
            {
              # Plain LAN IP, not proxied — router's own UI handles its own TLS/auth.
              name = "Router";
              logo = logo "router";
              url = "http://192.168.1.1";
            }
          ];
        }
        {
          name = "Internet links";
          icon = "fas fa-globe";
          items = [
            {
              # External site, not self-hosted/proxied — hence icon instead of logo.
              name = "AnimeZ";
              icon = "fas fa-tv";
              url = "https://animez.to";
            }
            {
              # External site, not self-hosted/proxied — hence icon instead of logo.
              name = "proxybay";
              icon = "fas fa-skull-crossbones";
              url = "https://piratebay-proxylist.com/";
            }
            {
              # Tailscale admin console.
              name = "Tailscale";
              logo = logo "tailscale";
              url = "https://login.tailscale.com/admin";
            }
          ];
        }
      ];
    };
  };
}
