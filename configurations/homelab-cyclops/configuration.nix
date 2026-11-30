{
  imports = [
    ../common/server.nix
    # Same sops secret as the Proxmox homelab until this machine has its own.
    # qbittorrentOnly: wg0 is qBittorrent's exit, not this host's default route.
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      qbittorrentOnly = true;
    })
    ../common/ai-stack.nix
  ];

  networking.hostName = "nixos-cyclops";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
