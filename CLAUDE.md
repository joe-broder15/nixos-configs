# NixOS Configurations

This repo defines NixOS configurations for homelab machines, built with flakes.

Read `FEATURE_MAP.md` first. It indexes invariants, flake wiring, features, edit targets, and sops key owners. Maintain it by invoking the `autodoc` agent (`.claude/agents/autodoc.md`); that agent rewrites only `FEATURE_MAP.md` and checks the result with `python3 scripts/check-feature-map.py`.

## Code comments

Code files in this repository must not contain comments. That covers Nix (`*.nix`), shell scripts (`*.sh` and any other file with a `sh` or `bash` shebang, including `.githooks/pre-commit`), Python (`*.py`), and YAML (`*.yml` / `*.yaml`, including `.github/workflows/` and `.sops.yaml`). `scripts/check-no-comments.py` enforces the rule, and `.github/workflows/flake-check.yml` runs it and then `scripts/check-feature-map.py` on pull requests and on pushes to `main`. Do not add either check to `flake.nix`.

The check follows the language lexer. It rejects Nix `#` line comments and `/* ... */` block comments (a block comment ends at the first `*/`, as Nix does), shell `#` comments, Python `#` comments, and YAML `#` comments. It leaves `#` inside strings, including Nix indented strings, URLs, and hex colors. It leaves shell `${#...}` and `${var#pattern}`, and it leaves shebang lines (`#!...`). Markdown (`*.md`), everything under `secrets/`, and `flake.lock` are outside the rule.

## Layout

- `configurations/` — software/service configs, grouped by host.
- `hardware/` — generated per-machine hardware scans, one file per machine, separate from the software configs.
- `home/` — zircon Home Manager profile as 11 module files (`home/zircon.nix` plus the ten modules it imports), not one file per user.
- `flake.nix` — pairs each host's software module with that host's file under `hardware/` into a `nixosConfiguration`, and exposes Home Manager configs as `homeConfigurations`.
- `scripts/` — deployment helpers, `scripts/check-no-comments.py`, and `scripts/check-feature-map.py`.

Hermes Agent keeps its own nixpkgs pin because this repo's nixpkgs does not build the packages this flake uses: cyclops takes `hermes-agent` at tag v1.0.8 as the `hermesAgent` specialArg and runs the `messaging` package, and zircon Home Manager takes the same input as `hermesAgent` in `homeExtraSpecialArgs` and installs the `default` package (`hermes` CLI) and Hermes Desktop through `home/hermes.nix`, with the local daemon disabled for remote Desktop connections.

## Agents

- **autodoc** (`.claude/agents/autodoc.md`) — Maintains `FEATURE_MAP.md` only. Incremental mode uses `git diff --name-status <base>...HEAD`; full reconcile rebuilds the map from the tree. It does not edit code, `home/alias.nix`, `README.md`, or the body of `CLAUDE.md`. It verifies with `python3 scripts/check-feature-map.py`. Invoke it after changes that add, remove, rename, or repurpose a file.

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
