{
  imports = [
    ../common/server.nix
    ../common/server-wireguard.nix
    ../common/ai-stack.nix
    ../common/tailscale.nix
    ./comfyui.nix
    ./comfy-cli.nix
    ./openchamber.nix
    ./sillytavern.nix
    ./hermes.nix
  ];

  networking.hostName = "cyclops";

  services.tailscaleRoutes.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
