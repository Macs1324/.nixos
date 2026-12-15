# The start screen, shown for `nvim` with no arguments. Snacks' own `startup`
# section needs lazy.nvim, so the start time is measured here instead.
{
  pkgs,
  hmConfig,
  ...
}: let
  colors = hmConfig.lib.stylix.colors.withHashtag;

  # The logo as coloured text, made once at build time: greyscale, then black
  # and white become the two blues of the wallpaper palette. Alpha is kept so
  # the terminal shows through.
  logo =
    pkgs.runCommand "nvim-logo.ansi" {
      nativeBuildInputs = [pkgs.imagemagick pkgs.chafa];
    } ''
      magick ${../../../assets/logo.png} -colorspace Gray -normalize \
        +level-colors '${colors.base0D},${colors.base0C}' logo.png
      chafa --format symbols --symbols block --colors full --size 36x16 --animate off logo.png > $out
    '';
in {
  # The path is exposed so the tests can read the built file.
  globals.macs_logo_file = "${logo}";

  # Runs first in init.lua. The time shown is from here to UIEnter, so it leaves
  # out only what runs before init.lua is read.
  extraConfigLuaPre = ''
    vim.g.macs_start_ns = vim.uv.hrtime()
  '';

  plugins.snacks.settings.dashboard = {
    # Only for plain `nvim`; snacks would otherwise open it behind a directory's tree.
    enabled.__raw = "vim.fn.argc(-1) == 0";
    width = 48;
    preset.keys = [
      {
        icon = "󰈞 ";
        key = "f";
        desc = "Find file";
        action.__raw = "function() Snacks.picker.files() end";
      }
      {
        icon = "󰊄 ";
        key = "w";
        desc = "Find text";
        action.__raw = "function() Snacks.picker.grep() end";
      }
      {
        icon = " ";
        key = "p";
        desc = "Projects";
        action.__raw = "function() Snacks.picker.projects() end";
      }
      {
        icon = " ";
        key = "c";
        desc = "NixOS config";
        # The same directory the projects picker lists, opened the same way.
        action.__raw = ''
          function()
            vim.cmd("cd " .. vim.fn.fnameescape(vim.fn.expand("~/.nixos")))
            Snacks.picker.files()
          end
        '';
      }
      {
        icon = " ";
        key = "q";
        desc = "Quit";
        action = ":qa";
      }
    ];
    sections = [
      {
        section = "terminal";
        cmd.__raw = ''{ "${pkgs.coreutils}/bin/cat", vim.g.macs_logo_file }'';
        # Rows: logo 16 + 1, keys 5 + 4 gaps + 1, recent 1 + 5 + 1, footer 1, and
        # 2 spare. Snacks clips from the bottom, so a section that does not fit is
        # left out: first the logo, then the recent files.
        enabled.__raw = "function() return vim.o.lines >= 37 end";
        height = 16;
        width = 36;
        indent = 6;
        padding = 1;
      }
      {
        section = "keys";
        gap = 1;
        padding = 1;
      }
      {
        title = "Recent files in this directory";
        section = "recent_files";
        cwd = true;
        limit = 5;
        indent = 2;
        enabled.__raw = "function() return vim.o.lines >= 20 end";
        padding = 1;
      }
      {
        __raw = ''
          function()
            -- Measured once, so a redraw does not make it grow.
            if not vim.g.macs_started_ms then
              vim.g.macs_started_ms = math.floor((vim.uv.hrtime() - vim.g.macs_start_ns) / 1e6 + 0.5)
            end
            local host = (vim.uv.os_gethostname() or ""):match("^[^.]+") or ""
            return {
              align = "center",
              text = { { host .. " · started in " .. vim.g.macs_started_ms .. " ms", hl = "footer" } },
            }
          end
        '';
      }
    ];
  };
}
