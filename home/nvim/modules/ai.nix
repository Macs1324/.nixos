{...}: {
  # Claude Code runs in a snacks terminal on the right and talks to nvim over
  # the IDE protocol. `claude` itself comes from PATH (Home Manager), so no
  # terminal_cmd is set.
  plugins.claudecode = {
    enable = true;
    settings = {
      terminal = {
        provider = "snacks";
        split_side = "right";
        split_width_percentage = 0.4;
        # Ctrl-h/j/k/l leave the Claude split like any other window, into
        # tmux panes at the edge. Shift-Enter is Claude's newline. These are
        # functions: snacks maps a string as a non-expr callback that only
        # returns it, so a string here would do nothing.
        snacks_win_opts.keys = {
          claude_left = {
            __unkeyed-1 = "<C-h>";
            __unkeyed-2.__raw = "function() vim.cmd('TmuxNavigateLeft') end";
            mode = "t";
            desc = "Go to the window on the left";
          };
          claude_down = {
            __unkeyed-1 = "<C-j>";
            __unkeyed-2.__raw = "function() vim.cmd('TmuxNavigateDown') end";
            mode = "t";
            desc = "Go to the window below";
          };
          claude_up = {
            __unkeyed-1 = "<C-k>";
            __unkeyed-2.__raw = "function() vim.cmd('TmuxNavigateUp') end";
            mode = "t";
            desc = "Go to the window above";
          };
          claude_right = {
            __unkeyed-1 = "<C-l>";
            __unkeyed-2.__raw = "function() vim.cmd('TmuxNavigateRight') end";
            mode = "t";
            desc = "Go to the window on the right";
          };
        };
      };
      diff_opts = {
        layout = "vertical";
        open_in_new_tab = true;
      };
    };
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>ac";
      action = "<cmd>ClaudeCode<CR>";
      options.desc = "Toggle Claude";
    }
    {
      mode = "n";
      key = "<leader>af";
      action = "<cmd>ClaudeCodeFocus<CR>";
      options.desc = "Focus Claude";
    }
    {
      mode = "n";
      key = "<leader>ar";
      action = "<cmd>ClaudeCode --resume<CR>";
      options.desc = "Resume Claude session";
    }
    {
      mode = "n";
      key = "<leader>ab";
      action = "<cmd>ClaudeCodeAdd %<CR>";
      options.desc = "Add buffer to Claude";
    }
    {
      mode = "v";
      key = "<leader>as";
      action = "<cmd>ClaudeCodeSend<CR>";
      options.desc = "Send selection to Claude";
    }
    {
      mode = "n";
      key = "<leader>aa";
      action = "<cmd>ClaudeCodeDiffAccept<CR>";
      options.desc = "Accept Claude diff";
    }
    {
      mode = "n";
      key = "<leader>ad";
      action = "<cmd>ClaudeCodeDiffDeny<CR>";
      options.desc = "Deny Claude diff";
    }
  ];

  # In the file tree <leader>as adds the file under the cursor.
  autoCmd = [
    {
      event = "FileType";
      pattern = "snacks_picker_list";
      callback.__raw = ''
        function(ev)
          vim.keymap.set("n", "<leader>as", "<cmd>ClaudeCodeTreeAdd<CR>", {
            buffer = ev.buf,
            desc = "Add file to Claude",
          })
        end
      '';
    }
  ];
}
