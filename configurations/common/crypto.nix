{ pkgs, ... }:

{
  # For manually inspecting/editing sops-encrypted files; sops-nix itself
  # decrypts secrets automatically at activation.
  environment.systemPackages = with pkgs; [
    age
    sops
  ];

  services.openssh = {
    enable = true;
    generateHostKeys = true;
    # Only this key is generated (not the usual rsa+ed25519 pair), since it
    # doubles as the host's sops-nix Age identity below.
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
  };

  # One secrets file. .sops.yaml has a single creation rule, so every
  # recipient (cyclops, homelab-proxmox, thinkpad, desktop, and both admin
  # keys) decrypts the whole file. sops-nix only materializes keys a module
  # declares.
  sops.defaultSopsFile = ../../secrets/common.yaml;
  # sops-nix derives this host's Age decryption key from its SSH host key, so
  # no separate Age key needs to be provisioned per host.
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
}
