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
