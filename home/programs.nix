{
  config,
  lib,
  pkgs,
  ...
}: {
  programs.firefox = {
    enable = true;
    # Preserve the pre-26.05 profile location until it is migrated explicitly.
    configPath = ".mozilla/firefox";
  };

  programs.zen-browser = {
    enable = true;
    profiles = {
      default = {};
    };
  };

  programs.bat = {
    enable = true;
  };

  programs.emacs = {
    enable = true;
  };

  programs.zed-editor = {
    enable = true;
  };

  # The one lazygit config: nvim's <leader>gg reads it too.
  stylix.targets.lazygit.enable = false;
  programs.lazygit = {
    enable = true;
    settings = {
      git.diffRenderers = [{command = "delta --paging=never";}];
      # Inside nvim, files open in that nvim; elsewhere this starts one.
      os.editPreset = "nvim-remote";
      gui = {
        nerdFontsVersion = "3";
        theme = with config.lib.stylix.colors.withHashtag; {
          activeBorderColor = ["bold"];
          searchingActiveBorderColor = ["bold"];
          inactiveBorderColor = [base03];
          defaultFgColor = [base05];
          optionsTextColor = [base0D];
          selectedLineBgColor = [base02];
          cherryPickedCommitFgColor = [base0D];
          cherryPickedCommitBgColor = [base08];
          unstagedChangesColor = [base08];
        };
      };
    };
  };

  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      navigate = true;
      line-numbers = true;
      # The theme Stylix generates for bat, so diffs follow the wallpaper palette.
      syntax-theme = "base16-stylix";
    };
  };

  # Prebuilt nix-index database: `, cmd` runs anything from nixpkgs, and an
  # unknown command names the package that provides it.
  programs.nix-index.enable = true;
  programs.nix-index-database.comma.enable = true;

  programs.cava = {
    enable = true;
  };

  programs.btop = {
    enable = true;
  };

  programs.git = {
    enable = true;
    settings.user = {
      name = "Macs1324";
      email = "max.blank410@gmail.com";
    };
  };
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = true;
  };
}
