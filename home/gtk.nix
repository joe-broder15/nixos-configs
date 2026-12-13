{ pkgs, ... }:
{
  gtk = {
    enable = true;

    theme = {
      name = "Dracula";
      package = pkgs.dracula-theme;
    };

    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };

    cursorTheme = {
      name = "Dracula-cursors";
      package = pkgs.dracula-theme;
      size = 32;
    };

    font = {
      name = "FiraCode Nerd Font";
      size = 11;
    };

    gtk3.extraConfig = {
      gtk-application-prefer-dark-theme = true;
    };

    gtk4.theme = {
      name = "Dracula";
      package = pkgs.dracula-theme;
    };
    gtk4.extraConfig = {
      gtk-application-prefer-dark-theme = true;
    };
  };

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      gtk-theme = "Dracula";
      icon-theme = "Papirus-Dark";
      cursor-theme = "Dracula-cursors";
      color-scheme = "prefer-dark";
      font-name = "FiraCode Nerd Font 11";
    };
  };
}
