{
  pkgs,
  lib,
  ...
}:

{
  imports = [
    ../common/base.nix
    ../common/crypto.nix
    ../common/synology.nix
    ../common/resilio.nix
    # domain.nix supplies the baseDomain module arg consumed by proxy.nix and homer.nix.
    ./domain.nix
    ./proxy.nix
    ./homer.nix
    (import ../common/namecheap-ddns-updater.nix { domain = "ddns.clubtropicalexcellent.vip"; })
    (import ../common/wireguard.nix {
      secretKey = "wireguard_secrets/homelab_proton_vpn_config";
      # Unlike thinkpad, homelab routes other hosts' traffic out through the
      # tunnel, so NAT is enabled on ens18 (this host's WAN-facing interface).
      natExternalInterface = "ens18";
    })
  ];

  networking.hostName = "homelab-nixos";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda"; # this host's boot disk
  boot.loader.grub.useOSProber = true;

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
      webuiPort = 8082; # must match proxy.nix's simplePorts.qbittorrent
    };

    plex = {
      enable = true;
      user = "user";
      openFirewall = true; # opens Plex's fixed default port (32400)
    };

    # common/resilio.nix sets this to 9000 at normal priority (thinkpad and
    # desktop keep that). Homelab's nginx proxies 9999, so override only here.
    resilio.httpListenPort = lib.mkForce 9999;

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
