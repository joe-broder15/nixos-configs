{
  imports = [
    ../common/server.nix
    # Same Proton profile as Cyclops. qbittorrentOnly: wg0 is not a default
    # route and not a gateway for other hosts.
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      qbittorrentOnly = true;
    })
  ];

  networking.hostName = "homelab-nixos";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda"; # this host's boot disk
  boot.loader.grub.useOSProber = true;
}
