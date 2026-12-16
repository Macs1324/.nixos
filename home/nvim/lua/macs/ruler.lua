-- A thin line at one column, drawn by a decoration provider. Marks are
-- ephemeral and set only while a line is drawn, so nothing is stored in the
-- buffer and nothing is cleared or edited during a redraw.
local M = {}

M.column = 80
M.char = "│"

local ns = vim.api.nvim_create_namespace("macs.ruler")
-- Where the bar sits in each window being drawn.
local cols = {}

function M.setup(opts)
  opts = opts or {}
  M.column = opts.column or M.column
  M.char = opts.char or M.char

  -- `:colorscheme` clears every group, so give the bar a quiet colour again
  -- after each one. It is a default: the Stylix look sets its own over it.
  local function colour()
    vim.api.nvim_set_hl(0, "MacsRuler", { default = true, link = "NonText" })
  end
  colour()
  vim.api.nvim_create_autocmd("ColorScheme", { callback = colour })

  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf)
      -- Only files in ordinary windows: not help, terminals, prompts or
      -- floats such as the picker's preview.
      if vim.bo[buf].buftype ~= "" or vim.api.nvim_win_get_config(win).relative ~= "" then
        return false
      end
      -- The bar is a window column, so a sideways scroll moves it, and a
      -- narrow window may not reach it at all.
      local info = vim.fn.getwininfo(win)[1]
      local at = M.column - info.leftcol
      if at < 0 or at >= info.width - info.textoff then
        return false
      end
      cols[win] = at
    end,
    on_line = function(_, win, buf, row)
      local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
      -- A NUL in the line would reach Vimscript as a Blob; it is drawn as ^@.
      if line and vim.fn.strdisplaywidth((line:gsub("%z", "^@"))) <= M.column then
        vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
          virt_text = { { M.char, "MacsRuler" } },
          virt_text_win_col = cols[win],
          hl_mode = "combine",
          priority = 1,
          ephemeral = true,
        })
      end
    end,
  })
end

return M
