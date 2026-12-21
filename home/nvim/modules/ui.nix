{pkgs, ...}: {
  plugins = {
    lualine = {
      enable = true;
      settings = {
        options = {
          # Keep the colored mode block, let the rest of the bar show through.
          theme.__raw = ''
            (function()
              local theme = vim.deepcopy(require("lualine.themes.auto"))
              for _, mode in pairs(theme) do
                mode.b.bg = "None"
                mode.c.bg = "None"
              end
              return theme
            end)()
          '';
          section_separators = {
            left = "";
            right = "";
          };
        };
        sections = {
          lualine_a = ["mode"];
          lualine_b = ["branch" "diff"];
          # Nixvim drops empty lists, which would keep lualine's defaults.
          lualine_c.__raw = "{}";
          lualine_x = [
            "diagnostics"
            {
              __raw = ''
                function()
                  local names = {}
                  for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
                    table.insert(names, client.name)
                  end
                  return table.concat(names, ", ")
                end
              '';
            }
            "filetype"
          ];
          lualine_y.__raw = "{}";
          lualine_z = [
            {
              __raw = ''
                function()
                  return vim.fn.line(".") .. ":" .. vim.fn.col(".")
                end
              '';
            }
          ];
        };
      };
    };

    nui.enable = true;
    noice = {
      enable = true;
      settings.presets = {
        command_palette = true;
        inc_rename = true;
        lsp_doc_border = true;
      };
    };
    which-key = {
      enable = true;
      settings = {
        # A small box in the bottom-left corner, one cell in from the edge
        # (col 1; row -1 counts up from the bottom of the editor area). The
        # width range includes the border, so 58 leaves room on a 60-column screen.
        win = {
          border = "rounded";
          no_overlap = true;
          title = false;
          padding = [0 1];
          col = 1;
          row = -1;
          width = {
            min = 30;
            max = 58;
          };
          height = {
            min = 4;
            max = 0.6;
          };
        };
        spec = [
          {
            __unkeyed-1 = "<leader>a";
            group = "AI";
            desc = "Claude Code";
          }
          {
            __unkeyed-1 = "<leader>u";
            group = "UI";
            desc = "UI operations";
          }
          {
            __unkeyed-1 = "<leader>l";
            group = "LSP";
            desc = "Language Server Protocol";
          }
          {
            __unkeyed-1 = "<leader>r";
            desc = "Run file or project";
          }
          {
            __unkeyed-1 = "<leader>s";
            group = "Search";
            desc = "Search operations";
          }
          {
            __unkeyed-1 = "<leader>f";
            group = "Find";
            desc = "Find files and content";
          }
          {
            __unkeyed-1 = "<leader>g";
            group = "Git";
            desc = "Git operations";
          }
          {
            __unkeyed-1 = "<leader>t";
            group = "Toggle";
            desc = "Toggle settings";
          }
        ];
      };
    };

    mini-tabline = {
      enable = true;
    };

    mini = {
      enable = true;

      modules = {
        ai = {
          n_lines = 50;
          search_method = "cover_or_next";
        };
        comment = {
          mappings = {
            comment = "<leader>/";
            comment_line = "<leader>/";
            comment_visual = "<leader>/";
            textobject = "<leader>/";
          };
        };
        surround = {
          mappings = {
            add = "gsa";
            delete = "gsd";
            find = "gsf";
            find_left = "gsF";
            highlight = "gsh";
            replace = "gsr";
            update_n_lines = "gsn";
          };
        };
        # Written on quit and read from the start screen by macs.session, in
        # the default global directory; no Session.vim in the project.
        sessions = {
          autoread = false;
          autowrite = false;
          file = "";
        };
      };
    };
  };

  opts = {
    cursorline = true;
    # Rounded borders on every float; the ruler draws the 80th column.
    winborder = "rounded";
    # No `~` past the end of a buffer.
    fillchars = "eob: ";
    # Without `blank` a session leaves out nofile windows (the explorer)
    # instead of restoring them as empty splits. Without `terminal` it leaves
    # out terminals too: restored, Claude's split would start a second Claude
    # outside claudecode.nvim.
    sessionoptions = "buffers,curdir,folds,help,tabpages,winsize";
  };

  # Inside tmux the status line moves into the tmux bar (see home/tmux.nix,
  # which places it) and nvim hides its own. Elsewhere the plugin does nothing.
  # 1.1 errors on every update under nvim 0.13, which rejects its fill
  # character. Pinned to the upstream fix (vimpostor/vim-tpipeline#82); drop
  # the override once nixpkgs has a release newer than 1.1.
  extraPlugins = [
    (pkgs.vimPlugins.vim-tpipeline.overrideAttrs {
      version = "1.1-unstable-2026-12-16";
      src = pkgs.fetchFromGitHub {
        owner = "vimpostor";
        repo = "vim-tpipeline";
        rev = "b6e9cc1b5e301305ba72f3e9d644e7b20c6a7fef";
        hash = "sha256-MITVC2oUP+feaQ4NJUoniNcXLHPUIW5NlDsfPhmVXDU=";
      };
    })
  ];
  globals.tpipeline_autoembed = 0;

  extraFiles."lua/macs/flow.lua".source = ../lua/macs/flow.lua;
  extraFiles."lua/macs/session.lua".source = ../lua/macs/session.lua;

  extraConfigLua = ''
    -- UI specific lua config
    vim.opt.termguicolors = true
    require("macs.flow").setup()
    require("macs.session").setup()

    -- which-key 3.17's check_overlap compares the cursor with its box without
    -- the border, so the rounded frame can still cover the cursor, and nvim
    -- then pushes the squeezed box back up over it. This depends on 3.17's
    -- view internals (opts: row/col are the outer corner, width/height the
    -- inside): test the outer frame, and when it holds the cursor move the box
    -- to the top-left, one cell in, at its own height. If the cursor is there
    -- too, which-key's own handling applies.
    do
      local view = require("which-key.view")
      local check_overlap = view.check_overlap
      view.check_overlap = function(opts)
        if require("which-key.config").win.no_overlap == false then
          return
        end
        local bw = (opts.border and opts.border ~= "none") and 2 or 0
        local pos = vim.api.nvim_win_get_position(0)
        local row, col = pos[1] + vim.fn.winline() - 1, pos[2] + vim.fn.wincol() - 1
        local function holds(top, left)
          return row >= top and row <= top + opts.height + bw - 1 and col >= left and col <= left + opts.width + bw - 1
        end
        if not holds(opts.row, opts.col) then
          return
        end
        if holds(1, 1) then
          return check_overlap(opts)
        end
        opts.row, opts.col = 1, 1
      end
    end
  '';
}
