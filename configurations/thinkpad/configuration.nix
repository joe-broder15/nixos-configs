{
  imports = [
    (import ../common/workstation.nix {
      secretKey = "wireguard_secrets/thinkpad_proton_vpn_config";
    })
  ];

  networking.hostName = "thinkpad-nixos";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  programs.firefox.enable = true;
}
