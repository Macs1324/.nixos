local T = require("helpers")
local flow = require("macs.flow")

local function hl_fg(name)
  return vim.api.nvim_get_hl(0, { name = name }).fg
end

local function colour(slot)
  return tonumber(require("macs.palette")[slot]:sub(2), 16)
end

local function flow_wins()
  local found = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.w[w].macs_flow then
      table.insert(found, w)
    end
  end
  return found
end

local function open_float()
  local buf = vim.api.nvim_create_buf(false, true)
  return vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    row = 5,
    col = 10,
    width = 20,
    height = 5,
    border = "rounded",
  })
end

T.test("flow colours run blue, purple, cyan", function()
  T.eq(hl_fg("MacsFlow0"), colour("base0D"))
  T.eq(hl_fg("MacsFlow16"), colour("base0E"))
  T.eq(hl_fg("MacsFlow32"), colour("base0C"))
end)

T.test("flow moves clockwise over time", function()
  T.eq(flow.group(0, 48, 0), "MacsFlow0")
  T.eq(flow.group(12, 48, 0), "MacsFlow12")
  T.eq(flow.group(12, 48, 0.5), "MacsFlow0")
end)

T.test("the busy overlay covers the border and goes away", function()
  local win = open_float()
  local stop = flow.overlay(win)
  local wins = flow_wins()
  T.eq(#wins, 4)
  -- Every cell of the outer frame must be covered exactly once.
  local cells = {}
  for _, w in ipairs(wins) do
    local pos = vim.api.nvim_win_get_position(w)
    for r = 0, vim.api.nvim_win_get_height(w) - 1 do
      for c = 0, vim.api.nvim_win_get_width(w) - 1 do
        local key = (pos[1] + r) .. ":" .. (pos[2] + c)
        cells[key] = (cells[key] or 0) + 1
      end
    end
  end
  local inner = vim.api.nvim_win_get_position(win)
  local expected = {}
  for r = inner[1] - 1, inner[1] + 5 do
    for c = inner[2] - 1, inner[2] + 20 do
      if r == inner[1] - 1 or r == inner[1] + 5 or c == inner[2] - 1 or c == inner[2] + 20 then
        expected[r .. ":" .. c] = 1
      end
    end
  end
  T.eq(cells, expected)
  T.eq(vim.api.nvim_get_current_win() ~= wins[1], true)
  stop()
  T.eq(#flow_wins(), 0)
  vim.api.nvim_win_close(win, true)
end)

T.test("closing the window closes the overlay", function()
  local win = open_float()
  flow.overlay(win)
  T.eq(#flow_wins(), 4)
  vim.api.nvim_win_close(win, true)
  T.eq(T.wait(2000, function()
    return #flow_wins() == 0
  end), true)
end)

T.run()
