{...}: {
  # Claude Code runs in a snacks terminal on the right and talks to nvim over
  # the IDE protocol. `claude` itself comes from PATH (Home Manager), so no
  # terminal_cmd is set and Nixvim's own copy, which would come first on
  # nvim's PATH, is off.
  dependencies.claude-code.enable = false;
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
      # After <leader>as/ab/tree add, type the question straight away.
      focus_after_send = true;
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
    {
      mode = "n";
      key = "<leader>am";
      action = "<cmd>ClaudeCodeSelectModel<CR>";
      options.desc = "Start Claude with a model";
    }
    {
      mode = "n";
      key = "<leader>aC";
      action = "<cmd>ClaudeCodeCloseAllDiffs<CR>";
      options.desc = "Close Claude diffs";
    }
  ];

  # Sends reach a Claude in a tmux pane, and the tree and Claude can share
  # the right side. See macs/claude.lua.
  extraFiles."lua/macs/claude.lua".source = ../lua/macs/claude.lua;
  extraConfigLua = ''
    require("macs.claude").setup()
  '';

  # The Claude split reads "Claude" in the status line, not snacks_terminal.
  plugins.lualine.settings.extensions = [
    {
      __raw = ''
        {
          filetypes = { "snacks_terminal" },
          sections = {
            lualine_a = { "mode" },
            lualine_z = { function() return require("macs.claude").label() end },
          },
        }
      '';
    }
  ];

  autoCmd = [
    # Claude also writes files without a diff (auto-approved edits, the format
    # hook, sed), and nvim only rereads them on focus from the terminal. Moving
    # between windows inside nvim, or pausing, picks the changes up.
    {
      event = ["BufEnter" "WinEnter" "TermLeave" "FocusGained" "CursorHold"];
      callback.__raw = ''
        function()
          -- Inside an autocmd nvim only marks the check for later.
          vim.schedule(function()
            if vim.fn.mode() ~= "c" and vim.fn.getcmdwintype() == "" then
              vim.cmd("silent! checktime")
            end
          end)
        end
      '';
    }
    # In the file tree <leader>as adds the file under the cursor.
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
