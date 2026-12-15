-- Hunk operators on top of gitsigns: `gh{motion}` stages and `gH{motion}`
-- resets the hunks the motion covers, restricted to the lines it covers.
local M = {}

local pending

function M.apply()
  local first = vim.fn.line("'[")
  local last = vim.fn.line("']")
  local gitsigns = require("gitsigns")
  local act = pending == "reset" and gitsigns.reset_hunk or gitsigns.stage_hunk
  local top, bot = math.min(first, last), math.max(first, last)
  local function run_range()
    if bot >= top then
      act({ top, bot })
    end
  end
  -- gitsigns cannot take a deletion at the top of the file (the hunk "at line
  -- 0") by range, only by cursor. So do that one from line 1 first, then the
  -- rest of the range.
  local at_top = false
  if top == 1 then
    for _, hunk in ipairs(gitsigns.get_hunks() or {}) do
      at_top = at_top or hunk.added.start == 0
    end
  end
  if not at_top then
    return run_range()
  end
  local view = vim.fn.winsaveview()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  act(nil, nil, function()
    vim.schedule(function()
      vim.fn.winrestview(view)
      top = 2
      run_range()
    end)
  end)
end

-- For an expression mapping: arms the operator and returns `g@`, so the next
-- motion (or the visual selection) is what gets staged or reset.
function M.operator(action)
  pending = action
  vim.o.operatorfunc = "v:lua.require'macs.hunks'.apply"
  return "g@"
end

-- The text object: selects the hunk under the cursor linewise. gitsigns'
-- select_hunk goes to line 0 for a deletion at the top of the file, so the
-- lines are worked out here; a deletion is shown on the line above it.
function M.textobject()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  for _, hunk in ipairs(require("gitsigns").get_hunks() or {}) do
    local first = math.max(hunk.added.start, 1)
    local last = math.max(hunk.added.start + hunk.added.count - 1, first)
    if row >= first and row <= last then
      vim.cmd(("normal! %dGV%dG"):format(first, last))
      return
    end
  end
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
