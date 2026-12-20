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

`home/zircon.nix` is `homeConfigurations.zircon`. ThinkPad and desktop activate it on `nixos-rebuild`. `home/hermes.nix` installs the Hermes Agent `hermes` CLI from the same `hermes-agent` flake input cyclops uses (`github:NousResearch/hermes-agent/v0.23.6`), package `default` for `x86_64-linux`, and points it at cyclops: custom provider `http://cyclops.local:8080/v1`, model `Qwen4-35B-A3B`, `agent.reasoning_effort` `xhigh`, gufo ASR at `http://cyclops.local:8080/v1` with model `qwen3-asr`, and gufo TTS at `http://cyclops.local:8080/v1` with model `qwen3-tts`. Port 8080 is the one cyclops already accepts from `192.168.1.0/24` and `tailscale0`. SearXNG stays off that list: it binds `0.0.0.0:8888`, but 8888 is not accepted from the LAN or the tailnet. Embedding `embeddinggemma-2` is on the same llama-swap URL, and cyclops Hermes uses it only through Mem0, which this CLI profile does not install. The Home Manager module writes `~/.hermes/config.yaml` by deep-merge on activation and leaves sessions, memory, logs, and the rest of `~/.hermes` writable. Elsewhere:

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

`configurations/common/tailscale.nix` joins thinkpad, desktop, and cyclops to the tailnet on every boot. The module points `services.tailscale.authKeyFile` at the sops key `tailscale/auth_key` in `secrets/common.yaml`; the pinned nixpkgs' `tailscaled-autoconnect` unit sends the key only while the node state needs login, so a reusable, preauthorized key makes joining fully automatic — no `tailscale up` in a browser. Node state lives in `/var/lib/tailscale/tailscaled.state` and survives rebuilds, and the stable `100.x` addresses and MagicDNS names (`thinkpad-nixos`, `desktop-nixos`, `cyclops`) come with it. SSH (22) is already open on every host, and cyclops additionally accepts llama-swap's 8080 on `tailscale0` (see Cyclops models). Homelab-proxmox does not import the module yet.

To join a tailnet for the first time: generate a reusable, preauthorized auth key in the admin console (Settings → Keys), add it as `tailscale/auth_key` with `sops secrets/common.yaml`, commit, and switch each host. MagicDNS must be enabled in the admin console for the names to resolve.

cyclops advertises its own LAN address, `192.168.1.184/32`, as a Tailscale subnet route. `configurations/cyclops/configuration.nix` sets `services.tailscaleRoutes.enable`; thinkpad and desktop import the same module and leave the option at its default, `false`, so they do not advertise the route. With the option on, `configurations/common/tailscale.nix` sets `services.tailscale.useRoutingFeatures` to `"server"` and `services.tailscale.extraSetFlags` to `[ "--advertise-routes=192.168.1.184/32" ]`. Those flags go through `extraSetFlags` so the `tailscaled-set` unit reapplies the route on every boot. The route stays pending until it is approved in the Tailscale admin console: open Machines, select cyclops, choose Edit route settings, and enable the `192.168.1.184/32` subnet route. After that approval, the Conduit iOS app reaches Open WebUI at `https://openwebui.local.clubtropicalexcellent.vip`.

## Cyclops models

`configurations/common/ai-stack.nix` is imported by `cyclops` only. Plex, qBittorrent, and the rest of `configurations/common/server.nix` are unchanged. The llama.cpp stack is gone; cyclops now runs its models on gufo (github:gufo-org/gufo), the open-source Strix Halo inference engine. gufo is not in nixpkgs, so `flake.nix` pins it as the `gufo` input at tag `v0.43.0` and passes it to cyclops as a specialArg. Its prebuilt package and ROCm 10.1 / gfx1151 closure come from `gufo.cachix.org`, which `ai-stack.nix` trusts through `nix.settings` and the flake's `nixConfig`.

gufo serves one model per process. nixpkgs `services.llama-swap` (v280 at this pin) listens on `0.0.0.0:8080` and starts every gufo child. The two chat models share one exclusive swap group, so only one heavy LLM is loaded at a time. The embedding, rerank, ASR and TTS models sit in a persistent group with `swap: false` and `exclusive: false`, stay loaded together, and are preloaded at llama-swap startup, so a chat-model swap never unloads them. A oneshot `gufo-models.service` runs `gufo model install <id>` for each id in the declarative keep-list in `configurations/common/ai-stack.nix` into `GUFO_MODELS_DIR` (`/var/lib/gufo/models`) before llama-swap starts. After that install and the abliterated fetch, `gufo-models-prune.service` removes any Gufo model id and any top-level directory under `/var/lib/gufo/models` that the keep-list does not name, then runs `gufo model clean --delete` so unreferenced blobs go away. gufo pins every model's files by Hugging Face revision and sha256, downloads in parallel, resumes, and reuses files already present, so the install unit is idempotent. llama-swap children take the model id and gufo resolves it from `GUFO_MODELS_DIR`. The abliterated chat model takes the first shard's path, and the TTS child takes a Nix store directory (see Weights below).

| Model | Served name | Main endpoint |
| --- | --- | --- |
| `qwen4-35b-a3b-q4` and the abliterated first shard, one at a time | `Qwen4-35B-A3B` or `qwen4-35b-a3b-abliterated-q4` | `POST /v1/chat/completions` (text and images, MTP drafting). The abliterated model has not been loaded in gufo. |
| `embeddinggemma-2` | `embeddinggemma-2` | `POST /v1/embeddings` |
| `qwen3-reranker-0.6b` | `qwen3-reranker-0.6b` | `POST /v1/rerank` |
| `qwen3-asr` | `qwen3-asr` | `POST /v1/audio/transcriptions` |
| Qwen3-TTS CustomVoice (Nix store) | `qwen3-tts` | `POST /v1/audio/speech` |

llama-swap listens on `0.0.0.0:8080`. The iptables firewall accepts new TCP connections to 8080 from `192.168.1.0/24` (not on `wg0`) and from the tailnet on `tailscale0` (see Tailscale above), and 8080 is not in `allowedTCPPorts`. Loopback stays trusted, so nginx reaches `127.0.0.1:8080`. Each gufo child of llama-swap binds `127.0.0.1` on the port llama-swap assigns. gufo has no API key; the firewall, not a key, limits who can connect. SearXNG binds `0.0.0.0:8888` so the Hermes bridge can reach it; 8888 is not in `allowedTCPPorts`.

| Service | Bind | Port | URL |
| --- | --- | --- | --- |
| llama-swap (chat and auxiliary models) | `0.0.0.0` | 8080 | `https://gufo.local.clubtropicalexcellent.vip` |
| Open WebUI | `127.0.0.1` | 8083 | `https://openwebui.local.clubtropicalexcellent.vip` |
| SearXNG | `0.0.0.0` | 8888 | `https://searxng.local.clubtropicalexcellent.vip` |
| ComfyUI | `127.0.0.1` | 8188 | `https://comfyui.local.clubtropicalexcellent.vip` |
| OpenChamber | `127.0.0.1` | 3000 | `https://openchamber.local.clubtropicalexcellent.vip` |
| SillyTavern | `127.0.0.1` | 8000 | `https://sillytavern.local.clubtropicalexcellent.vip` |
| Hermes Webapp | `127.0.0.1` | 9120 | `https://hermes.local.clubtropicalexcellent.vip` |

ComfyUI is `configurations/cyclops/comfyui.nix`. nginx proxies that hostname to `127.0.0.1:8188`. Port 8188 is not in `allowedTCPPorts`. The machine is `cyclops.local` (`192.168.1.184` in `configurations/common/hosts.nix`). State is `/var/lib/comfyui` (`models`, `custom_nodes`, `input`, `output`, `user`). Qwen3-TTS weights download on first use into `/var/lib/comfyui/models/qwen-tts`. Video checkpoints go in `/var/lib/comfyui/models` on the root disk. `comfy` is `configurations/cyclops/comfy-cli.nix` (PyPI comfy-cli 1.29.0). `comfy model` reads and writes `/var/lib/comfyui/models`, and `comfy run` talks to `http://127.0.0.1:8188`. The `user` account is in the `comfyui` group. `comfy node install` uses pip at runtime; custom nodes stay in Nix. ComfyUI-Manager is on via `--enable-manager` with nixpkgs' `python3Packages.comfyui-manager`. Its dialog manages custom nodes only — installs clone into `/var/lib/comfyui/custom_nodes` — and models are fetched on the server with `comfy model download` or scp into `models/`, because the dialog has no model registry (that lives only in the legacy menu, which would swap the dialog out). The Python env is a read-only store path, so a node's pip dependencies must be added to `extraPackages` in the module.

OpenChamber is `configurations/cyclops/openchamber.nix`. nginx proxies that hostname to `127.0.0.1:3000`. Port 3000 is not in `allowedTCPPorts`. State is `/var/lib/openchamber`. The UI password is sops key `openchamber/ui_password` in `secrets/common.yaml`. The package is the official OpenChamber flake (`github:openchamber/openchamber/v2.8.2`), which bundles OpenCode 2.4.3. That CLI reads `OPENCODE_CONFIG` and uses the gufo provider at `http://127.0.0.1:8080/v1` with model `Qwen4-35B-A3B` (`limit.context` 524288) and `qwen4-35b-a3b-abliterated-q4` (`limit.context` 262144). Both models set `settings.reasoningEffort` to `xhigh` and offer `xhigh`, `high`, `low`, and `off` variants. The default model stays `Qwen4-35B-A3B`. The old Clef decision model is gone, so `OPENCHAMBER_JEV_URL`/`OPENCHAMBER_JEV_MODEL` are no longer set; without enterprise mode, classification defaults to off and there is no custom decision endpoint.

SillyTavern is `configurations/cyclops/sillytavern.nix` (the chat/roleplay frontend for the gufo LLM). nginx proxies that hostname to `127.0.0.1:8000`. Port 8000 is not in `allowedTCPPorts`. State is `/var/lib/SillyTavern`. The package and module are nixpkgs' `services.sillytavern` (1.19.1, already in `module-list.nix`, so no import). The vhost is public, so the login is SillyTavern's own basic auth: username `user`, password from sops key `sillytavern/basic_auth_password` in `secrets/common.yaml`, rendered into an EnvironmentFile so it never enters the Nix store. Two module quirks are worked around: its boolean options render with `toString` (`--listen=1`, `--whitelist=`, which ST's yargs does not read as booleans), so `listen` and `whitelist` are driven through `SILLYTAVERN_LISTEN`/`SILLYTAVERN_WHITELISTMODE` env vars instead; and the `config.yaml` it symlinks is gitignored upstream, so `configFile` points at the package's shipped `default/config.yaml`. After the first login the operator connects it to gufo under API Connections → Chat Completion → source Custom (OpenAI-compatible) with `http://127.0.0.1:8080/v1` and model `Qwen4-35B-A3B`; ST dials that from its own server process, so no CORS or firewall change is involved.

Hermes Agent is `configurations/cyclops/hermes.nix`. The package is the official Hermes flake (`github:NousResearch/hermes-agent/v0.23.6`), its lean `messaging` variant, run by the flake's NixOS module in container mode. The upstream module still passes `--network=host` to `docker create`; cyclops wraps that CLI so the `hermes-agent` container is attached only to the Docker bridge `hermes-net` (interface `br-hermes`, subnet `172.30.13.0/24`, gateway `172.30.13.1`). Firewall rules inserted at the front of `nixos-fw` accept established and related packets from `br-hermes`, then TCP 8080 and 8888, and refuse every other packet from that interface. The established rule is what lets docker-proxy finish the handshake to the published webapp; without it those return packets are dropped and `https://hermes.local.clubtropicalexcellent.vip` hangs. New connections from the container still reach only llama-swap and SearXNG at that gateway, not the host's other listening ports. Loopback services such as ComfyUI and OpenChamber are not on that bridge. The agent can still `apt`/`pip`/`npm` install inside the persistent Ubuntu container. State is `/var/lib/hermes`; the `user` account is in the `hermes` group and its `hermes` CLI routes into the container. Activation and the service both force `$HERMES_HOME/.env` to mode `0600` owned by `hermes`, the uid the container runs as. The gateway talks to Discord (sops `discord_secrets/discord_bot_token` and `discord_allowed_user_id`, the entries the old homelab Hermes used) and answers the allowlisted user. The model is gufo's `Qwen4-35B-A3B` at `http://172.30.13.1:8080/v1` (`provider: custom`, placeholder key, `context_length` 524288); `agent.reasoning_effort` is `xhigh`, which the custom provider sends as top-level `reasoning_effort`. Web search goes to SearXNG at `http://172.30.13.1:8888` (`SEARXNG_URL`, `web.search_backend: searxng`). Speech runs through llama-swap on `:8080`: Qwen3-ASR (`qwen3-asr`) transcribes voice notes through hermes' built-in openai STT provider — gufo reads wav, flac, mp3, ogg (vorbis or opus) and webm, so Discord voice notes arrive as-is — and Qwen3-TTS CustomVoice (`qwen3-tts`, voice `ryan`) speaks replies through a command provider: gufo serves only wav/pcm, while hermes' built-in openai TTS provider asks voice-bubble platforms for opus (retrying once as mp3), so a small script bridges the two, reports HTTP failures on stderr, and hermes' ffmpeg step converts the wav into the Opus bubble. The Webapp TTS and voice-mode buttons relay through `/api/audio/speak`, `/api/audio/speak-stream`, and `/api/audio/transcribe`; those handlers use the same TTS command (`POST /v1/audio/speech` with `model` `qwen3-tts`) and STT provider (`POST /v1/audio/transcriptions` with `model` `qwen3-asr`). Memory adds the Mem0 provider in OSS mode on top of Hermes' built-in memory: the `hermes-plugin-mem0` directory plugin, fetched with `pkgs.fetchgit` at `cae3d8cda89437863e047a311688d7f44cceef60`, plus the `mem0ai` 2.2.1 SDK join the sealed venv, and `mem0.json` (a `hermesHomeFiles` entry) sets `mode` to `oss` with `llm`, `embedder`, and `vector_store` nested under `oss`. Facts are extracted with Qwen4 at `http://172.30.13.1:8080/v1`, embedded with `embeddinggemma-2` at the same URL (768 dims, which is also `vector_store.config.embedding_model_dims`), and stored in a local qdrant database at `~/mem0_qdrant` (the container home, host `/var/lib/hermes/home`). `MEM0_TELEMETRY=false`. The gateway unit is ordered `after` `llama-swap.service` and does not `wants` that GPU unit. The web portal is the Webapp the gateway serves on `0.0.0.0:9120` inside the container (container mode does not allow the module's `backend.mode`), published only as `127.0.0.1:9120` on the host; `webapp.public_url` turns on basic-auth sign-in from sops keys `hermes/webapp_basic_auth_password` and `hermes/webapp_basic_auth_secret`, and nginx proxies `https://hermes.local.clubtropicalexcellent.vip` with the shared long-lived proxy. Port 9120 is not in `allowedTCPPorts`. The persona is the packaged `SOUL.md`, declared in `hermesHomeFiles`: Hermes reads `SOUL.md` from `HERMES_HOME` only, and a soul there replaces its built-in default identity. The container also gets `pkgs.chromium`, `pkgs.opencode`, `pkgs.gh`, `pkgs.rtk`, `pkgs.agent-browser`, and `pkgs.defuddle` through `extraPackages`, with those store bins linked into the container home and prepended on the login-shell `PATH` because the NixOS per-user profile is not mounted in the Ubuntu container. `container.extraOptions` also sets the container `PATH` so the gateway process can find `rtk` and `defuddle` when a plugin or skill loads. `settings.browser.executable_path` and `AGENT_BROWSER_EXECUTABLE_PATH` point at that Chromium, and `container.extraOptions` adds `--shm-size=1g` (`docker create` receives `extraOptions`). `agent-browser` reads `AGENT_BROWSER_EXECUTABLE_PATH` for the browser binary. OpenCode reads `OPENCODE_CONFIG` and `~/.config/opencode/opencode.json` for the gufo provider at `http://172.30.13.1:8080/v1`, model `Qwen4-35B-A3B`, reasoning effort `xhigh`. The official optional `opencode` skill is mounted through `skills.external_dirs`; the bundled `github` skill covers `gh`. Official Obsidian skills from `obsidianmd/obsidian-skills` tag `1.2.4` are fetched with `pkgs.fetchFromGitHub` and installed file by file through `hermesHomeFiles."skills/..."` because that option copies files, not skill directories. `GH_TOKEN` comes from sops key `github_secrets/gh_token` in `secrets/common.yaml` via `sops.templates."hermes.env"`, and the same token is rendered to the container `gh` hosts file because Hermes strips `GH_TOKEN` from terminal children. Context uses the `hermes-lcm` plugin at tag `v0.20.0` (`plugins.enabled` name `hermes-lcm`, `context.engine` `lcm`); optional `tiktoken` and `regex` join `extraPythonPackages`. `tiktoken` and `blobfile` are stripped of propagated dependencies so nixpkgs `charset-normalizer` 3.5.1 does not collide with the sealed venv's 3.5.2; `filelock`, `lxml`, and `pycryptodomex` are added because the messaging venv does not already provide them. Terminal commands are rewritten by the official RTK Hermes plugin `hooks/hermes/rtk-rewrite` from RTK `v1.3.0`, enabled as `rtk-rewrite`. That first-party plugin does not read `RTK_HERMES_BACKENDS`; the container terminal backend is local, and `rtk` is installed in the same container. Homer links it in the AI group (`configurations/common/ai-stack.nix`).

llama-swap routes every Gufo model by name on port 8080. Each `gufo serve llm` child starts with `--reasoning-effort xhigh`. Qwen4's own default is `high`, and a request that sends `reasoning_effort` still overrides the server default. Open WebUI reads the chat list from `http://127.0.0.1:8080/v1` (`OPENAI_API_BASE_URL`); `DEFAULT_MODELS` stays `Qwen4-35B-A3B`, `DEFAULT_MODEL_PARAMS` sets `reasoning_effort` to `xhigh`, and there is no model allow-list, so the chat models and the auxiliary served names all appear in `/v1/models`.

Open WebUI's microphone posts multipart audio to `http://127.0.0.1:8080/v1/audio/transcriptions` with `model` `qwen3-asr`. The speaker button uses `http://127.0.0.1:8080/v1/audio/speech` with model `qwen3-tts` and voice `ryan`: that child serves the CustomVoice variant, and `GET /v1/audio/voices?model=qwen3-tts` lists its nine speakers with lowercase ids (aiden, dylan, eric, ono_anna, ryan, serena, sohee, uncle_fu, vivian). Document embeddings use `embeddinggemma-2` at `http://127.0.0.1:8080/v1`. gufo serves `wav` and `pcm`, not mp3, so Open WebUI asks for `wav` and transcodes it for playback. gufo's ASR reads wav, FLAC, mp3, Ogg and WebM. Open WebUI 0.13.4 converts other codecs, such as browser Opus, to mp3 with pydub when ffprobe can read the file. ffmpeg is on the Open WebUI service path.

Open WebUI 0.13.4 web search uses this pin's names: `ENABLE_WEB_SEARCH`, `WEB_SEARCH_ENGINE=searxng`, and `SEARXNG_QUERY_URL`. The query URL is `http://127.0.0.1:8888/search?q=<query>`. SearXNG answers `html` and `json`. The rate limiter is off, and there is no local Redis or Valkey. `SEARXNG_SECRET` is rendered from sops key `searxng/secret` in `secrets/common.yaml`. New chats start with the web search toggle on: `DEFAULT_MODEL_METADATA` sets `defaultFeatureIds` to `web_search`. `ENABLE_PERSISTENT_CONFIG` is `False`, so a saved row in Open WebUI's database does not override that.

llama-swap starts the official model with `--context 524288` (half of that GGUF's 1048576 `context_length`), `--speculative mtp`, `--sessions 2`, and `--reasoning-effort xhigh`. The abliterated model uses `--speculative mtp`, `--sessions 1`, `--context 262144`, and `--reasoning-effort xhigh`. There is no ttl on the chat models, so the loaded chat model stays until a request names another one. The auxiliary models set `ttl: 0` and belong to the persistent group. `healthCheckTimeout` is 600 seconds. The embedding, rerank, ASR and TTS children run their models with gufo's defaults.

### Weights

The four extension models live in `/var/lib/gufo/models`, not in the Nix store. The keep-list in `configurations/common/ai-stack.nix` is the single source of truth for those Gufo ids (`qwen4-35b-a3b-q4`, `embeddinggemma-2`, `qwen3-reranker-0.6b`, `qwen3-asr`) and for the custom directory `qwen4-35b-a3b-abliterated`. The `gufo-models.service` oneshot runs `gufo model install` for each keep-list id. gufo pins each model's files to a Hugging Face revision with per-file size and sha256, downloads over parallel connections, resumes after an interruption, and reuses files already present. EmbeddingGemma 2, Qwen3-Reranker and Qwen3-ASR are BF16 safetensors checkpoints; Qwen4-35B-A3B is a sharded Q4 GGUF whose built-in MTP head and image projector `gufo model install` fetches as default companions. `gufo model update` moves an installed model to the files a newer gufo pins; deleting a model's directory under `/var/lib/gufo/models` re-fetches it. Removing an id or custom directory from the keep-list and switching starts `gufo-models-prune.service`, which runs `gufo model remove` for unlisted ids, deletes unlisted top-level directories, leaves `blobs`, `downloads`, `installed.json`, kept model directories and kept custom directories in place, and finishes with `gufo model clean --delete`. If `gufo model remove` fails for an id whose extension is gone, the prune unit still deletes that directory and drops the id from `installed.json`. The prune unit does not touch `/var/lib/comfyui/models`.

The abliterated Qwen4 GGUF is the other runtime download. It is not a gufo extension id, and at about 36 GB it is not a Nix store `fetchurl` (the official LLM is already fetched at runtime). `gufo-abliterated-models.service` downloads `SC117/Qwen4-35B-A3B-abliterated-UD-GGUF` at commit `adc42b50ad912f36717a5c8836bd1922a18caac7` into `/var/lib/gufo/models/qwen4-35b-a3b-abliterated/UD-Q4_K_XL/`, checks sha256, and hardlinks shard 2 and `mmproj-BF16.gguf` from the official install when those files match (they are the unsloth bytes gufo pins). llama-swap passes the first shard to that model's `--model`. This model has not been loaded in gufo.

Text to speech is fetched at build time. gufo's built-in `qwen3-tts` id offers only the Base variant, which clones voices from a reference recording — every speech request would need `reference_audio` and there is no default voice. The stack serves the CustomVoice variant instead, whose checkpoint ships nine fixed speakers, and no gufo extension offers it. Its weights (`Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`, about 4.5 GB) are therefore fetched at build time with sha256-pinned `fetchurl` from one immutable Hugging Face commit and assembled into a Nix store directory (`qwen3TtsCustomVoice` in `ai-stack.nix`) that `gufo serve tts --model` serves; gufo detects the variant from the directory. A Base variant installed by an earlier configuration is not on the keep-list, so `gufo-models-prune.service` removes it from `/var/lib/gufo/models` on the next switch.

### Memory

`ttm.pages_limit` and `ttm.page_pool_size` are `27525120` (105 GiB of 4 KiB pages). That is a cap on how much system RAM the iGPU may map, not a reservation. Unlike the old router, which kept three presets resident with LRU eviction, llama-swap keeps one chat model and the four auxiliary models resident at the same time, so their weights, KV caches and compute buffers count against this cap together with ComfyUI. `llama-swap.service` sets `LimitMEMLOCK=infinity` (gufo mlocks GPU buffers and the kernel default RLIMIT_MEMLOCK is 8 MiB) and `Restart=on-failure` (gufo exits with status 75 when the GPU driver resets). The unit does not set `MemoryMax`. If memory gets tight while gufo and ComfyUI run together, lower `--sessions` on the LLM child or ComfyUI's `--reserve-vram` and `MemoryMax` in `configurations/cyclops/comfyui.nix`.

llama-swap keeps one Qwen4 loaded. Each Q4 GGUF is 33.749 GiB on disk; the upload re-encode adds about 1.690 GiB, so the resident weights are about 35.439 GiB, plus one mmproj of 0.841 GiB. KV is 22528 bytes per token with MTP. The official model is the larger cache: 2 sessions at 524288 is 22 GiB of KV plus 0.688 GiB of pooled keys. With the auxiliary models (~11.1 GiB) and ComfyUI's 24 GiB that is about 94 GiB, about 11 GiB under the cap. The abliterated model is 1 session at 262144, 5.5 GiB of KV plus 0.172 GiB of pooled keys. With the same neighbours that is about 77 GiB. Counting those weights at file size instead of the re-encoded size is about 76 GiB. A swap unloads one process and loads the other; that wait is the weight load, and it has not been timed on this host. ComfyUI's cgroup `MemoryMax` is 24G. `--reserve-vram 81` is unchanged: it tells ComfyUI to leave 81 GiB of VRAM for other software.

### Manual steps

1. In the MS-S1 MAX BIOS, set the UMA framebuffer to the minimum, 512 MB. Do not carve out a multi-gigabyte framebuffer. A BIOS carveout is hidden from the CPU even when no model is loaded. The kernel parameters above are the GPU budget. `configurations/cyclops/configuration.nix` sets the CPU scaling governor and `amd_pstate` `energy_performance_preference` to `performance`, and `amdgpu` `power_dpm_force_performance_level` to `high`.
2. The first rebuild that introduces gufo must trust its Cachix: the substituter is not in the generated `/etc/nix/nix.conf` until that rebuild activates, so run it as `sudo nixos-rebuild switch --flake .#cyclops --accept-flake-config`. After it activates, `nix.conf` carries the substituter and later rebuilds (including `scripts/rebuild.sh`) need no flag.
3. Leave enough free space on `/` for the model weights under `/var/lib/gufo/models` (on the order of 30 GiB across the original models, plus about 25 GiB for the abliterated shard 1; shard 2 and mmproj are hardlinked from the official install when the hashes match) plus gufo's cache. `gufo-models.service` downloads the extension models on first boot. `gufo-abliterated-models.service` runs after it and downloads the abliterated shard. `gufo-models-prune.service` then drops any weights the keep-list no longer names. The first request waits for that download and the model load.
4. The model repos are public, so no token is required. To send one anyway (higher Hugging Face rate limits, or a later gated file), add `huggingface/token` to `secrets/common.yaml` with `sops` and set `services.aiStack.hfTokenKey = "huggingface/token";` in the cyclops config. This repo does not contain that key. `gufo model install` and the abliterated fetch read `HF_TOKEN`.
5. `searxng/secret` is already in `secrets/common.yaml`. To rotate it, run `openssl rand -hex 32`, set that hex value with `sops secrets/common.yaml`, and switch again.
