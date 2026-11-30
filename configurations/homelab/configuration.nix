{
  imports = [
    ../common/server.nix
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      # Unlike thinkpad, this VM routes other hosts' traffic out through the
      # tunnel, so NAT is enabled on ens18 (this host's WAN-facing interface).
      natExternalInterface = "ens18";
    })
  ];

  networking.hostName = "homelab-nixos";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda"; # this host's boot disk
  boot.loader.grub.useOSProber = true;
}
