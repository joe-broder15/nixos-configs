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

llama.cpp (`pkgs.llama-cpp-vulkan`, nixpkgs 1.1.0) listens on `0.0.0.0:8080` in router mode with `models-max = 3`, so Inkling, Qwen3-Embedding-4B, and Kokoro stay loaded together. A request for Clef, the fourth preset, unloads the least recently used idle model. That package ships without a web UI, so `--path` serves the prebuilt Llama Chat assets for build 12359. whisper.cpp stays loaded on its own. llama.cpp opens TCP 8080. The other services in this stack do not open a firewall port. The router does not set `--api-key`, so any host that can reach port 8080 can call the API. `settings.api-key` is the module's `--api-key` and is not set. nginx on 443 still proxies the TLS vhosts to `127.0.0.1`, with a one-hour read timeout. Workstations reach the router as `http://cyclops.local:8080` (`cyclops.local` in `configurations/common/hosts.nix`).

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| llama.cpp router | `0.0.0.0` | 8080 | `https://llama.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| whisper.cpp | `127.0.0.1` | 8084 | `https://whisper.local.clubtropicalexcellent.vip` |
| SearXNG | `127.0.0.1` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |

On port 8080 the router picks the model from the JSON `model` field:

| Use | `model` | Endpoint |
| --- | --- | --- |
| Chat | `Inkling-2-Mini` | `POST /v1/chat/completions` (images via its Q8_0 projector) |
| Embeddings | `Qwen3-Embedding-4B` | `POST /v1/embeddings` (`pooling = last`) |
| Decisions | `Clef` | `POST /v1/systemone` (not a chat model; images via its Q8_0 projector) |
| Speech | `Kokoro-82M` | `POST /v1/audio/speech` (voice `af_heart`, `response_format` `wav` or `pcm`) |

Whisper accepts `POST /v1/audio/transcriptions` as multipart form data with a `file` field. `--convert` runs the upload through ffmpeg, so WebM from a browser works. Open WebUI's microphone and speaker buttons point at these endpoints, and its document embeddings use `Qwen3-Embedding-4B` on the same router. Kokoro rejects OpenAI voice names such as `alloy`. Open WebUI asks for `wav` and transcodes it for playback.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The limiter uses a local Redis. `127.0.0.1` is on the limiter pass list so Open WebUI is not capped at 4 JSON requests per hour. Other clients keep the built-in limits. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`.

Each llama.cpp preset uses that model's GGUF context length. Inkling is 1048576. Clef has no KV cache, so `ctx-size`, `batch-size`, and `ubatch-size` are all 262144. Qwen3-Embedding-4B is 40960, and its ubatch stays 8192. Inkling and Qwen3-Embedding-4B store K and V as q8_0. Kokoro is 512, with the batch and the ubatch at 512. whisper.cpp does not take a context size: the GGML file fixes the audio context at 1500 and the text context at 448. The chat default in Open WebUI stays `Inkling-2-Mini`. Inkling and Clef each load the Q8_0 vision projector from their own repo. The embedding model stays text-only.

### Weights

llama-server downloads each router model on first use. The preset sets `hf-repo` and `hf-file`. Each projector is an `mmproj-url`. The NixOS module sets `LLAMA_CACHE=/var/cache/llama-cpp`. llama.cpp 1.1.0 follows the repository `main` branch. `--hf-repo` accepts `<user>/<model>[:quant]`. The text after `:` is a quant name, not a git commit. The cache checks the HTTP ETag. It does not check a sha256. whisper.cpp uses the packaged `whisper-cpp-download-ggml-model large-v3-turbo` script and stores `ggml-large-v3-turbo.bin` in `/var/lib/whisper-cpp`. That script also follows `resolve/main` and skips a file that is already present. It does not check a hash. The bytes are not in the Nix store. About 41.3 GiB of files (44317681515 bytes):

| Role | Repo | File | Bytes |
| --- | --- | --- | --- |
| Chat | `ggml-org/Inkling-2-Mini-GGUF` | `Inkling-2-Mini-IQ4_NL.gguf` | 17627940768 |
| Inkling vision | `ggml-org/Inkling-2-Mini-GGUF` | `mmproj-Inkling-2-Mini-Q8_0.gguf` | 345910944 |
| Decisions | `ggml-org/Clef-GGUF` | `Clef-Q4_K_M.gguf` | 19540136096 |
| Clef vision | `ggml-org/Clef-GGUF` | `mmproj-Clef-Q8_0.gguf` | 629247456 |
| Embeddings | `Qwen/Qwen3-Embedding-4B-GGUF` | `Qwen3-Embedding-4B-Q8_0.gguf` | 4279660224 |
| Speech to text | `ggerganov/whisper.cpp` | `ggml-large-v3-turbo.bin` | 1624555275 |
| Text to speech | `ggml-org/Kokoro-82M-GGUF` | `Kokoro-82M-F32.gguf` | 61774240 |
| Kokoro voices | `ggml-org/Kokoro-82M-GGUF` | `mmproj-Kokoro-82M-F16.gguf` | 208456512 |

Kokoro's llama.cpp conversion is published as F32 plus an F16 mmproj. The voices are inside the mmproj. There is no smaller official GGUF in that repo.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. With `models-max = 3`, the router keeps Inkling (17627940768 bytes plus its 345910944 byte projector), Qwen3-Embedding-4B (4279660224 bytes), and Kokoro (61774240 bytes plus its 208456512 byte projector) resident: 22523742688 bytes, about 21.0 GiB of files. Clef plus its projector is 20169383552 bytes (about 18.8 GiB) and is loaded by unloading whichever of those three was used least recently. Whisper's 1624555275 bytes (about 1.5 GiB) stay mapped on their own. Plex and qBittorrent keep using the rest. The on-disk total is about 41.3 GiB because Clef is not loaded with the other three.

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget.
2. Leave at least 50 GiB free on `/`. llama.cpp writes its cache under `/var/cache/llama-cpp`. Whisper writes its model under `/var/lib/whisper-cpp`.
3. The listed repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. llama-server reads `HF_TOKEN`. The whisper download script on this NixOS package uses wget and does not send that token.
4. The first request for a llama.cpp model waits while that model downloads. Whisper downloads when `whisper-cpp.service` starts. Delete `/var/cache/llama-cpp` to fetch the router models again. Delete `/var/lib/whisper-cpp/ggml-large-v3-turbo.bin` to fetch the whisper model again. This switch does not delete `/var/lib/models`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
