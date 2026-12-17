-- Every highlight the editor owns, in terms of palette slots. The Stylix
-- colorscheme (mini.base16) paints the rest.
local M = {}

local p = require("macs.palette")

-- Gutter, statusline and tabline keep their text colour and lose the opaque
-- base01/base02 background, so they match the transparent editor.
local function groups()
  return {
    LineNr = { fg = p.base03 },
    LineNrAbove = { fg = p.base03 },
    LineNrBelow = { fg = p.base03 },
    -- Without a CursorLine background, the bold number marks the current line.
    CursorLineNr = { fg = p.base04, bold = true },
    CursorLine = {},
    CursorLineSign = { fg = p.base03 },
    CursorLineFold = { fg = p.base0C },
    SignColumn = { fg = p.base03 },
    FoldColumn = { fg = p.base0C },
    StatusLine = { fg = p.base04 },
    StatusLineNC = { fg = p.base03 },
    WinBar = { fg = p.base04 },
    WinBarNC = { fg = p.base03 },
    TabLine = { fg = p.base03 },
    TabLineFill = { fg = p.base03 },
    TabLineSel = { fg = p.base0B },
    -- The current tab is its accent as text; modified buffers show their
    -- usual inverted colour as text instead.
    MiniTablineCurrent = { fg = p.base0B, bold = true },
    MiniTablineVisible = { fg = p.base05, bold = true },
    MiniTablineHidden = { fg = p.base04 },
    MiniTablineTrunc = { fg = p.base05, bold = true },
    MiniTablineModifiedCurrent = { fg = p.base05, bold = true },
    MiniTablineModifiedVisible = { fg = p.base04, bold = true },
    MiniTablineModifiedHidden = { fg = p.base04 },
    GitSignsAdd = { fg = p.base0B },
    GitSignsChange = { fg = p.base0E },
    GitSignsDelete = { fg = p.base08 },
    GitSignsUntracked = { fg = p.base0D },

    -- Floats: the editor's own background, a quiet border, a violet title.
    NormalFloat = { link = "Normal" },
    FloatBorder = { fg = p.base03 },
    FloatTitle = { fg = p.base0E },
    -- which-key: no background boxes behind keys and arrows.
    WhichKeySeparator = { fg = p.base0B },
    WhichKeyFloat = { link = "NormalFloat" },
    SnacksPickerBorder = { fg = p.base03 },
    BlinkCmpMenuBorder = { fg = p.base03 },
    BlinkCmpDocBorder = { fg = p.base03 },
    NoiceCmdlinePopupBorder = { fg = p.base03 },
    SnacksPickerTitle = { fg = p.base0E },
    SnacksPickerBoxTitle = { fg = p.base0E },

    -- Accent.
    Directory = { fg = p.base0D },
    SnacksPickerMatch = { fg = p.base0D, bold = true },
    BlinkCmpLabelMatch = { fg = p.base0D, bold = true },

    MacsRuler = { fg = p.base02 },
  }
end

function M.apply()
  for name, spec in pairs(groups()) do
    -- Setting a group replaces it, so a group listed without a background has none.
    vim.api.nvim_set_hl(0, name, spec)
  end
end

return M
