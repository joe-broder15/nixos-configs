{ pkgs, ... }:

let
  oh-my-tmux = pkgs.fetchFromGitHub {
    owner = "gpakosz";
    repo = ".tmux";
    rev = "58a3dcc0d718ec0fa1c0d5a2fddd640a1ad7a5b7";
    hash = "sha256-YDzbZVFhrAMBhOI8HVDxR3rEPkrEwG57IUbnZicmfn4=";
  };

  tmuxConfLocal = pkgs.runCommand "tmux.conf.local" { } ''
    sed \
      -e 's/^#set -g mouse on$/set -g mouse on/' \
      -e 's/^tmux_conf_theme_\(left\|right\)_separator_\(main\|sub\)=/#&/' \
      -e 's/^#\(tmux_conf_theme_\(left\|right\)_separator_\(main\|sub\)=.*\\uE0B[0-3].*\)/\1/' \
      ${oh-my-tmux}/.tmux.conf.local > "$out"
    test "$(grep -cx 'set -g mouse on' "$out")" = 1
    test "$(grep -cx '#set -g mouse on' "$out")" = 0
    for name in left_separator_main left_separator_sub right_separator_main right_separator_sub; do
      case "$name" in
        *_main) plain='""' ;;
        *) plain='"|"' ;;
      esac
      test "$(grep -cx "#tmux_conf_theme_$name=$plain" "$out")" = 1
      test "$(grep -cx "tmux_conf_theme_$name=$plain" "$out")" = 0
    done
    grep -q "^tmux_conf_theme_left_separator_main='\\\\uE0B0'" "$out"
    grep -q "^tmux_conf_theme_left_separator_sub='\\\\uE0B1'" "$out"
    grep -q "^tmux_conf_theme_right_separator_main='\\\\uE0B2'" "$out"
    grep -q "^tmux_conf_theme_right_separator_sub='\\\\uE0B3'" "$out"
    test "$(grep -c "^#tmux_conf_theme_.*separator_.*=.*\\\\uE0B" "$out")" = 0
  '';
in
{
  home.packages = with pkgs; [
    tmux
    perl
    gawk
    gnused
    gnugrep
  ];

  home.file.".tmux.conf".source = "${oh-my-tmux}/.tmux.conf";

  home.file.".tmux.conf.local" = {
    source = tmuxConfLocal;
    force = true;
  };
}
