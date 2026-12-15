{...}: {
  plugins = {
    blink-cmp = {
      enable = true;
      lazyLoad.settings.event = "InsertEnter";
      settings = {
        sources.default = ["lsp" "snippets" "path" "buffer"];

        # Nothing is selected until asked for; selecting previews the item.
        completion = {
          list.selection = {
            preselect = false;
            auto_insert = true;
          };
          accept.auto_brackets.enabled = true;
          menu.border = "rounded";
          documentation = {
            auto_show = true;
            window.border = "rounded";
          };
        };

        # noice shows signature help.
        signature.enabled = false;
        cmdline.enabled = false;

        # The library nixpkgs ships; never download one.
        fuzzy = {
          implementation = "prefer_rust_with_warning";
          prebuilt_binaries.download = false;
        };

        keymap = {
          preset = "none";
          "<C-p>" = ["select_prev" "fallback"];
          "<C-n>" = ["select_next" "fallback"];
          "<Up>" = ["select_prev" "fallback"];
          "<Down>" = ["select_next" "fallback"];
          "<C-u>" = ["scroll_documentation_up" "fallback"];
          "<C-d>" = ["scroll_documentation_down" "fallback"];
          "<C-Space>" = ["show" "fallback"];
          "<C-e>" = ["cancel" "fallback"];
          "<CR>" = ["accept" "fallback"];
          "<Tab>" = ["select_next" "snippet_forward" "fallback"];
          "<S-Tab>" = ["select_prev" "snippet_backward" "fallback"];
          "<C-j>" = ["snippet_forward" "fallback"];
          "<C-k>" = ["snippet_backward" "fallback"];
        };
      };
    };

    # blink's snippets source reads these.
    friendly-snippets.enable = true;

    # Autopairs
    nvim-autopairs = {
      enable = true;
      settings = {
        check_ts = true;
        disable_filetype = ["snacks_picker_input"];
        disable_in_macro = true;
        disable_in_visualblock = false;
        disable_in_replace_mode = true;
        enable_moveright = true;
        enable_afterquote = true;
        enable_check_bracket_line = false;
        enable_bracket_in_quote = true;
        break_undo = true;
        check_comma = true;
        map_cr = true;
        map_bs = true;
      };
    };
  };

  opts = {
    updatetime = 300;
    timeoutlen = 500;
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>tc";
      action.__raw = "function() vim.b.completion = vim.b.completion == false end";
      options = {
        desc = "Toggle completion";
        silent = true;
      };
    }
  ];
}
