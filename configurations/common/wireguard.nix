# Reusable wg0 client. Each host passes its own sops secret
# (wireguard_secrets/<host>_proton_vpn_config), a whole wg-quick profile.
#
# qbittorrentOnly is the homelab case. The profile is a full tunnel, which
# would make DDNS and Plex egress via Proton. Table=off and dropping DNS keep
# the WAN as the real default route. A worse-metric default via wg0 exists
# only so a socket bound to that device (qBittorrent's WebUI network-interface
# setting) has a route. Unbound sockets keep the WAN default.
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
  # Higher than DHCP or NetworkManager (typically 100 or 1024), so this never
  # wins for a socket that is not bound to wg0.
  wgMetric = "8192";
in

{
  environment.systemPackages = [ pkgs.wireguard-tools ];

  sops.secrets.${secretKey} = { };

  networking.wg-quick.interfaces.wg0.configFile =
    if qbittorrentOnly then "/run/wg-quick/wg0.conf" else secretPath;

  systemd.services = lib.mkIf qbittorrentOnly {
    # The secret is only available at runtime, and Table=/PostUp= are only
    # honored inside [Interface], so rewrite the profile just before wg-quick
    # reads it.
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

    # libtorrent implements the WebUI interface setting with SO_BINDTODEVICE,
    # which the stock unit cannot do: PrivateUsers drops host capabilities,
    # and NoNewPrivileges blocks the ambient set.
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
