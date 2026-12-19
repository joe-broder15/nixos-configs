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

`configurations/common/tailscale.nix` joins thinkpad, desktop, and cyclops to the tailnet on every boot. The module points `services.tailscale.authKeyFile` at the sops key `tailscale/auth_key` in `secrets/common.yaml`; the pinned nixpkgs' `tailscaled-autoconnect` unit sends the key only while the node state needs login, so a reusable, preauthorized key makes joining fully automatic — no `tailscale up` in a browser. Node state lives in `/var/lib/tailscale/tailscaled.state` and survives rebuilds, and the stable `100.x` addresses and MagicDNS names (`thinkpad-nixos`, `desktop-nixos`, `cyclops`) come with it. SSH (22) is already open on every host, and cyclops additionally accepts the gufo servers' 8080 and 8090-8093 on `tailscale0` (see Cyclops models). Homelab-proxmox does not import the module yet.

To join a tailnet for the first time: generate a reusable, preauthorized auth key in the admin console (Settings → Keys), add it as `tailscale/auth_key` with `sops secrets/common.yaml`, commit, and switch each host. MagicDNS must be enabled in the admin console for the names to resolve.

cyclops advertises its own LAN address, `192.168.1.184/32`, as a Tailscale subnet route. `configurations/cyclops/configuration.nix` sets `services.tailscaleRoutes.enable`; thinkpad and desktop import the same module and leave the option at its default, `false`, so they do not advertise the route. With the option on, `configurations/common/tailscale.nix` sets `services.tailscale.useRoutingFeatures` to `"server"` and `services.tailscale.extraSetFlags` to `[ "--advertise-routes=192.168.1.184/32" ]`. Those flags go through `extraSetFlags` so the `tailscaled-set` unit reapplies the route on every boot. The route stays pending until it is approved in the Tailscale admin console: open Machines, select cyclops, choose Edit route settings, and enable the `192.168.1.184/32` subnet route. After that approval, the Conduit iOS app reaches Open WebUI at `https://openwebui.local.clubtropicalexcellent.vip`.

## Cyclops models

`configurations/common/ai-stack.nix` is imported by `cyclops` only. Plex, qBittorrent, and the rest of `configurations/common/server.nix` are unchanged. The llama.cpp stack is gone; cyclops now runs its models on gufo (github:gufo-org/gufo), the open-source Strix Halo inference engine. gufo is not in nixpkgs, so `flake.nix` pins it as the `gufo` input at tag `v0.43.0` and passes it to cyclops as a specialArg. Its prebuilt package and ROCm 10.1 / gfx1151 closure come from `gufo.cachix.org`, which `ai-stack.nix` trusts through `nix.settings` and the flake's `nixConfig`.

gufo serves one model per process. The three chat models share one URL: nixpkgs `services.llama-swap` (v280 at this pin) listens on `0.0.0.0:8080` and starts one `gufo serve llm` child at a time. The embedding, rerank, ASR and TTS units are still their own `gufo serve` processes. A oneshot `gufo-models.service` runs `gufo model install <id>` for each extension model into `GUFO_MODELS_DIR` (`/var/lib/gufo/models`) before the servers start. gufo pins every model's files by Hugging Face revision and sha256, downloads in parallel, resumes, and reuses files already present, so that unit is idempotent. Those serve units take the model id and gufo resolves it from `GUFO_MODELS_DIR`. The abliterated chat model takes the first shard's path, and the TTS unit takes a Nix store directory (see Weights below).

| Unit | Model | Served name | Bind | Port | Main endpoint |
| --- | --- | --- | --- | --- | --- |
| `llama-swap` | `qwen4-35b-a3b-q4`, the abliterated first shard, and NemoChonk Nano Q8_0, one at a time | `Qwen4-35B-A3B`, `qwen4-35b-a3b-abliterated-q4`, or `NemoChonk-Nano-95B-A7B` | `0.0.0.0` | 8080 | `POST /v1/chat/completions` (text and images, MTP drafting). The abliterated model has not been loaded in gufo. |
| `gufo-embedding` | `embeddinggemma-2` | `embeddinggemma-2` | `0.0.0.0` | 8090 | `POST /v1/embeddings` |
| `gufo-rerank` | `qwen3-reranker-0.6b` | `qwen3-reranker-0.6b` | `0.0.0.0` | 8091 | `POST /v1/rerank` |
| `gufo-asr` | `qwen3-asr` | `qwen3-asr` | `0.0.0.0` | 8092 | `POST /v1/audio/transcriptions` |
| `gufo-tts` | Qwen3-TTS CustomVoice (Nix store) | `qwen3-tts` | `0.0.0.0` | 8093 | `POST /v1/audio/speech` |

All gufo servers listen beyond loopback. The iptables firewall accepts new TCP connections to 8080 and 8090-8093 from `192.168.1.0/24` (not on `wg0`) and from the tailnet on `tailscale0` (see Tailscale above), and none of those ports are in `allowedTCPPorts`. Loopback stays trusted, so nginx reaches `127.0.0.1:8080`. Each gufo chat child of llama-swap binds `127.0.0.1` on the port llama-swap assigns. gufo has no API key; the firewall, not a key, limits who can connect. SearXNG binds `0.0.0.0:8888` so the Hermes bridge can reach it; 8888 is not in `allowedTCPPorts`.

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| llama-swap (three chat models) | `0.0.0.0` | 8080 | `https://gufo.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| SearXNG | `0.0.0.0` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |
| ComfyUI | `127.0.0.1` | 8188 | `https://comfyui.local.clubtropicalexcellent.vip` |
| OpenChamber | `127.0.0.1` | 3000 | `https://openchamber.local.clubtropicalexcellent.vip` |
| SillyTavern | `127.0.0.1` | 8000 | `https://sillytavern.local.clubtropicalexcellent.vip` |
| Hermes Webapp | `127.0.0.1` | 9120 | `https://hermes.local.clubtropicalexcellent.vip` |

ComfyUI is `configurations/cyclops/comfyui.nix`. nginx proxies that hostname to `127.0.0.1:8188`. Port 8188 is not in `allowedTCPPorts`. The machine is `cyclops.local` (`192.168.1.184` in `configurations/common/hosts.nix`). State is `/var/lib/comfyui` (`models`, `custom_nodes`, `input`, `output`, `user`). Qwen3-TTS weights download on first use into `/var/lib/comfyui/models/qwen-tts`. Video checkpoints go in `/var/lib/comfyui/models` on the root disk. `comfy` is `configurations/cyclops/comfy-cli.nix` (PyPI comfy-cli 1.29.0). `comfy model` reads and writes `/var/lib/comfyui/models`, and `comfy run` talks to `http://127.0.0.1:8188`. The `user` account is in the `comfyui` group. `comfy node install` uses pip at runtime; custom nodes stay in Nix. ComfyUI-Manager is on via `--enable-manager` with nixpkgs' `python3Packages.comfyui-manager`. Its dialog manages custom nodes only — installs clone into `/var/lib/comfyui/custom_nodes` — and models are fetched on the server with `comfy model download` or scp into `models/`, because the dialog has no model registry (that lives only in the legacy menu, which would swap the dialog out). The Python env is a read-only store path, so a node's pip dependencies must be added to `extraPackages` in the module.

OpenChamber is `configurations/cyclops/openchamber.nix`. nginx proxies that hostname to `127.0.0.1:3000`. Port 3000 is not in `allowedTCPPorts`. State is `/var/lib/openchamber`. The UI password is sops key `openchamber/ui_password` in `secrets/common.yaml`. The package is the official OpenChamber flake (`github:openchamber/openchamber/v2.8.2`), which bundles OpenCode 2.4.3. That CLI reads `OPENCODE_CONFIG` and uses the gufo provider at `http://127.0.0.1:8080/v1` with model `Qwen4-35B-A3B` (`limit.context` 524288), `qwen4-35b-a3b-abliterated-q4` (`limit.context` 262144), and `NemoChonk-Nano-95B-A7B` (`limit.context` 524288, reasoning effort `low`, `high`, or `max`). The default model stays `Qwen4-35B-A3B`. The old Clef decision model is gone, so `OPENCHAMBER_JEV_URL`/`OPENCHAMBER_JEV_MODEL` are no longer set; without enterprise mode, classification defaults to off and there is no custom decision endpoint.

SillyTavern is `configurations/cyclops/sillytavern.nix` (the chat/roleplay frontend for the gufo LLM). nginx proxies that hostname to `127.0.0.1:8000`. Port 8000 is not in `allowedTCPPorts`. State is `/var/lib/SillyTavern`. The package and module are nixpkgs' `services.sillytavern` (1.19.1, already in `module-list.nix`, so no import). The vhost is public, so the login is SillyTavern's own basic auth: username `user`, password from sops key `sillytavern/basic_auth_password` in `secrets/common.yaml`, rendered into an EnvironmentFile so it never enters the Nix store. Two module quirks are worked around: its boolean options render with `toString` (`--listen=1`, `--whitelist=`, which ST's yargs does not read as booleans), so `listen` and `whitelist` are driven through `SILLYTAVERN_LISTEN`/`SILLYTAVERN_WHITELISTMODE` env vars instead; and the `config.yaml` it symlinks is gitignored upstream, so `configFile` points at the package's shipped `default/config.yaml`. After the first login the operator connects it to gufo under API Connections → Chat Completion → source Custom (OpenAI-compatible) with `http://127.0.0.1:8080/v1` and model `Qwen4-35B-A3B`; ST dials that from its own server process, so no CORS or firewall change is involved.

Hermes Agent is `configurations/cyclops/hermes.nix`. The package is the official Hermes flake (`github:NousResearch/hermes-agent/v0.23.6`), its lean `messaging` variant, run by the flake's NixOS module in container mode. The upstream module still passes `--network=host` to `docker create`; cyclops wraps that CLI so the `hermes-agent` container is attached only to the Docker bridge `hermes-net` (interface `br-hermes`, subnet `172.30.13.0/24`, gateway `172.30.13.1`). Firewall rules inserted at the front of `nixos-fw` accept established and related packets from `br-hermes`, then TCP 8080, 8090, 8092, 8093, and 8888, and refuse every other packet from that interface. The established rule is what lets docker-proxy finish the handshake to the published webapp; without it those return packets are dropped and `https://hermes.local.clubtropicalexcellent.vip` hangs. New connections from the container still reach only llama-swap, gufo embedding, gufo ASR, gufo TTS, and SearXNG at that gateway, not the host's other listening ports. Loopback services such as ComfyUI and OpenChamber are not on that bridge. The agent can still `apt`/`pip`/`npm` install inside the persistent Ubuntu container. State is `/var/lib/hermes`; the `user` account is in the `hermes` group and its `hermes` CLI routes into the container. Activation and the service both force `$HERMES_HOME/.env` to mode `0600` owned by `hermes`, the uid the container runs as. The gateway talks to Discord (sops `discord_secrets/discord_bot_token` and `discord_allowed_user_id`, the entries the old homelab Hermes used) and answers the allowlisted user. The model is gufo's `Qwen4-35B-A3B` at `http://172.30.13.1:8080/v1` (`provider: custom`, placeholder key, `context_length` 524288); web search goes to SearXNG at `http://172.30.13.1:8888` (`SEARXNG_URL`, `web.search_backend: searxng`). Speech runs through gufo's audio units: Qwen3-ASR on `:8092` transcribes voice notes through hermes' built-in openai STT provider — gufo reads wav, flac, mp3, ogg (vorbis or opus) and webm, so Discord voice notes arrive as-is — and Qwen3-TTS CustomVoice on `:8093` (voice `ryan`) speaks replies through a command provider: gufo serves only wav/pcm, while hermes' built-in openai TTS provider asks voice-bubble platforms for opus (retrying once as mp3), so a small script bridges the two, reports HTTP failures on stderr, and hermes' ffmpeg step converts the wav into the Opus bubble. Memory adds the Mem0 provider in OSS mode on top of Hermes' built-in memory: the `hermes-plugin-mem0` directory plugin, fetched with `pkgs.fetchgit` at `cae3d8cda89437863e047a311688d7f44cceef60`, plus the `mem0ai` 2.2.1 SDK join the sealed venv, and `mem0.json` (a `hermesHomeFiles` entry) sets `mode` to `oss` with `llm`, `embedder`, and `vector_store` nested under `oss`. Facts are extracted with Qwen4 at `http://172.30.13.1:8080/v1`, embedded with `embeddinggemma-2` at `http://172.30.13.1:8090/v1` (768 dims, which is also `vector_store.config.embedding_model_dims`), and stored in a local qdrant database at `~/mem0_qdrant` (the container home, host `/var/lib/hermes/home`). `MEM0_TELEMETRY=false`. The gateway unit is ordered `after` `llama-swap.service` and `gufo-embedding.service` and does not `wants` those GPU units. The web portal is the Webapp the gateway serves on `0.0.0.0:9120` inside the container (container mode does not allow the module's `backend.mode`), published only as `127.0.0.1:9120` on the host; `webapp.public_url` turns on basic-auth sign-in from sops keys `hermes/webapp_basic_auth_password` and `hermes/webapp_basic_auth_secret`, and nginx proxies `https://hermes.local.clubtropicalexcellent.vip` with the shared long-lived proxy. Port 9120 is not in `allowedTCPPorts`. The persona is the packaged `SOUL.md`, declared in `hermesHomeFiles`: Hermes reads `SOUL.md` from `HERMES_HOME` only, and a soul there replaces its built-in default identity. Homer links it in the AI group (`configurations/common/ai-stack.nix`).

llama-swap routes the three chat models by name on port 8080. The embedding, rerank, ASR and TTS units are still one model per port (the table above). Open WebUI reads that same list from `http://127.0.0.1:8080/v1` (`OPENAI_API_BASE_URL`); `DEFAULT_MODELS` stays `Qwen4-35B-A3B`, and there is no model allow-list, so `NemoChonk-Nano-95B-A7B` shows up beside the two Qwen4 models.

Open WebUI's microphone posts multipart audio to the gufo ASR unit at `http://127.0.0.1:8092/v1/audio/transcriptions` with `model` `qwen3-asr`. The speaker button uses the gufo TTS unit at `http://127.0.0.1:8093/v1/audio/speech` with voice `ryan`: the unit serves the CustomVoice variant, and `GET /v1/audio/voices` lists its nine speakers with lowercase ids (aiden, dylan, eric, ono_anna, ryan, serena, sohee, uncle_fu, vivian). Document embeddings use `embeddinggemma-2` at `http://127.0.0.1:8090/v1`. gufo serves `wav` and `pcm`, not mp3, so Open WebUI asks for `wav` and transcodes it for playback. gufo's ASR reads wav, FLAC, mp3, Ogg and WebM. Open WebUI 0.13.4 converts other codecs, such as browser Opus, to mp3 with pydub when ffprobe can read the file. ffmpeg is on the Open WebUI service path.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The rate limiter is off, and there is no local Redis or Valkey. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`. New chats start with the web search toggle on: `DEFAULT_MODEL_METADATA` sets `defaultFeatureIds` to `web_search`. `ENABLE_PERSISTENT_CONFIG` is `False`, so a saved row in Open WebUI's database does not override that.

llama-swap starts the official model with `--context 524288` (half of that GGUF's 1048576 `context_length`), `--speculative mtp`, and `--sessions 2`. The abliterated model uses `--speculative mtp`, `--sessions 1`, and `--context 262144`. NemoChonk Nano uses `--context 524288`, `--speculative mtp`, `--sessions 1`, `--mmproj` pointed at the installed BF16 projector, and `--kv-type q8_0`. There is no ttl, so the loaded chat model stays until a request names another one. `healthCheckTimeout` is 600 seconds. The embedding, rerank, ASR and TTS units run their models with gufo's defaults.

### Weights

The four extension models live in `/var/lib/gufo/models`, not in the Nix store. The `gufo-models.service` oneshot runs `gufo model install` for each of their ids. gufo pins each model's files to a Hugging Face revision with per-file size and sha256, downloads over parallel connections, resumes after an interruption, and reuses files already present. EmbeddingGemma 2, Qwen3-Reranker and Qwen3-ASR are BF16 safetensors checkpoints; Qwen4-35B-A3B is a sharded Q4 GGUF whose built-in MTP head and image projector `gufo model install` fetches as default companions. `gufo model update` moves an installed model to the files a newer gufo pins; deleting a model's directory under `/var/lib/gufo/models` re-fetches it.

The abliterated Qwen4 GGUF is the other runtime download. It is not a gufo extension id, and at about 36 GB it is not a Nix store `fetchurl` (the official LLM is already fetched at runtime). `gufo-abliterated-models.service` downloads `SC117/Qwen4-35B-A3B-abliterated-UD-GGUF` at commit `adc42b50ad912f36717a5c8836bd1922a18caac7` into `/var/lib/gufo/models/qwen4-35b-a3b-abliterated/UD-Q4_K_XL/`, checks sha256, and hardlinks shard 2 and `mmproj-BF16.gguf` from the official install when those files match (they are the unsloth bytes gufo pins). llama-swap passes the first shard to that model's `--model`. This model has not been loaded in gufo.

NemoChonk Nano is the third chat model. Its code is the community extension `WidowMakes/nemochonk-gufo-extension` at tag `v0.3.0` (commit `298279cf3fe50e9de2e4894b8cc8ef19467f7e18`), compiled into the Gufo binary with `gufo.lib.withExtensionModules` because registry pull request 121 is still open. `gufo-nemochonk-models.service` runs `gufo model install nemochonk-nano-95b`, which downloads the upstream `NemoChonk-Nano-95B-A7B-Preview-MXFP4-MTP.gguf` (55.78 GiB, sha256 `a033d2ac3eb7b4a82fd0a6ebc9f93af69e94db5f82da407a18b051b92af5b97b`) and `mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf` (3.14 GiB, sha256 `ebee84979a8702cc1ae89ec99b68bd1e21ae43a39217625f34205e643f7a2872`) from `Nu0p/NemoChonk-Nano-95B-A7B-Preview-GGUF` at `0d525ba91cf51a674ae7ee58d756006839d42fbb` into `/var/lib/gufo/models/nemochonk-nano-95b/`. The recommended Q8_0 file has no Hugging Face URL. A Nix-built `nemochonk-quantize-q8_0`, the extension's `tools/nemochonk_quantize_q8_0.cpp` linked against its vendored llama.cpp (`LLAMA_FTYPE_MOSTLY_MXFP4_MOE`, `--threads 32`), writes `NemoChonk-Nano-95B-A7B-Preview-MXFP4-Q8_0-MTP.gguf` to `/var/lib/gufo/models/nemochonk-nano-95b-q8/` and keeps it only when sha256 is `82a31db2fbbd435ba9dcf74ba75975c3dc2a5f202cbb6d9f6b7941defba185b3` (55,182,868,288 bytes). That directory is outside the model id `gufo model install` owns. `gufo model clean` lists it and leaves it; `--delete` removes only installed models, stray files inside a kept model directory, staging directories, and unreferenced blobs. llama-swap passes the Q8_0 path to `--model`.

Text to speech is fetched at build time. gufo's built-in `qwen3-tts` id offers only the Base variant, which clones voices from a reference recording — every speech request would need `reference_audio` and there is no default voice. The stack serves the CustomVoice variant instead, whose checkpoint ships nine fixed speakers, and no gufo extension offers it. Its weights (`Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`, about 4.5 GB) are therefore fetched at build time with sha256-pinned `fetchurl` from one immutable Hugging Face commit and assembled into a Nix store directory (`qwen3TtsCustomVoice` in `ai-stack.nix`) that `gufo serve tts --model` serves; gufo detects the variant from the directory. A Base variant installed by an earlier configuration stays unused under `/var/lib/gufo/models` until removed with `gufo model remove qwen3-tts`.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. Unlike the old router, which kept three presets resident with LRU eviction, the gufo units are resident at the same time, so their weights, KV caches and compute buffers count against this cap together with ComfyUI. Each gufo unit sets `LimitMEMLOCK=infinity` (gufo mlocks GPU buffers and the kernel default RLIMIT_MEMLOCK is 8 MiB) and `Restart=on-failure` (gufo exits with status 75 when the GPU driver resets). The units do not set `MemoryMax`. If memory gets tight while gufo and ComfyUI run together, lower `--sessions` on the LLM unit or ComfyUI's `--reserve-vram` and `MemoryMax` in `configurations/cyclops/comfyui.nix`.

llama-swap keeps one chat model loaded. Each Qwen4 Q4 GGUF is 33.749 GiB on disk; the upload re-encode adds about 1.690 GiB, so the resident weights are about 35.439 GiB, plus one mmproj of 0.841 GiB. KV is 22528 bytes per token with MTP. The official model is the larger Qwen cache: 2 sessions at 524288 is 22 GiB of KV plus 0.688 GiB of pooled keys. With the auxiliary models (~11.1 GiB) and ComfyUI's 24 GiB that is about 94 GiB, about 11 GiB under the cap. The abliterated model is 1 session at 262144, 5.5 GiB of KV plus 0.172 GiB of pooled keys. With the same neighbours that is about 77 GiB. NemoChonk Nano at 1 session and 524288, with `--mmproj` and `--speculative mtp`, measured 67.58 GiB of GTT on Gufo 0.43.0. With the auxiliary models (~11.1 GiB) and ComfyUI's 24 GiB that is about 102.7 GiB, about 2.3 GiB under the 105 GiB cap. A swap unloads one process and loads the other; that wait is the weight load, and it has not been timed on this host. ComfyUI's cgroup `MemoryMax` is 24G. `--reserve-vram 81` is unchanged: it tells ComfyUI to leave 81 GiB of VRAM for other software, which is the neighbourhood of the NemoChonk plus auxiliary footprint.

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget. `configurations/cyclops/configuration.nix` sets the CPU scaling governor and `amd_pstate` `energy_performance_preference` to `performance`, and `amdgpu` `power_dpm_force_performance_level` to `high`.
2. The first rebuild that introduces gufo must trust its Cachix: the substituter is not in the generated `/etc/nix/nix.conf` until that rebuild activates, so run it as `sudo nixos-rebuild switch --flake .#cyclops --accept-flake-config`. After it activates, `nix.conf` carries the substituter and later rebuilds (including `scripts/rebuild.sh`) need no flag.
3. Leave enough free space on `/` for the model weights under `/var/lib/gufo/models` (on the order of 30 GiB across the original models, plus about 25 GiB for the abliterated shard 1; shard 2 and mmproj are hardlinked from the official install when the hashes match; plus about 56 GiB for the NemoChonk upstream GGUF, 3 GiB for its mmproj, and 51 GiB for the derived Q8_0 file, with both the upstream and the Q8_0 present while quantizing) plus gufo's cache. `gufo-models.service` downloads the extension models on first boot. `gufo-abliterated-models.service` runs after it and downloads the abliterated shard. `gufo-nemochonk-models.service` downloads NemoChonk and quantizes it before llama-swap starts, so the first boot waits on that before any chat model is served. The first request still waits for the model load.
4. The model repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. `gufo model install` and the abliterated fetch read `HF_TOKEN`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
