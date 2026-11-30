{ pkgs, ... }:

# Same service profile as ../homelab/configuration.nix (proxy, Homer, DDNS,
# Resilio, Plex, qBittorrent). Boot and WireGuard differ because this machine
# is not the Proxmox VM: EFI systemd-boot, and no NAT on ens18.
{
  imports = [
    ../common/base.nix
    ../common/crypto.nix
    ../common/synology.nix
    ../common/resilio.nix
    ../common/domain.nix
    ../common/proxy.nix
    ../common/homer.nix
    (import ../common/namecheap-ddns-updater.nix { domain = "ddns.clubtropicalexcellent.vip"; })
    # Same sops secret as the Proxmox homelab until this machine has its own.
    # No natExternalInterface: ens18 is that VM's NIC, not this one's.
    (import ../common/wireguard.nix { secretKey = "wireguard_secrets/homelab_proton_vpn_config"; })
  ];

  networking.hostName = "homelab-cyclops-nixos";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  environment.systemPackages = with pkgs; [
    vim
    wget
    qbittorrent
    plex
    htop
    fastfetch
    git
    tree
    tmux
    homer
    clamav
  ];

  services = {
    openssh = {
      enable = true;
    };

    # qbittorrent/plex all run as the single "user" account declared below,
    # rather than each getting a dedicated service user.
    qbittorrent = {
      enable = true;
      openFirewall = true;
      user = "user";
      webuiPort = 8082; # must match common/proxy.nix's qbittorrent vhost
    };

    plex = {
      enable = true;
      user = "user";
      openFirewall = true; # opens Plex's fixed default port (32400)
    };

    clamav = {
      scanner.enable = true;
      daemon.enable = true;
    };
  };

  networking.firewall = {
    enable = true;
    # Plex and qBittorrent aren't listed here — they open their own ports via
    # their services.*.openFirewall option instead.
    allowedTCPPorts = [
      80 # HTTP — nginx redirects to HTTPS
      443 # HTTPS — nginx
      22 # SSH
    ];
  };

  users.users.user = {
    isNormalUser = true;
    description = "user";
    extraGroups = [
      "networkmanager"
      "wheel" # sudo access; convenience for this shared homelab account
    ];
  };
}
