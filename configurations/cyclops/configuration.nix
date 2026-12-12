{
  imports = [
    ../common/server.nix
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
  ];

  networking.hostName = "cyclops";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
