# The start screen, shown for `nvim` with no arguments. Snacks' own `startup`
# section needs lazy.nvim, so the start time is measured here instead.
{...}: let
  # The banner the start screen has always had, drawn by lua/macs/start.lua.
  banner = [
    "██████╗  █████╗ ███████╗███████╗██████╗ ██╗   ██╗██╗███╗   ███╗"
    "██╔══██╗██╔══██╗██╔════╝██╔════╝██╔══██╗██║   ██║██║████╗ ████║"
    "██████╔╝███████║███████╗█████╗  ██║  ██║██║   ██║██║██╔████╔██║"
    "██╔══██╗██╔══██║╚════██║██╔══╝  ██║  ██║╚██╗ ██╔╝██║██║╚██╔╝██║"
    "██████╔╝██║  ██║███████║███████╗██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║"
    "╚═════╝ ╚═╝  ╚═╝╚══════╝╚══════╝╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝"
  ];
in {
  extraFiles."lua/macs/start.lua".source = ../lua/macs/start.lua;
  extraFiles."lua/macs/tips.lua".source = ../lua/macs/tips.lua;

  globals.macs_banner = banner;

  # Runs first in init.lua. The time shown is from here to UIEnter, so it leaves
  # out only what runs before init.lua is read.
  extraConfigLuaPre = ''
    vim.g.macs_start_ns = vim.uv.hrtime()
  '';

  plugins.snacks.settings.dashboard = {
    # Only for plain `nvim`; snacks would otherwise open it behind a directory's tree.
    enabled.__raw = "vim.fn.argc(-1) == 0";
    width = 48;
    # One section draws the whole screen: logo, cards, tip line and footer.
    sections = [
      {
        __unkeyed-1.__raw = ''require("macs.start").section()'';
      }
    ];
  };
}
