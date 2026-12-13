{ pkgs, ... }:

let
  latexPreviewer = pkgs.vscode-utils.buildVscodeMarketplaceExtension {
    mktplcRef = {
      publisher = "mjpvs";
      name = "latex-previewer";
      version = "0.9.9";
      hash = "sha256-fS/zRxOnIAfCvUto5W1+Cq30CC6TJrNn7zvu+9V/IpU=";
    };
  };
  vscodeLatex = pkgs.vscode-utils.buildVscodeMarketplaceExtension {
    mktplcRef = {
      publisher = "mathematic";
      name = "vscode-latex";
      version = "2.2.3";
      hash = "sha256-3Z6+kJhSP0zhVMakJPY/9zHBpnT0XGSUK5g324VyVFc=";
    };
  };
  opencode = pkgs.vscode-utils.buildVscodeMarketplaceExtension {
    mktplcRef = {
      publisher = "sst-dev";
      name = "opencode";
      version = "1.0.0";
      hash = "sha256-3eyBWrmkpIGzUeHqKXmWaIpEPZrALLIbfZtCPOMV4MQ=";
    };
  };
in
{
  programs.vscode = {
    enable = true;
    package = pkgs.vscode;
    profiles.default.userSettings = {
      "terminal.integrated.fontFamily" = "'GohuFont 11 Nerd Font Mono'";
      "terminal.integrated.fontSize" = 12;
      "editor.fontFamily" = "'GohuFont 14 Nerd Font Mono'";
      "editor.fontSize" = 14;
      "workbench.colorTheme" = "Dracula Theme";
    };
    profiles.default.extensions =
      (with pkgs.vscode-extensions; [
        rust-lang.rust-analyzer
        golang.go
        jnoortheen.nix-ide
        ms-python.python
        usernamehw.errorlens
        eamodio.gitlens
        johnpapa.vscode-peacock
        dracula-theme.theme-dracula
      ])
      ++ [
        latexPreviewer
        vscodeLatex
        opencode
      ];
  };
}
