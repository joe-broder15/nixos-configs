# nixos-configs

NixOS and Home Manager configs for this homelab, built as a flake.

`flake.nix` pairs a software module with a hardware file:

| Output | Software | Hardware | Hostname |
| --- | --- | --- | --- |
| `homelab-proxmox` | `configurations/homelab/configuration.nix` | `hardware/homelab-proxmox.nix` | `homelab-nixos` |
| `homelab-cyclops` | `configurations/homelab-cyclops/configuration.nix` | `hardware/homelab-cyclops.nix` | `nixos-cyclops` |
| `thinkpad` | `configurations/thinkpad/configuration.nix` | `hardware/thinkpad.nix` | `thinkpad-nixos` |
| `desktop` | `configurations/desktop/configuration.nix` | `hardware/desktop.nix` | `desktop-nixos` |

Both homelab hosts import `configurations/common/server.nix` (packages, Plex, qBittorrent, ClamAV, firewall, user, proxy, Homer, and DDNS). Hostname, boot loader, and WireGuard stay in each host file. ThinkPad and desktop share a GNOME profile; desktop adds the NVIDIA driver.

## Rebuild

```sh
sudo nixos-rebuild switch --flake /path/to/nixos-configs#homelab-proxmox
sudo nixos-rebuild switch --flake /path/to/nixos-configs#homelab-cyclops
sudo nixos-rebuild switch --flake /path/to/nixos-configs#thinkpad
sudo nixos-rebuild switch --flake /path/to/nixos-configs#desktop
```

`scripts/rebuild.sh <output>` does the same from the working tree. `scripts/pull-and-rebuild.sh <output>` pulls first.

## Home Manager

`home/zircon.nix` is `homeConfigurations.zircon`. ThinkPad and desktop activate it on `nixos-rebuild`. Elsewhere:

```sh
home-manager switch --flake /path/to/nixos-configs#zircon
```

## Bootstrap a new host

### Flakes and unfree

The running Nix has to allow flakes before the first `nixos-rebuild --flake`. Add this to `/etc/nix/nix.conf`, then restart `nix-daemon` if it is already running:

```
experimental-features = nix-command flakes
```

Unfree packages (Resilio, the NVIDIA driver, and others) are allowed by `nixpkgs.config.allowUnfree` in `configurations/common/base.nix`, which every host imports. That setting is part of the system config, so it applies on the first switch. To install an unfree package with the Nix CLI before that switch, create `~/.config/nixpkgs/config.nix`:

```nix
{ allowUnfree = true; }
```

`base.nix` also turns `nix-command` and `flakes` on for the installed system, so the `/etc/nix/nix.conf` line is only needed to get the first rebuild started.

### Age keys

Secrets in `secrets/common.yaml` are decrypted with the host's SSH ed25519 key. `configurations/common/crypto.nix` generates `/etc/ssh/ssh_host_ed25519_key` and points sops-nix at it. A new host cannot decrypt that file until its public key is a recipient.

On the new machine, create the key if it is not there yet, then print the Age recipient:

```sh
sudo ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
nix shell nixpkgs#ssh-to-age -c ssh-to-age -i /etc/ssh/ssh_host_ed25519_key.pub
```

On a machine that can already decrypt the secrets, add that `age1...` key to `.sops.yaml` (a new anchor under `keys`, and the same anchor in the creation rule). Then re-encrypt:

```sh
sops updatekeys secrets/common.yaml
```

That command uses your personal key at `~/.config/sops/age/keys.txt`. Create one with `age-keygen -o ~/.config/sops/age/keys.txt` and add the `age1...` line from its `# public key:` comment to `.sops.yaml` the same way. After Home Manager is applied, `host-age-pubkey`, `user-age-pubkey`, and `update-sops-keys` wrap these commands.

## Service URLs

- Homer: `https://homer.local.clubtropicalexcellent.vip`
- Plex: `https://plex.local.clubtropicalexcellent.vip`
- qBittorrent: `https://qbittorrent.local.clubtropicalexcellent.vip`
- Resilio Sync: `https://resilio.local.clubtropicalexcellent.vip`
- DDNS Updater: `https://ddns.local.clubtropicalexcellent.vip`
- Proxmox: `https://proxmox.local.clubtropicalexcellent.vip`
