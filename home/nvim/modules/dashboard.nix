# The start screen, shown for `nvim` with no arguments. Snacks' own `startup`
# section needs lazy.nvim, so the start time is measured here instead.
{
  pkgs,
  hmConfig,
  ...
}: let
  colors = hmConfig.lib.stylix.colors.withHashtag;

  # The banner the start screen has always had. It is drawn as text where the
  # terminal cannot show pictures, and is the source of the picture below.
  banner = [
    "██████╗  █████╗ ███████╗███████╗██████╗ ██╗   ██╗██╗███╗   ███╗"
    "██╔══██╗██╔══██╗██╔════╝██╔════╝██╔══██╗██║   ██║██║████╗ ████║"
    "██████╔╝███████║███████╗█████╗  ██║  ██║██║   ██║██║██╔████╔██║"
    "██╔══██╗██╔══██║╚════██║██╔══╝  ██║  ██║╚██╗ ██╔╝██║██║╚██╔╝██║"
    "██████╔╝██║  ██║███████║███████╗██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║"
    "╚═════╝ ╚═╝  ╚═╝╚══════╝╚══════╝╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝"
  ];

  # The same banner as a picture, made once at build time: set in JetBrains
  # Mono, filled with the palette's blue-to-purple gradient, with a soft cyan
  # glow. The background is transparent so the terminal shows through.
  logo =
    pkgs.runCommand "nvim-logo.png" {
      nativeBuildInputs = [pkgs.imagemagick];
      banner = builtins.concatStringsSep "\n" banner;
      passAsFile = ["banner"];
      font = "${pkgs.nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFontMono-Regular.ttf";
    } ''
      magick -background none -fill white -font "$font" -pointsize 40 -interline-spacing -8 \
        label:@"$bannerPath" -trim +repage -bordercolor none -border 16 mask.png
      size=$(magick identify -format '%hx%w' mask.png)
      magick -size "$size" gradient:'${colors.base0E}-${colors.base0D}' -rotate 90 fill.png
      magick fill.png \( mask.png -alpha extract \) -compose CopyOpacity -composite text.png
      magick text.png \( +clone -background '${colors.base0C}' -shadow 70x6+0+0 \) +swap \
        -background none -layers merge +repage $out
    '';
in {
  extraFiles."lua/macs/logo.lua".source = ../lua/macs/logo.lua;
  extraFiles."lua/macs/tips.lua".source = ../lua/macs/tips.lua;

  globals = {
    macs_logo_file = "${logo}";
    macs_logo_banner = banner;
  };

  # Runs first in init.lua. The time shown is from here to UIEnter, so it leaves
  # out only what runs before init.lua is read.
  extraConfigLuaPre = ''
    vim.g.macs_start_ns = vim.uv.hrtime()
  '';

  plugins.snacks.settings.dashboard = {
    # Only for plain `nvim`; snacks would otherwise open it behind a directory's tree.
    enabled.__raw = "vim.fn.argc(-1) == 0";
    width = 48;
    # Recent files are listed for the directory nvim was opened in, so show them
    # relative to it. Long paths keep their file name and lose the middle.
    formats.file.__raw = ''
      function(item, ctx)
        local name = vim.fn.fnamemodify(item.file, ":.")
        if ctx.width and vim.fn.strchars(name) > ctx.width then
          local tail = vim.fn.fnamemodify(name, ":t")
          local keep = ctx.width - vim.fn.strchars(tail) - 2
          if keep > 0 then
            name = vim.fn.strcharpart(vim.fn.fnamemodify(name, ":h"), 0, keep) .. "…/" .. tail
          else
            name = "…" .. vim.fn.strcharpart(tail, vim.fn.strchars(tail) - ctx.width + 1)
          end
        end
        local dir, file = name:match("^(.*/)(.+)$")
        return dir and { { dir, hl = "dir" }, { file, hl = "file" } } or { { name, hl = "file" } }
      end
    '';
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
        # Rows: logo 7 + 1, keys 5 + 4 gaps + 1, recent 1 + 5 + 1, footer 1, and
        # 2 spare. Snacks clips from the bottom, so a section that does not fit is
        # left out: first the logo, then the recent files.
        enabled.__raw = "function() return vim.o.lines >= 28 end";
        __unkeyed-1.__raw = ''require("macs.logo").section({ padding = 1 })'';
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
