{ ... }:

{
  programs.zsh.shellAliases = {
    ll = "ls -lhrt";
    gs = "git status";
    help = "printf '%s\\n' 'Available aliases:' '  gs                Show Git status' '  help              Show this alias list' '  hmp               Pull and reload Home Manager (nixos-rebuild on NixOS-managed hosts)' '  hmr               Reload Home Manager (nixos-rebuild on NixOS-managed hosts)' '  home              Go to the home directory' '  host-age-pubkey   Print the host AGE public key' '  jfu               journalctl -f -u (follow a units logs)' '  ll                List files by modification time' '  syno              Go to the Synology share' '  update-sops-keys  Update SOPS recipients' '  user-age-pubkey   Print your personal sops AGE public key' '  wg-start          Start the wg0 WireGuard service' '  wg-stop           Stop the wg0 WireGuard service' '  za                Attach to the newest zellij session' '  zd                Detach from the current zellij session' '  zka               Kill all zellij sessions' '  zls               List zellij sessions'";
    "host-age-pubkey" = "nix run nixpkgs#ssh-to-age -- -i /etc/ssh/ssh_host_ed25519_key.pub";
    "user-age-pubkey" = "sed -n 's/^# public key: //p' ~/.config/sops/age/keys.txt";
    "update-sops-keys" = "sops updatekeys secrets/common.yaml";
    hmr = "if systemctl cat home-manager-$USER.service >/dev/null 2>&1; then ~/nixos-configs/scripts/rebuild.sh \${HOST%-nixos}; else home-manager switch --flake ~/nixos-configs#zircon; fi";
    hmp = "if systemctl cat home-manager-$USER.service >/dev/null 2>&1; then ~/nixos-configs/scripts/pull-and-rebuild.sh \${HOST%-nixos}; else git -C ~/nixos-configs pull && home-manager switch --flake ~/nixos-configs#zircon; fi";
    home = "cd ~";
    syno = "cd /mnt/Library1";
    jfu = "journalctl -f -u";
    wg-start = "sudo systemctl start wg-quick-wg0";
    wg-stop = "sudo systemctl stop wg-quick-wg0";
    zls = "zellij list-sessions";
    za = "zellij attach \"$(zellij list-sessions --short | tail -n 1)\"";
    zd = "zellij action detach";
    zka = "zellij kill-all-sessions --yes";
  };
}
