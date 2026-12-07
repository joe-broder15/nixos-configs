# Shared ThinkPad and desktop profile. The host file keeps the hostname, the
# boot loader, the WireGuard secret, and that machine's extras (Firefox;
# NVIDIA and the DualShock rules).
{ secretKey }:
{ pkgs, ... }:
{
  imports = [
    ./base.nix
    ./crypto.nix
    ./synology.nix
    # baseDomain for the port table. Workstations do not serve these URLs;
    # hosts.nix reads the Proxmox address out of the same attrset.
    ./domain.nix
    ./ports.nix
    ./resilio.nix
    ./hosts.nix
    ./logitech.nix
    (import ./github-cli.nix { user = "zircon"; })
    # Full-tunnel client. The server profile passes qbittorrentOnly instead.
    (import ./wireguard.nix { inherit secretKey; })
  ];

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
    # Wayland clipboard tools (wl-paste/wl-copy). Both workstations run GNOME
    # on Wayland, and TUIs like OpenCode and Claude Code shell out to these to
    # read the clipboard on Linux; without them a paste is a silent no-op.
    # xclip is deliberately not added: on Wayland the tools prefer it and
    # route through the XWayland bridge, which cannot see Wayland clipboard.
    wl-clipboard
  ];
}
