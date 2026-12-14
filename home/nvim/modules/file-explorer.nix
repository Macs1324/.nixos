{...}: {
  plugins.web-devicons.enable = true;

  extraFiles."lua/macs/explorer.lua".source = ../lua/macs/explorer.lua;

  plugins.snacks.settings = {
    explorer.replace_netrw = true;

    picker.sources.explorer = {
      hidden = false;
      ignored = false;
      # Replaces the picker-wide list: notebooks and data/ belong in the tree.
      exclude = ["__pycache__"];
      layout = {
        # The search box only appears while searching with `/`.
        hidden = ["input"];
        auto_hide = ["input"];
        layout = {
          position = "right";
          width = 30;
          min_width = 30;
        };
      };
      actions = {
        toggle_filtered.__raw = "function(picker) require('macs.explorer').toggle_filtered(picker) end";
        file_copy.__raw = "function(picker) require('macs.explorer').copy(picker) end";
        file_cut.__raw = "function(picker) require('macs.explorer').cut(picker) end";
        file_paste.__raw = "function(picker) require('macs.explorer').paste(picker) end";
        file_rename.__raw = "function(picker) require('macs.explorer').rename(picker) end";
        file_delete.__raw = "function(picker) require('macs.explorer').delete(picker) end";
      };
      win.list = {
        wo = {
          number = true;
          relativenumber = true;
        };
        keys = {
          l = "confirm";
          "<CR>" = "confirm";
          h = "explorer_close";
          z = "explorer_close_all";
          a = "explorer_add";
          r = "file_rename";
          d = "file_delete";
          y = "file_copy";
          x = "file_cut";
          p = "file_paste";
          H = "toggle_filtered";

          # Snacks' own copy and move; move overwrites without asking.
          c = false;
          m = false;
          # These keep their global meaning in the tree.
          "<Esc>" = false;
          "<C-j>" = false;
          "<C-k>" = false;
        };
      };
    };
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>e";
      action.__raw = "function() Snacks.explorer() end";
      options.desc = "Toggle file tree";
    }
  ];
}
