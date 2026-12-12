# NixOS Configurations

This repo defines NixOS configurations for homelab machines, built with flakes.

## Code comments

Code files in this repository must not contain comments. That covers Nix (`*.nix`), shell scripts (`*.sh` and any other file with a `sh` or `bash` shebang, including `.githooks/pre-commit`), Python (`*.py`), and YAML (`*.yml` / `*.yaml`, including `.github/workflows/` and `.sops.yaml`). `scripts/check-no-comments.py` enforces the rule, and `.github/workflows/flake-check.yml` runs it on pull requests and on pushes to `main`. Do not add this check to `flake.nix`.

The check follows the language lexer. It rejects Nix `#` line comments and `/* ... */` block comments (a block comment ends at the first `*/`, as Nix does), shell `#` comments, Python `#` comments, and YAML `#` comments. It leaves `#` inside strings, including Nix indented strings, URLs, and hex colors. It leaves shell `${#...}` and `${var#pattern}`, and it leaves shebang lines (`#!...`). Markdown (`*.md`), everything under `secrets/`, and `flake.lock` are outside the rule.

## Layout

- `configurations/` — software/service configs, grouped by host.
- `hardware/` — generated per-machine hardware scans, one file per machine, separate from the software configs.
- `home/` — standalone Home Manager configs, one file per user.
- `flake.nix` — pairs each host's software module with that host's file under `hardware/` into a `nixosConfiguration`, and exposes Home Manager configs as `homeConfigurations`.
- `scripts/` — deployment helpers and the no-comments check.

```
.
├── .github/
│   └── workflows/
│       └── flake-check.yml                # Runs `scripts/check-no-comments.py` and `nix flake check` on pull requests and pushes to main.
├── .sops.yaml                             # SOPS creation rules and public Age recipients for encrypted files under secrets/.
├── README.md                              # Short repo overview, rebuild commands, and new-host bootstrap (flakes, unfree, Age keys).
├── flake.nix                              # Defines NixOS/Home Manager outputs and imports sops-nix; grok-bot, OpenChamber v2.8.2, and gufo v0.40.0 are inputs (OpenChamber follows nixpkgs; gufo keeps its own ROCm/rust-overlay pins) and Brave comes from a pinned nixpkgs; the top-level nixConfig trusts gufo.cachix.org so the prebuilt GPU closure is fetched, not source-built; mkHost takes a software module and a hardware file as separate arguments. The cyclops call passes the OpenChamber and gufo flakes as specialArgs; the other hosts pass none.
├── flake.lock                             # Pinned input versions for the flake.
├── configurations/
│   ├── common/
│   │   ├── ai-stack.nix                   # Cyclops local models, served by gufo (the Strix Halo inference engine, flake input v0.40.0, prebuilt from gufo.cachix.org trusted via nix.settings and the flake nixConfig). llama-swap (nixpkgs services.llama-swap v268) on 0.0.0.0:8080, iptables accepts TCP 8080 and 8090-8093 from 192.168.1.0/24 and not on wg0, plus from the tailnet on tailscale0, one gufo child at a time, no ttl, healthCheckTimeout 600: Qwen4-35B-A3B (--speculative mtp, --sessions 2, --context 524288) and SC117/Qwen4-35B-A3B-abliterated-UD-GGUF at commit adc42b50ad912f36717a5c8836bd1922a18caac7 (served name qwen4-35b-a3b-abliterated-q4, --speculative mtp, --sessions 1, --context 262144; gufo-abliterated-models.service sha256-checks the shards into /var/lib/gufo/models/qwen4-35b-a3b-abliterated/UD-Q4_K_XL/ and hardlinks shard 2 plus mmproj-BF16.gguf from the official install; not tested in gufo), EmbeddingGemma 2 (embedding on 0.0.0.0:8090), Qwen3-Reranker 0.6B (rerank on :8091), Qwen3-ASR (asr on :8092), and Qwen3-TTS CustomVoice (tts on :8093; the built-in qwen3-tts id is the clone-only Base variant with no default voice, so the CustomVoice weights are fetchurl'd from a pinned HF commit into a Nix store directory and served from there). A oneshot gufo-models.service runs `gufo model install` for the four extension ids into /var/lib/gufo/models before the servers start. Also Open WebUI, SearXNG (pkgs.searxng on 127.0.0.1:8888, limiter off, no local Redis, SEARXNG_SECRET from sops key searxng/secret, Open WebUI web search uses the local JSON API), and a 105 GiB ttm GTT cap. Imported by cyclops only. nginx proxies gufo.* to 127.0.0.1:8080 (renamed from the old llama.* vhost).
│   │   ├── base.nix                       # Shared base NixOS settings: NetworkManager, timezone, locale/xkb, flakes enabled, unfree allowed, and the pinned stateVersion; imported by server.nix and workstation.nix.
│   │   ├── crypto.nix                     # Shared SOPS/Age setup: generates an Ed25519 SSH host key and sets it as the sops-nix Age identity; also installs age and sops system packages for manually inspecting/editing sops-encrypted files.
│   │   ├── domain.nix                     # Defines the shared baseDomain module arg used by proxy.nix, homer.nix, ports.nix, and ai-stack.nix.
│   │   ├── github-cli.nix                 # Renders a given user's gh login store (hosts.yml) from sops (github_secrets/gh_token) so the GitHub CLI is logged in as joe-broder15 without `gh auth login`; { user } parameter — workstation.nix passes zircon, cyclops' openchamber.nix passes openchamber.
│   │   ├── homer.nix                      # Homer dashboard config listing links to other services; imported by homelab and cyclops.
│   │   ├── hosts.nix                      # Static hosts-file entries for proxmox.local (address from ports.nix), homelab.local, and cyclops.local (synology.local comes from common/synology.nix); imported by workstation.nix.
│   │   ├── logitech.nix                   # Enables hardware.bluetooth and programs.openlogi (pkgs.openlogi, its udev rules, and the openlogi-agent user service) so OpenLogi can manage Logitech peripherals (e.g. MX Master mouse, MX Keys keyboard) via Bolt/Unifying receiver or Bluetooth; imported by workstation.nix. hardware.logitech.wireless stays off.
│   │   ├── namecheap-ddns-updater.nix      # DDNS Updater package and services.ddns-updater block: { domain }: { ... } takes domain as a parameter, hardcodes provider to "namecheap", and sources only the account password from sops-nix; imported by homelab and cyclops. Listen port comes from ports.nix.
│   │   ├── ports.nix                      # Shared ports and public URLs for qBittorrent, Plex, Resilio (listen 9000, proxied 9999), DDNS, and Proxmox. Read by proxy.nix, homer.nix, server.nix, resilio.nix, namecheap-ddns-updater.nix, and hosts.nix.
│   │   ├── proxy.nix                      # nginx reverse proxy and ACME wildcard certificate config; imported by homelab and cyclops. Vhost ports and upstreams come from ports.nix.
│   │   ├── resilio.nix                    # Reusable resilio-sync component: web-UI-managed services.resilio, license and WebUI creds sourced from sops-nix, /resilio-shared-folders created via tmpfiles; imported by server.nix and workstation.nix. Listens on 127.0.0.1 and ports.resilio.listen unless server.nix sets the proxied port. License and KeePass share key copies are mode 0640, owner rslsync.
│   │   ├── server.nix                     # Shared homelab profile (packages, qBittorrent, Plex, ClamAV, firewall, user, plus base/crypto/synology/resilio/domain/ports/proxy/homer/DDNS). Sets Resilio to the proxied port. Imported by homelab and cyclops.
│   │   ├── synology.nix                   # Shared CIFS mount for //synology.local/Library1, with credentials rendered by sops-nix.
│   │   ├── tailscale.nix                  # Shared Tailscale client: services.tailscale with authKeyFile from sops key tailscale/auth_key, so each host joins the tailnet automatically on boot (the key must be reusable and preauthorized); imported by thinkpad, desktop, and cyclops.
│   │   ├── wireguard.nix                  # Reusable wg0 client: { secretKey, qbittorrentOnly ? false }. Passes the sops wg-quick profile through as configFile. qbittorrentOnly (homelab hosts) rewrites it to Table=off, strips DNS, and adds a worse-metric default via wg0 so only a socket bound to that device (qBittorrent's WebUI interface setting) uses Proton.
│   │   └── workstation.nix                # Shared ThinkPad and desktop profile: { secretKey } full-tunnel WireGuard plus base, crypto, synology, domain, ports, resilio, hosts, logitech, and github-cli. GNOME/GDM, PipeWire, printing, zircon, Steam, and the shared packages. Firefox, NVIDIA, and the DualShock rules stay in the host files.
│   ├── desktop/
│   │   └── configuration.nix              # Imports ../common/workstation.nix with its own WireGuard secret and ../common/tailscale.nix. Adds NVIDIA (RTX 2080 Super via hardware.nvidia, proprietary driver) and DualShock udev rules. Firefox stays on the ThinkPad. Hostname desktop-nixos. systemd-boot.
│   ├── homelab/
│   │   └── configuration.nix              # Proxmox VM: imports ../common/server.nix and ../common/wireguard.nix (qbittorrentOnly, same Proton secret as cyclops). GRUB on /dev/sda. Hostname homelab-nixos.
│   ├── cyclops/
│   │   ├── comfy-cli.nix                  # comfy-cli 1.29.0 for the cyclops user `user`: wrapper targets /var/lib/comfyui and 127.0.0.1:8188, COMFY_NO_TELEMETRY=1, user in group comfyui, model dirs 2775 setgid. Imported by cyclops configuration.nix.
│   │   ├── comfy-cli-package.nix          # PyPI comfy-cli 1.29.0 (buildPythonApplication; not in this nixpkgs pin, no flake input). Wrapper passes --workspace /var/lib/comfyui unless one was given. Called by comfy-cli.nix.
│   │   ├── comfyui.nix                    # ComfyUI (nixpkgs services.comfyui, ROCm gfx1151) on 127.0.0.1:8188 behind nginx, with ComfyUI-Qwen-TTS pinned and ComfyUI-Manager 4.2 (nixpkgs python3Packages.comfyui-manager) loaded via --enable-manager (new frontend dialog, custom nodes only; models go on via the comfy CLI or scp); nodes Manager installs clone into custom_nodes and their pip deps belong in extraPackages, the store env being read-only; state under /var/lib/comfyui. Imported by cyclops configuration.nix.
│   │   ├── openchamber.nix                # OpenChamber 2.8.2 (official flake input, packages.${system}.openchamber and nixosModules.openchamber) on 127.0.0.1:3000 behind nginx, UI password from sops key openchamber/ui_password, bundled OpenCode 2.4.3 via OPENCODE_CONFIG pointed at gufo http://127.0.0.1:8080/v1 model Qwen4-35B-A3B (limit.context 524288), plus model qwen4-35b-a3b-abliterated-q4 on the same base URL (limit.context 262144) that is not the default; the same config names the @openchamber/opencode-search-providers plugin with websearch.provider searxng (SEARXNG_URL http://127.0.0.1:8888, a websearch permission allow, and a searx.service ordering). The Clef decision model is dropped, so OPENCHAMBER_JEV_URL/OPENCHAMBER_JEV_MODEL are no longer set and classification has no custom endpoint. gh (pkgs.gh in systemPackages) is authenticated as joe-broder15 via the shared github-cli.nix module (user openchamber) so OpenChamber can open PRs, and GIT_AUTHOR_*/GIT_COMMITTER_* env vars on the unit give its commits the joe-broder15 noreply identity; state under /var/lib/openchamber. Imported by cyclops configuration.nix.
│   │   ├── sillytavern.nix                # SillyTavern 1.19.1 (nixpkgs services.sillytavern, already in module-list.nix so no import) — the chat/roleplay frontend for the gufo LLM — on 127.0.0.1:8000 behind nginx. Basic-auth login (username user, password from sops key sillytavern/basic_auth_password via an EnvironmentFile) is switched on through SILLYTAVERN_* env vars, not the module's listen/whitelist options, because the module renders booleans with toString (--listen=1, --whitelist=) that ST's yargs does not read as booleans; configFile points at the package's default/config.yaml because the root config.yaml the module symlinks is gitignored and absent, which would otherwise make ST exit at startup. The operator connects it to gufo http://127.0.0.1:8080/v1 model Qwen4-35B-A3B via the Chat Completion Custom (OpenAI-compatible) source; state under /var/lib/SillyTavern. Imported by cyclops configuration.nix.
│   │   └── configuration.nix              # Imports ../common/server.nix, ../common/wireguard.nix (qbittorrentOnly, shared Proton secret while the Proxmox homelab is offline), ../common/ai-stack.nix, ../common/tailscale.nix, ./comfyui.nix, ./comfy-cli.nix, ./openchamber.nix, and ./sillytavern.nix. EFI systemd-boot. Hostname cyclops.
│   └── thinkpad/
│       └── configuration.nix              # ThinkPad T14. Imports ../common/workstation.nix with its own WireGuard secret and ../common/tailscale.nix, and enables Firefox. Hostname thinkpad-nixos. systemd-boot.
├── hardware/
│   ├── desktop.nix                        # This machine's nixos-generate-config scan; mkHost takes it as hardware, separate from the software module.
│   ├── cyclops.nix                        # This machine's nixos-generate-config scan; mkHost pairs it with configurations/cyclops/configuration.nix as nixosConfigurations.cyclops.
│   ├── homelab-proxmox.nix                # This machine's nixos-generate-config scan; mkHost pairs it with configurations/homelab/configuration.nix as nixosConfigurations.homelab-proxmox.
│   └── thinkpad.nix                       # This machine's nixos-generate-config scan; mkHost takes it as hardware, separate from the software module.
├── home/
│   ├── alias.nix                          # Shell aliases (ll, gs, help, host-age-pubkey, user-age-pubkey, update-sops-keys, hmr, hmp, home, syno, jfu, wg-start, wg-stop, zls, za, zd, zka) imported by zircon.nix.
│   ├── gtk.nix                            # GTK theme (Dracula, via pkgs.dracula-theme, incl. gtk4), icon theme (vanilla Papirus-Dark), cursor theme (Dracula-cursors, bundled in pkgs.dracula-theme), and system font (FiraCode Nerd Font 11) config, imported by zircon.nix.
│   ├── latex.nix                          # LuaLaTeX via texliveSmall plus lualatex-math, enumitem, titlesec, chktex, and latexindent for zircon; sets programs.vscode latexPreview.latexFontDir to that environment's texmf font tree and pins latex.linter.path/latex.formatter.path at the same env's binaries; imported by zircon.nix.
│   ├── opencode.nix                       # OpenCode config (programs.opencode, pkgs.opencode 2.4.1 from this nixpkgs pin): default model xai/grok-4.7 in opencode.json, gufo provider gufo (package aisdk:@ai-sdk/openai-compatible, http://cyclops.local:8080/v1, model Qwen4-35B-A3B, limit.context 524288) and on the same base URL model qwen4-35b-a3b-abliterated-q4 (limit.context 262144, output 131072), Dracula theme in cli.json, and a local stdio mcp-nixos server (pkgs.mcp-nixos store path) under settings.mcp.servers; imported by zircon.nix.
│   ├── shell.nix                          # Shared zsh/bash/starship configuration imported by zircon.nix.
│   ├── terminator.nix                     # Terminator terminal config (GohuFont 11 Nerd Font Mono, ibeam cursor, theme colors), imported by zircon.nix.
│   ├── tmux.nix                           # Oh my tmux! (gpakosz/.tmux) for zircon: ~/.tmux.conf symlinks to a pinned fetchFromGitHub store path; ~/.tmux.conf.local is a Home Manager file derived from that sample with mouse mode on, and a rebuild overwrites it. Installs tmux plus perl, gawk, gnused, and gnugrep because the config's shell half requires them. Imported by zircon.nix.
│   ├── vscode.nix                         # VS Code config (GohuFont terminal/editor fonts, Dracula theme, nixpkgs extensions plus marketplace mjpvs.latex-previewer 0.9.9, mathematic.vscode-latex 2.2.3, and sst-dev.opencode 1.0.0), imported by zircon.nix.
│   ├── zellij.nix                         # Zellij config (Dracula theme, full pane frames, no zsh auto-start) with a zellaude tab bar (Claude Code activity per tab; pinned release wasm, jq for its hook) on top and a zjstatus (nixpkgs zellijPlugins) + zjstatus-hints (pinned release wasm) keybinding-hints bar on the bottom; imported by zircon.nix.
│   └── zircon.nix                         # Home Manager module for the zircon user (shared by standalone + thinkpad + desktop); imports shell.nix, gtk.nix, alias.nix, terminator.nix, vscode.nix, latex.nix, zellij.nix, tmux.nix, and opencode.nix; configures alacritty as the terminal (programs.alacritty: Dracula theme, GohuFont 11 Nerd Font Mono, beam cursor); sets the GNOME top-bar clock to 12-hour format (dconf clock-format); bootstraps Spacemacs into ~/.emacs.d on first activation (home.activation.installSpacemacs) alongside the emacs package.
├── secrets/
│   └── common.yaml                        # SOPS-encrypted shared secrets: Synology CIFS credentials (homelab, thinkpad, and desktop), Namecheap API credentials (common/proxy.nix ACME DNS challenge), the OpenAI API key (llm_providers/openai_key, no longer used), the Discord bot token/allowed user ID (discord_secrets, no longer used), and the OpenClaw gateway token (openclaw/gateway_token, no longer used), per-host WireGuard wg0 configs (homelab, thinkpad, and desktop, common/wireguard.nix), the DDNS Updater Namecheap account password (common/namecheap-ddns-updater.nix, used by homelab and cyclops; domain and provider are no longer sops-sourced), and Resilio Sync's license/WebUI credentials (common/resilio.nix, used by homelab, cyclops, thinkpad, and desktop), the GitHub CLI PAT (github_secrets/gh_token, common/github-cli.nix, used by thinkpad, desktop, and cyclops), the SearXNG secret (searxng/secret, common/ai-stack.nix, cyclops), the OpenChamber UI password (openchamber/ui_password, configurations/cyclops/openchamber.nix, cyclops), the SillyTavern basic-auth password (sillytavern/basic_auth_password, configurations/cyclops/sillytavern.nix, cyclops), and the Tailscale auth key (tailscale/auth_key, common/tailscale.nix, used by thinkpad, desktop, and cyclops).
└── scripts/
    ├── check-no-comments.py               # Syntax-aware check that Nix, shell, Python, and YAML code files contain no comments. `.github/workflows/flake-check.yml` runs it.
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
3. Follow README's "Bootstrap a new host": pass flakes on the first rebuild with `NIX_CONFIG` (do not edit `/etc/nix/nix.conf`), allow unfree, add the host Age key to `.sops.yaml`, and run `sops updatekeys`.

A new server should import `configurations/common/server.nix` the way cyclops and the Proxmox homelab do. A new workstation should import `configurations/common/workstation.nix` the way ThinkPad and desktop do, and keep the hostname, boot loader, WireGuard secret, and any one-machine extras in the host file. A host joins the tailnet by importing `configurations/common/tailscale.nix`, the way thinkpad, desktop, and cyclops do; the auth key is the sops key `tailscale/auth_key`.

## Home Manager

The `zircon` user's Home Manager config lives in `home/zircon.nix` and is consumed two ways:

- **Standalone** (any machine with Nix, including non-NixOS) via the `homeConfigurations."zircon"` flake output:
  `home-manager switch --flake .#zircon` (or `nix run home-manager/master -- switch --flake .#zircon`).
- **NixOS-integrated**: `flake.nix` has one home-manager block, passed to both the `thinkpad` and `desktop` `mkHost` calls, and sets
  `home-manager.users.zircon = ./home/zircon.nix;`, so the profile is built and activated with every `nixos-rebuild`.

The same module file is reused in both paths; `home.username`/`home.homeDirectory` are set explicitly so it works standalone, and the NixOS module sets the same values via `mkDefault` so there is no conflict.

On NixOS-integrated hosts, don't run a standalone `home-manager switch`: it installs a second copy of the packages into `~/.nix-profile`, which the next `nixos-rebuild` uninstalls, breaking already-open shells that resolved binaries (e.g. starship) from there. The `hmr`/`hmp` aliases detect this (via the `home-manager-$USER.service` unit) and delegate to `scripts/rebuild.sh` / `scripts/pull-and-rebuild.sh` instead.
