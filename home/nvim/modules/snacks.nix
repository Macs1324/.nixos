# One plugin for most of the UI. The picker's sources live in finder.nix and the
# file tree in file-explorer.nix.
{...}: {
  plugins.snacks = {
    enable = true;
    settings = {
      bigfile.enabled = true;
      bufdelete.enabled = true;
      explorer.enabled = true;
      indent.enabled = true;
      input.enabled = true;
      lazygit = {
        enabled = true;
        # Read lazygit's own config (home/programs.nix) instead of generating one.
        configure = false;
        win.border = "rounded";
      };
      picker.enabled = true;
      quickfile.enabled = true;
      statuscolumn.enabled = true;
      words.enabled = true;

      # Floats (picker, lazygit, terminals) open without dimming what is behind.
      styles.float.backdrop = false;

      notifier = {
        enabled = true;
        timeout = 5000;
        top_down = false;
        level.__raw = "vim.log.levels.INFO";
      };

      scroll = {
        # Neovide animates scrolling itself.
        enabled.__raw = "not vim.g.neovide";
        animate.duration = {
          step = 10;
          total = 150;
        };
      };

      # Provides the ii, ai, [i and ]i keys, by indentation and whole lines.
      scope = {
        enabled = true;
        treesitter.enabled = false;
        keys.textobject = {
          ii.linewise = true;
          ai.linewise = true;
        };
      };
    };
  };

  # Snacks runs these, so they must not depend on the user's profile.
  dependencies = {
    fd.enable = true;
    git.enable = true;
    lazygit.enable = true;
    ripgrep.enable = true;
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>un";
      action.__raw = "function() Snacks.picker.notifications() end";
      options.desc = "Notification history";
    }
  ];
}
