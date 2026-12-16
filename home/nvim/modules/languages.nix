# Language servers and the checks that come with them. Every server starts
# only when a file of its filetype opens (vim.lsp.enable with nvim-lspconfig's
# filetypes) and sits at the end of PATH, so a project's dev shell wins.
# Formatters live in formatting.nix; their names are listed under tools here
# so the tools view shows them.
{
  pkgs,
  lib,
  hmConfig,
  ...
}: let
  cucumber-language-server = import ../../../lib/cucumber-language-server.nix {inherit pkgs;};

  # What each filetype gets: servers by their client name, and the extra
  # tools (executables) that format or check it. Read by the tools view as
  # vim.g.macs_tools.
  languages = [
    # TypeScript, JavaScript, Svelte, HTML, CSS. eslint and biome attach only
    # where the project configures them; tailwindcss only with a config.
    {
      filetypes = ["javascript" "javascriptreact" "typescript" "typescriptreact"];
      servers = ["ts_ls" "eslint" "biome" "tailwindcss"];
      tools = ["prettier"];
    }
    {
      filetypes = ["svelte"];
      servers = ["svelte" "eslint" "biome" "tailwindcss"];
    }
    {
      filetypes = ["html"];
      servers = ["html" "tailwindcss"];
      tools = ["prettier"];
    }
    # biome handles CSS and JSON but not scss or less.
    {
      filetypes = ["css"];
      servers = ["cssls" "biome" "tailwindcss"];
      tools = ["prettier"];
    }
    {
      filetypes = ["scss" "less"];
      servers = ["cssls" "tailwindcss"];
      tools = ["prettier"];
    }
    # rust-analyzer comes through rustaceanvim (rust.nix); clippy comes with
    # the project's Rust toolchain.
    {
      filetypes = ["rust"];
      servers = ["rust-analyzer"];
      tools = ["cargo-clippy" "rustfmt"];
    }
    {
      filetypes = ["python"];
      servers = ["basedpyright" "ruff"];
      tools = ["ruff"];
    }
    # staticcheck runs inside gopls.
    {
      filetypes = ["go" "gomod" "gowork" "gotmpl"];
      servers = ["gopls"];
      tools = ["goimports"];
    }
    {
      filetypes = ["nix"];
      servers = ["nixd"];
      tools = ["statix" "alejandra" "treefmt"];
    }
    # bashls runs shellcheck.
    {
      filetypes = ["sh" "bash"];
      servers = ["bashls"];
      tools = ["shellcheck" "shfmt"];
    }
    {
      filetypes = ["nu"];
      servers = ["nushell"];
    }
    {
      filetypes = ["yaml"];
      servers = ["yamlls"];
      tools = ["prettier"];
    }
    {
      filetypes = ["json" "jsonc"];
      servers = ["jsonls" "biome"];
      tools = ["prettier"];
    }
    {
      filetypes = ["toml"];
      servers = ["taplo"];
      tools = ["taplo"];
    }
    # ansiblels runs ansible-lint.
    {
      filetypes = ["yaml.ansible"];
      servers = ["ansiblels"];
      tools = ["ansible-lint" "prettier"];
    }
    # clangd runs clang-tidy.
    {
      filetypes = ["c" "cpp"];
      servers = ["clangd"];
      tools = ["clang-tidy" "clang-format"];
    }
    {
      filetypes = ["zig"];
      servers = ["zls"];
    }
    {
      filetypes = ["java"];
      servers = ["jdtls"];
    }
    {
      filetypes = ["sql"];
      servers = ["sqls"];
      tools = ["sqlfluff"];
    }
    {
      filetypes = ["markdown"];
      servers = ["marksman"];
      tools = ["prettier"];
    }
    {
      filetypes = ["tex" "plaintex" "bib"];
      servers = ["texlab"];
      tools = ["tex-fmt"];
    }
    {
      filetypes = ["lua"];
      servers = ["lua_ls"];
      tools = ["stylua"];
    }
    {
      filetypes = ["cucumber"];
      servers = ["cucumber_language_server"];
    }
    # The running Godot editor is the server.
    {
      filetypes = ["gdscript"];
      servers = ["gdscript"];
      tools = ["gdformat"];
    }
  ];

  # Tools no server brings along. gopls cannot work without go (nvim-lspconfig
  # runs `go env` to find its root), so go comes too, last on PATH.
  tools = [pkgs.statix pkgs.shellcheck pkgs.ansible-lint pkgs.go];

  # Each filetype belongs to one block, so its servers and tools are in one
  # place.
  duplicateFiletypes = let
    all = lib.concatMap (l: l.filetypes) languages;
  in
    lib.unique (lib.filter (ft: lib.count (x: x == ft) all > 1) all);

  # Server names, minus rust-analyzer, which rustaceanvim starts.
  servers = lib.remove "rust-analyzer" (lib.unique (lib.concatMap (l: l.servers) languages));

  # Server-specific setup, merged over `enable` and `packageFallback`.
  serverConfig = {
    gopls.config.settings.gopls.staticcheck = true;
    clangd.config.cmd = ["clangd" "--clang-tidy"];
    lua_ls.config.settings.Lua.diagnostics.globals = ["vim"];
    # basedpyright answers hover.
    ruff.config.on_attach.__raw = ''
      function(client)
        client.server_capabilities.hoverProvider = false
      end
    '';
    # Schemas come from the SchemaStore plugin, never the network, and are
    # loaded only when the server starts.
    yamlls.config = {
      settings.yaml.schemaStore = {
        enable = false;
        url = "";
      };
      before_init.__raw = "require('macs.languages').schemas_before_init('yaml')";
    };
    jsonls.config = {
      settings.json.validate.enable = true;
      before_init.__raw = "require('macs.languages').schemas_before_init('json')";
    };
    # nixpkgs from this flake's input; NixOS and Home Manager options for the
    # host nvim runs on.
    nixd.config.settings.nixd.__raw = let
      args = lib.concatMapStringsSep ", " lib.nixvim.toLuaObject [
        "${hmConfig.home.homeDirectory}/.nixos"
        hmConfig.home.username
      ];
    in "require('macs.languages').nixd_settings(${args}, vim.uv.os_gethostname())";
    # Missing from nixvim's package list.
    ansiblels.package = pkgs.ansible-language-server;
    # Missing from nixpkgs: built here.
    cucumber_language_server.package = cucumber-language-server;
    # Nothing to install: nvim connects to the editor.
    gdscript.package = null;
  };
in
  assert lib.assertMsg (duplicateFiletypes == [])
  "languages.nix lists these filetypes more than once: ${toString duplicateFiletypes}"; {
    extraFiles."lua/macs/languages.lua".source = ../lua/macs/languages.lua;

    plugins.lspconfig.enable = true;

    lsp.servers = lib.genAttrs servers (name:
      lib.recursiveUpdate {
        enable = true;
        packageFallback = true;
      } (serverConfig.${name} or {}));

    plugins.lint = {
      enable = true;
      lintersByFt.nix = ["statix"];
      # FileType, not BufReadPost: this autocmd is created before filetype
      # detection's, so on BufReadPost the filetype is still unknown.
      autoCmd.event = ["FileType" "BufWritePost"];
    };

    # Loads a project's allowed .envrc when nvim moves into it, quietly.
    plugins.direnv = {
      enable = true;
      settings.silent_load = 1;
    };
    dependencies.direnv.packageFallback = true;

    extraPlugins = [pkgs.vimPlugins.SchemaStore-nvim];
    extraPackagesAfter = tools;

    filetype.pattern = let
      ansible = "yaml.ansible";
    in {
      ".*/playbooks/.*%.ya?ml" = ansible;
      ".*/roles/[^/]+/tasks/.*%.ya?ml" = ansible;
      ".*/roles/[^/]+/handlers/.*%.ya?ml" = ansible;
      ".*/roles/[^/]+/defaults/.*%.ya?ml" = ansible;
      ".*/roles/[^/]+/vars/.*%.ya?ml" = ansible;
      ".*/site%.ya?ml" = ansible;
    };

    # Through JSON, because toLuaObject drops empty lists.
    globals.macs_tools.__raw = let
      byFiletype = lib.foldl' (acc: l:
        acc
        // lib.genAttrs l.filetypes (_: {
          inherit (l) servers;
          tools = l.tools or [];
        })) {}
      languages;
    in "vim.json.decode(${lib.nixvim.toLuaObject (builtins.toJSON byFiletype)})";

    extraConfigLua = ''
      vim.treesitter.language.register("yaml", "yaml.ansible")
    '';
  }
