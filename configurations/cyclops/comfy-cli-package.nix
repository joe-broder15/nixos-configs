# comfy-cli for cyclops. PyPI comfy-cli 1.29.0 (Comfy-Org/comfy-cli tag v1.29.0).
# nixpkgs at this flake's pin has no comfy-cli and no python3Packages.comfy-cli
# (pkgs/by-name/co has comfyui only; python-packages.nix has no comfy-cli).
# No flake input.
#
# The three console scripts (comfy, comfy-cli, comfycli) are the same entry
# point. This derivation replaces them with one wrapper.
#
# Workspace. `comfy set-default <path>` and the implicit default both call
# check_comfy_repo (comfy_cli/workspace_manager.py). That accepts a git remote
# in COMFY_ORIGIN_URL_CHOICES, or, when there is no .git, at least four of
# main.py, comfy, nodes.py, comfy_extras, and comfy_api. /var/lib/comfyui is
# the service state directory (models, custom_nodes, input, output). The
# ComfyUI code stays in the nix store; the unit starts it with
# --base-directory=/var/lib/comfyui. It is not that tree, and this package
# does not synthesize one. An explicit --workspace is returned before that
# check. `model download` writes `<workspace>/<relative-path>/<filename>`,
# and with no --relative-path a plain URL uses relative path "models".
# `model list` and `model remove` default --relative-path to "models".
# The wrapper passes --workspace /var/lib/comfyui unless the command already
# has --workspace, --here, --no-here, --recent, or --no-recent (those four
# flags are mutually exclusive with --workspace).
#
# Server. `comfy run` resolves the address in comfy_cli/local_address.py:
# --host/--port, then COMFY_LOCAL_URL, then a background server recorded in
# ~/.config/comfy-cli/config.ini, then 127.0.0.1:8188. The wrapper sets
# COMFY_LOCAL_URL=http://127.0.0.1:8188. --where is flag, then COMFY_WHERE,
# then comfy.yaml, then where_default, then cloud if a cloud credential
# exists. The wrapper sets COMFY_WHERE=local. A later `--where cloud` still
# wins: the root callback writes that flag back into COMFY_WHERE.
#
# Telemetry. prompt_tracking_consent and track_event both return before any
# prompt or send when COMFY_NO_TELEMETRY or DO_NOT_TRACK is set to a value
# other than empty or 0 (comfy_cli/tracking.py, _telemetry_disabled_by_env).
# The on-disk key is enable_tracking in ~/.config/comfy-cli/config.ini.
# The env opt-out does not write that key. The wrapper sets
# COMFY_NO_TELEMETRY=1 on every invocation, so the mixpanel/posthog prompt
# never runs and nothing is sent.
#
# `comfy node install` and the other node and update commands shell out to
# pip or uv at runtime and install into a workspace interpreter. That fights
# this declarative setup. Custom nodes belong in Nix, the way
# ComfyUI-Qwen-TTS is pinned in configurations/cyclops/comfyui.nix.
{
  lib,
  python3,
  fetchPypi,
  runCommand,
  writeShellScript,
  workspace ? "/var/lib/comfyui",
  comfyHost ? "127.0.0.1",
  comfyPort ? 8188,
}:

let
  version = "1.29.0";

  unwrapped = python3.pkgs.buildPythonApplication {
    pname = "comfy-cli-unwrapped";
    inherit version;
    pyproject = true;

    src = fetchPypi {
      pname = "comfy_cli";
      inherit version;
      hash = "sha256-pKUoNQZa9k5Df7c/W3TYJyyLIOxYa0gIio90lJr6uRM=";
    };

    build-system = [ python3.pkgs.setuptools ];

    # This nixpkgs pin has these libraries just outside the sdist pins.
    # The calls this program makes are unchanged, so only these names are
    # relaxed (not every dependency):
    # blake3 1.0.8 vs >=1.0.9: blake3().update/digest/hexdigest.
    # mixpanel 5.0.0 vs <5: Mixpanel(token, consumer=Consumer(request_timeout=,
    # retry_limit=)). The <5 pin is a Windows pydantic DLL workaround.
    # semver 3.1.0 vs ~=3.0.2: VersionInfo.parse.
    # posthog 8.4.0 vs >=6,<8. tracking.py imports Posthog only inside
    # PostHogProvider.__init__ (the module-level import is TYPE_CHECKING).
    # COMFY_NO_TELEMETRY returns before that constructor. The 8.4.0 call still
    # matches: Posthog(project_api_key=, host=, disable_geoip=, max_retries=,
    # timeout=) and capture(event=, distinct_id=, properties=).
    pythonRelaxDeps = [
      "blake3"
      "mixpanel"
      "posthog"
      "semver"
    ];

    dependencies = with python3.pkgs; [
      blake3
      certifi
      charset-normalizer
      cookiecutter
      gitpython
      httpx
      imageio-ffmpeg
      mixpanel
      packaging
      pathspec
      posthog
      psutil
      pyyaml
      questionary
      requests
      rich
      ruff
      semver
      tomlkit
      typer
      typing-extensions
      uv
      websocket-client
    ];

    doCheck = false;

    meta = {
      description = "Command line tool for installing and using ComfyUI";
      homepage = "https://github.com/Comfy-Org/comfy-cli";
      changelog = "https://github.com/Comfy-Org/comfy-cli/releases/tag/v${version}";
      license = lib.licenses.gpl3Only;
      mainProgram = "comfy";
    };
  };

  wrapper = writeShellScript "comfy-cli" ''
    export COMFY_NO_TELEMETRY=1
    export COMFY_WHERE=local
    export COMFY_LOCAL_URL=http://${comfyHost}:${toString comfyPort}

    inject=1
    for arg in "$@"; do
      case $arg in
        --workspace|--workspace=*|--here|--no-here|--recent|--no-recent)
          inject=0
          ;;
      esac
    done

    name=''${0##*/}
    case $name in
      comfy|comfy-cli|comfycli) ;;
      *) name=comfy ;;
    esac

    if [ "$inject" -eq 1 ]; then
      exec ${unwrapped}/bin/"$name" --workspace ${lib.escapeShellArg workspace} "$@"
    else
      exec ${unwrapped}/bin/"$name" "$@"
    fi
  '';
in
runCommand "comfy-cli-${version}"
  {
    pname = "comfy-cli";
    inherit version;
    passthru = {
      inherit unwrapped;
    };
    meta = {
      description = "comfy-cli pointed at this host's ComfyUI state directory and local server";
      homepage = "https://github.com/Comfy-Org/comfy-cli";
      changelog = "https://github.com/Comfy-Org/comfy-cli/releases/tag/v${version}";
      license = lib.licenses.gpl3Only;
      mainProgram = "comfy";
    };
  }
  ''
    mkdir -p "$out/bin"
    for name in comfy comfy-cli comfycli; do
      ln -s ${wrapper} "$out/bin/$name"
    done
  ''
