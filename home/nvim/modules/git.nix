{...}: {
  extraFiles."lua/macs/hunks.lua".source = ../lua/macs/hunks.lua;

  plugins.gitsigns = {
    enable = true;
    settings = {
      current_line_blame = true;
    };
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>gg";
      action.__raw = "function() Snacks.lazygit() end";
      options.desc = "LazyGit";
    }
    {
      mode = ["n" "x"];
      key = "gh";
      action.__raw = "function() return require('macs.hunks').operator('stage') end";
      options = {
        expr = true;
        desc = "Stage hunks";
      };
    }
    {
      mode = ["n" "x"];
      key = "gH";
      action.__raw = "function() return require('macs.hunks').operator('reset') end";
      options = {
        expr = true;
        desc = "Reset hunks";
      };
    }
    {
      mode = "o";
      key = "gh";
      action = "<Cmd>Gitsigns select_hunk<CR>";
      options.desc = "Hunk";
    }
    {
      mode = "n";
      key = "]h";
      action.__raw = "function() require('macs.hunks').goto_hunk('next') end";
      options.desc = "Next hunk";
    }
    {
      mode = "n";
      key = "[h";
      action.__raw = "function() require('macs.hunks').goto_hunk('prev') end";
      options.desc = "Previous hunk";
    }
    {
      mode = "n";
      key = "]H";
      action.__raw = "function() require('macs.hunks').goto_hunk('last') end";
      options.desc = "Last hunk";
    }
    {
      mode = "n";
      key = "[H";
      action.__raw = "function() require('macs.hunks').goto_hunk('first') end";
      options.desc = "First hunk";
    }
  ];
}
