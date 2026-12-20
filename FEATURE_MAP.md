# Feature map

## Invariants

- Do not add checks to `flake.nix`. `.github/workflows/flake-check.yml` runs `scripts/check-no-comments.py` and `scripts/check-feature-map.py`.
- Edit sops secrets in `secrets/common.yaml`. Age recipients are `.sops.yaml`. `configurations/common/crypto.nix` sets the host key.
- Read `FEATURE_MAP.md` first. Only `.claude/agents/autodoc.md` rewrites it.
- `hardware/` scans stay separate from software modules. `flake.nix` passes both to `mkHost`.
- `scripts/check-no-comments.py` rejects comments in code files. `flake.lock` is outside that scan.

## Wiring

| Output | Software | Hardware | Imports | specialArgs |
| --- | --- | --- | --- | --- |
| `nixosConfigurations.homelab-proxmox` | `configurations/homelab/configuration.nix` | `hardware/homelab-proxmox.nix` | `configurations/common/server.nix` | none |
| `nixosConfigurations.homelab-proxmox` | | | `configurations/common/server-wireguard.nix` | |
| `nixosConfigurations.cyclops` | `configurations/cyclops/configuration.nix` | `hardware/cyclops.nix` | `configurations/common/server.nix` | openchamber gufo hermesAgent |
| `nixosConfigurations.cyclops` | | | `configurations/common/server-wireguard.nix` | |
| `nixosConfigurations.cyclops` | | | `configurations/common/ai-stack.nix` `configurations/common/tailscale.nix` `configurations/cyclops/comfyui.nix` | |
| `nixosConfigurations.cyclops` | | | `configurations/cyclops/comfy-cli.nix` `configurations/cyclops/openchamber.nix` `configurations/cyclops/sillytavern.nix` | |
| `nixosConfigurations.cyclops` | | | `configurations/cyclops/hermes.nix` `home/shell.nix` | |
| `nixosConfigurations.cyclops` | | | `configurations/cyclops/protonmail-bridge.nix` | |
| `nixosConfigurations.thinkpad` | `configurations/thinkpad/configuration.nix` | `hardware/thinkpad.nix` | `configurations/common/workstation.nix` `configurations/common/tailscale.nix` | none |
| `nixosConfigurations.desktop` | `configurations/desktop/configuration.nix` | `hardware/desktop.nix` | `configurations/common/workstation.nix` `configurations/common/tailscale.nix` | none |
| `homeConfigurations.zircon` | `home/zircon.nix` | none | `home/alias.nix` `home/gtk.nix` `home/hermes.nix` `home/latex.nix` `home/opencode.nix` | brave grokBot hermesAgent |
| `homeConfigurations.zircon` | | | `home/shell.nix` `home/terminator.nix` `home/tmux.nix` `home/vscode.nix` `home/zellij.nix` | |

- `configurations/common/server.nix` imports `configurations/common/base.nix` `configurations/common/crypto.nix` `configurations/common/domain.nix`
- `configurations/common/server.nix` imports `configurations/common/homer.nix` `configurations/common/namecheap-ddns-updater.nix` `configurations/common/ports.nix`
- `configurations/common/server.nix` imports `configurations/common/proxy.nix` `configurations/common/resilio.nix` `configurations/common/synology.nix`
- `configurations/common/workstation.nix` imports `configurations/common/base.nix` `configurations/common/crypto.nix` `configurations/common/domain.nix`
- `configurations/common/workstation.nix` imports `configurations/common/github-cli.nix` `configurations/common/hosts.nix` `configurations/common/logitech.nix`
- `configurations/common/workstation.nix` imports `configurations/common/ports.nix` `configurations/common/resilio.nix` `configurations/common/synology.nix` `configurations/common/wireguard.nix`
- `home/zircon.nix` imports `home/alias.nix` `home/gtk.nix` `home/hermes.nix` `home/latex.nix` `home/opencode.nix`
- `home/zircon.nix` imports `home/shell.nix` `home/terminator.nix` `home/tmux.nix` `home/vscode.nix` `home/zellij.nix`

## Feature index

| Feature | Files | Anchor |
| --- | --- | --- |
| AI stack | `configurations/common/ai-stack.nix` | `services.llama-swap` |
| Aliases | `home/alias.nix` | `programs.zsh.shellAliases` |
| Comfy CLI | `configurations/cyclops/comfy-cli.nix` `configurations/cyclops/comfy-cli-package.nix` | `comfy-cli` |
| ComfyUI | `configurations/cyclops/comfyui.nix` | `services.comfyui` |
| Crypto | `configurations/common/crypto.nix` | `sops.age.sshKeyPaths` |
| Desktop NVIDIA | `configurations/desktop/configuration.nix` | `hardware.nvidia` |
| Domain | `configurations/common/domain.nix` | `baseDomain` |
| Firefox | `configurations/thinkpad/configuration.nix` | `programs.firefox.enable` |
| Flake | `flake.nix` | `mkHost` |
| GTK | `home/gtk.nix` | `cursorTheme` |
| GitHub CLI | `configurations/common/github-cli.nix` | `system.activationScripts.ghConfigDir` |
| Hardware scan | `hardware/cyclops.nix` `hardware/desktop.nix` `hardware/homelab-proxmox.nix` `hardware/thinkpad.nix` | `boot.initrd.availableKernelModules` |
| Hermes | `configurations/cyclops/hermes.nix` `home/hermes.nix` | `services.hermes-agent` |
| Homer | `configurations/common/homer.nix` | `services.homer` |
| Latex | `home/latex.nix` | `latexindent` |
| Logitech | `configurations/common/logitech.nix` | `programs.openlogi.enable` |
| Namecheap DDNS | `configurations/common/namecheap-ddns-updater.nix` | `services.ddns-updater` |
| OpenChamber | `configurations/cyclops/openchamber.nix` | `services.openchamber` |
| OpenCode | `home/opencode.nix` | `programs.opencode` |
| Ports | `configurations/common/ports.nix` | `_module.args.ports` |
| Proton Mail | `configurations/cyclops/protonmail-bridge.nix` | `protonmail-bridge` |
| Proxy | `configurations/common/proxy.nix` | `services.nginx.enable` |
| Resilio | `configurations/common/resilio.nix` | `services.resilio` |
| Server | `configurations/common/server.nix` | `users.users.user` |
| Shell | `home/shell.nix` | `programs.starship` |
| SillyTavern | `configurations/cyclops/sillytavern.nix` | `services.sillytavern` |
| Synology | `configurations/common/synology.nix` | `fileSystems` |
| Tailscale | `configurations/common/tailscale.nix` | `services.tailscale` |
| Terminator | `home/terminator.nix` | `programs.terminator` |
| Tmux | `home/tmux.nix` | `home.file.".tmux.conf"` |
| VS Code | `home/vscode.nix` | `programs.vscode` |
| WireGuard | `configurations/common/wireguard.nix` | `networking.wg-quick` |
| Workstation | `configurations/common/workstation.nix` | `programs.steam.enable` |
| Zellij | `home/zellij.nix` | `programs.zellij` |
| Zircon | `home/zircon.nix` | `home.username` |

## Where to change X

| Task | Edit | Also touch |
| --- | --- | --- |
| Add a host | `flake.nix` | `.sops.yaml` |
| Comment check | `scripts/check-no-comments.py` | `.github/workflows/flake-check.yml` |
| Feature map | `FEATURE_MAP.md` | `scripts/check-feature-map.py` |
| Git ignore | `.gitignore` | `.githooks/pre-commit` |
| Home rebuild | `scripts/rebuild-home.sh` | `scripts/pull-and-rebuild-home.sh` |
| Host rebuild | `scripts/rebuild.sh` | `scripts/pull-and-rebuild.sh` |
| Repo overview | `README.md` | `CLAUDE.md` |
| Tool hooks | `.claude/settings.json` | `.claude/agents/autodoc.md` |

## Sops key owners

| Key | File |
| --- | --- |
| `ddns_updater_secrets/password` | `configurations/common/namecheap-ddns-updater.nix` |
| `discord_secrets/discord_allowed_user_id` | `configurations/cyclops/hermes.nix` |
| `discord_secrets/discord_bot_token` | `configurations/cyclops/hermes.nix` |
| `github_secrets/gh_token` | `configurations/common/github-cli.nix` |
| `github_secrets/gh_token` | `configurations/cyclops/hermes.nix` |
| `hermes/webapp_basic_auth_password` | `configurations/cyclops/hermes.nix` |
| `hermes/webapp_basic_auth_secret` | `configurations/cyclops/hermes.nix` |
| `namecheap_secrets/namecheap_api_key` | `configurations/common/proxy.nix` |
| `namecheap_secrets/namecheap_api_user` | `configurations/common/proxy.nix` |
| `openchamber/ui_password` | `configurations/cyclops/openchamber.nix` |
| `protonmail/bridge_email` | `configurations/cyclops/protonmail-bridge.nix` |
| `protonmail/bridge_imap_password` | `configurations/cyclops/protonmail-bridge.nix` |
| `resilio_secrets/btskey` | `configurations/common/resilio.nix` |
| `resilio_secrets/shared_folder_keepass_rw_key` | `configurations/common/resilio.nix` |
| `resilio_secrets/ui_password` | `configurations/common/resilio.nix` |
| `resilio_secrets/ui_username` | `configurations/common/resilio.nix` |
| `searxng/secret` | `configurations/common/ai-stack.nix` |
| `sillytavern/basic_auth_password` | `configurations/cyclops/sillytavern.nix` |
| `smb_secrets/synology_creds/password` | `configurations/common/synology.nix` |
| `smb_secrets/synology_creds/username` | `configurations/common/synology.nix` |
| `tailscale/auth_key` | `configurations/common/tailscale.nix` |
| `wireguard_secrets/desktop_proton_vpn_config` | `configurations/desktop/configuration.nix` |
| `wireguard_secrets/homelab_proton_vpn_config` | `configurations/common/server-wireguard.nix` |
| `wireguard_secrets/thinkpad_proton_vpn_config` | `configurations/thinkpad/configuration.nix` |
