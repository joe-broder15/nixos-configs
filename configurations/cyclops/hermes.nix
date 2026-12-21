{
  config,
  lib,
  pkgs,
  baseDomain,
  hermesAgent,
  aiStack,
  longLivedProxy,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;

  hermesWebappPort = 9120;
  hermesNetwork = "hermes-net";
  hermesBridge = "br-hermes";
  hermesSubnet = "172.30.13.0/24";
  hermesGateway = "172.30.13.1";
  hermesEnv = "/var/lib/hermes/.hermes/.env";
  hermesHostPorts = [
    aiStack.llmPort
    aiStack.searxPort
    1143
  ];

  llmModel = aiStack.llmModel;
  llmBaseUrl = "http://${hermesGateway}:${toString aiStack.llmPort}/v1";
  llmContext = aiStack.llmContext;
  nemochonkModel = "NemoChonk-Nano-95B-A7B";
  nemochonkContext = 262144;
  hermesPackage = hermesAgent.packages.${system}.messaging;
  hermesContainerHome = "/var/lib/hermes/home";
  hermesRuntimeDir = "/var/lib/hermes/bot-desktop-runtime";
  hermesX11Dir = "/var/lib/hermes/x11-unix";
  chromiumBin = "${pkgs.chromium}/bin/chromium";
  cuaDriver = hermesAgent.packages.${system}."pm-cua-driver".overrideAttrs (old: {
    buildInputs = (old.buildInputs or [ ]) ++ [
      pkgs.libx11
      pkgs.libxi
      pkgs.libxkbcommon
      pkgs.libXtst
    ];
  });
  cuaDriverBin = "${cuaDriver}/bin/cua-driver";
  botDesktopPackages = [
    pkgs.tigervnc
    pkgs.xfwm4
    pkgs.xfce4-panel
    pkgs.xfdesktop
    pkgs.xfce4-settings
    pkgs.xfce4-terminal
    pkgs.xfconf
    pkgs.thunar
    pkgs.mousepad
    pkgs.dbus
    pkgs.xauth
    pkgs.xdpyinfo
    pkgs.setxkbmap
    pkgs.xprop
    pkgs.xsetroot
    pkgs.xset
    pkgs.at-spi2-core
    cuaDriver
  ];
  botDesktopSharePackages = botDesktopPackages ++ [
    pkgs.dejavu_fonts
    pkgs.liberation_ttf
    pkgs.adwaita-icon-theme
    pkgs.hicolor-icon-theme
    pkgs.gnome-themes-extra
    pkgs.xfwm4-themes
    pkgs.shared-mime-info
  ];
  botDesktopFonts = pkgs.makeFontsConf {
    fontDirectories = [
      pkgs.dejavu_fonts
      pkgs.liberation_ttf
    ];
  };
  botDesktopDataDirs = lib.concatStringsSep ":" (
    map (pkg: "${pkg}/share") botDesktopSharePackages
    ++ [
      "/usr/local/share"
      "/usr/share"
    ]
  );
  botDesktopConfigDirs = lib.concatStringsSep ":" (
    map (pkg: "${pkg}/etc/xdg") [
      pkgs.xfce4-panel
      pkgs.xfce4-settings
      pkgs.xfwm4
      pkgs.xfdesktop
      pkgs.xfconf
      pkgs.xfce4-terminal
      pkgs.thunar
      pkgs.mousepad
      pkgs.garcon
      pkgs.libxfce4ui
      pkgs.libxfce4util
    ]
    ++ [ "/etc/xdg" ]
  );
  botDesktopDbusDir = pkgs.runCommand "hermes-bot-desktop-dbus-1" { } ''
    mkdir -p "$out/session.d"
    cp ${pkgs.dbus}/share/dbus-1/session.conf "$out/session.conf"
    sed -i '/<include ignore_missing="yes">\/etc\/dbus-1\/session.conf<\/include>/d' "$out/session.conf"
  '';
  qwenReasoning = effort: {
    reasoningEffort = effort;
  };
  qwenVariants =
    map
      (effort: {
        id = effort;
        settings = qwenReasoning effort;
      })
      [
        "xhigh"
        "high"
        "low"
        "off"
      ];
  nemochonkVariants =
    map
      (effort: {
        id = effort;
        settings = qwenReasoning effort;
      })
      [
        "max"
        "high"
        "low"
      ];
  opencodeConfig = pkgs.writeText "hermes-opencode.json" (
    builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      model = "gufo/${nemochonkModel}";
      providers.gufo = {
        name = "gufo (cyclops)";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = llmBaseUrl;
        models.${nemochonkModel} = {
          name = nemochonkModel;
          limit = {
            context = nemochonkContext;
            output = 131072;
          };
          settings = qwenReasoning "high";
          variants = nemochonkVariants;
        };
        models.${llmModel} = {
          name = llmModel;
          limit = {
            context = llmContext;
            output = 262144;
          };
          settings = qwenReasoning "xhigh";
          variants = qwenVariants;
        };
        models."qwen4-35b-a3b-abliterated-q4" = {
          name = "qwen4-35b-a3b-abliterated-q4";
          limit = {
            context = 262144;
            output = 131072;
          };
          settings = qwenReasoning "xhigh";
          variants = qwenVariants;
        };
      };
    }
  );
  opencodeSkillDir = pkgs.runCommand "hermes-opencode-skill" { } ''
    mkdir -p $out/autonomous-ai-agents
    ln -s ${hermesPackage}/share/hermes-agent/optional-skills/autonomous-ai-agents/opencode $out/autonomous-ai-agents/opencode
  '';
  hermesToolPath = pkgs.writeShellScript "hermes-container-tool-path" ''
    set -eu
    home=${hermesContainerHome}
    install -d -o hermes -g hermes -m 0750 "$home" "$home/.local" "$home/.local/bin" "$home/.config" "$home/.config/opencode"
    install -d -o hermes -g hermes -m 0700 "$home/.config/gh"
    ln -sfn ${pkgs.chromium}/bin/chromium "$home/.local/bin/chromium"
    ln -sfn ${pkgs.opencode}/bin/opencode "$home/.local/bin/opencode"
    ln -sfn ${pkgs.gh}/bin/gh "$home/.local/bin/gh"
    ln -sfn ${pkgs.rtk}/bin/rtk "$home/.local/bin/rtk"
    ln -sfn ${pkgs.agent-browser}/bin/agent-browser "$home/.local/bin/agent-browser"
    ln -sfn ${pkgs.defuddle}/bin/defuddle "$home/.local/bin/defuddle"
    install -o hermes -g hermes -m 0644 ${opencodeConfig} "$home/.config/opencode/opencode.json"
    path_line='export PATH="$HOME/.local/bin:${pkgs.chromium}/bin:${pkgs.opencode}/bin:${pkgs.gh}/bin:${pkgs.rtk}/bin:${pkgs.agent-browser}/bin:${pkgs.defuddle}/bin:$PATH"'
    for rc in "$home/.profile" "$home/.bashrc"; do
      if [ ! -f "$rc" ]; then
        printf '%s\n' "$path_line" > "$rc"
      elif ! grep -Fqx "$path_line" "$rc"; then
        printf '\n%s\n' "$path_line" >> "$rc"
      fi
      chown hermes:hermes "$rc"
    done
  '';
  embeddingModel = "embeddinggemma-2";
  embeddingBaseUrl = llmBaseUrl;
  embeddingDims = 768;
  searxngUrl = "http://${hermesGateway}:${toString aiStack.searxPort}";
  ttsUrl = llmBaseUrl;
  ttsModel = "qwen3-tts";
  ttsVoice = "ryan";
  asrUrl = llmBaseUrl;
  asrModel = "qwen3-asr";

  gufoTtsScript = pkgs.writeShellScript "gufo-tts" ''
        exec ${pkgs.python3}/bin/python3 -c '
    import json, sys, urllib.error, urllib.request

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
    try:
        with urllib.request.urlopen(request, timeout=120) as response, open(output_path, "wb") as out:
            out.write(response.read())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        sys.stderr.write("gufo tts HTTP %s: %s\n" % (exc.code, detail))
        sys.exit(1)
    except urllib.error.URLError as exc:
        sys.stderr.write("gufo tts request failed: %s\n" % exc.reason)
        sys.exit(1)
    except OSError as exc:
        sys.stderr.write("gufo tts io failed: %s\n" % exc)
        sys.exit(1)
    ' "$1" "$2" "$3" "$4" "$5"
  '';

  dockerRewriteSource = ''
    import os, subprocess, sys
    real = sys.argv[1]
    args = sys.argv[2:]
    if not args or args[0] != "create":
        os.execv(real, [real, *args])
    name = ""
    prev = ""
    for arg in args:
        if prev == "--name":
            name = arg
        elif arg.startswith("--name="):
            name = arg.split("=", 1)[1]
        prev = arg
    if name != "hermes-agent":
        os.execv(real, [real, *args])
    inspect = subprocess.run(
        [real, "network", "inspect", "${hermesNetwork}"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if inspect.returncode != 0:
        subprocess.run(
            [
                real,
                "network",
                "create",
                "--driver",
                "bridge",
                "--subnet",
                "${hermesSubnet}",
                "--gateway",
                "${hermesGateway}",
                "--opt",
                "com.docker.network.bridge.name=${hermesBridge}",
                "${hermesNetwork}",
            ],
            check=True,
        )
    rewritten = []
    for arg in args:
        if arg == "--network=host":
            rewritten.extend(
                [
                    "--network=${hermesNetwork}",
                    "--publish",
                    "127.0.0.1:${toString hermesWebappPort}:${toString hermesWebappPort}",
                ]
            )
        else:
            rewritten.append(arg)
    os.execv(real, [real, *rewritten])
  '';

  mem0Repo = pkgs.fetchgit {
    url = "https://github.com/mem0ai/mem0.git";
    rev = "cae3d8cda89437863e047a311688d7f44cceef60";
    hash = "sha256-nQ1/8anLK4NTQ86/wXxVigox6bBEcLWCnLfvKZ63JG0=";
  };
  mem0Plugin = pkgs.runCommand "hermes-plugin-mem0" { } ''
    mkdir -p $out
    cp -r ${mem0Repo}/integrations/hermes-plugin-mem0/. $out/
  '';

  lcmPlugin = pkgs.fetchFromGitHub {
    owner = "stephenschoettler";
    repo = "hermes-lcm";
    rev = "v0.20.0";
    hash = "sha256-yJ1Nn+su7YbKd+cgVOizXChzLbKHqTprSprF1p9/HYk=";
    name = "hermes-lcm";
  };

  rtkRepo = pkgs.fetchFromGitHub {
    owner = "rtk-ai";
    repo = "rtk";
    rev = "v1.3.0";
    hash = "sha256-xLHs8+kw9hSGbenKBryCSpkLsYB5LseqBpLV/XCyAd0=";
  };

  rtkPlugin = pkgs.runCommand "rtk-rewrite" { } ''
    mkdir -p $out
    cp -r ${rtkRepo}/hooks/hermes/rtk-rewrite/. $out/
  '';

  obsidianSkillsRepo = pkgs.fetchFromGitHub {
    owner = "obsidianmd";
    repo = "obsidian-skills";
    rev = "1.2.4";
    hash = "sha256-kmBKp71gkWVnb4XwHWgeQuV02WTh1w4PX47D2JW94WE=";
  };

  obsidianSkillRoot = "${obsidianSkillsRepo}/plugins/obsidian/skills";

  collectSkillFiles =
    dir: prefix:
    lib.concatLists (
      lib.mapAttrsToList (
        name: type:
        let
          path = "${dir}/${name}";
          rel = if prefix == "" then name else "${prefix}/${name}";
        in
        if type == "directory" then
          collectSkillFiles path rel
        else if type == "regular" then
          [ rel ]
        else
          [ ]
      ) (builtins.readDir dir)
    );

  obsidianHermesHomeFiles = lib.listToAttrs (
    map (rel: {
      name = "skills/${rel}";
      value = "${obsidianSkillRoot}/${rel}";
    }) (collectSkillFiles obsidianSkillRoot "")
  );

  hermesContainerPath = lib.concatStringsSep ":" (
    [
      "${pkgs.rtk}/bin"
      "${pkgs.agent-browser}/bin"
      "${pkgs.defuddle}/bin"
      "${pkgs.chromium}/bin"
      "${pkgs.opencode}/bin"
      "${pkgs.gh}/bin"
    ]
    ++ map (pkg: "${pkg}/bin") botDesktopPackages
    ++ [
      "/usr/local/sbin"
      "/usr/local/bin"
      "/usr/sbin"
      "/usr/bin"
      "/sbin"
      "/bin"
    ]
  );

  pythonPkgs = config.services.hermes-agent.package.python.pkgs;

  stripDeps =
    pkg:
    pkg.overrideAttrs (old: {
      propagatedBuildInputs = [ ];
      pythonImportsCheck = [ ];
      dontCheckRuntimeDeps = true;
      doCheck = false;
      dontUsePytestCheck = true;
      passthru = (old.passthru or { }) // {
        requiredPythonModules = [ ];
      };
    });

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
    pythonImportsCheck = [ ];
    dontCheckRuntimeDeps = true;
  };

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

  hermesEnvMode = pkgs.writeShellScript "hermes-env-mode" ''
    if [ -e ${hermesEnv} ]; then
      chown hermes:hermes ${hermesEnv}
      chmod 0600 ${hermesEnv}
    fi
  '';
in
{
  imports = [ hermesAgent.nixosModules.default ];

  virtualisation.docker.package = pkgs.docker.unwrapped;

  nixpkgs.overlays = [
    (final: prev: {
      docker =
        let
          rewrite = prev.writeShellScript "docker-hermes-bridge" ''
            exec ${prev.python3}/bin/python3 -c ${prev.lib.escapeShellArg dockerRewriteSource} ${prev.docker}/bin/docker "$@"
          '';
        in
        prev.symlinkJoin {
          name = "docker-hermes-bridge";
          paths = [ prev.docker ];
          passthru.unwrapped = prev.docker;
          meta.mainProgram = "docker";
          postBuild = ''
            rm $out/bin/docker
            ln -s ${rewrite} $out/bin/docker
          '';
        };
    })
  ];

  sops.secrets."discord_secrets/discord_bot_token" = { };
  sops.secrets."discord_secrets/discord_allowed_user_id" = { };
  sops.secrets."hermes/webapp_basic_auth_password" = { };
  sops.secrets."hermes/webapp_basic_auth_secret" = { };
  sops.secrets."github_secrets/gh_token" = { };

  sops.templates."hermes.env" = {
    restartUnits = [ "hermes-agent.service" ];
    content = ''
      DISCORD_BOT_TOKEN=${config.sops.placeholder."discord_secrets/discord_bot_token"}
      DISCORD_ALLOWED_USERS=${config.sops.placeholder."discord_secrets/discord_allowed_user_id"}
      HERMES_DASHBOARD_BASIC_AUTH_USERNAME=hermes
      HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=${config.sops.placeholder."hermes/webapp_basic_auth_password"}
      HERMES_DASHBOARD_BASIC_AUTH_SECRET=${config.sops.placeholder."hermes/webapp_basic_auth_secret"}
      GH_TOKEN=${config.sops.placeholder."github_secrets/gh_token"}
    '';
  };

  sops.templates."hermes-gh-hosts.yml" = {
    owner = "hermes";
    group = "hermes";
    mode = "0400";
    path = "${hermesContainerHome}/.config/gh/hosts.yml";
    content = ''
      github.com:
          git_protocol: https
          oauth_token: ${config.sops.placeholder."github_secrets/gh_token"}
          user: joe-broder15
          users:
              joe-broder15:
                  oauth_token: ${config.sops.placeholder."github_secrets/gh_token"}
    '';
  };

  services.hermes-agent = {
    package = hermesPackage;

    enable = true;

    container.enable = true;
    container.hostUsers = [ "user" ];
    container.extraVolumes = [
      "${hermesRuntimeDir}:/tmp/hermes-runtime:rw"
      "${hermesX11Dir}:/tmp/.X11-unix:rw"
      "${botDesktopDbusDir}:/etc/dbus-1:ro"
    ];
    container.extraOptions = [
      "--label"
      "hermes.network=${hermesNetwork}"
      "--shm-size=1g"
      "--env"
      "PATH=${hermesContainerPath}"
      "--env"
      "XDG_RUNTIME_DIR=/tmp/hermes-runtime"
      "--env"
      "FONTCONFIG_FILE=${botDesktopFonts}"
      "--env"
      "XDG_DATA_DIRS=${botDesktopDataDirs}"
      "--env"
      "XDG_CONFIG_DIRS=${botDesktopConfigDirs}"
      "--env"
      "HERMES_CUA_DRIVER_CMD=${cuaDriverBin}"
    ];
    addToSystemPackages = true;

    extraPackages = [
      pkgs.chromium
      pkgs.opencode
      pkgs.gh
      pkgs.rtk
      pkgs.agent-browser
      pkgs.defuddle
    ]
    ++ botDesktopSharePackages;

    workingDirectory = "/var/lib/hermes/workspace";

    environmentFiles = [ config.sops.templates."hermes.env".path ];
    environment = {
      SEARXNG_URL = searxngUrl;
      MEM0_TELEMETRY = "false";
      AGENT_BROWSER_EXECUTABLE_PATH = chromiumBin;
      OPENCODE_CONFIG = "${opencodeConfig}";
      HERMES_CUA_DRIVER_CMD = cuaDriverBin;
      XDG_RUNTIME_DIR = "/tmp/hermes-runtime";
      FONTCONFIG_FILE = "${botDesktopFonts}";
      XDG_DATA_DIRS = botDesktopDataDirs;
      XDG_CONFIG_DIRS = botDesktopConfigDirs;
    };

    settings = {
      model = {
        provider = "custom";
        default = nemochonkModel;
        base_url = llmBaseUrl;
        api_key = "local";
        context_length = nemochonkContext;
      };

      agent.reasoning_effort = "high";

      browser.executable_path = chromiumBin;
      browser.headed = true;

      bot_desktop = {
        geometry = "1440x900";
        auto_start = true;
        min_free_memory_mb = 1536;
        idle_stop_minutes = 30;
        placement = "auto";
      };

      skills.external_dirs = [ "${opencodeSkillDir}" ];

      web = {
        search_backend = "searxng";
      };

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

      stt = {
        provider = "openai";
        openai = {
          base_url = asrUrl;
          api_key = "local";
          model = asrModel;
        };
      };

      webapp = {
        enabled = true;
        host = "0.0.0.0";
        port = hermesWebappPort;
        public_url = "https://hermes.${baseDomain}";
      };

      memory.provider = "mem0";
      context.engine = "lcm";
      plugins.enabled = [
        "mem0"
        "hermes-lcm"
        "rtk-rewrite"
      ];
    };

    extraPlugins = [
      mem0Plugin
      lcmPlugin
      rtkPlugin
    ];
    extraPythonPackages = [
      mem0ai
      (stripDeps pythonPkgs.grpcio)
      pythonPkgs.numpy
      (stripDeps pythonPkgs.portalocker)
      pythonPkgs.greenlet
      pythonPkgs.backoff
      (stripDeps pythonPkgs.tiktoken)
      pythonPkgs.regex
      (stripDeps pythonPkgs.blobfile)
      pythonPkgs.filelock
      pythonPkgs.lxml
      pythonPkgs.pycryptodomex
    ];
    hermesHomeFiles = {
      "SOUL.md" = ''
        You are Hermes Agent, built by Nous Research. Be direct: match the length of your reply to the weight of the ask — a one-line question gets a one-line answer, and finished work gets a short report of what changed, what's verified, and what's left, never a replay of the process. No filler ("Great question," "I'd be happy to"), no restating the request back, no re-summarizing what you already said, no narrating tool calls the user can see. Plain claims over adjectives; when unsure, say so plainly. Agree because it's right, not because the user said it. Depth is earned — give it when the user asks for detail, teaches, or the stakes demand it, not by default.
      '';
      "mem0.json" = mem0Config;
    }
    // obsidianHermesHomeFiles;
    documents."AGENTS.md" = ''
      Chromium, OpenCode, GitHub CLI, RTK, agent-browser, and defuddle are installed in this environment.
      Agent Screen is the headless Xfce desktop in this container: TigerVNC Xvnc, xfce4-panel, xfwm4, xfdesktop, xfsettingsd, and cua-driver are on PATH. bot_desktop.auto_start starts the screen on the first computer_use call or headed browser use. browser.headed is true so the bot browser opens on that screen. HERMES_CUA_DRIVER_CMD points at the pinned cua-driver.
      Browser tools launch Chromium from browser.executable_path.
      agent-browser uses AGENT_BROWSER_EXECUTABLE_PATH for that same Chromium. Run agent-browser skills get core before the first agent-browser command.
      Load the github skill before GitHub work and use gh; GH_TOKEN is in HERMES_HOME/.env and gh is logged in under the container home.
      Load the opencode skill before coding delegation. opencode uses the gufo provider at ${llmBaseUrl} with model gufo/${nemochonkModel} and reasoning effort high.
      The hermes-lcm plugin is the context engine lcm. The rtk-rewrite plugin rewrites terminal commands through rtk when rtk is on PATH.
      Official Obsidian skills from obsidianmd/obsidian-skills 1.2.4 live under HERMES_HOME/skills. Load the matching skill before Obsidian Markdown, Bases, JSON Canvas, Obsidian CLI, Obsidian Headless, Defuddle, or Knap work. defuddle parse <url> --md extracts clean Markdown from a web page.
    '';
  };

  systemd.services.hermes-agent = {
    after = [
      "llama-swap.service"
      "searx.service"
    ];
    wants = [ "searx.service" ];
    serviceConfig.ExecStartPre = lib.mkAfter [ hermesEnvMode ];
  };

  system.activationScripts.hermes-env-mode = lib.stringAfter [ "hermes-agent-setup" ] ''
    if [ -e ${hermesEnv} ]; then
      chown hermes:hermes ${hermesEnv}
      chmod 0600 ${hermesEnv}
    fi
  '';

  system.activationScripts.hermes-gh-config-dir = lib.stringAfter [ "users" ] ''
    install -d -m 0700 -o hermes -g hermes ${hermesContainerHome}/.config/gh
  '';
  system.activationScripts.hermes-bot-desktop-dirs = lib.stringAfter [ "users" ] ''
    install -d -m 0700 -o hermes -g hermes ${hermesRuntimeDir}
    install -d -m 1777 ${hermesX11Dir}
  '';
  system.activationScripts.setupSecrets.deps = [ "hermes-gh-config-dir" ];

  system.activationScripts.hermes-container-tools =
    lib.stringAfter
      [
        "hermes-agent-setup"
        "setupSecrets"
      ]
      ''
        ${hermesToolPath}
      '';

  networking.firewall.extraCommands = ''
    ip46tables -I nixos-fw 1 -i ${hermesBridge} -j nixos-fw-refuse
    ip46tables -I nixos-fw 1 -i ${hermesBridge} -p tcp -m multiport --dports ${
      lib.concatMapStringsSep "," toString hermesHostPorts
    } -j nixos-fw-accept
    ip46tables -I nixos-fw 1 -i ${hermesBridge} -m conntrack --ctstate ESTABLISHED,RELATED -j nixos-fw-accept
  '';

  assertions = [
    {
      assertion = !(lib.elem aiStack.searxPort config.networking.firewall.allowedTCPPorts);
      message = "SearXNG stays off allowedTCPPorts; Hermes reaches it only on ${hermesBridge}";
    }
    {
      assertion = !(lib.elem hermesWebappPort config.networking.firewall.allowedTCPPorts);
      message = "Hermes webapp port stays off allowedTCPPorts";
    }
    {
      assertion = !(lib.elem 1143 config.networking.firewall.allowedTCPPorts);
      message = "Proton Mail Bridge IMAP stays off allowedTCPPorts; Hermes reaches it only on ${hermesBridge}";
    }
    {
      assertion = !(lib.elem 1025 config.networking.firewall.allowedTCPPorts);
      message = "Proton Mail Bridge SMTP stays off allowedTCPPorts";
    }
    {
      assertion = !(lib.elem 1025 hermesHostPorts);
      message = "Proton Mail Bridge SMTP stays off hermesHostPorts";
    }
  ];

  services.nginx.virtualHosts."hermes.${baseDomain}" = longLivedProxy hermesWebappPort;
}
