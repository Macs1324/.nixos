{...}: {
  extraFiles = {
    "lua/macs/run.lua".source = ../lua/macs/run.lua;
    "lua/macs/tools.lua".source = ../lua/macs/tools.lua;
  };

  # tiny-inline-diagnostic loads when the first server attaches: it attaches
  # buffers from its own LspAttach handler, and lz.n replays the event that
  # loaded it, so the first buffer is attached too. inc-rename is not
  # lazy: a lazy stub of :IncRename has no live preview on its first use.
  # noice's inc_rename preset (ui.nix) shows the rename prompt.
  plugins.lz-n.enable = true;

  plugins.inc-rename.enable = true;

  # Diagnostics on the cursor line only; virtual_text stays off below.
  plugins.tiny-inline-diagnostic = {
    enable = true;
    lazyLoad.settings.event = "LspAttach";
    settings.options.show_all_diags_on_cursorline = false;
  };

  keymaps = [
    {
      mode = "n";
      key = "gd";
      action = "<cmd>lua vim.lsp.buf.definition()<cr>";
      options.desc = "Go to definition";
    }
    {
      mode = "n";
      key = "<leader>lr";
      action = "<cmd>lua vim.lsp.buf.references()<cr>";
      options.desc = "LSP References";
    }
    {
      mode = "n";
      key = "<leader>tf";
      action = "<cmd>ToggleAutoFormat<cr>";
      options.desc = "Toggle auto format";
    }
    {
      mode = "n";
      key = "<leader>le";
      action = "<cmd>lua vim.diagnostic.open_float()<cr>";
      options.desc = "Show line diagnostics";
    }
    {
      mode = "n";
      key = "<leader>ln";
      action.__raw = "function() return ':IncRename ' .. vim.fn.expand('<cword>') end";
      options = {
        desc = "Rename symbol";
        expr = true;
      };
    }
    {
      mode = "n";
      key = "<leader>la";
      action = "<cmd>lua vim.lsp.buf.code_action()<cr>";
      options.desc = "Code action";
    }
    {
      mode = "n";
      key = "<leader>lx";
      action.__raw = "function() Snacks.picker.diagnostics() end";
      options.desc = "Diagnostics";
    }
    {
      mode = "n";
      key = "<leader>lI";
      action.__raw = "function() require('macs.tools').show() end";
      options.desc = "Tools for this file";
    }
    {
      mode = "n";
      key = "<leader>r";
      action.__raw = "function() require('macs.run').run() end";
      options.desc = "Run file or project";
    }
  ];

  extraConfigLua = ''
    -- LSP specific configuration
    vim.diagnostic.config({
      virtual_text = false,
      signs = true,
      underline = true,
      update_in_insert = false,
    })

    -- Auto format toggle
    vim.g.auto_format = true

    -- conform formats on save while this is on (formatting.nix).

    -- Toggle auto format function
    local function toggle_auto_format()
      vim.g.auto_format = not vim.g.auto_format
      local status = vim.g.auto_format and "enabled" or "disabled"
      print("Auto format " .. status)
    end

    -- Create user command for toggling
    vim.api.nvim_create_user_command("ToggleAutoFormat", toggle_auto_format, {})
  '';
}
