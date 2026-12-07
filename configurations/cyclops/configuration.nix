{
  imports = [
    ../common/server.nix
    # Shared wireguard_secrets/homelab_proton_vpn_config on purpose while the
    # Proxmox homelab is offline. qbittorrentOnly: wg0 is qBittorrent's exit,
    # not this host's default route.
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      qbittorrentOnly = true;
    })
    ../common/ai-stack.nix
    ../common/tailscale.nix
    ./comfyui.nix
    ./comfy-cli.nix
    ./openchamber.nix
    ./sillytavern.nix
    ./hermes.nix
  ];

  networking.hostName = "cyclops";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
