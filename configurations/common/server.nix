{ pkgs, ports, ... }:

{
  imports = [
    ./base.nix
    ./crypto.nix
    ./synology.nix
    ./resilio.nix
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

    qbittorrent = {
      enable = true;
      openFirewall = true;
      user = "user";
      webuiPort = ports.qbittorrent.port;
    };

    plex = {
      enable = true;
      user = "user";
      openFirewall = true;
    };

    resilio.httpListenPort = ports.resilio.proxied;

    clamav = {
      scanner.enable = true;
      daemon.enable = true;
      updater.enable = true;
    };
  };

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      80
      443
      22
    ];
  };

  users.users.user = {
    isNormalUser = true;
    description = "user";
    extraGroups = [
      "networkmanager"
      "wheel"
    ];
  };
}
