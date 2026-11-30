# Reusable wg0 client. Each host passes its own sops secret
# (wireguard_secrets/<host>_proton_vpn_config), a whole wg-quick profile.
#
# qbittorrentOnly is the homelab case: the profile is a full tunnel, but wg0
# should exist only so qBittorrent can exit through Proton. Table=off keeps
# wg-quick from installing a default route or DNS, and policy routing sends
# just that service's cgroup into the tunnel. Everything else, including
# DDNS, keeps the WAN default route. No fallback: if wg0 is down, marked
# packets blackhole instead of leaking out Spectrum.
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
  # Below the main table (32766), above local (0). Unmarked traffic never
  # consults vpnTable. 100 suppresses the WAN default for marked packets so
  # LAN and localhost routes still win; 101 is the tunnel default.
  vpnTable = "200";
  vpnMark = "0x71";
in

{
  environment.systemPackages = [ pkgs.wireguard-tools ];

  sops.secrets.${secretKey} = { };

  networking.wg-quick.interfaces.wg0.configFile =
    if qbittorrentOnly then "/run/wg-quick/wg0.conf" else secretPath;

  systemd.services = lib.mkIf qbittorrentOnly {
    # The secret is only available at runtime, and Table= is only honored
    # inside [Interface], so rewrite the profile just before wg-quick reads it.
    wg-quick-wg0-conf = {
      description = "Rewrite the Proton profile so wg0 is not the default route";
      requiredBy = [ "wg-quick-wg0.service" ];
      before = [ "wg-quick-wg0.service" ];
      partOf = [ "wg-quick-wg0.service" ];
      path = [ pkgs.gnused ];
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
        sed -E \
          -e '/^[[:space:]]*[Dd][Nn][Ss][[:space:]]*=/d' \
          -e '/^[[:space:]]*[Tt][Aa][Bb][Ll][Ee][[:space:]]*=/d' \
          -e '/^[[:space:]]*\[Interface\][[:space:]]*$/a Table = off' \
          ${secretPath} > "$tmp"
        install -m 0400 "$tmp" /run/wg-quick/wg0.conf
        rm -f "$tmp"
      '';
    };

    # Marks stay up across tunnel bounces (preStop must not flush them) so a
    # wg-quick restart cannot leak. The route itself is replaced every start;
    # it disappears with the device, which is the kill switch.
    qbittorrent-vpn = {
      description = "Send only qBittorrent through wg0";
      wantedBy = [
        "multi-user.target"
        "wg-quick-wg0.service"
      ];
      after = [ "wg-quick-wg0.service" ];
      partOf = [ "wg-quick-wg0.service" ];
      path = with pkgs; [
        iproute2
        nftables
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -euo pipefail

        install_family() {
          local family="$1"
          if nft list table "$family" qbittorrent-vpn >/dev/null 2>&1; then
            return 0
          fi
          nft -f - <<EOF
        add table $family qbittorrent-vpn
        add chain $family qbittorrent-vpn output { type route hook output priority mangle; policy accept; }
        add rule $family qbittorrent-vpn output socket cgroupv2 level 2 "qbittorrent.service" meta mark set ${vpnMark}
        EOF
        }

        add_rule() {
          local proto="$1" match="$2"
          shift 2
          if ! ip "$proto" rule show | grep -q "$match"; then
            ip "$proto" rule add "$@"
          fi
        }

        install_family ip
        install_family ip6
        add_rule -4 "fwmark ${vpnMark} lookup main" fwmark ${vpnMark} lookup main suppress_prefixlength 0 priority 100
        add_rule -4 "fwmark ${vpnMark} lookup ${vpnTable}" fwmark ${vpnMark} lookup ${vpnTable} priority 101
        add_rule -6 "fwmark ${vpnMark} lookup main" fwmark ${vpnMark} lookup main suppress_prefixlength 0 priority 100
        add_rule -6 "fwmark ${vpnMark} lookup ${vpnTable}" fwmark ${vpnMark} lookup ${vpnTable} priority 101

        ip -4 route replace default dev wg0 table ${vpnTable}
        ip -6 route replace default dev wg0 table ${vpnTable} 2>/dev/null || true
      '';
    };

    # Plex shares the "user" account, so this has to be the cgroup, not the uid.
    qbittorrent = {
      after = [ "qbittorrent-vpn.service" ];
      wants = [ "qbittorrent-vpn.service" ];
    };
  };
}
