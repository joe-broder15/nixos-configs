{
  imports = [
    ../common/server.nix
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      qbittorrentOnly = true;
    })
  ];

  networking.hostName = "homelab-nixos";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda";
  boot.loader.grub.useOSProber = true;
}
