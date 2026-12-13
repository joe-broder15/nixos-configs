{ ports, ... }:
{
  networking.hosts = {
    ${ports.proxmox.address} = [ "proxmox.local" ];
    "192.168.1.101" = [ "homelab.local" ];
    "192.168.1.184" = [ "cyclops.local" ];
  };
}
