# Shared homelab service profile imported by the Proxmox VM and Cyclops.
# Hostname, boot loader, and WireGuard stay in each host's configuration.nix.
{ pkgs, ports, ... }:

{
  imports = [
    ./base.nix
    ./crypto.nix
    ./synology.nix
    ./resilio.nix
    # domain.nix supplies baseDomain for proxy.nix, homer.nix, and ports.nix.
    ./domain.nix
    ./ports.nix
    ./proxy.nix
    ./homer.nix
    (import ./namecheap-ddns-updater.nix { domain = "ddns.clubtropicalexcellent.vip"; })
  ];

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
    # rather than each getting a dedicated service user. On the homelab, the
    # WebUI network-interface setting binds qBittorrent to wg0; see wireguard.nix.
    qbittorrent = {
      enable = true;
      openFirewall = true;
      user = "user";
      webuiPort = ports.qbittorrent.port;
    };

    plex = {
      enable = true;
      user = "user";
      # Opens Plex's fixed port, the same one ports.plex.port gives the proxy.
      openFirewall = true;
    };

    # Proxied listen port from ports.nix. resilio.nix's mkDefault leaves
    # workstations on ports.resilio.listen. This assignment wins without mkForce.
    resilio.httpListenPort = ports.resilio.proxied;

    clamav = {
      scanner.enable = true;
      daemon.enable = true;
      updater.enable = true;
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
