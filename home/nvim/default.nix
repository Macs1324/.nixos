{pkgs, ...}: {
  programs.nixvim = {
    imports = [
      ./modules/ai.nix
      ./modules/completion.nix
      ./modules/dashboard.nix
      ./modules/file-explorer.nix
      ./modules/finder.nix
      ./modules/formatting.nix
      ./modules/git.nix
      ./modules/highlights.nix
      ./modules/languages.nix
      ./modules/lsp.nix
      ./modules/markdown.nix
      ./modules/navigation.nix
      ./modules/neovide.nix
      ./modules/rust.nix
      ./modules/snacks.nix
      ./modules/treesitter.nix
      ./modules/ui.nix
      ./modules/ux.nix
    ];
    enable = true;
    nixpkgs.useGlobalPackages = true;
    # snacks.nvim clashes with the markdown queries of nvim-treesitter, and
    # friendly-snippets is found through its package.json, which a combined
    # plugin does not link.
    performance.combinePlugins = {
      enable = true;
      standalonePlugins = ["snacks.nvim" "friendly-snippets"];
    };
    performance.byteCompileLua = {
      enable = true;
      plugins = true;
    };

    globals.mapleader = " ";

    # Colorscheme comes from the Stylix nixvim target.

    clipboard = {
      providers.wl-copy.enable = true; # for Wayland
      register = "unnamedplus";
    };

    extraLuaPackages = ps: [ps.magick];
    extraPackages = [pkgs.imagemagick];
  };

  # Settings that must be known before Neovim starts belong in Neovide's own
  # config. Runtime and keybinding settings live in modules/neovide.nix.
  # The font comes from the Stylix neovide target.
  programs.neovide = {
    enable = true;
    settings = {
      fork = true;
      frame = "full";
      idle = true;
      startup-message-capture = true;
      tabs = false;
      title-hidden = false;
      vsync = true;
      wayland-app-id = "neovide";
    };
  };
}
