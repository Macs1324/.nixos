-- A thin line at one column, drawn by a decoration provider. Marks are
-- ephemeral and set only while a line is drawn, so nothing is stored in the
-- buffer and nothing is cleared or edited during a redraw.
local M = {}

M.column = 80
M.char = "│"

local ns = vim.api.nvim_create_namespace("macs.ruler")

function M.setup(opts)
  opts = opts or {}
  M.column = opts.column or M.column
  M.char = opts.char or M.char

  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, _, buf)
      -- Only files: not help, terminals, prompts or pickers.
      return vim.bo[buf].buftype == ""
    end,
    on_line = function(_, _, buf, row)
      local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
      if line and vim.fn.strdisplaywidth(line) <= M.column then
        vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
          virt_text = { { M.char, "MacsRuler" } },
          virt_text_win_col = M.column,
          hl_mode = "combine",
          priority = 1,
          ephemeral = true,
        })
      end
    end,
  })
end

return M
