{ pkgs, lib, ... }:

let
  fetchPluginWasm =
    {
      pname,
      version,
      url,
      hash,
    }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit pname version;
      src = pkgs.fetchurl { inherit url hash; };
      dontUnpack = true;
      installPhase = "cp $src $out";
    };

  zjstatus-hints = fetchPluginWasm rec {
    pname = "zjstatus-hints";
    version = "0.1.4";
    url = "https://github.com/b0o/zjstatus-hints/releases/download/v${version}/zjstatus-hints.wasm";
    hash = "sha256-k2xV6QJcDtvUNCE4PvwVG9/ceOkk+Wa/6efGgr7IcZ0=";
  };

  zellaude = fetchPluginWasm rec {
    pname = "zellaude";
    version = "0.5.1";
    url = "https://github.com/ishefi/zellaude/releases/download/v${version}/zellaude.wasm";
    hash = "sha256-63Ss3skvmN/m4XwAXBwY29cR1v3G8KMU3n5EUr9PF/k=";
  };

  pluginPermissions = {
    zjstatus-hints = [
      "ReadApplicationState"
      "MessageAndLaunchOtherPlugins"
    ];
    zellaude = [
      "ReadApplicationState"
      "ChangeApplicationState"
      "RunCommands"
      "ReadCliPipes"
      "MessageAndLaunchOtherPlugins"
    ];
  };
in
{
  home.packages = [ pkgs.jq ];

  home.activation.grantZellijPluginPermissions = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    ''
      PERMS="''${XDG_CACHE_HOME:-$HOME/.cache}/zellij/permissions.kdl"
      $DRY_RUN_CMD mkdir -p "$(dirname "$PERMS")"
    ''
    + lib.concatStrings (
      lib.mapAttrsToList (name: perms: ''
        PLUGIN="$HOME/.config/zellij/plugins/${name}.wasm"
        if ! grep -qF "\"$PLUGIN\"" "$PERMS" 2>/dev/null; then
          printf '"%s" {\n${lib.concatMapStrings (p: "    ${p}\\n") perms}}\n' "$PLUGIN" \
            | $DRY_RUN_CMD tee -a "$PERMS" > /dev/null
        fi
      '') pluginPermissions
    )
  );

  programs.zellij = {
    enable = true;
    enableZshIntegration = false;
    plugins = [
      pkgs.zellijPlugins.zjstatus
      zjstatus-hints
      zellaude
    ];
    settings = {
      load_plugins = lib.mkForce { _children = [ { zjstatus-hints = [ ]; } ]; };
      theme = "dracula";
      pane_frames = true;
      pane_frame_style = "full";
      show_startup_tips = false;
    };

    layouts.default =
      let
        bar = location: pluginConfig: {
          pane = {
            _props = {
              size = 1;
              borderless = true;
            };
            plugin = {
              _props.location = location;
            }
            // pluginConfig;
          };
        };
      in
      {
        layout.default_tab_template._children = [
          (bar "zellaude" { })
          { children = { }; }
          (bar "zjstatus" {
            format_left = "{pipe_zjstatus_hints}";
            format_space = "";

            pipe_zjstatus_hints_format = "{output}";
          })
        ];
      };
  };
}
