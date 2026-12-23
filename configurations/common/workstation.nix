{ secretKey }:
{ pkgs, ... }:
{
  imports = [
    ./base.nix
    ./crypto.nix
    ./synology.nix
    ./domain.nix
    ./ports.nix
    ./resilio.nix
    ./hosts.nix
    ./logitech.nix
    (import ./github-cli.nix { user = "zircon"; })
    (import ./wireguard.nix { inherit secretKey; })
  ];

  networking.networkmanager.settings.connectivity = {
    enabled = true;
    uri = "http://nmcheck.gnome.org/check_network_status.txt";
  };

  services.xserver.enable = true;
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  services.power-profiles-daemon.enable = true;
  services.upower.enable = true;

  services.printing.enable = true;

  security.rtkit.enable = true;
  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  users.users.zircon = {
    isNormalUser = true;
    description = "zircon";
    extraGroups = [
      "networkmanager"
      "wheel"
    ];
  };

  programs.steam.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    git
    wget
    zsh
    home-manager
    gnome-tweaks
    wl-clipboard
  ];
}
