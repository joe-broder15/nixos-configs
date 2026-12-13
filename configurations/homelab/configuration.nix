{
  imports = [
    ../common/server.nix
    ../common/server-wireguard.nix
  ];

  networking.hostName = "homelab-nixos";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda";
  boot.loader.grub.useOSProber = true;
}
