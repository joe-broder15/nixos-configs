{
  imports = [
    ../common/server.nix
    # Same sops secret as the Proxmox homelab until this machine has its own.
    # No natExternalInterface: ens18 is that VM's NIC, not this one's.
    (import ../common/wireguard.nix { secretKey = "wireguard_secrets/homelab_proton_vpn_config"; })
    ../common/ai-stack.nix
  ];

  networking.hostName = "nixos-cyclops";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
