{ config, ... }:

{
  imports = [
    (import ../common/workstation.nix {
      secretKey = "wireguard_secrets/desktop_proton_vpn_config";
    })
    ../common/tailscale.nix
  ];

  networking.hostName = "desktop-nixos";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.graphics.enable = true;
  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  services.udev.extraRules = ''
    # Disable DualShock 4 touchpad as desktop mouse
    # USB
    ATTRS{name}=="Sony Interactive Entertainment Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"

    # Bluetooth
    ATTRS{name}=="Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
  '';
}
