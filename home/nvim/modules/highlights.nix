# One look: the Stylix palette, a named colorscheme for it, and every
# highlight the editor owns (lua/macs/highlights.lua) in terms of palette slots.
{
  lib,
  hmConfig,
  ...
}: let
  palette = lib.filterAttrs (name: _: lib.hasPrefix "base" name) hmConfig.lib.stylix.colors.withHashtag;
in {
  extraFiles = {
    "lua/macs/palette.lua".text = ''
      -- Generated from the Stylix palette; do not edit.
      return ${lib.generators.toLua {} palette}
    '';
    "lua/macs/highlights.lua".source = ../lua/macs/highlights.lua;
    "lua/macs/ruler.lua".source = ../lua/macs/ruler.lua;

    # The Stylix nixvim target sets mini.base16 up at startup but never names
    # it, so :colorscheme could not return to it. This is the same setup under
    # a name; the highlights follow on ColorScheme.
    "colors/stylix.lua".text = ''
      require("mini.base16").setup({ palette = require("macs.palette") })
      vim.g.colors_name = "stylix"
    '';
  };

  extraConfigLua = ''
    local highlights = require("macs.highlights")
    vim.api.nvim_create_autocmd("ColorScheme", {
      pattern = "stylix",
      callback = highlights.apply,
    })
    -- Startup already ran mini.base16 through Stylix; name it and own it.
    vim.g.colors_name = "stylix"
    highlights.apply()

    require("macs.ruler").setup({ column = 80, char = "│" })
  '';
}
