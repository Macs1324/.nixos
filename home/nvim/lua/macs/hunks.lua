-- Hunk operators on top of gitsigns: `gh{motion}` stages and `gH{motion}`
-- resets the hunks the motion covers, restricted to the lines it covers.
local M = {}

local pending

function M.apply()
  local first = vim.fn.line("'[")
  local last = vim.fn.line("']")
  local gitsigns = require("gitsigns")
  local range = { math.min(first, last), math.max(first, last) }
  if pending == "reset" then
    gitsigns.reset_hunk(range)
  else
    gitsigns.stage_hunk(range)
  end
end

-- For an expression mapping: arms the operator and returns `g@`, so the next
-- motion (or the visual selection) is what gets staged or reset.
function M.operator(action)
  pending = action
  vim.o.operatorfunc = "v:lua.require'macs.hunks'.apply"
  return "g@"
end

-- Moves to the first line of a hunk. where is "next", "prev", "first" or
-- "last". gitsigns' own nav_hunk lands on the bottom of the previous hunk, so
-- the jump is done here from get_hunks, which is synchronous.
function M.goto_hunk(where)
  local hunks = require("gitsigns").get_hunks()
  if not hunks or #hunks == 0 then
    return
  end
  local starts = {}
  for _, hunk in ipairs(hunks) do
    -- A pure deletion has no added lines; its start is the line above it.
    table.insert(starts, math.max(hunk.added.start, 1))
  end
  table.sort(starts)
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local target
  if where == "first" then
    target = starts[1]
  elseif where == "last" then
    target = starts[#starts]
  elseif where == "next" then
    local ahead = vim.tbl_filter(function(l)
      return l > row
    end, starts)
    target = ahead[math.min(vim.v.count1, #ahead)]
  else
    local behind = vim.tbl_filter(function(l)
      return l < row
    end, starts)
    target = behind[math.max(#behind - vim.v.count1 + 1, 1)]
  end
  if target then
    vim.cmd("normal! m'")
    vim.api.nvim_win_set_cursor(0, { target, 0 })
    vim.cmd("normal! zv")
  end
end

return M
