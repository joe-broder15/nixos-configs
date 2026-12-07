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

## Tailscale

`configurations/common/tailscale.nix` joins thinkpad, desktop, and cyclops to the tailnet on every boot. The module points `services.tailscale.authKeyFile` at the sops key `tailscale/auth_key` in `secrets/common.yaml`; the pinned nixpkgs' `tailscaled-autoconnect` unit sends the key only while the node state needs login, so a reusable, preauthorized key makes joining fully automatic — no `tailscale up` in a browser. Node state lives in `/var/lib/tailscale/tailscaled.state` and survives rebuilds, and the stable `100.x` addresses and MagicDNS names (`thinkpad-nixos`, `desktop-nixos`, `cyclops`) come with it. SSH (22) is already open on every host, and cyclops additionally accepts the llama.cpp router's 8080 on `tailscale0` (see Cyclops models). Homelab-proxmox does not import the module yet.

To join a tailnet for the first time: generate a reusable, preauthorized auth key in the admin console (Settings → Keys), add it as `tailscale/auth_key` with `sops secrets/common.yaml`, commit, and switch each host. MagicDNS must be enabled in the admin console for the names to resolve.

## Cyclops models

`configurations/common/ai-stack.nix` is imported by `cyclops` only. Plex, qBittorrent, and the rest of `configurations/common/server.nix` are unchanged. The previous single Qwen3.8-Flash-Next llama.cpp preset is gone; this stack is what cyclops serves instead.

llama.cpp listens on `0.0.0.0:8080` in router mode with `models-max = 3`, so Qwen4-35B-A3B, Qwen3-Embedding-4B, and Kokoro stay loaded together. The package is a temporary `overrideAttrs` of `pkgs.llama-cpp-vulkan` in `configurations/common/ai-stack.nix`, building ggml-org/llama.cpp tag b12973 (commit `59b716523f1ba73be12a9f0f51eb4c072b7fa523`). Remove it when nixpkgs packages llama.cpp >= b12969 (`ggml-org/llama.cpp#33626`). nixpkgs on this pin is still llama.cpp 1.1.0, which cannot load this GGUF. Only cyclops imports that module. A request for Clef or Qwen3-ASR-1.7B, the other two presets, unloads the least recently used idle model. Speech to text waits for that load when Qwen3-ASR-1.7B is not already resident. That package ships without a web UI, so `--path` serves the prebuilt Llama Chat assets for build 12973. The iptables firewall accepts new TCP 8080 connections from `192.168.1.0/24` (not on `wg0`) and from the tailnet on `tailscale0` (see Tailscale below). Port 8080 is not in `allowedTCPPorts`. Loopback stays trusted, so nginx still reaches `127.0.0.1:8080`. The router does not set `--api-key`. nginx on 443 still proxies the TLS vhosts to `127.0.0.1`. llama.cpp and Open WebUI turn proxy buffering off, use a one-hour proxy read and send timeout, and allow a `1024m` request body. Open WebUI also upgrades `/ws/socket.io`. Forwarded headers come from `recommendedProxySettings`. Workstations reach the router as `http://cyclops.local:8080` (`cyclops.local` in `configurations/common/hosts.nix`).

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| llama.cpp router | `0.0.0.0` | 8080 | `https://llama.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| SearXNG | `127.0.0.1` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |
| ComfyUI | `127.0.0.1` | 8188 | `https://comfyui.local.clubtropicalexcellent.vip` |
| OpenChamber | `127.0.0.1` | 3000 | `https://openchamber.local.clubtropicalexcellent.vip` |

ComfyUI is `configurations/cyclops/comfyui.nix`. nginx proxies that hostname to `127.0.0.1:8188`. Port 8188 is not in `allowedTCPPorts`. The machine is `cyclops.local` (`192.168.1.184` in `configurations/common/hosts.nix`). State is `/var/lib/comfyui` (`models`, `custom_nodes`, `input`, `output`, `user`). Qwen3-TTS weights download on first use into `/var/lib/comfyui/models/qwen-tts`. Video checkpoints go in `/var/lib/comfyui/models` on the root disk. `comfy` is `configurations/cyclops/comfy-cli.nix` (PyPI comfy-cli 1.29.0). `comfy model` reads and writes `/var/lib/comfyui/models`, and `comfy run` talks to `http://127.0.0.1:8188`. The `user` account is in the `comfyui` group. `comfy node install` uses pip at runtime; custom nodes stay in Nix.

OpenChamber is `configurations/cyclops/openchamber.nix`. nginx proxies that hostname to `127.0.0.1:3000`. Port 3000 is not in `allowedTCPPorts`. State is `/var/lib/openchamber`. The UI password is sops key `openchamber/ui_password` in `secrets/common.yaml`. The package is the official OpenChamber flake (`github:openchamber/openchamber/v2.8.2`), which bundles OpenCode 2.4.3. That CLI reads `OPENCODE_CONFIG` and uses llama.cpp at `http://127.0.0.1:8080/v1` with model `Qwen4-35B-A3B` and `limit.context` 524288.

On port 8080 the router picks the model from the `model` field. A transcription request is multipart form data. The router reads the `model` field and forwards the file to that preset.

| Use | `model` | Endpoint |
| --- | --- | --- |
| Chat | `Qwen4-35B-A3B` | `POST /v1/chat/completions` (images via its Q8_0 projector) |
| Embeddings | `Qwen3-Embedding-4B` | `POST /v1/embeddings` (`pooling = last`) |
| Decisions | `Clef` | `POST /v1/systemone` (Clef-Flash weights; not a chat model; images via its Q8_0 projector) |
| Speech to text | `Qwen3-ASR-1.7B` | `POST /v1/audio/transcriptions` (Q8_0 audio projector; `response_format` `json`) |
| Speech | `Kokoro-82M` | `POST /v1/audio/speech` (voice `af_heart`, `response_format` `wav` or `pcm`) |

Open WebUI's microphone posts multipart audio to the router at `http://127.0.0.1:8080/v1/audio/transcriptions` with `model` `Qwen3-ASR-1.7B`. The speaker button uses Kokoro on the same router. Document embeddings use `Qwen3-Embedding-4B`. Kokoro rejects OpenAI voice names such as `alloy`. Open WebUI asks for `wav` and transcodes it for playback. llama.cpp 1.1.0 decodes wav, mp3, and flac for transcription. Open WebUI 0.13.4 converts other codecs, such as browser Opus, to mp3 with pydub when ffprobe can read the file. ffmpeg is on the Open WebUI service path.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The rate limiter is off, and there is no local Redis or Valkey. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`. New chats start with the web search toggle on: `DEFAULT_MODEL_METADATA` sets `defaultFeatureIds` to `web_search`. `ENABLE_PERSISTENT_CONFIG` is `False`, so a saved row in Open WebUI's database does not override that.

Each llama.cpp preset sets that model's context. Clef, Qwen3-Embedding-4B, Kokoro, and Qwen3-ASR use the GGUF context length. Qwen4-35B-A3B's GGUF context length is 1048576; the preset sets `ctx-size` to 524288. Qwen4's section sets `cache-ram=0`. b12973 still copies slot state in `prompt_save`, which is the path that aborted on Vulkan in v1.1.0. With the cache off, that copy does not run, and the slot still reuses its own KV prefix. Clef has no KV cache and its decision prompt cannot be chunked, so the prompt has to fit one ubatch; `ctx-size` stays at the GGUF's 262144, while `batch-size` and `ubatch-size` are 4096 — a 262144-token ubatch makes the compute graph reserve about 4.75 TiB and the child fails to load. Qwen3-Embedding-4B is 40960, and its ubatch stays 8192. Qwen4 and Qwen3-Embedding-4B store K and V as q8_0. Kokoro is 512, with the batch and the ubatch at 512. Qwen3-ASR-1.7B is 65536, the `qwen3vl.context_length` value in `Qwen3-ASR-1.7B-Q8_0.gguf`. That file has no `rope.scaling` key. `Qwen/Qwen3-ASR-1.7B` `config.json` sets `text_config.max_position_embeddings` to 65536. K and V for that preset are `q8_0`, and `flash-attn` is `on`. The chat default and the task model in Open WebUI are `Qwen4-35B-A3B`. Qwen4 loads the Q8_0 projector. Clef loads the Clef-Flash Q8_0 projector fetched at build time; Qwen3-ASR loads its Q8_0 projector on first use. The embedding model stays text-only. The GGUF metadata sets thinking-mode sampling (`temp` 1.0, `top_p` 0.95, `top_k` 20). The preset does not override it.

### Weights

llama-server downloads each router model on first use, except Clef: its weights are fetched at build time by sha256-pinned `fetchurl` derivations in `configurations/common/ai-stack.nix`, and the preset names the store paths with `model` and `mmproj`, so the first Clef call only waits for the model to load, not for ~7 GB to download. The other presets set `hf-repo` and `hf-file`. Each projector is an `mmproj-url`. Qwen4's `hf-file` is the first of three shards. b12973 downloads the other two with it, and the loader opens the set from that first shard. The NixOS module sets `LLAMA_CACHE=/var/cache/llama-cpp`. llama.cpp b12973 follows the repository `main` branch. `--hf-repo` accepts `<user>/<model>[:quant]`. The text after `:` is a quant name, not a git commit. The cache checks the HTTP ETag. It does not check a sha256. The bytes are not in the Nix store, except for the two Clef-Flash files, which are. The preset's `[*]` section sets `dedup-cache-models`, so a cached model is omitted from `GET /models` when a preset names the same file. A split is one cache row, the first shard, which is the file the preset names. The preset section name stays the model id. About 44.6 GiB of files (47939679840 bytes):

| Role | Repo | File | Bytes |
| --- | --- | --- | --- |
| Chat | `ggml-org/Qwen4-35B-A3B-GGUF` | `Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf` | 10948032 |
| Chat | `ggml-org/Qwen4-35B-A3B-GGUF` | `Qwen4-35B-A3B-Q4_K_M-00002-of-00003.gguf` | 27989660224 |
| Chat | `ggml-org/Qwen4-35B-A3B-GGUF` | `Qwen4-35B-A3B-Q4_K_M-00003-of-00003.gguf` | 4897230240 |
| Qwen4 vision | `ggml-org/Qwen4-35B-A3B-GGUF` | `mmproj-Qwen4-35B-A3B-Q8_0.gguf` | 614194208 |
| Decisions | `ggml-org/Clef-Flash-GGUF` | `Clef-Flash-Q4_K_M.gguf` | 6732781824 |
| Clef vision | `ggml-org/Clef-Flash-GGUF` | `mmproj-Clef-Flash-Q8_0.gguf` | 624229728 |
| Embeddings | `Qwen/Qwen3-Embedding-4B-GGUF` | `Qwen3-Embedding-4B-Q8_0.gguf` | 4279660224 |
| Speech to text | `ggml-org/Qwen3-ASR-1.7B-GGUF` | `Qwen3-ASR-1.7B-Q8_0.gguf` | 2165035232 |
| Qwen3-ASR audio | `ggml-org/Qwen3-ASR-1.7B-GGUF` | `mmproj-Qwen3-ASR-1.7B-Q8_0.gguf` | 355709376 |
| Text to speech | `ggml-org/Kokoro-82M-GGUF` | `Kokoro-82M-F32.gguf` | 61774240 |
| Kokoro voices | `ggml-org/Kokoro-82M-GGUF` | `mmproj-Kokoro-82M-F16.gguf` | 208456512 |

Kokoro's llama.cpp conversion is published as F32 plus an F16 mmproj. The voices are inside the mmproj. There is no smaller official GGUF in that repo.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. With `models-max = 3`, the router keeps three presets resident. These file sizes do not include the KV cache.

`llama-cpp.service` sets `LimitMEMLOCK=infinity`. Vulkan pinned host memory is mlock'd, and the kernel default is 8 MiB. The 105 GiB ttm cap still applies to GTT, including those host-visible buffers. The unit does not set `MemoryMax`.

| Weights | Bytes | About |
| --- | --- | --- |
| Qwen4-35B-A3B + projector + Qwen3-Embedding-4B + Kokoro + projector | 38061923680 | 35.4 GiB |
| Clef-Flash + projector | 7357011552 | 6.85 GiB |
| Qwen3-ASR-1.7B + projector | 2520744608 | 2.35 GiB (about 2.5 GB) |

The first row is the set that stays loaded when those three are the most recent. A request for Clef or Qwen3-ASR-1.7B unloads the least recently used idle model in that set, then loads the requested weights. Plex and qBittorrent keep using the rest. The on-disk total is about 56.6 GiB because only three presets are loaded at once.

Q4_K_M stays the chat quant. Vulkan on this integrated GPU reports no mmap support, so b12973 turns lazy mode off and the whole GGUF, including the 11520258048-byte n-gram table, is allocated in GTT. The published card's smaller resident figures assume lazy mode, which this GPU does not use. ComfyUI's budget in this arithmetic is 24G (24000000000 bytes), which is `MemoryMax` in `configurations/cyclops/comfyui.nix`.

Qwen4's cache at `ctx-size` 524288 is 7394951168 bytes (6.89 GiB). Ten full-attention layers store K and V as q8_0 (2 KV heads, head dim 256, 34 bytes per 32 values). The same ten layers store a q8_0 indexer key (128 by 2, no V). Thirty Gated DeltaNet layers store a fixed F32 state for 4 sequences, 264634368 bytes, which does not grow with context. Qwen3-Embedding-4B's q8_0 cache at 40960 is 3208642560 bytes (2.99 GiB): 36 layers, 8 KV heads, head dim 128. Kokoro has no KV cache. The reserved compute graphs are one ubatch, not the full context: Qwen4's default ubatch is 512, the embedding preset's ubatch is 8192, and Kokoro's is 512. Flash attention and QSA do not allocate an n_ctx score matrix, so those buffers do not grow when the context goes from 262144 to 524288. An upper bound is 1968177152 bytes (1.83 GiB): Qwen4 logits at 512 by 248320 f32 plus the live hyper-connection tensors (659554304), the embedding FFN gate, up, and residual together at ubatch 8192 (1174405120), and 134217728 for Kokoro. Those caches and graphs, the 35.4 GiB of resident files, the 4 GiB fit target, and ComfyUI's 24G come to 78928661856 bytes, 73.51 GiB of the 105 GiB cap, leaving 33814229664 bytes (31.49 GiB).

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget.
2. Leave at least 70 GiB free on `/`. llama.cpp writes its cache under `/var/cache/llama-cpp`.
3. The listed repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. llama-server reads `HF_TOKEN`.
4. The first request for a model waits while that model downloads. Delete `/var/cache/llama-cpp` to fetch the router models again. This switch does not delete `/var/lib/models`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
