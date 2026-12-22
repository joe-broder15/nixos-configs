{ ports, ... }:

let
  logo = name: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/${name}.png";
in
{
  services.homer = {
    enable = true;
    virtualHost = {
      domain = ports.homer.host;
      nginx.enable = true;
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
              name = "Proxmox";
              logo = logo "proxmox";
              url = ports.proxmox.url;
            }
            {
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
              name = "AnimeZ";
              logo = "https://animez.to/favicons/apple-touch-icon.png";
              url = "https://animez.to";
            }
            {
              name = "proxybay";
              logo = "https://piratebay-proxylist.com/assets/img/apple-touch-icon-114x114-precomposed.png";
              url = "https://piratebay-proxylist.com/";
            }
            {
              name = "Tailscale";
              logo = logo "tailscale";
              url = "https://login.tailscale.com/admin";
            }
            {
              name = "Cursor";
              logo = "https://cursor.com/marketing-static/icon-192x192-light.png";
              url = "https://cursor.com";
            }
            {
              name = "Grok";
              logo = logo "grok";
              url = "https://grok.com";
            }
          ];
        }
      ];
    };
  };
}
