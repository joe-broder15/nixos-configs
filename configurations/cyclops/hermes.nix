# Hermes Agent on cyclops, behind nginx the way OpenChamber and ComfyUI are.
# Imported by configurations/cyclops/configuration.nix only.
#
# The package and the service module come from the official Hermes Agent
# flake (github:NousResearch/hermes-agent/v0.23.6, passed in as the
# hermesAgent specialArg on the cyclops host only). The module's container
# mode runs the gateway in a persistent Ubuntu container that the agent can
# apt/pip/npm install into; the module creates it with --network=host, which
# is what lets the container reach gufo and SearXNG on the host loopback and
# puts the web portal's port on the host loopback for nginx. Container mode
# does not allow the module's backend.mode (the assertion in the flake), so
# the portal is the Webapp the gateway itself serves (settings.webapp),
# exposed at hermes.<baseDomain> behind basic-auth sign-in.
#
# The model is gufo's Qwen4-35B-A3B unit (configurations/common/ai-stack.nix)
# at http://127.0.0.1:8080/v1 — llama-swap fronts the port and routes the two
# chat models by name; Qwen4-35B-A3B stays the default. gufo has no API key,
# so the placeholder below only satisfies the SDK's non-empty check. Memory
# runs the Mem0 provider in OSS mode on top of the built-in memory: facts are
# extracted by Qwen4, embedded by gufo's embeddinggemma-2 unit at
# http://127.0.0.1:8090/v1, and stored in a local qdrant database. Web search
# goes to the local SearXNG (web.search_backend; the instance already serves
# format=json). Speech: incoming voice notes are transcribed by gufo's
# Qwen3-ASR unit (hermes' built-in openai STT provider), and replies are
# spoken by gufo's Qwen3-TTS CustomVoice unit through a command provider,
# because gufo serves only wav/pcm and hermes' built-in openai TTS provider
# asks for opus/mp3 (see gufoTtsScript below).
#
# The Discord credentials reuse the discord_secrets sops entries the old
# homelab Hermes (and later OpenClaw) setup used; the gateway answers the
# allowlisted user and DMs it, and requires an @mention in server channels.
{
  config,
  pkgs,
  baseDomain,
  hermesAgent,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;

  # The Webapp port the gateway serves (settings.webapp.port below). 9120 is
  # the hermes default and nothing else on this host uses it. The container
  # shares the host network, so this lands on the host loopback for nginx.
  hermesWebappPort = 9120;

  # gufo's served names (configurations/common/ai-stack.nix). The LLM keeps
  # the name the llama.cpp router used, so client model strings did not move.
  llmModel = "Qwen4-35B-A3B";
  llmBaseUrl = "http://127.0.0.1:8080/v1";
  # The gufo LLM unit's --context. The GGUF context_length is 1048576; the
  # server runs it at half. Hermes needs the window to size its compaction
  # thresholds, and it cannot learn it from a bare /v1/models listing.
  llmContext = 524288;
  embeddingModel = "embeddinggemma-2";
  embeddingBaseUrl = "http://127.0.0.1:8090/v1";
  # Gufo v0.40.0 docs/models/embeddinggemma-2.md: the served model emits
  # 768-dimensional vectors (dimensions 128/256/512/768 are also accepted;
  # 768 is the default). Mem0's qdrant collection is sized from this.
  embeddingDims = 768;
  searxngUrl = "http://127.0.0.1:8888";
  # gufo's audio units (configurations/common/ai-stack.nix): Qwen3-TTS
  # CustomVoice on :8093 and Qwen3-ASR on :8092, both OpenAI-compatible.
  # The voice is one of the CustomVoice variant's nine lowercase speaker
  # ids — the same one Open WebUI's speaker button uses.
  ttsUrl = "http://127.0.0.1:8093/v1";
  ttsModel = "qwen3-tts";
  ttsVoice = "ryan";
  asrUrl = "http://127.0.0.1:8092/v1";
  asrModel = "qwen3-asr";

  # gufo's TTS unit serves only wav and pcm — mp3 and opus come back as
  # 400 invalid_response_format — while hermes' built-in openai TTS
  # provider asks voice-bubble platforms for opus (retrying once as mp3),
  # so neither format ever reaches gufo. A command provider bridges the
  # two: hermes stages the text and an output file, the script asks gufo
  # for the configured format, and with voice_compatible hermes' ffmpeg
  # step converts the wav into the Opus bubble Discord expects. The
  # {format} placeholder keeps the requested response_format in lockstep
  # with the provider's output_format.
  gufoTtsScript = pkgs.writeShellScript "gufo-tts" ''
    exec ${pkgs.python3}/bin/python3 -c '
import json, sys, urllib.request

input_path, output_path, voice, model, response_format = sys.argv[1:6]
with open(input_path, encoding="utf-8") as fh:
    text = fh.read()
body = json.dumps({
    "model": model,
    "voice": voice,
    "input": text,
    "response_format": response_format,
}).encode()
request = urllib.request.Request(
    "${ttsUrl}/audio/speech",
    data=body,
    headers={"Content-Type": "application/json"},
)
with urllib.request.urlopen(request, timeout=120) as response, open(output_path, "wb") as out:
    out.write(response.read())
' "$1" "$2" "$3" "$4" "$5"
  '';

  # The Mem0 plugin, a directory plugin (plugin.yaml + __init__.py) living in
  # mem0ai/mem0's integrations tree. fetchFromGitHub pins the whole repo
  # (fetchzip, stable tarball hash); the plugin directory is copied to the
  # derivation root because that is where hermes scans for plugin.yaml.
  mem0Repo = pkgs.fetchFromGitHub {
    owner = "mem0ai";
    repo = "mem0";
    rev = "cae3d8cda89437863e047a311688d7f44cceef60"; # plugin v1.3.0, 2026-12-07
    # GitHub serves different gzip streams of the same commit archive to
    # different fetchers (curl/nix-prefetch-url give one hash, the nix
    # build fetcher another — same repo content either way). This is the
    # hash the build fetcher sees on cyclops, the only machine that builds
    # this. If a rebuild ever reports a mismatch, re-prefetch and update.
    hash = "sha256-xo2sIkEgV2TGPEaz0edzaO8nAe/tTTI4xAjlY2zUKeY=";
  };
  mem0Plugin = pkgs.runCommand "hermes-plugin-mem0" { } ''
    mkdir -p $out
    cp -r ${mem0Repo}/integrations/hermes-plugin-mem0/. $out/
  '';

  pythonPkgs = config.services.hermes-agent.package.python.pkgs;

  # Hermes' sealed venv already carries most of what mem0 imports —
  # openai, httpx, pydantic, protobuf 6, requests, urllib3, certifi, idna,
  # charset-normalizer, distro, six, typing-extensions — at the versions
  # its lock pins, which differ from this nixpkgs pin's. Handing mem0's
  # nixpkgs dependency chains to the venv would collide file-by-file with
  # those (the venv merge raises on the first differing file:
  # charset-normalizer, certifi, idna, urllib3, openai, pydantic, ...).
  # So the SDKs hermes lacks join the venv with their chains stripped —
  # only the module itself is merged — and the shared libraries resolve
  # from hermes' venv at runtime. The build-time checks that read wheel
  # metadata or import the module (runtime deps, imports) are disabled
  # for the same reason; the venv is exercised after the build instead.
  stripDeps = pkg:
    pkg.overrideAttrs (old: {
      propagatedBuildInputs = [ ];
      pythonImportsCheck = [ ];
      dontCheckRuntimeDeps = true;
      doCheck = false;
      # pytestCheckPhase is hooked into preDistPhases and ignores doCheck;
      # these suites need the stripped dependencies (portalocker's redis
      # extras, qdrant-client's network, ...) or simply do not belong in
      # this build.
      dontUsePytestCheck = true;
      # requiredPythonModules is what the venv assembly recurses into, and
      # toPythonModule computed it from the ORIGINAL propagatedBuildInputs;
      # it survives a plain overrideAttrs, so the old chain would still be
      # merged in. Replace it with the empty list to match the emptied deps.
      passthru = (old.passthru or { }) // {
        requiredPythonModules = [ ];
      };
    });

  # The mem0ai SDK the plugin imports. Built against hermes' own
  # interpreter package set so the Python family always matches what the
  # package was built with (its pm/lock.json pins 3.14).
  mem0ai = pythonPkgs.buildPythonPackage rec {
    pname = "mem0ai";
    version = "2.2.1";
    format = "pyproject";
    src = pkgs.fetchPypi {
      inherit pname version;
      hash = "sha256-CZp9WDaJCNCgWmM8XaOSD2B6V9sA1PFogA3gWWaypKg=";
    };
    nativeBuildInputs = [ pythonPkgs.hatchling ];
    propagatedBuildInputs = [
      (stripDeps pythonPkgs.posthog)
      pythonPkgs.pytz
      (stripDeps pythonPkgs.qdrant-client)
      (stripDeps pythonPkgs.sqlalchemy)
    ];
    # Importing mem0 creates $HOME/.mem0 as a side effect
    # (mem0/memory/setup.py) — not writable in the build sandbox. At
    # runtime HOME is the agent's home and the directory lands there.
    pythonImportsCheck = [ ];
    # mem0's metadata lists openai/httpx/pydantic/protobuf, which resolve
    # from hermes' venv, not from this build's environment.
    dontCheckRuntimeDeps = true;
  };

  # The Mem0 plugin (hermes-plugin-mem0 _load_config) defaults mode to
  # "platform" and only builds the local SDK from the nested "oss" object.
  # Top-level llm/embedder/vector_store are ignored, and platform mode then
  # requires MEM0_API_KEY. mode = "oss" plus that nested object is the shape
  # _setup._finish_oss writes and OSSBackend reads.
  #
  # OSSBackend copies embedder.config.embedding_dims onto
  # vector_store.config.embedding_model_dims (the QdrantConfig field).
  # embeddinggemma-2 is not in the plugin's KNOWN_DIMS, so the dimension has
  # to be set here. Gufo's EmbeddingGemma 2 card (docs/models/embeddinggemma-2.md
  # at gufo v0.40.0) says the model emits 768-d vectors and accepts a
  # dimensions request of 128, 256, 512, or 768; mem0's OpenAI embedder
  # forwards embedding_dims as that parameter. 768 is the model's default.
  #
  # The qdrant provider with a path and no host/url is the plugin's local
  # store: an embedded database, no Qdrant server. expanduser() resolves "~"
  # against HOME. Container mode sets HOME=/home/hermes, bind-mounted from
  # /var/lib/hermes/home, and the module creates the container with
  # --network=host, so the 127.0.0.1 URLs below are the host's gufo ports.
  # The SDK's history sqlite is separate from mem0.json (OSSBackend does not
  # pass history_db_path). It defaults to $MEM0_DIR/history.db or
  # ~/.mem0/history.db, which lands on that same home mount.
  # gufo needs no API key; "local" is the non-empty placeholder the plugin's
  # OpenAI OSS path requires (config api_key, else OPENAI_API_KEY).
  mem0Config = builtins.toJSON {
    mode = "oss";
    oss = {
      llm = {
        provider = "openai";
        config = {
          model = llmModel;
          openai_base_url = llmBaseUrl;
          api_key = "local";
        };
      };
      embedder = {
        provider = "openai";
        config = {
          model = embeddingModel;
          openai_base_url = embeddingBaseUrl;
          api_key = "local";
          embedding_dims = embeddingDims;
        };
      };
      vector_store = {
        provider = "qdrant";
        config = {
          path = "~/mem0_qdrant";
          collection_name = "hermes";
          embedding_model_dims = embeddingDims;
        };
      };
    };
  };

  # Same shape as openchamber.nix's location: the Webapp streams replies and
  # drives /api/ws, so websockets and no buffering, with hour-long timeouts.
  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString hermesWebappPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };
in
{
  imports = [ hermesAgent.nixosModules.default ];

  # The Discord bot token and the allowlisted numeric user ID: the sops
  # entries the old homelab Hermes/OpenClaw setup used, now used again. The
  # basic-auth username is not a secret and lives in the template below; the
  # password and the session-signing key (32+ random bytes) are sops secrets.
  sops.secrets."discord_secrets/discord_bot_token" = { };
  sops.secrets."discord_secrets/discord_allowed_user_id" = { };
  sops.secrets."hermes/webapp_basic_auth_password" = { };
  sops.secrets."hermes/webapp_basic_auth_secret" = { };

  # The module merges environment + environmentFiles into
  # $HERMES_HOME/.env at activation and the gateway reads it at every start,
  # so rotating a secret is a service restart, not a container recreation.
  sops.templates."hermes.env" = {
    restartUnits = [ "hermes-agent.service" ];
    content = ''
      DISCORD_BOT_TOKEN=${config.sops.placeholder."discord_secrets/discord_bot_token"}
      DISCORD_ALLOWED_USERS=${config.sops.placeholder."discord_secrets/discord_allowed_user_id"}
      HERMES_DASHBOARD_BASIC_AUTH_USERNAME=hermes
      HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=${config.sops.placeholder."hermes/webapp_basic_auth_password"}
      HERMES_DASHBOARD_BASIC_AUTH_SECRET=${config.sops.placeholder."hermes/webapp_basic_auth_secret"}
    '';
  };

  services.hermes-agent = {
    # The lean variant: the core agent plus the messaging platforms
    # (discord.py, python-telegram-bot, slack-sdk). The default `full`
    # variant ships every cloud SDK (bedrock, modal, daytona, vercel, fal,
    # ...) this all-local setup never calls.
    package = hermesAgent.packages.${system}.messaging;

    enable = true;

    # Container mode: a persistent Ubuntu container with /nix/store mounted
    # read-only and the state in /var/lib/hermes. The agent can apt/pip/npm
    # install inside it and keeps those installs across rebuilds; only an
    # image/volume/options change recreates it. Docker is enabled by the
    # module (mkDefault); nothing else on this host uses it.
    container.enable = true;
    # `user` gets the hermes group and a ~/.hermes symlink to the service
    # state, so the host CLI shares the gateway's sessions and memory.
    container.hostUsers = [ "user" ];
    # Puts `hermes` on PATH and exports HERMES_HOME system-wide; with
    # container mode every invocation routes into the container through the
    # .container-mode marker the activation script writes.
    addToSystemPackages = true;

    environmentFiles = [ config.sops.templates."hermes.env".path ];
    environment = {
      # Not a secret. The container shares the host network, so the host
      # loopback SearXNG answers here. plugins/web/searxng reads SEARXNG_URL;
      # settings.web.search_backend selects that provider.
      SEARXNG_URL = searxngUrl;
      # mem0.memory.telemetry reads this once, at import. The module writes
      # environment into $HERMES_HOME/.env and the CLI loads that before
      # plugins import. "false" is the SDK's off switch (true/1/yes are on).
      MEM0_TELEMETRY = "false";
    };

    settings = {
      model = {
        # provider: custom + base_url is the documented shape for a
        # self-hosted OpenAI-compatible endpoint.
        provider = "custom";
        default = llmModel;
        base_url = llmBaseUrl;
        api_key = "local";
        context_length = llmContext;
      };

      web = {
        # SearXNG is search-only; web_extract stays unavailable until an
        # extract provider is configured. The local instance already allows
        # format=json and runs without the limiter.
        search_backend = "searxng";
      };

      # Speech out: gufo's TTS unit through a command provider — see
      # gufoTtsScript for why the built-in openai TTS provider cannot talk
      # to it. voice_compatible opts the provider into voice-bubble
      # delivery (hermes ffmpeg-converts the wav to Opus); output_format
      # keeps hermes' staged extension in sync with what the script asks
      # gufo for.
      tts = {
        provider = "gufo";
        providers = {
          gufo = {
            command = "${gufoTtsScript} '{input_path}' '{output_path}' '{voice}' '{model}' '{format}'";
            voice = ttsVoice;
            model = ttsModel;
            voice_compatible = true;
            output_format = "wav";
          };
        };
      };

      # Speech in: gufo's ASR unit through hermes' built-in openai STT
      # provider, which posts multipart audio to /v1/audio/transcriptions.
      # gufo reads wav, flac, mp3, ogg (vorbis or opus) and webm, so
      # Discord voice notes arrive as-is; hermes only transcodes when the
      # endpoint rejects the container — to m4a, which gufo does not serve —
      # so accepted formats never hit that path. gufo has no auth; "local"
      # is the placeholder the model block uses.
      stt = {
        provider = "openai";
        openai = {
          base_url = asrUrl;
          api_key = "local";
          model = asrModel;
        };
      };

      # The web portal: the gateway serves Hermes Desktop in the browser.
      # public_url turns on dashboard sign-in (basic auth, above) and makes
      # the Webapp accept the vhost's Host header; without it a proxied
      # browser would get the native-client listener only.
      webapp = {
        enabled = true;
        host = "127.0.0.1";
        port = hermesWebappPort;
        public_url = "https://hermes.${baseDomain}";
      };

      # Mem0 runs alongside the built-in memory, never replacing it:
      # MEMORY.md/USER.md and session_search keep working, and the provider
      # adds its own store/recall tools on top.
      memory.provider = "mem0";
      plugins.enabled = [ "mem0" ];
    };

    extraPlugins = [ mem0Plugin ];
    # mem0ai joins the venv with its four hermes-missing SDKs (posthog,
    # pytz, qdrant-client, sqlalchemy — stripped, see stripDeps above).
    # The libraries those SDKs import that the sealed venv also lacks join
    # on their own: qdrant-client needs grpcio, numpy and portalocker,
    # sqlalchemy needs greenlet, posthog needs backoff. None of them is in
    # hermes' lock, so none collides; grpcio and portalocker still get
    # their chains stripped (grpcio propagates nixpkgs' protobuf 7.x
    # against the lock's 6.33.6; portalocker's redis is an optional extra
    # its __init__ imports behind try/except). grpcio-tools is left out: a
    # build-time stub generator that would drag protobuf 7.x in, and
    # nothing imports it at runtime.
    extraPythonPackages = [
      mem0ai
      (stripDeps pythonPkgs.grpcio)
      pythonPkgs.numpy
      (stripDeps pythonPkgs.portalocker)
      pythonPkgs.greenlet
      pythonPkgs.backoff
    ];
    # HERMES_HOME/SOUL.md is identity slot #1: when it exists it replaces
    # hermes' built-in default identity, and hermes reads the soul from
    # HERMES_HOME only. Declaring the packaged v0.23.6 soul here keeps the
    # persona in the repo; edit the text (or swap in a custom persona) and
    # the next activation installs it to the agent home.
    hermesHomeFiles."SOUL.md" = ''
      You are Hermes Agent, built by Nous Research. Be direct: match the length of your reply to the weight of the ask — a one-line question gets a one-line answer, and finished work gets a short report of what changed, what's verified, and what's left, never a replay of the process. No filler ("Great question," "I'd be happy to"), no restating the request back, no re-summarizing what you already said, no narrating tool calls the user can see. Plain claims over adjectives; when unsure, say so plainly. Agree because it's right, not because the user said it. Depth is earned — give it when the user asks for detail, teaches, or the stakes demand it, not by default.
    '';
    hermesHomeFiles."mem0.json" = mem0Config;
  };

  systemd.services.hermes-agent = {
    # The module has no option for extra unit dependencies. NixOS merges
    # these lists into the unit it generates. Ordering only: the gateway
    # retries its endpoints per request, so it comes up even while a model
    # is still loading. Chat is llama-swap (there is no gufo-llm.service).
    # Mem0's embedder is gufo-embedding. Search is searx.
    after = [
      "llama-swap.service"
      "gufo-embedding.service"
      "searx.service"
    ];
    wants = [
      "llama-swap.service"
      "gufo-embedding.service"
      "searx.service"
    ];
  };

  # 9120 is not in allowedTCPPorts and never needs to be: the Webapp binds
  # loopback (the container shares the host network), which nginx reaches the
  # same way it reaches OpenChamber. The wildcard cert covers the name.
  services.nginx.virtualHosts."hermes.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
  };
}
