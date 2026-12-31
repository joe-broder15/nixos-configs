{ pkgs, ... }:
{
  imports = [
    ../common/server.nix
    ../common/server-wireguard.nix
    ../common/ai-stack.nix
    ../common/tailscale.nix
    ./comfyui.nix
    ./comfy-cli.nix
    ./openchamber.nix
    ./sillytavern.nix
    ./hermes.nix
  ];

  networking.hostName = "cyclops";
  services.aiStack.epigon.enable = true;
  services.aiStack.glimmer.enable = true;

  services.tailscaleRoutes.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  powerManagement.cpuFreqGovernor = "performance";

  boot.kernel.sysfs.devices.system.cpu.cpufreq."policy*" = {
    scaling_governor = "performance";
    energy_performance_preference = "performance";
  };

  services.udev.extraRules = ''
    ACTION=="bind", SUBSYSTEM=="pci", DRIVER=="amdgpu", TEST=="power_dpm_force_performance_level", ATTR{power_dpm_force_performance_level}="high"
  '';

  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
    promptInit = "";
  };

  users.users.user.shell = pkgs.zsh;

  home-manager.users.user =
    { config, ... }:
    {
      imports = [
        ../../home/shell.nix
      ];
      home.stateVersion = "24.11";
      programs.zsh.dotDir = config.home.homeDirectory;
    };
}
