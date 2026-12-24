{
  imports = [
    (import ../common/workstation.nix {
      secretKey = "wireguard_secrets/thinkpad_proton_vpn_config";
    })
    ../common/tailscale.nix
  ];

  networking.hostName = "thinkpad-nixos";

  services.tailscale.extraSetFlags = [ "--accept-routes=true" ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  programs.firefox.enable = true;
}
