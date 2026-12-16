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

    # The border flows while the picker has been busy for a moment. One 50 ms
    # check per open picker; it also re-opens the overlay when the box it
    # covers is resized or moved, since the overlay does not follow it.
    # This is a config hook, which runs after the source and call options are
    # merged, so it wraps whatever on_show / on_close they set.
    config.__raw = ''
      function(opts)
        -- Snacks can run this hook more than once on the same options.
        if opts.macs_flow_wrapped then return end
        opts.macs_flow_wrapped = true
        local on_show, on_close = opts.on_show, opts.on_close

        opts.on_show = function(picker)
          if on_show then on_show(picker) end

          local flow = require("macs.flow")
          local timer = vim.uv.new_timer()
          local stop, win, geo, busy_since

          -- A border with all eight parts, not "none" or a partial one.
          local function bordered(w)
            local border = vim.api.nvim_win_get_config(w).border
            if type(border) ~= "table" or #border < 8 then return false end
            for _, part in ipairs(border) do
              local c = type(part) == "table" and part[1] or part
              if c == nil or c == "" then return false end
            end
            return true
          end

          -- The window carrying the outer border: the root if it has one,
          -- else the first bordered box (the default layout's root has none).
          local function target()
            local wins = { picker.layout.root }
            local ids = vim.tbl_keys(picker.layout.box_wins)
            table.sort(ids)
            for _, id in ipairs(ids) do
              table.insert(wins, picker.layout.box_wins[id])
            end
            for _, w in ipairs(wins) do
              if w:win_valid() and bordered(w.win) then
                return w.win
              end
            end
          end

          local function geometry(w)
            return vim.inspect({ vim.api.nvim_win_get_position(w), vim.api.nvim_win_get_width(w), vim.api.nvim_win_get_height(w) })
          end

          local function release()
            if stop then
              stop()
              stop = nil
            end
          end

          local function cleanup()
            release()
            if not timer:is_closing() then
              timer:stop()
              timer:close()
            end
          end
          picker.macs_flow_cleanup = cleanup

          timer:start(50, 50, vim.schedule_wrap(function()
            if timer:is_closing() then return end
            if picker.closed then return cleanup() end
            if not picker:is_active() then
              busy_since = nil
              return release()
            end
            busy_since = busy_since or vim.uv.now()
            if stop then
              if not win or not vim.api.nvim_win_is_valid(win) or geometry(win) ~= geo then
                release()
              end
            end
            if not stop and vim.uv.now() - busy_since >= 150 then
              win = target()
              if win then
                geo = geometry(win)
                stop = flow.overlay(win)
              end
            end
          end))
        end

        opts.on_close = function(picker)
          if picker.macs_flow_cleanup then picker.macs_flow_cleanup() end
          if on_close then on_close(picker) end
        end
      end
    '';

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
