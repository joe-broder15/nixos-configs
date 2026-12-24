{
  pkgs,
  lib,
  grokBot,
  brave,
  ...
}:

{
  imports = [
    ./shell.nix
    ./gtk.nix
    ./alias.nix
    ./terminator.nix
    ./vscode.nix
    ./latex.nix
    ./zellij.nix
    ./tmux.nix
    ./opencode.nix
    ./hermes.nix
  ];

  home.username = "zircon";
  home.homeDirectory = "/home/zircon";

  home.stateVersion = "24.11";

  home.packages = with pkgs; [
    spotify
    brave
    nerd-fonts.gohufont
    nerd-fonts.fira-code
    discord
    zoom-us
    signal-desktop
    protonmail-desktop
    proton-vpn
    keepassxc
    claude-code
    chatgpt
    grok-build
    grokBot
    code-cursor
    pi-coding-agent
    gh
    gnomeExtensions.dash-to-panel
    tree
    fastfetch
    dnsutils
    gparted
    popsicle
    htop
    python3
    emacs
  ];

  dconf.settings."org/gnome/desktop/interface".clock-format = "12h";

  dconf.settings."org/gnome/shell" = {
    enabled-extensions = [
      pkgs.gnomeExtensions.dash-to-panel.extensionUuid
    ];
    favorite-apps = [
      "brave-browser.desktop"
      "Alacritty.desktop"
      "code.desktop"
      "grok-bot.desktop"
      "com.nousresearch.hermes.desktop"
      "org.gnome.Nautilus.desktop"
      "discord.desktop"
      "proton-mail.desktop"
      "signal.desktop"
      "org.keepassxc.KeePassXC.desktop"
      "steam.desktop"
    ];
  };

  programs.obsidian.enable = true;

  programs.git = {
    enable = true;
    settings.user = {
      name = "joe-broder15";
      email = "joe.broder@proton.me";
    };
  };

  programs.alacritty = {
    enable = true;
    theme = "dracula";
    settings.font = {
      normal.family = "GohuFont 11 Nerd Font Mono";
      size = 11;
    };
    settings.cursor.style.shape = "Beam";
  };

  programs.home-manager.enable = true;

  home.activation.generateSopsAgeKey = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    KEY_FILE="$HOME/.config/sops/age/keys.txt"
    if [ ! -f "$KEY_FILE" ]; then
      # $DRY_RUN_CMD is a Home Manager convention: it no-ops under `--dry-run`.
      $DRY_RUN_CMD mkdir -p "$(dirname "$KEY_FILE")"
      # Full store path since activation scripts run with a minimal PATH.
      $DRY_RUN_CMD ${pkgs.age}/bin/age-keygen -o "$KEY_FILE"
      $DRY_RUN_CMD chmod 600 "$KEY_FILE"
    fi
  '';

  home.activation.installSpacemacs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    EMACS_DIR="$HOME/.emacs.d"
    if [ ! -d "$EMACS_DIR" ]; then
      $DRY_RUN_CMD ${pkgs.git}/bin/git clone -b develop https://github.com/syl20bnr/spacemacs "$EMACS_DIR"
    fi
  '';
}
