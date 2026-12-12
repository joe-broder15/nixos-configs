import ./wireguard.nix {
  secretKey = "wireguard_secrets/homelab_proton_vpn_config";
  qbittorrentOnly = true;
}
