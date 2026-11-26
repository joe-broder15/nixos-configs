{ pkgs, ... }:

let
  # scheme-basic has the lualatex/dvilualatex binaries, but not fontspec or
  # unicode-math. scheme-small is the next step up. scheme-medium also works,
  # but it pulls in ConTeXt and is much larger.
  #
  # unicode-math (pulled in by scheme-small) \RequirePackage's lualatex-math,
  # which lives in collection-luatex and is not part of scheme-small. Without
  # it, a normal LuaLaTeX math file dies before the previewer ever sees a DVI.
  #
  # enumitem and titlesec live in collection-latexextra, which scheme-small
  # does not include. The previewer cannot tlmgr-install a missing .sty, so a
  # resume dies on the first one (enumitem) before titlesec is even loaded.
  #
  # mathematic.vscode-latex lints with chktex and formats with latexindent,
  # and on Nix it cannot tlmgr-install them when they're missing.
  #
  # LaTeX Previewer (mjpvs.latex-previewer) does not use fontconfig. It shells
  # out to dvilualatex/lualatex and looks up OpenType files by basename under
  # latexPreview.latexFontDir. On NixOS that tree lives in the store, and it
  # has to be this same environment or the previewer and the engine disagree
  # about which fonts exist. The linter and formatter paths are pinned to this
  # same env so VS Code does not depend on PATH order to find them.
  texlive = pkgs.texliveSmall.withPackages (
    ps: with ps; [
      lualatex-math
      enumitem
      titlesec
      chktex
      latexindent
    ]
  );
in
{
  home.packages = [ texlive ];

  programs.vscode.profiles.default.userSettings = {
    "latexPreview.latexFontDir" = texlive.fonts;
    "latex.linter.path" = "${texlive}/bin/chktex";
    "latex.formatter.path" = "${texlive}/bin/latexindent";
  };
}
