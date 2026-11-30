# NixOS Configurations

This repo defines NixOS configurations for homelab machines, built with flakes.

## Layout

- `configurations/` — software/service configs, grouped by host.
- `hardware/` — generated per-machine hardware scans, one file per machine, separate from the software configs.
- `home/` — standalone Home Manager configs, one file per user.
- `flake.nix` — pairs each host's software module with that host's file under `hardware/` into a `nixosConfiguration`, and exposes Home Manager configs as `homeConfigurations`.
- `scripts/` — helper scripts to assist with deployment.

```
.
├── .github/
│   └── workflows/
│       └── flake-check.yml                # Runs `nix flake check` on pull requests and pushes to main.
├── .sops.yaml                             # SOPS creation rules and public Age recipients for encrypted files under secrets/.
├── README.md                              # Short repo overview, rebuild commands, and new-host bootstrap (flakes, unfree, Age keys).
├── flake.nix                              # Defines NixOS/Home Manager outputs and imports sops-nix; mkHost takes a software module and a hardware file as separate arguments.
├── flake.lock                             # Pinned input versions for the flake.
├── configurations/
│   ├── common/
│   │   ├── ai-stack.nix                   # Cyclops local models: llama.cpp Vulkan router (Inkling 2 Mini plus its Q8_0 mmproj, Clef plus its Q8_0 mmproj, Qwen3-Embedding-4B, Kokoro-82M), whisper.cpp, Open WebUI, a /var/lib/models fetch oneshot, and a 105 GiB ttm GTT cap. Imported by homelab-cyclops only.
│   │   ├── base.nix                       # Shared base NixOS settings: NetworkManager, timezone, locale/xkb, flakes enabled, unfree allowed, and the pinned stateVersion; imported by homelab, homelab-cyclops, thinkpad, and desktop.
│   │   ├── crypto.nix                     # Shared SOPS/Age setup: generates an Ed25519 SSH host key and sets it as the sops-nix Age identity; also installs age and sops system packages for manually inspecting/editing sops-encrypted files.
│   │   ├── domain.nix                     # Defines the shared baseDomain module arg used by proxy.nix and homer.nix.
│   │   ├── github-cli.nix                 # Renders zircon's gh hosts.yml from sops (github_secrets/gh_token) so the GitHub CLI is logged in as joe-broder15 without `gh auth login`; imported by thinkpad and desktop.
│   │   ├── homer.nix                      # Homer dashboard config listing links to other services; imported by homelab and homelab-cyclops.
│   │   ├── hosts.nix                      # Static hosts-file entries for proxmox.local, homelab.local, and cyclops.local (synology.local comes from common/synology.nix); imported by thinkpad and desktop.
│   │   ├── logitech.nix                   # Enables hardware.bluetooth and hardware.logitech.wireless plus programs.solaar, so Solaar can manage Logitech peripherals (e.g. MX Master mouse, MX Keys keyboard) via Unifying receiver or Bluetooth; imported by thinkpad and desktop.
│   │   ├── namecheap-ddns-updater.nix      # DDNS Updater package and services.ddns-updater block: { domain }: { ... } takes domain as a parameter, hardcodes provider to "namecheap", and sources only the account password from sops-nix; imported by homelab and homelab-cyclops.
│   │   ├── proxy.nix                      # nginx reverse proxy and ACME wildcard certificate config; imported by homelab and homelab-cyclops. Forces services.resilio.httpListenPort to 9999.
│   │   ├── resilio.nix                    # Reusable resilio-sync component: web-UI-managed services.resilio, license and WebUI creds sourced from sops-nix, /resilio-shared-folders created via tmpfiles; imported by homelab, homelab-cyclops, thinkpad, and desktop. Listens on 127.0.0.1:9000 unless common/proxy.nix forces 9999.
│   │   ├── server.nix                     # Shared homelab profile (packages, qBittorrent, Plex, ClamAV, firewall, user, plus base/crypto/synology/resilio/domain/proxy/homer/DDNS); imported by homelab and homelab-cyclops.
│   │   ├── synology.nix                   # Shared CIFS mount for //synology.local/Library1, with credentials rendered by sops-nix.
│   │   └── wireguard.nix                  # Reusable wg0 client: { secretKey, qbittorrentOnly ? false }. Passes the sops wg-quick profile through as configFile. qbittorrentOnly (homelab hosts) rewrites it to Table=off, strips DNS, and adds a worse-metric default via wg0 so only a socket bound to that device (qBittorrent's WebUI interface setting) uses Proton.
│   ├── desktop/
│   │   └── configuration.nix              # Desktop-class machine config with GNOME/GDM, same profile as ../thinkpad/configuration.nix plus NVIDIA GPU support (RTX 2080 Super via hardware.nvidia, proprietary driver); imports ../common/base.nix, ../common/crypto.nix and ../common/synology.nix for SOPS-managed CIFS credentials, ../common/resilio.nix for Resilio Sync, ../common/hosts.nix, ../common/logitech.nix, ../common/github-cli.nix for sops-rendered gh auth, and ../common/wireguard.nix (full-tunnel client; own WireGuard secret, separate from thinkpad's).
│   ├── homelab/
│   │   └── configuration.nix              # Proxmox VM: imports ../common/server.nix and ../common/wireguard.nix (qbittorrentOnly, same Proton secret as cyclops). GRUB on /dev/sda. Hostname homelab-nixos.
│   ├── homelab-cyclops/
│   │   └── configuration.nix              # Imports ../common/server.nix, ../common/wireguard.nix (qbittorrentOnly, shared homelab Proton secret), and ../common/ai-stack.nix. EFI systemd-boot. Hostname nixos-cyclops.
│   └── thinkpad/
│       └── configuration.nix              # ThinkPad T14 desktop config with GNOME/GDM; imports ../common/base.nix, ../common/crypto.nix and ../common/synology.nix for SOPS-managed CIFS credentials, ../common/resilio.nix for Resilio Sync, ../common/hosts.nix, ../common/logitech.nix, ../common/github-cli.nix for sops-rendered gh auth, and ../common/wireguard.nix (full-tunnel client).
├── hardware/
│   ├── desktop.nix                        # This machine's nixos-generate-config scan; mkHost takes it as hardware, separate from the software module.
│   ├── homelab-cyclops.nix                # This machine's nixos-generate-config scan; mkHost pairs it with configurations/homelab-cyclops/configuration.nix as nixosConfigurations.homelab-cyclops.
│   ├── homelab-proxmox.nix                # This machine's nixos-generate-config scan; mkHost pairs it with configurations/homelab/configuration.nix as nixosConfigurations.homelab-proxmox.
│   └── thinkpad.nix                       # This machine's nixos-generate-config scan; mkHost takes it as hardware, separate from the software module.
├── home/
│   ├── alias.nix                          # Shell aliases (ll, gs, help, host-age-pubkey, user-age-pubkey, update-sops-keys, hmr, hmp, home, syno, jfu, wg-start, wg-stop, zls, za, zd, zka) imported by zircon.nix.
│   ├── gtk.nix                            # GTK theme (Dracula, via pkgs.dracula-theme, incl. gtk4), icon theme (vanilla Papirus-Dark), cursor theme (Dracula-cursors, bundled in pkgs.dracula-theme), and system font (FiraCode Nerd Font 11) config, imported by zircon.nix.
│   ├── latex.nix                          # LuaLaTeX via texliveSmall plus lualatex-math, enumitem, titlesec, chktex, and latexindent for zircon; sets programs.vscode latexPreview.latexFontDir to that environment's texmf font tree and pins latex.linter.path/latex.formatter.path at the same env's binaries; imported by zircon.nix.
│   ├── opencode.nix                       # OpenCode config (programs.opencode): default model xai/grok-4.7 in opencode.json, Dracula theme in tui.json, and a local stdio mcp-nixos server (pkgs.mcp-nixos store path) under settings.mcp; imported by zircon.nix.
│   ├── shell.nix                          # Shared zsh/bash/starship configuration imported by zircon.nix.
│   ├── terminator.nix                     # Terminator terminal config (GohuFont 11 Nerd Font Mono, ibeam cursor, theme colors), imported by zircon.nix.
│   ├── tmux.nix                           # Oh my tmux! (gpakosz/.tmux) for zircon: ~/.tmux.conf symlinks to a pinned fetchFromGitHub store path; ~/.tmux.conf.local is a Home Manager file derived from that sample with mouse mode on, and a rebuild overwrites it. Installs tmux plus perl, gawk, gnused, and gnugrep because the config's shell half requires them. Imported by zircon.nix.
│   ├── vscode.nix                         # VS Code config (GohuFont terminal/editor fonts, Dracula theme, nixpkgs extensions plus marketplace mjpvs.latex-previewer 0.9.9, mathematic.vscode-latex 2.2.3, and sst-dev.opencode 1.0.0), imported by zircon.nix.
│   ├── zellij.nix                         # Zellij config (Dracula theme, full pane frames, no zsh auto-start) with a zellaude tab bar (Claude Code activity per tab; pinned release wasm, jq for its hook) on top and a zjstatus (nixpkgs zellijPlugins) + zjstatus-hints (pinned release wasm) keybinding-hints bar on the bottom; imported by zircon.nix.
│   └── zircon.nix                         # Home Manager module for the zircon user (shared by standalone + thinkpad + desktop); imports shell.nix, gtk.nix, alias.nix, terminator.nix, vscode.nix, latex.nix, zellij.nix, tmux.nix, and opencode.nix; configures alacritty as the terminal (programs.alacritty: Dracula theme, GohuFont 11 Nerd Font Mono, beam cursor); sets the GNOME top-bar clock to 12-hour format (dconf clock-format); bootstraps Spacemacs into ~/.emacs.d on first activation (home.activation.installSpacemacs) alongside the emacs package.
├── secrets/
│   └── common.yaml                        # SOPS-encrypted shared secrets: Synology CIFS credentials (homelab, thinkpad, and desktop), Namecheap API credentials (common/proxy.nix ACME DNS challenge), the OpenAI API key (llm_providers/openai_key, no longer used), the Discord bot token/allowed user ID (discord_secrets, no longer used), and the OpenClaw gateway token (openclaw/gateway_token, no longer used), per-host WireGuard wg0 configs (homelab, thinkpad, and desktop, common/wireguard.nix), the DDNS Updater Namecheap account password (common/namecheap-ddns-updater.nix, used by homelab and homelab-cyclops; domain and provider are no longer sops-sourced), and Resilio Sync's license/WebUI credentials (common/resilio.nix, used by homelab, homelab-cyclops, thinkpad, and desktop), and the GitHub CLI PAT (github_secrets/gh_token, common/github-cli.nix, used by thinkpad and desktop).
└── scripts/
    ├── pull-and-rebuild.sh                # Pulls latest changes and runs nixos-rebuild switch for a given configuration.
    ├── pull-and-rebuild-home.sh           # Pulls latest changes and runs home-manager switch for a given home configuration.
    ├── rebuild.sh                         # Runs nixos-rebuild switch for a given configuration, no git pull.
    └── rebuild-home.sh                    # Runs home-manager switch for a given home configuration, no git pull.
```

## Agents

- **autodoc** (`.claude/agents/autodoc.md`) — Keeps README.md, CLAUDE.md, and the curated alias help listing factually accurate after code changes. Updates file listings, path references, one-line descriptions, and alias entries when files or aliases are added, removed, renamed, or repurposed. Does not restructure or redesign documentation — layout and prose decisions are left to humans. Invoke it after staging or committing changes that affect the file tree, aliases, or a module's purpose.

## Adding a new host

1. Add a software config directory under `configurations/`.
2. Add that host's generated hardware file as `hardware/<name>.nix` and pass it with the software module as the two arguments to `mkHost` in `flake.nix`.

## Home Manager

The `zircon` user's Home Manager config lives in `home/zircon.nix` and is consumed two ways:

- **Standalone** (any machine with Nix, including non-NixOS) via the `homeConfigurations."zircon"` flake output:
  `home-manager switch --flake .#zircon` (or `nix run home-manager/master -- switch --flake .#zircon`).
- **NixOS-integrated**: the `thinkpad` and `desktop` configs import `home-manager.nixosModules.home-manager` and set
  `home-manager.users.zircon = import ./home/zircon.nix;`, so the profile is built and activated with every `nixos-rebuild`.

The same module file is reused in both paths; `home.username`/`home.homeDirectory` are set explicitly so it works standalone, and the NixOS module sets the same values via `mkDefault` so there is no conflict.

On NixOS-integrated hosts, don't run a standalone `home-manager switch`: it installs a second copy of the packages into `~/.nix-profile`, which the next `nixos-rebuild` uninstalls, breaking already-open shells that resolved binaries (e.g. starship) from there. The `hmr`/`hmp` aliases detect this (via the `home-manager-$USER.service` unit) and delegate to `scripts/rebuild.sh` / `scripts/pull-and-rebuild.sh` instead.
