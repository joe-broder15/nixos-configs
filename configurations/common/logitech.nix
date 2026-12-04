# Lets OpenLogi manage Logitech peripherals (MX Master, MX Keys, and the
# same class of HID++ devices) on the GNOME/GDM desktops. programs.openlogi
# installs pkgs.openlogi and the package's udev rules: hidraw for USB and
# Bluetooth Logitech devices, the mouse evdev node, and /dev/uinput, all
# via logind uaccess for the active seat. The NixOS module does not start
# the agent, so the user unit below follows the unit the package ships and
# the upstream NixOS module's launch-at-login settings. Bluetooth stays
# enabled because these devices also pair over Bluetooth through the
# normal tools; OpenLogi talks HID++ after that, it does not pair them.
#
# hardware.logitech.wireless is left off. It does not run a manager; it
# installs logitech-udev-rules (Solaar's hidraw and uinput uaccess rules)
# and the ltunify pairing CLI. OpenLogi's packaged rules already grant
# hidraw, uinput, and the Bluetooth mouse event node, so those Solaar
# rules are redundant. ltunify is no longer installed.
{ config, lib, ... }:
{
  hardware.bluetooth.enable = true;

  programs.openlogi.enable = true;

  systemd.user.services.openlogi-agent = {
    description = "OpenLogi background agent (Logitech HID++ device control)";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = lib.getExe' config.programs.openlogi.package "openlogi-agent";
      Restart = "on-failure";
      RestartSec = "5";
    };
  };
}
