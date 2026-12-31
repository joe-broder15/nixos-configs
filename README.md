# nixos-configs

NixOS and Home Manager configs for this homelab, built as a flake.

Module wiring, feature files, and sops key owners live in [`FEATURE_MAP.md`](FEATURE_MAP.md). Layout and agent rules live in [`CLAUDE.md`](CLAUDE.md).

## Hosts

`flake.nix` pairs each host software module with its hardware file:

| Output | Software | Hardware | Hostname |
| --- | --- | --- | --- |
| `homelab-proxmox` | `configurations/homelab/configuration.nix` | `hardware/homelab-proxmox.nix` | `homelab-nixos` |
| `cyclops` | `configurations/cyclops/configuration.nix` | `hardware/cyclops.nix` | `cyclops` |
| `thinkpad` | `configurations/thinkpad/configuration.nix` | `hardware/thinkpad.nix` | `thinkpad-nixos` |
| `desktop` | `configurations/desktop/configuration.nix` | `hardware/desktop.nix` | `desktop-nixos` |

- Servers import `configurations/common/server.nix`. Workstations import `configurations/common/workstation.nix`.
- ThinkPad enables Firefox. Desktop enables the NVIDIA driver and DualShock udev rules.
- `thinkpad`, `desktop`, and `cyclops` import `configurations/common/tailscale.nix`. cyclops also advertises `192.168.1.184/32`.
- `homeConfigurations.zircon` is `home/zircon.nix`. ThinkPad and desktop activate it on `nixos-rebuild`. cyclops applies `home/shell.nix` for user `user`.

## Rebuild

```sh
sudo nixos-rebuild switch --flake /path/to/nixos-configs#homelab-proxmox
sudo nixos-rebuild switch --flake /path/to/nixos-configs#cyclops
sudo nixos-rebuild switch --flake /path/to/nixos-configs#thinkpad
sudo nixos-rebuild switch --flake /path/to/nixos-configs#desktop
```

`scripts/rebuild.sh <output>` rebuilds from this tree. `scripts/pull-and-rebuild.sh <output>` pulls first.

The first `cyclops` rebuild needs `--accept-flake-config` so Nix trusts `gufo.cachix.org` from `flake.nix`. After that switch, later rebuilds use the generated `nix.conf`.

Standalone Home Manager:

```sh
home-manager switch --flake /path/to/nixos-configs#zircon
```

`scripts/rebuild-home.sh zircon` and `scripts/pull-and-rebuild-home.sh zircon` wrap that. On thinkpad and desktop, rebuild the host so the zircon profile stays managed by NixOS.

After a zircon rebuild, point Hermes Desktop at the remote cyclops Hermes webapp: Settings → Machines → Primary machine → Connection mode → Remote machine, URL `https://hermes.local.clubtropicalexcellent.vip`.

## Bootstrap a new host

NixOS generates `/etc/nix/nix.conf`. Pass flakes on the first rebuild with `NIX_CONFIG`:

```sh
sudo NIX_CONFIG="experimental-features = nix-command flakes" nixos-rebuild switch --flake /path/to/nixos-configs#<output>
```

`configurations/common/base.nix` sets flakes and `nixpkgs.config.allowUnfree` for every host. To install an unfree package with the Nix CLI before that switch, put this in `~/.config/nixpkgs/config.nix`:

```nix
{ allowUnfree = true; }
```

Secrets in `secrets/common.yaml` decrypt with the host SSH ed25519 key. `configurations/common/crypto.nix` points sops-nix at `/etc/ssh/ssh_host_ed25519_key`. On the new machine:

```sh
sudo ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
NIX_CONFIG="experimental-features = nix-command flakes" \
  nix shell nixpkgs#ssh-to-age -c ssh-to-age -i /etc/ssh/ssh_host_ed25519_key.pub
```

Add that `age1...` recipient to `.sops.yaml`, then re-encrypt:

```sh
sops updatekeys secrets/common.yaml
```

That command uses `~/.config/sops/age/keys.txt`. Create one with `age-keygen -o ~/.config/sops/age/keys.txt` and add its public key to `.sops.yaml` the same way.

A new server imports `configurations/common/server.nix`. A new workstation imports `configurations/common/workstation.nix`. Join the tailnet by importing `configurations/common/tailscale.nix`; the auth key is `tailscale/auth_key`. Add `hardware/<name>.nix` and an `mkHost` entry as described in [`CLAUDE.md`](CLAUDE.md).

## Service URLs

Shared server UIs use `https://<name>.local.clubtropicalexcellent.vip`:

- Homer, Plex, qBittorrent, Resilio Sync, DDNS Updater, Proxmox

cyclops AI UIs use the same domain:

- llama-swap, Open WebUI, SearXNG, ComfyUI, OpenChamber, SillyTavern, Hermes

### Epigon Alpha on Cyclops

Cyclops lists `epigon-alpha` in llama-swap alongside the existing models. It does
not replace the default model. On hosts with `services.aiStack.epigon.enable`,
a systemd timer starts preparation in the background after activation or boot
if the converted model or its checksum is missing. Existing models can start
without waiting. Epigon itself is usable after preparation finishes.

Already-prepared weights are reused. For first-time preparation, allow at
least 117 GB free under `/var/lib/gufo/models`. Follow progress with
`journalctl -fu gufo-epigon-model.service`. To retry a failed run or verify an
existing conversion, use `sudo systemctl start --no-block gufo-epigon-model.service`.

When the unit finishes, try a text request through the existing endpoint:

```sh
curl -fsS http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"epigon-alpha","messages":[{"role":"user","content":"Describe an abandoned lighthouse in two sentences."}],"reasoning_effort":"low","max_tokens":512}'
```

Epigon serves a **256K (262,144-token) context window** in one session, with
drafting and vision off. That limit is shared by the prompt and output. After
activation, refresh the provider’s model list in Open Dungeon. llama-swap
advertises the same limit in `/v1/models` even before Epigon is loaded:

```sh
curl -fsS http://127.0.0.1:8080/v1/models | jq '.data[] | select(.id == "epigon-alpha") | .context_length'
```

For a host-level check, start with the short request above, then
try a long test request with room left for output and check prompt usage and
memory pressure on Cyclops before calling the full window validated.

The preparation unit verifies the upstream SHA-256, converts just the required tensor types, and
validates the resulting header before publishing it. After a successful Gufo
smoke test, set `services.aiStack.epigon.outputSha256` to the hash printed in
the journal and rerun the preparation unit to verify the existing output.
The converted file and source are retained under
`/var/lib/gufo/models/epigon-alpha` even if the model is disabled; remove them
manually only when the model is not in use. No changes are needed in Open Dungeon
apart from selecting the new model after preparation.

### Muse Glimmer 1.5 on Cyclops

Cyclops now exposes `Muse-Glimmer-1.5-30B` through its existing llama-swap
endpoint (port 8080), in the exclusive LLM group. The default remains Qwen4.
The reviewed `muse_glimmer` v0.6.1 extension is built as a module against the
existing Gufo 0.44.0 release SDK, without changing the Gufo pin. Native Meta
INT4 weights include vision; the matching INT4 DFlash2 assistant is used for
speculative decoding. This configuration exposes 262,144 context tokens and
one concurrent generation session.

As with Epigon, a systemd timer fetches the pinned weights in the background
on activation or boot if any required file is missing. Allow at least 20 GB
of free disk space beneath `/var/lib/gufo/glimmer`. Downloads are resumable,
checksummed and reused; they are separate from the Gufo model-prune directory.
Existing models do not wait for Glimmer's downloads. Monitor or retry with:

```sh
journalctl -fu gufo-glimmer-models.service
sudo systemctl start --no-block gufo-glimmer-models.service
```

After preparation succeeds, verify discovery and generation through llama-swap:

```sh
curl -fsS http://127.0.0.1:8080/v1/models | jq '.data[] | select(.id == "Muse-Glimmer-1.5-30B")'
curl -fsS http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Muse-Glimmer-1.5-30B","messages":[{"role":"user","content":"Describe a floating crystal palace in two sentences."}],"reasoning_effort":"low","max_tokens":512}'
```

Live GPU, vision, drafting and near-256K context behavior must still be checked
on Cyclops. If rollback disables Glimmer, the revision-pinned downloaded files
remain on disk for reuse; delete them manually only when no model is using them.
