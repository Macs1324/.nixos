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
      action = "<Cmd>lua require('macs.hunks').textobject()<CR>";
      options.desc = "Hunk";
    }
    {
      mode = ["n" "x"];
      key = "]h";
      action.__raw = "function() require('macs.hunks').goto_hunk('next') end";
      options.desc = "Next hunk";
    }
    {
      mode = ["n" "x"];
      key = "[h";
      action.__raw = "function() require('macs.hunks').goto_hunk('prev') end";
      options.desc = "Previous hunk";
    }
    {
      mode = ["n" "x"];
      key = "]H";
      action.__raw = "function() require('macs.hunks').goto_hunk('last') end";
      options.desc = "Last hunk";
    }
    {
      mode = ["n" "x"];
      key = "[H";
      action.__raw = "function() require('macs.hunks').goto_hunk('first') end";
      options.desc = "First hunk";
    }
    {
      mode = "o";
      key = "]h";
      action.__raw = "function() return require('macs.hunks').motion('next') end";
      options = {
        expr = true;
        desc = "Hunk motion";
      };
    }
    {
      mode = "o";
      key = "[h";
      action.__raw = "function() return require('macs.hunks').motion('prev') end";
      options = {
        expr = true;
        desc = "Hunk motion";
      };
    }
    {
      mode = "o";
      key = "]H";
      action.__raw = "function() return require('macs.hunks').motion('last') end";
      options = {
        expr = true;
        desc = "Hunk motion";
      };
    }
    {
      mode = "o";
      key = "[H";
      action.__raw = "function() return require('macs.hunks').motion('first') end";
      options = {
        expr = true;
        desc = "Hunk motion";
      };
    }
  ];
}
