{ ... }:

{
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    oh-my-zsh = {
      enable = true;
      theme = "";
      plugins = [
        "git"
        "z"
      ];
    };

    history = {
      size = 100000;
      save = 100000;
      ignoreDups = true;
      share = true;
    };
  };

  programs.bash = {
    enable = true;
    bashrcExtra = ''
      # nix develop sources this file from its own rcfile before it exports
      # PATH and IN_NIX_SHELL. exec'ing here replaces bash and that setup
      # never runs, so the dev shell is empty (uv and the rest are missing).
      if [[ -z "$ZSH_VERSION" && $- == *i* ]]; then
        if [[ ''${#BASH_SOURCE[@]} -gt 1 && ''${BASH_SOURCE[1]} == *nix-shell* ]]; then
          PROMPT_COMMAND='exec zsh'
        else
          exec zsh
        fi
      fi
    '';
  };

  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      format = ''
        [╭╴](fg:arrow)$username$hostname$os$git_branch$git_status (at $directory)$cmd_duration$time( via $nix_shell$python$conda$nodejs$c$rust$java$docker_context)
        [╰─](fg:arrow)$character'';

      add_newline = true;

      palette = "normal";

      palettes.normal = {
        arrow = "#f8f8f2";
        os = "#8be9fd";
        os_admin = "#f1fa8c";
        directory = "#bd93f9";
        time = "#6272a4";
        node = "#50fa7b";
        git = "#ffb86c";
        git_status = "#6272a4";
        python = "#f1fa8c";
        conda = "#50fa7b";
        java = "#ff79c6";
        rust = "#ffb86c";
        clang = "#8be9fd";
        nix = "#8be9fd";
        duration = "#ff5555";
        text_color = "#f8f8f2";
        text_light = "#282a36";
      };

      username = {
        style_user = "bold os";
        style_root = "bold os_admin";
        format = "[  $user](fg:$style)";
        disabled = false;
        show_always = true;
      };

      hostname = {
        format = "[ 󰒋 $hostname](bold green) ";
        ssh_only = false;
        disabled = false;
      };

      os = {
        format = "on [($name)]($style) ";
        style = "bold blue";
        disabled = false;
        symbols = {
          Alpine = " ";
          Arch = " ";
          Debian = " ";
          EndeavourOS = " ";
          Fedora = " ";
          Linux = " ";
          Macos = " ";
          Manjaro = " ";
          Mint = " ";
          NixOS = " ";
          openSUSE = " ";
          Pop = " ";
          SUSE = " ";
          Ubuntu = " ";
          Windows = " ";
        };
      };

      character = {
        success_symbol = "[󰍟](fg:arrow)";
        error_symbol = "[󰍟](fg:red)";
      };

      directory = {
        format = "[$path](bold $style)[$read_only]($read_only_style) ";
        truncation_length = 2;
        style = "fg:directory";
        read_only_style = "fg:directory";
        before_repo_root_style = "fg:directory";
        truncation_symbol = "…/";
        truncate_to_repo = true;
        read_only = "  ";
      };

      time = {
        disabled = false;
        format = "at [󱑈 $time]($style)";
        time_format = "%H:%M";
        style = "bold fg:time";
      };

      cmd_duration = {
        format = "took [ $duration]($style) ";
        style = "bold fg:duration";
        min_time = 500;
      };

      git_branch = {
        format = "via [$symbol$branch]($style) ";
        style = "bold fg:git";
        symbol = " ";
      };

      git_status = {
        format = "[ $all_status$ahead_behind ]($style)";
        style = "fg:text_color bg:git";
        disabled = false;
      };

      docker_context = {
        disabled = false;
        symbol = " ";
      };

      package.disabled = true;

      fill.symbol = " ";

      nodejs = {
        format = "[ $symbol$version ]($style)";
        style = "bg:node fg:text_light";
        symbol = " ";
        version_format = "\${raw}";
        disabled = false;
      };

      python = {
        disabled = false;
        format = "[ \${symbol}\${pyenv_prefix}(\${version})( \\($virtualenv\\)) ]($style)";
        symbol = " ";
        version_format = "\${raw}";
        style = "bg:python fg:text_light";
      };

      conda = {
        format = "[ $symbol$environment ]($style)";
        style = "bg:conda fg:text_light";
        ignore_base = false;
        disabled = false;
        symbol = " ";
      };

      java = {
        format = "[ $symbol$version ]($style)";
        style = "bg:java fg:text_light";
        version_format = "\${raw}";
        symbol = " ";
        disabled = false;
      };

      c = {
        format = "[ $symbol($version(-$name)) ]($style)";
        style = "bg:clang fg:text_light";
        symbol = " ";
        version_format = "\${raw}";
        disabled = false;
      };

      rust = {
        format = "[ $symbol$version ]($style)";
        style = "bg:rust fg:text_light";
        symbol = " ";
        version_format = "\${raw}";
        disabled = false;
      };

      nix_shell = {
        disabled = false;
        heuristic = false;
        format = "[ $symbol$state( \\($name\\)) ]($style)";
        symbol = " ";
        style = "bg:nix fg:text_light";
        impure_msg = "dev";
        pure_msg = "pure";
      };
    };
  };
}
