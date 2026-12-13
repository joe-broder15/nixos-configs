{
  secretKey,
  qbittorrentOnly ? false,
}:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  secretPath = config.sops.secrets.${secretKey}.path;
  wgMetric = "8192";
in

{
  environment.systemPackages = [ pkgs.wireguard-tools ];

  sops.secrets.${secretKey} = { };

  networking.wg-quick.interfaces.wg0.configFile =
    if qbittorrentOnly then "/run/wg-quick/wg0.conf" else secretPath;

  systemd.services = lib.mkIf qbittorrentOnly {
    wg-quick-wg0-conf = {
      description = "Rewrite the Proton profile so wg0 is not the default route";
      requiredBy = [ "wg-quick-wg0.service" ];
      before = [ "wg-quick-wg0.service" ];
      partOf = [ "wg-quick-wg0.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -euo pipefail
        if [[ ! -r ${secretPath} ]]; then
          echo "Proton config ${secretPath} is not readable" >&2
          exit 1
        fi
        install -d -m 0700 /run/wg-quick
        tmp=$(mktemp /run/wg-quick/wg0.conf.XXXXXX)
        ${pkgs.gawk}/bin/awk \
          -v ip4='${pkgs.iproute2}/bin/ip -4 route replace default dev %i metric ${wgMetric}' \
          -v ip6='${pkgs.iproute2}/bin/ip -6 route replace default dev %i metric ${wgMetric} || true' \
          '
            BEGIN { IGNORECASE = 1 }
            /^[[:space:]]*(DNS|Table)[[:space:]]*=/ { next }
            /^[[:space:]]*\[Interface\][[:space:]]*$/ {
              print
              print "Table = off"
              print "PostUp = " ip4
              print "PostUp = " ip6
              next
            }
            { print }
          ' ${secretPath} > "$tmp"
        install -m 0400 "$tmp" /run/wg-quick/wg0.conf
        rm -f "$tmp"
      '';
    };

    qbittorrent = {
      after = [ "wg-quick-wg0.service" ];
      wants = [ "wg-quick-wg0.service" ];
      serviceConfig = {
        PrivateUsers = lib.mkForce false;
        NoNewPrivileges = lib.mkForce false;
        CapabilityBoundingSet = lib.mkForce "CAP_NET_RAW";
        AmbientCapabilities = [ "CAP_NET_RAW" ];
      };
    };
  };
}
