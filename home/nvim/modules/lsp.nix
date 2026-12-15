{...}: {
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
