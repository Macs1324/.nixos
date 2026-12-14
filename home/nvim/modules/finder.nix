{...}: let
  # A normal-mode key under <leader> that opens a snacks picker.
  pick = key: call: desc: {
    mode = "n";
    key = "<leader>${key}";
    action.__raw = "function() Snacks.picker.${call} end";
    options.desc = desc;
  };
in {
  plugins.snacks.settings.picker = {
    # A leading slash anchors to the directory being searched.
    exclude = [
      ".git"
      ".mypy_cache"
      "__pycache__"
      "*.ipynb"
      "/output"
      "/data"
    ];

    sources = {
      projects = {
        dev = ["~/Code" "~/uxtream"];
        # Expanded, or it is listed again as a recently used project.
        projects = [{__raw = "vim.fn.expand('~/.nixos')";}];
        patterns = [".git"];
        confirm.__raw = ''
          function(picker, item)
            picker:close()
            if item then
              -- Global, so every later search starts there.
              vim.cmd("cd " .. vim.fn.fnameescape(item.file))
              vim.schedule(function() Snacks.picker.files() end)
            end
          end
        '';
      };

      # Cancelling a preview restores the theme by name, and Stylix's has none
      # yet.
      colorschemes = {
        preview = "none";
        layout.preview = false;
      };

      # Enter runs the command instead of only filling in the command line.
      command_history.confirm.__raw = ''
        function(picker, item)
          picker:norm(function()
            picker:close()
            if not item then return end
            vim.schedule(function()
              vim.fn.histadd("cmd", item.cmd)
              local ok, err = pcall(vim.cmd, item.cmd)
              if not ok then vim.notify(err, vim.log.levels.ERROR) end
            end)
          end)
        end
      '';

      # Parts of words count too; snacks adds --word-regexp.
      grep_word.args.__raw = "{}";

      undo = {
        # Enter yanks the added lines; Ctrl-r restores the undo state.
        confirm.__raw = ''
          function(picker, item)
            picker:close()
            if item then
              vim.fn.setreg(vim.v.register, item.added_lines, item.added > 1 and "V" or "v")
            end
          end
        '';
        win.input.keys."<C-r>" = {
          __unkeyed-1 = "item_action";
          mode = ["n" "i"];
        };
      };

      git_branches.all = true;
      # Insert the register instead of copying it to another one.
      registers.confirm = "put";
      # Snacks hides variables, constants and strings, which leaves nothing to
      # list in Nix or JSON files.
      lsp_symbols.filter = {
        default = true;
        lua = true;
      };
      lsp_workspace_symbols.filter = {
        default = true;
        lua = true;
      };
    };
  };

  plugins.todo-comments.enable = true;

  keymaps = [
    # General
    (pick "sP" "pickers()" "Pickers")
    (pick "ss" "files()" "Find Files")

    # Search
    (pick "s:" "command_history()" "Command History")
    (pick "s," "buffers()" "Buffers")
    (pick "sh" "help()" "Help Pages")
    (pick "sk" "keymaps()" "Keymaps")
    (pick "su" "undo()" "Undo Tree")
    (pick "st" "todo_comments()" "Todo Comments")
    (pick "sT" "todo_comments({ keywords = { 'TODO', 'FIX', 'FIXME' } })" "Todo (TODO/FIX/FIXME)")
    (pick "sm" "marks()" "Marks")
    (pick "sj" "jumps()" "Jump List")
    (pick "sr" "registers()" "Registers")
    (pick "sc" "colorschemes()" "Colorschemes")
    (pick "ut" "colorschemes()" "Colorschemes")
    (pick "sw" "grep_word()" "Grep Word Under Cursor")

    # Files
    (pick "ff" "files()" "Find Files")
    (pick "fF" "files({ hidden = true, ignored = true })" "Find All Files (inc. hidden/ignored)")
    (pick "fw" "grep()" "Grep in Files")
    (pick "fW" "grep({ hidden = true, ignored = true })" "Grep All Files (inc. hidden/ignored)")
    (pick "fr" "recent()" "Recent Files")
    (pick "fp" "projects()" "Find Projects")

    # Git
    (pick "gL" "git_log()" "Git Commits")
    (pick "gb" "git_branches()" "Git Branches")
    (pick "gs" "git_status()" "Git Status")
    (pick "gS" "git_stash()" "Git Stash")

    # LSP
    (pick "fR" "lsp_references()" "LSP References")
    (pick "ld" "lsp_definitions()" "LSP Definitions")
    (pick "lD" "lsp_type_definitions()" "LSP Type Definitions")
    (pick "li" "lsp_implementations()" "LSP Implementations")
    (pick "ls" "lsp_symbols()" "Document Symbols")
    (pick "lS" "lsp_workspace_symbols()" "Workspace Symbols")
  ];
}
