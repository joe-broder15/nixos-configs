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

`configurations/common/ai-stack.nix` is imported by `cyclops` only. Plex, qBittorrent, and the rest of `configurations/common/server.nix` are unchanged. The previous single Qwen3.8-Flash-Next llama.cpp preset is gone; this stack is what cyclops serves instead.

llama.cpp (`pkgs.llama-cpp-vulkan`, nixpkgs 1.1.0) listens on `0.0.0.0:8080` in router mode with `models-max = 3`, so Inkling, Qwen3-Embedding-4B, and Qwen3-TTS stay loaded together. A request for Clef or Qwen3-ASR-1.7B, the other two presets, unloads the least recently used idle model. Speech to text waits for that load when Qwen3-ASR-1.7B is not already resident. That package ships without a web UI, so `--path` serves the prebuilt Llama Chat assets for build 12359. The iptables firewall accepts new TCP 8080 connections only from `192.168.1.0/24` and not on `wg0`. Port 8080 is not in `allowedTCPPorts`. Loopback stays trusted, so nginx still reaches `127.0.0.1:8080`. The router does not set `--api-key`. nginx on 443 still proxies the TLS vhosts to `127.0.0.1`. llama.cpp and Open WebUI turn proxy buffering off, use a one-hour proxy read and send timeout, and allow a `1024m` request body. Open WebUI also upgrades `/ws/socket.io`. Forwarded headers come from `recommendedProxySettings`. Workstations reach the router as `http://cyclops.local:8080` (`cyclops.local` in `configurations/common/hosts.nix`).

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| llama.cpp router | `0.0.0.0` | 8080 | `https://llama.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| SearXNG | `127.0.0.1` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |
| ComfyUI | `127.0.0.1` | 8188 | `https://comfyui.local.clubtropicalexcellent.vip` |

ComfyUI is `configurations/cyclops/comfyui.nix`. nginx proxies that hostname to `127.0.0.1:8188`. Port 8188 is not in `allowedTCPPorts`. The machine is `cyclops.local` (`192.168.1.184` in `configurations/common/hosts.nix`). State is `/var/lib/comfyui` (`models`, `custom_nodes`, `input`, `output`, `user`). Qwen3-TTS weights download on first use into `/var/lib/comfyui/models/qwen-tts`. Video checkpoints go in `/var/lib/comfyui/models` on the root disk.

On port 8080 the router picks the model from the `model` field. A transcription request is multipart form data. The router reads the `model` field and forwards the file to that preset.

| Use | `model` | Endpoint |
| --- | --- | --- |
| Chat | `Inkling-2-Mini` | `POST /v1/chat/completions` (images via its Q8_0 projector) |
| Embeddings | `Qwen3-Embedding-4B` | `POST /v1/embeddings` (`pooling = last`) |
| Decisions | `Clef` | `POST /v1/systemone` (not a chat model; images via its Q8_0 projector) |
| Speech to text | `Qwen3-ASR-1.7B` | `POST /v1/audio/transcriptions` (Q8_0 audio projector; `response_format` `json`) |
| Speech | `Qwen3-TTS` | `POST /v1/audio/speech` (`response_format` `wav` or `pcm`; speaker clip in `speaker_ref_b64`) |

Open WebUI's microphone posts multipart audio to the router at `http://127.0.0.1:8080/v1/audio/transcriptions` with `model` `Qwen3-ASR-1.7B`. The speaker button uses Qwen3-TTS on the same router. Document embeddings use `Qwen3-Embedding-4B`. The Base GGUF has no named voices, so the `voice` field (`reference`) is ignored. Open WebUI also sends `speaker_ref_b64` (Qwen's `clone.wav`) and `speaker_ref_text` (that clip's transcript). Open WebUI asks for `wav` and transcodes it for playback. llama.cpp 1.1.0 decodes wav, mp3, and flac for transcription. Open WebUI 0.13.4 converts other codecs, such as browser Opus, to mp3 with pydub when ffprobe can read the file. ffmpeg is on the Open WebUI service path.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The rate limiter is off, and there is no local Redis or Valkey. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`. New chats start with the web search toggle on: `DEFAULT_MODEL_METADATA` sets `defaultFeatureIds` to `web_search`. `ENABLE_PERSISTENT_CONFIG` is `False`, so a saved row in Open WebUI's database does not override that.

Each llama.cpp preset sets that model's context. Clef, Qwen3-Embedding-4B, Qwen3-TTS, and Qwen3-ASR use the GGUF context length. Inkling's GGUF context length is 1048576; the preset sets `ctx-size` to 524288. Inkling's section sets `cache-ram=0`. llama.cpp v1.1.0 aborts in `prompt_save` while copying slot KV into the RAM prompt cache on Vulkan. With the cache off, that copy does not run, and the slot still reuses its own KV prefix. Clef has no KV cache, so `ctx-size`, `batch-size`, and `ubatch-size` are all 262144. Qwen3-Embedding-4B is 40960, and its ubatch stays 8192. Inkling, Qwen3-Embedding-4B, and Qwen3-TTS store K and V as q8_0. Qwen3-TTS is 32768, the `qwen3tts.context_length` value in `Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf`. Its head dim is 128. Qwen3-ASR-1.7B is 65536, the `qwen3vl.context_length` value in `Qwen3-ASR-1.7B-Q8_0.gguf`. That file has no `rope.scaling` key. `Qwen/Qwen3-ASR-1.7B` `config.json` sets `text_config.max_position_embeddings` to 65536. K and V for that preset are `q8_0`, and `flash-attn` is `on`. The chat default in Open WebUI stays `Inkling-2-Mini`. Inkling, Clef, Qwen3-ASR, and Qwen3-TTS each load the Q8_0 projector from their own repo. The embedding model stays text-only. Qwen3-TTS speaks English unless a request sets `lang`. The preset's `tts-lang` is `en`.

### Weights

llama-server downloads each router model on first use. The preset sets `hf-repo` and `hf-file`. Each projector is an `mmproj-url`. The NixOS module sets `LLAMA_CACHE=/var/cache/llama-cpp`. llama.cpp 1.1.0 follows the repository `main` branch. `--hf-repo` accepts `<user>/<model>[:quant]`. The text after `:` is a quant name, not a git commit. The cache checks the HTTP ETag. It does not check a sha256. The bytes are not in the Nix store. The preset's `[*]` section sets `dedup-cache-models`, so a GGUF already in that cache is omitted from `GET /models` when a preset names the same file. The preset section name stays the model id. About 44.0 GiB of files (47237937408 bytes):

| Role | Repo | File | Bytes |
| --- | --- | --- | --- |
| Chat | `ggml-org/Inkling-2-Mini-GGUF` | `Inkling-2-Mini-IQ4_NL.gguf` | 17627940768 |
| Inkling vision | `ggml-org/Inkling-2-Mini-GGUF` | `mmproj-Inkling-2-Mini-Q8_0.gguf` | 345910944 |
| Decisions | `ggml-org/Clef-GGUF` | `Clef-Q4_K_M.gguf` | 19540136096 |
| Clef vision | `ggml-org/Clef-GGUF` | `mmproj-Clef-Q8_0.gguf` | 629247456 |
| Embeddings | `Qwen/Qwen3-Embedding-4B-GGUF` | `Qwen3-Embedding-4B-Q8_0.gguf` | 4279660224 |
| Speech to text | `ggml-org/Qwen3-ASR-1.7B-GGUF` | `Qwen3-ASR-1.7B-Q8_0.gguf` | 2165035232 |
| Qwen3-ASR audio | `ggml-org/Qwen3-ASR-1.7B-GGUF` | `mmproj-Qwen3-ASR-1.7B-Q8_0.gguf` | 355709376 |
| Text to speech | `ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF` | `Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf` | 1847874400 |
| Qwen3-TTS audio | `ggml-org/Qwen3-TTS-12Hz-1.7B-Base-GGUF` | `mmproj-Qwen3-TTS-12Hz-1.7B-Base-Q8_0.gguf` | 446422912 |

ggml-org's Qwen3-TTS conversion is the 1.7B Base model. That repo also publishes Q4_K_M and bf16 weights, and a bf16 mmproj. This host uses the Q8_0 pair, 2294297312 bytes (2.14 GiB, about 2.3 GB). The speaker clip is not in that repo. It is Qwen's `clone.wav`, fetched by hash into the Open WebUI speech params.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. With `models-max = 3`, the router keeps three presets resident. These file sizes do not include the KV cache.

`llama-cpp.service` sets `LimitMEMLOCK=infinity`. Vulkan pinned host memory is mlock'd, and the kernel default is 8 MiB. The 105 GiB ttm cap still applies to GTT, including those host-visible buffers. The unit does not set `MemoryMax`.

| Weights | Bytes | About |
| --- | --- | --- |
| Inkling + projector + Qwen3-Embedding-4B + Qwen3-TTS + projector | 24547809248 | 22.9 GiB |
| Clef + projector | 20169383552 | 18.8 GiB |
| Qwen3-ASR-1.7B + projector | 2520744608 | 2.35 GiB (about 2.5 GB) |

The first row is the set that stays loaded when those three are the most recent. A request for Clef or Qwen3-ASR-1.7B unloads the least recently used idle model in that set, then loads the requested weights. Plex and qBittorrent keep using the rest. The on-disk total is about 44.0 GiB because only three presets are loaded at once. Qwen3-TTS also allocates a 32768-token q8_0 KV cache while it is resident. That still fits in the 105 GiB cap, so `models-max` stays 3.

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget.
2. Leave at least 50 GiB free on `/`. llama.cpp writes its cache under `/var/cache/llama-cpp`.
3. The listed repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. llama-server reads `HF_TOKEN`.
4. The first request for a model waits while that model downloads. Delete `/var/cache/llama-cpp` to fetch the router models again. This switch does not delete `/var/lib/models`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
