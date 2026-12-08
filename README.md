# nixos-configs

NixOS and Home Manager configs for this homelab, built as a flake.

`flake.nix` pairs a software module with a hardware file:

| Output | Software | Hardware | Hostname |
| --- | --- | --- | --- |
| `homelab-proxmox` | `configurations/homelab/configuration.nix` | `hardware/homelab-proxmox.nix` | `homelab-nixos` |
| `cyclops` | `configurations/cyclops/configuration.nix` | `hardware/cyclops.nix` | `cyclops` |
| `thinkpad` | `configurations/thinkpad/configuration.nix` | `hardware/thinkpad.nix` | `thinkpad-nixos` |
| `desktop` | `configurations/desktop/configuration.nix` | `hardware/desktop.nix` | `desktop-nixos` |

cyclops and the Proxmox homelab import `configurations/common/server.nix` (packages, Plex, qBittorrent, ClamAV, firewall, user, proxy, Homer, and DDNS). Hostname, boot loader, and WireGuard stay in each host file. ThinkPad and desktop import `configurations/common/workstation.nix`; Firefox is ThinkPad-only, and desktop adds the NVIDIA driver and DualShock udev rules.

## Rebuild

```sh
sudo nixos-rebuild switch --flake /path/to/nixos-configs#homelab-proxmox
sudo nixos-rebuild switch --flake /path/to/nixos-configs#cyclops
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

NixOS generates `/etc/nix/nix.conf`, so don't edit that file. The first rebuild passes the setting on the command instead:

```sh
sudo NIX_CONFIG="experimental-features = nix-command flakes" nixos-rebuild switch --flake <path>#cyclops
```

`configurations/common/base.nix` sets `nix.settings.experimental-features` for every host, so that switch writes flakes into the generated `nix.conf` and later rebuilds don't need `NIX_CONFIG`.

Unfree packages (Resilio, the NVIDIA driver, and others) are allowed by `nixpkgs.config.allowUnfree` in that same file, so they apply on the first switch too. To install an unfree package with the Nix CLI before that switch, create `~/.config/nixpkgs/config.nix`:

```nix
{ allowUnfree = true; }
```

### Age keys

Secrets in `secrets/common.yaml` are decrypted with the host's SSH ed25519 key. `configurations/common/crypto.nix` generates `/etc/ssh/ssh_host_ed25519_key` and points sops-nix at it. A new host cannot decrypt that file until its public key is a recipient.

On the new machine, create the key if it is not there yet, then print the Age recipient:

```sh
sudo ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
NIX_CONFIG="experimental-features = nix-command flakes" \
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

## Cyclops models

`configurations/common/ai-stack.nix` is imported by `cyclops` only. Plex, qBittorrent, and the rest of `configurations/common/server.nix` are unchanged. The llama.cpp stack is gone; cyclops now runs its models on gufo (github:gufo-org/gufo), the open-source Strix Halo inference engine. gufo is not in nixpkgs, so `flake.nix` pins it as the `gufo` input at tag `v0.40.0` and passes it to cyclops as a specialArg. Its prebuilt package and ROCm 10.1 / gfx1151 closure come from `gufo.cachix.org`, which `ai-stack.nix` trusts through `nix.settings` and the flake's `nixConfig`.

gufo serves one model per process, so each model is its own `gufo serve` systemd unit on its own port; there is no multi-model router. A oneshot `gufo-models.service` runs `gufo model install <id>` for each extension model into `GUFO_MODELS_DIR` (`/var/lib/gufo/models`) before the servers start. gufo pins every model's files by Hugging Face revision and sha256, downloads in parallel, resumes, and reuses files already present, so that unit is idempotent. The extension serve units are passed the model id and gufo resolves it from `GUFO_MODELS_DIR`. The abliterated LLM takes the first shard's path, and the TTS unit takes a Nix store directory (see Weights below).

| Unit | Model | Served name | Bind | Port | Main endpoint |
| --- | --- | --- | --- | --- | --- |
| `gufo-llm` | `qwen4-35b-a3b-q4` | `Qwen4-35B-A3B` | `0.0.0.0` | 8080 | `POST /v1/chat/completions` (text and images, MTP drafting) |
| `gufo-llm-abliterated` | first shard under `/var/lib/gufo/models/qwen4-35b-a3b-abliterated/UD-Q4_K_XL/` | `qwen4-35b-a3b-abliterated-q4` | `0.0.0.0` | 8084 | `POST /v1/chat/completions` (text and images, MTP drafting). Not tested in gufo. |
| `gufo-embedding` | `embeddinggemma-2` | `embeddinggemma-2` | `127.0.0.1` | 8090 | `POST /v1/embeddings` |
| `gufo-rerank` | `qwen3-reranker-0.6b` | `qwen3-reranker-0.6b` | `127.0.0.1` | 8091 | `POST /v1/rerank` |
| `gufo-asr` | `qwen3-asr` | `qwen3-asr` | `127.0.0.1` | 8092 | `POST /v1/audio/transcriptions` |
| `gufo-tts` | Qwen3-TTS CustomVoice (Nix store) | `qwen3-tts` | `127.0.0.1` | 8093 | `POST /v1/audio/speech` |

Only the two LLM units listen beyond loopback. The iptables firewall accepts new TCP 8080 and 8084 connections only from `192.168.1.0/24` and not on `wg0`, and those ports are not in `allowedTCPPorts`. Loopback stays trusted, so nginx reaches `127.0.0.1`. gufo has no API key; the firewall, not a key, limits who can connect.

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| gufo LLM | `0.0.0.0` | 8080 | `https://gufo.local.clubtropicalexcellent.vip` |
| gufo LLM (abliterated) | `0.0.0.0` | 8084 | `https://gufo-abliterated.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| SearXNG | `127.0.0.1` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |
| ComfyUI | `127.0.0.1` | 8188 | `https://comfyui.local.clubtropicalexcellent.vip` |
| OpenChamber | `127.0.0.1` | 3000 | `https://openchamber.local.clubtropicalexcellent.vip` |

ComfyUI is `configurations/cyclops/comfyui.nix`. nginx proxies that hostname to `127.0.0.1:8188`. Port 8188 is not in `allowedTCPPorts`. The machine is `cyclops.local` (`192.168.1.184` in `configurations/common/hosts.nix`). State is `/var/lib/comfyui` (`models`, `custom_nodes`, `input`, `output`, `user`). Qwen3-TTS weights download on first use into `/var/lib/comfyui/models/qwen-tts`. Video checkpoints go in `/var/lib/comfyui/models` on the root disk. `comfy` is `configurations/cyclops/comfy-cli.nix` (PyPI comfy-cli 1.29.0). `comfy model` reads and writes `/var/lib/comfyui/models`, and `comfy run` talks to `http://127.0.0.1:8188`. The `user` account is in the `comfyui` group. `comfy node install` uses pip at runtime; custom nodes stay in Nix. ComfyUI-Manager is on via `--enable-manager` with nixpkgs' `python3Packages.comfyui-manager`. Its dialog manages custom nodes only — installs clone into `/var/lib/comfyui/custom_nodes` — and models are fetched on the server with `comfy model download` or scp into `models/`, because the dialog has no model registry (that lives only in the legacy menu, which would swap the dialog out). The Python env is a read-only store path, so a node's pip dependencies must be added to `extraPackages` in the module.

OpenChamber is `configurations/cyclops/openchamber.nix`. nginx proxies that hostname to `127.0.0.1:3000`. Port 3000 is not in `allowedTCPPorts`. State is `/var/lib/openchamber`. The UI password is sops key `openchamber/ui_password` in `secrets/common.yaml`. The package is the official OpenChamber flake (`github:openchamber/openchamber/v2.8.2`), which bundles OpenCode 2.4.3. That CLI reads `OPENCODE_CONFIG` and uses the gufo provider at `http://127.0.0.1:8080/v1` with model `Qwen4-35B-A3B` and `limit.context` 524288. A second provider, `gufo-abliterated`, points at `http://127.0.0.1:8084/v1` with model `qwen4-35b-a3b-abliterated-q4` and `limit.context` 262144. The default model stays `Qwen4-35B-A3B`. The old Clef decision model is gone, so `OPENCHAMBER_JEV_URL`/`OPENCHAMBER_JEV_MODEL` are no longer set; without enterprise mode, classification defaults to off and there is no custom decision endpoint.

There is no model-field routing anymore: each gufo unit serves one model on one port (the table above), and a client picks the model by the port and served name it connects to.

Open WebUI's microphone posts multipart audio to the gufo ASR unit at `http://127.0.0.1:8092/v1/audio/transcriptions` with `model` `qwen3-asr`. The speaker button uses the gufo TTS unit at `http://127.0.0.1:8093/v1/audio/speech` with voice `ryan`: the unit serves the CustomVoice variant, and `GET /v1/audio/voices` lists its nine speakers with lowercase ids (aiden, dylan, eric, ono_anna, ryan, serena, sohee, uncle_fu, vivian). Document embeddings use `embeddinggemma-2` at `http://127.0.0.1:8090/v1`. gufo serves `wav` and `pcm`, not mp3, so Open WebUI asks for `wav` and transcodes it for playback. gufo's ASR reads wav, FLAC, mp3, Ogg and WebM. Open WebUI 0.13.4 converts other codecs, such as browser Opus, to mp3 with pydub when ffprobe can read the file. ffmpeg is on the Open WebUI service path.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The rate limiter is off, and there is no local Redis or Valkey. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`. New chats start with the web search toggle on: `DEFAULT_MODEL_METADATA` sets `defaultFeatureIds` to `web_search`. `ENABLE_PERSISTENT_CONFIG` is `False`, so a saved row in Open WebUI's database does not override that.

The LLM unit runs Qwen4-35B-A3B with `--context 524288` (half of that GGUF's 1048576 `context_length`, matching the OpenCode configs' `limit.context`), `--speculative mtp` (the MTP head is built into the Q4 weights, so no separate draft file), and `--sessions 2`. The abliterated unit runs the same flags with `--sessions 1` and `--context 262144`. The embedding, rerank, ASR and TTS units run their models with gufo's defaults.

### Weights

The four extension models live in `/var/lib/gufo/models`, not in the Nix store. The `gufo-models.service` oneshot runs `gufo model install` for each of their ids. gufo pins each model's files to a Hugging Face revision with per-file size and sha256, downloads over parallel connections, resumes after an interruption, and reuses files already present. EmbeddingGemma 2, Qwen3-Reranker and Qwen3-ASR are BF16 safetensors checkpoints; Qwen4-35B-A3B is a sharded Q4 GGUF whose built-in MTP head and image projector `gufo model install` fetches as default companions. `gufo model update` moves an installed model to the files a newer gufo pins; deleting a model's directory under `/var/lib/gufo/models` re-fetches it.

The abliterated Qwen4 GGUF is the other runtime download. It is not a gufo extension id, and at about 36 GB it is not a Nix store `fetchurl` (the official LLM is already fetched at runtime). `gufo-abliterated-models.service` downloads `SC117/Qwen4-35B-A3B-abliterated-UD-GGUF` at commit `adc42b50ad912f36717a5c8836bd1922a18caac7` into `/var/lib/gufo/models/qwen4-35b-a3b-abliterated/UD-Q4_K_XL/`, checks sha256, and hardlinks shard 2 and `mmproj-BF16.gguf` from the official install when those files match (they are the unsloth bytes gufo pins). `gufo-llm-abliterated` passes the first shard to `--model`. This model has not been loaded in gufo.

Text to speech is fetched at build time. gufo's built-in `qwen3-tts` id offers only the Base variant, which clones voices from a reference recording — every speech request would need `reference_audio` and there is no default voice. The stack serves the CustomVoice variant instead, whose checkpoint ships nine fixed speakers, and no gufo extension offers it. Its weights (`Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`, about 4.5 GB) are therefore fetched at build time with sha256-pinned `fetchurl` from one immutable Hugging Face commit and assembled into a Nix store directory (`qwen3TtsCustomVoice` in `ai-stack.nix`) that `gufo serve tts --model` serves; gufo detects the variant from the directory. A Base variant installed by an earlier configuration stays unused under `/var/lib/gufo/models` until removed with `gufo model remove qwen3-tts`.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. Unlike the old router, which kept three presets resident with LRU eviction, the gufo units are resident at the same time, so their weights, KV caches and compute buffers count against this cap together with ComfyUI. Each gufo unit sets `LimitMEMLOCK=infinity` (gufo mlocks GPU buffers and the kernel default RLIMIT_MEMLOCK is 8 MiB) and `Restart=on-failure` (gufo exits with status 75 when the GPU driver resets). The units do not set `MemoryMax`. If memory gets tight while gufo and ComfyUI run together, lower `--sessions` on the LLM unit or ComfyUI's `--reserve-vram` and `MemoryMax` in `configurations/cyclops/comfyui.nix`.

The abliterated unit is a second copy of the Qwen4 weights, one session at 262144 tokens. Each Q4 GGUF is 33.749 GiB on disk; gufo's upload re-encode adds about 1.690 GiB, and each process also uploads the 0.841 GiB mmproj. KV is 22528 bytes per token with MTP (10 full-attention layers plus the MTP block, fp16, 2 kv heads, head dim 256). The official unit's two 524288-token sessions are 22 GiB of KV plus 0.688 GiB of pooled keys. This unit's one 262144-token session is 5.5 GiB of KV plus 0.172 GiB of pooled keys. Both weight sets on the GPU (70.878 GiB), both mmprojs (1.682), both full KV caches (22 + 5.5), both pooled-key sets (0.688 + 0.172), the auxiliary models (~11.1 GiB) and ComfyUI's 24 GiB working set are about 136 GiB, about 31 GiB over the 105 GiB cap. Leaving the auxiliary models out of that sum (the two LLMs, their KV, and ComfyUI only) is about 125 GiB, still about 20 GiB over. The second weight set is what misses. KV is demand-mapped, so an empty official session holds 0.688 GiB of pooled keys rather than 22 GiB; that case plus this unit filled to 262144, both weight sets, the auxiliary models and ComfyUI's 24 GiB is about 114 GiB, about 9 GiB over. Do not run both LLMs at full context together with ComfyUI.

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget.
2. The first rebuild that introduces gufo must trust its Cachix: the substituter is not in the generated `/etc/nix/nix.conf` until that rebuild activates, so run it as `sudo nixos-rebuild switch --flake .#cyclops --accept-flake-config`. After it activates, `nix.conf` carries the substituter and later rebuilds (including `scripts/rebuild.sh`) need no flag.
3. Leave enough free space on `/` for the model weights under `/var/lib/gufo/models` (on the order of 30 GiB across the original models, plus about 25 GiB for the abliterated shard 1; shard 2 and mmproj are hardlinked from the official install when the hashes match) plus gufo's cache. `gufo-models.service` downloads the extension models on first boot. `gufo-abliterated-models.service` runs after it and downloads the abliterated shard. The first request waits for that download and the model load.
4. The model repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. `gufo model install` and the abliterated fetch read `HF_TOKEN`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
