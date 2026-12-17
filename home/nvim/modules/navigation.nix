{...}: {
  opts = {
    number = true;
    relativenumber = true;
  };

  # <C-h/j/k/l> move between splits and, at the edge, hand over to tmux (see
  # home/tmux.nix). Wrapping is off: tmux keeps the key when no pane is there.
  # The plugin's own maps are off: inside tmux it adds Vim-style terminal maps
  # (<C-w>:…) that, under Neovim, type "TmuxNavigateDown" into the terminal.
  # Normal mode is mapped here; the Claude terminal maps its own (ai.nix).
  plugins.tmux-navigator = {
    enable = true;
    settings = {
      no_wrap = 1;
      no_mappings = 1;
    };
    keymaps = [
      {
        key = "<C-h>";
        action = "left";
      }
      {
        key = "<C-j>";
        action = "down";
      }
      {
        key = "<C-k>";
        action = "up";
      }
      {
        key = "<C-l>";
        action = "right";
      }
      {
        key = "<C-\\>";
        action = "previous";
      }
    ];
  };

  keymaps = [
    {
      mode = "n";
      key = "<C-Left>";
      action.__raw = ''
        function()
          if vim.fn.winnr() == vim.fn.winnr('h') then
            vim.cmd('vertical resize -2')
          else
            vim.cmd('vertical resize +2')
          end
        end
      '';
      options.desc = "Expand window towards left";
    }
    {
      mode = "n";
      key = "<C-Right>";
      action.__raw = ''
        function()
          if vim.fn.winnr() == vim.fn.winnr('l') then
            vim.cmd('vertical resize -2')
          else
            vim.cmd('vertical resize +2')
          end
        end
      '';
      options.desc = "Expand window towards right";
    }
    {
      mode = "n";
      key = "<C-Up>";
      action.__raw = ''
        function()
          if vim.fn.winnr() == vim.fn.winnr('k') then
            vim.cmd('resize -2')
          else
            vim.cmd('resize +2')
          end
        end
      '';
      options.desc = "Expand window towards top";
    }
    {
      mode = "n";
      key = "<C-Down>";
      action.__raw = ''
        function()
          if vim.fn.winnr() == vim.fn.winnr('j') then
            vim.cmd('resize -2')
          else
            vim.cmd('resize +2')
          end
        end
      '';
      options.desc = "Expand window towards bottom";
    }
    {
      mode = "n";
      key = "\\";
      action = "<c-w>s";
      options.desc = "Horizontal split";
    }
    {
      mode = "n";
      key = "|";
      action = "<c-w>v";
      options.desc = "Vertical split";
    }

    # Tab navigation
    {
      mode = "n";
      key = "<leader>c";
      # Unlike :bdelete, this keeps the window layout.
      action.__raw = "function() Snacks.bufdelete() end";
      options.desc = "Close current tab";
    }
    {
      mode = "n";
      key = "<S-h>";
      action = "<cmd>bprevious<cr>";
      options.desc = "Previous tab";
    }
    {
      mode = "n";
      key = "<S-l>";
      action = "<cmd>bnext<cr>";
      options.desc = "Next tab";
    }
  ];
}
