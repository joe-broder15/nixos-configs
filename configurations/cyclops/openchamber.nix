# OpenChamber on cyclops, in front of nginx the same way Open WebUI and ComfyUI are.
# Imported by configurations/cyclops/configuration.nix only.
#
# connoralydon/openchamber-nix is a fork of openchamber/openchamber (both MIT).
# This pin is 344c455, "Preserve Nix integration on OpenChamber 2.7.3". The
# flake's nixosModules.openchamber is nix/modules/openchamber.nix. Importing
# that file from a pinned fetchFromGitHub does not add a flake input.
#
# The web package's bun dependency hash was recorded with the fork's nixpkgs
# pin (1559d3daa3ec, bun 1.3.13 and Node 24). The build uses that nixpkgs for
# bun and Node 24 so the hash still matches. bun 1.3.13 mis-applies the
# virtual-core patch; virtualCorePatched below re-applies it before vite runs.
# The OpenCode process is pkgs.opencode from this flake's nixpkgs (2.4.1), the
# same package home/opencode.nix uses. OpenChamber 2.7.3 requires OpenCode
# >= 2.2.4 and does not ship its own OpenCode binary.
{
  config,
  pkgs,
  baseDomain,
  ...
}:

let
  openchamberPort = 3000;
  stateDir = "/var/lib/openchamber";
  # Chat preset ctx-size in configurations/common/ai-stack.nix. The GGUF
  # context_length is 1048576. The running preset uses half of that.
  modelContext = 524288;
  modelId = "Qwen4-35B-A3B";

  openchamberRev = "344c455d15c5c18e551f7aa7bcd90eadc6742b50";
  # builtins.fetchTarball, not pkgs.fetchFromGitHub: this path is imported
  # below, and an import that needs pkgs recurses through config.
  openchamberSrc = builtins.fetchTarball {
    url = "https://github.com/connoralydon/openchamber-nix/archive/${openchamberRev}.tar.gz";
    sha256 = "sha256-lAWqdqKrg3gT/LghrIL8Pt6/jhahM8Js6HJOtRrAivw=";
  };

  # Fork flake.lock nixpkgs (bun 1.3.13 and nodejs_24). The published
  # bunDeps output hash was computed with this pin. The rev is the lock
  # file's full sha; a shorter copy of it does not resolve.
  openchamberNixpkgs = import (pkgs.fetchFromGitHub {
    owner = "NixOS";
    repo = "nixpkgs";
    rev = "1559d3daa3ecc813a650b79375ea61b6741b8746";
    hash = "sha256-LQy14TZp77TwbQf40gg1V3jo8FwJG0jGDkAH+zRHqg8=";
  }) { system = pkgs.stdenv.hostPlatform.system; };

  # bun 1.3.13 applies bun-patches/@tanstack+virtual-core+3.19.11.patch in
  # the wrong place: `if (!flat || flat.length < need || min === 0)` lands
  # above `let flat`, and `if (lanes === 1)` is dropped. The browser then
  # throws ReferenceError: flat is not defined from getMeasurements
  # (ReceivedPagePanel -> vendor-tanstack-virtual-core). bun 1.4.4, the
  # packageManager in that repo, applies this same patch correctly, and so
  # does GNU patch. Re-apply it onto the published 3.19.11 tarball and copy
  # that dist over the bun 1.3.13 tree before vite runs.
  # Remove this once openchamber-web.nix is built with bun >= 1.4.4.
  # https://github.com/connoralydon/openchamber-nix/blob/344c455d15c5c18e551f7aa7bcd90eadc6742b50/bun-patches/@tanstack+virtual-core+3.19.11.patch
  virtualCoreTarball = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@tanstack/virtual-core/-/virtual-core-3.19.11.tgz";
    hash = "sha256-YedRM9t19bwbFlagleGpI4fAw7JLUFLyzZvwAoPFCB0=";
  };

  virtualCorePatched = pkgs.runCommand "tanstack-virtual-core-3.19.11-patched" {
    nativeBuildInputs = [
      pkgs.gnutar
      pkgs.patch
    ];
  } ''
    tar -xzf ${virtualCoreTarball}
    patch -d package -p1 < ${openchamberSrc}/bun-patches/@tanstack+virtual-core+3.19.11.patch
    mkdir -p "$out"
    cp -a package/dist "$out/dist"
  '';

  openchamberPackage = (openchamberNixpkgs.callPackage (
    openchamberSrc + "/nix/packages/openchamber-web.nix"
  ) { }).overrideAttrs (old: {
    buildPhase = pkgs.lib.replaceStrings [ "chmod -R u+w node_modules\n" ] [
      ''
        chmod -R u+w node_modules
        found=0
        checked=
        for dist in \
          node_modules/@tanstack/virtual-core/dist \
          node_modules/.bun/@tanstack+virtual-core@*/node_modules/@tanstack/virtual-core/dist \
          packages/*/node_modules/@tanstack/virtual-core/dist \
          packages/*/node_modules/.bun/@tanstack+virtual-core@*/node_modules/@tanstack/virtual-core/dist
        do
          [ -d "$dist" ] || continue
          found=1
          chmod -R u+w "$dist"
          cp -a ${virtualCorePatched}/dist/. "$dist/"
          checked="$dist/esm/index.js"
        done
        if [ "$found" -eq 0 ]; then
          echo "openchamber: @tanstack/virtual-core dist not found after bun install" >&2
          exit 1
        fi
        node -e '
          const fs = require("fs");
          const text = fs.readFileSync(process.argv[1], "utf8");
          const declared = text.indexOf("let flat = (_a = this._singleLaneMeasurements)");
          const guard = text.indexOf("if (!flat || flat.length < need || min === 0)");
          if (declared < 0 || guard < declared) {
            console.error("virtual-core patch still mis-applied", declared, guard);
            process.exit(1);
          }
        ' "$checked"
      ''
    ] old.buildPhase;
  });

  # OpenCode 2.4.1 does not list models for a generic OpenAI-compatible
  # provider. OpenChamber can still GET {baseURL}/models, which is the
  # router's /v1/models. The declared id is the preset name from the
  # in-progress rename. Until that lands, the router still advertises the
  # previous preset id, and a chat with this id does not resolve.
  opencodeConfig = pkgs.writeText "openchamber-opencode.json" (
    builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      model = "llama-cpp/${modelId}";
      providers."llama-cpp" = {
        name = "llama.cpp";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://127.0.0.1:8080/v1";
        models.${modelId} = {
          name = modelId;
          limit.context = modelContext;
        };
      };
    }
  );

  proxyLocation = {
    proxyPass = "http://127.0.0.1:${toString openchamberPort}";
    proxyWebsockets = true;
    extraConfig = ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
    '';
  };

  # The service runs git, ssh, node, and a shell. It must reach llama.cpp
  # on 127.0.0.1:8080, so the network stays open. State is /var/lib, which
  # ProtectSystem=full still allows. /home is not the workspace.
  hardenedService = {
    NoNewPrivileges = true;
    PrivateTmp = true;
    ProtectSystem = "full";
    ProtectHome = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    RestrictRealtime = true;
  };
in
{
  imports = [ (openchamberSrc + "/nix/modules/openchamber.nix") ];

  # 443 is open for the other vhosts. With no UI password, OpenChamber's
  # auth middleware allows every request. The password is loaded through
  # systemd credentials and never enters the Nix store.
  sops.secrets."openchamber/ui_password" = {
    restartUnits = [ "openchamber.service" ];
  };

  services.openchamber = {
    enable = true;
    package = openchamberPackage;
    stateDir = stateDir;
    host = "127.0.0.1";
    port = openchamberPort;
    openFirewall = false;
    passwordFile = config.sops.secrets."openchamber/ui_password".path;
    # Update checks POST an install id to api.openchamber.dev. Enterprise
    # mode leaves that id out, and it refuses Cloudflare tunnels and the
    # public relay unless a relay URL is pinned. Loopback bind is still
    # allowed. The llama.cpp provider is in the OpenCode file, so the
    # blocked "connect a provider" routes are unused.
    extraEnvironment = {
      OPENCODE_CONFIG = "${opencodeConfig}";
      OPENCHAMBER_ENTERPRISE_MODE = "1";
      OPENCHAMBER_RELAY_HOST = "off";
    };
    opencode = {
      enable = true;
      package = pkgs.opencode;
      host = "127.0.0.1";
      extraEnvironment.OPENCODE_CONFIG = "${opencodeConfig}";
    };
  };

  systemd.services.openchamber.serviceConfig = hardenedService;

  systemd.services.openchamber-opencode = {
    after = [
      "network-online.target"
      "llama-cpp.service"
    ];
    serviceConfig = hardenedService;
  };

  # 3000 is not in allowedTCPPorts. Loopback is already trusted, which is
  # how nginx reaches Open WebUI. The wildcard cert covers this name.
  services.nginx.virtualHosts."openchamber.${baseDomain}" = {
    forceSSL = true;
    useACMEHost = baseDomain;
    locations."/" = proxyLocation;
    extraConfig = ''
      client_max_body_size 1024m;
    '';
  };

  services.homer.settings.services = [
    {
      name = "OpenChamber";
      icon = "fas fa-comments";
      items = [
        {
          name = "OpenChamber";
          logo = "https://raw.githubusercontent.com/openchamber/openchamber/main/packages/web/public/pwa-512.png";
          url = "https://openchamber.${baseDomain}";
        }
      ];
    }
  ];
}
