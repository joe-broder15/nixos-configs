{ pkgs, ... }:

let
  # Not in pkgs.vscode-extensions, so fetch the VSIX from the marketplace.
  # LaTeX versions match the copies already installed in this profile.
  # sst-dev.opencode 1.0.0 just runs `opencode` in a split terminal; the CLI
  # comes from programs.opencode.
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
  # Match the terminal font configured for Terminator (see zircon.nix).
  # terminal.integrated.fontFamily is parsed as CSS font-family, where an
  # unquoted identifier can't contain whitespace or digits; since the family
  # name here has both, it must be single-quoted or VS Code silently falls
  # back to its default terminal font instead of erroring.
  programs.vscode = {
    enable = true;
    package = pkgs.vscode;
    profiles.default.userSettings = {
      "terminal.integrated.fontFamily" = "'GohuFont 11 Nerd Font Mono'";
      "terminal.integrated.fontSize" = 12;
      # Same quoting rule as the terminal font above.
      "editor.fontFamily" = "'GohuFont 14 Nerd Font Mono'";
      # GohuFont is a bitmap font; point size must be 11 or 14.
      "editor.fontSize" = 14;
      # Must match the "label" in the dracula-theme extension's package.json,
      # not just "Dracula".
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
