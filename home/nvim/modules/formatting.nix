# Formatting. conform formats on save where format.lua says so and on demand
# with <leader>lf. Formatters sit at the end of PATH, so a project's dev shell
# (or node_modules for prettier) wins. Svelte, C, C++, Zig and Java format
# through their language servers; prettier-plugin-svelte is not in nixpkgs.
{pkgs, ...}: {
  extraFiles."lua/macs/format.lua".source = ../lua/macs/format.lua;

  plugins.conform-nvim = {
    enable = true;
    lazyLoad.settings = {
      event = "BufWritePre";
      cmd = "ConformInfo";
    };
    settings = {
      formatters_by_ft.__raw = "require('macs.format').formatters_by_ft()";
      format_on_save.__raw = "require('macs.format').format_on_save";
      # Nothing to say when no formatter applies.
      notify_no_formatters = false;
      # Postgres unless the project configures sqlfluff. Exit 1 means some
      # violations could not be fixed; the rest was still fixed.
      formatters.sqlfluff = {
        options.dialect = "postgres";
        cwd.__raw = "require('macs.format').sqlfluff_cwd";
        exit_codes = [0 1];
      };
    };
  };

  extraPackagesAfter = [
    pkgs.prettier
    pkgs.biome
    pkgs.ruff
    pkgs.gotools
    pkgs.alejandra
    pkgs.shfmt
    pkgs.taplo
    pkgs.stylua
    pkgs.sqlfluff
    pkgs.tex-fmt
    pkgs.gdtoolkit_4
    pkgs.rustfmt
    pkgs.clang-tools
    pkgs.treefmt
  ];

  keymaps = [
    {
      mode = "n";
      key = "<leader>lf";
      action.__raw = "function() require('lz.n').trigger_load('conform.nvim') require('conform').format({ lsp_format = 'fallback', async = true }) end";
      options.desc = "Format buffer";
    }
  ];
}
