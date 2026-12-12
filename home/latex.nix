{ pkgs, ... }:

let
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
