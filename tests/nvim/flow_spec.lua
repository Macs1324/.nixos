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

-- Pickers need a UI to be shown, so each case runs in a child with one attached.
local function child(dir)
  local cmd = { T.nvim_bin(), "--embed", "--headless", dir .. "/a.txt" }
  local chan = vim.fn.jobstart(cmd, { rpc = true, cwd = dir })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 160, 50, {})
  assert(T.wait(20000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end), "the child never finished starting")
  return chan
end

local function exec(chan, code)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, {})
end

local function stop_child(chan)
  pcall(vim.rpcrequest, chan, "nvim_command", "qall!")
end

local function open_picker(chan)
  exec(chan, "_G.P = Snacks.picker.files()")
  assert(T.wait(10000, function()
    return exec(chan, "return P.shown == true")
  end), "the picker never showed")
end

local function set_busy(chan, busy)
  exec(chan, "P.is_active = function() return " .. tostring(busy) .. " end")
end

local function child_flow_count(chan)
  return exec(chan, [[local n = 0
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      if vim.w[w].macs_flow then n = n + 1 end
    end
    return n]])
end

-- Runs body(chan) in a fresh child that is stopped even if body fails.
local function with_child(body)
  local chan = child(T.project({ ["a.txt"] = "a" }))
  local ok, err = pcall(body, chan)
  stop_child(chan)
  if not ok then
    error(err, 0)
  end
end

T.test("a busy picker flows its border", function()
  with_child(function(chan)
  open_picker(chan)
  T.eq(child_flow_count(chan), 0)
  set_busy(chan, true)
  T.eq(T.wait(400, function() return child_flow_count(chan) == 4 end), true)
  set_busy(chan, false)
  T.eq(T.wait(200, function() return child_flow_count(chan) == 0 end), true)
  end)
end)

T.test("a quick picker never flows", function()
  with_child(function(chan)
  open_picker(chan)
  set_busy(chan, true)
  vim.wait(100)
  set_busy(chan, false)
  local seen = false
  local deadline = vim.uv.now() + 400
  while vim.uv.now() < deadline do
    if child_flow_count(chan) > 0 then
      seen = true
    end
    vim.wait(20)
  end
  T.eq(seen, false)
  end)
end)

T.test("closing a busy picker closes the overlay", function()
  with_child(function(chan)
  open_picker(chan)
  set_busy(chan, true)
  T.eq(T.wait(400, function() return child_flow_count(chan) == 4 end), true)
  exec(chan, "P:close()")
  exec(chan, [[local done = false
    vim.schedule(function() vim.schedule(function() done = true end) end)
    vim.wait(2000, function() return done end)]])
  T.eq(child_flow_count(chan), 0)
  end)
end)

T.test("the border follows a resized picker", function()
  with_child(function(chan)
  open_picker(chan)
  set_busy(chan, true)
  T.eq(T.wait(400, function() return child_flow_count(chan) == 4 end), true)
  -- The cells the flow floats cover, and the outer frame of the bordered box.
  local check = [[
    local function frame(win, grow)
      local pos = vim.api.nvim_win_get_position(win)
      local top, left = pos[1] - grow, pos[2] - grow
      local w = vim.api.nvim_win_get_width(win) + 2 * grow
      local h = vim.api.nvim_win_get_height(win) + 2 * grow
      return top, left, w, h
    end
    local box
    for _, b in ipairs(P.layout.box_wins) do
      local border = b:win_valid() and vim.api.nvim_win_get_config(b.win).border
      if border and border ~= "none" and border ~= "" then
        box = b.win
        break
      end
    end
    local covered, expected = {}, {}
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      if vim.w[w].macs_flow then
        local pos = vim.api.nvim_win_get_position(w)
        for r = 0, vim.api.nvim_win_get_height(w) - 1 do
          for c = 0, vim.api.nvim_win_get_width(w) - 1 do
            local key = (pos[1] + r) .. ":" .. (pos[2] + c)
            covered[key] = (covered[key] or 0) + 1
          end
        end
      end
    end
    local top, left, w, h = frame(box, 1)
    for r = top, top + h - 1 do
      for c = left, left + w - 1 do
        if r == top or r == top + h - 1 or c == left or c == left + w - 1 then
          expected[r .. ":" .. c] = 1
        end
      end
    end
    return vim.deep_equal(covered, expected)]]
  T.eq(exec(chan, check), true)
  vim.rpcrequest(chan, "nvim_ui_try_resize", 140, 40)
  T.eq(T.wait(2000, function() return exec(chan, check) end), true)
  T.eq(child_flow_count(chan), 4)
  end)
end)

T.test("a picker with its own on_show and on_close still flows and keeps them", function()
  with_child(function(chan)
    exec(chan, [[_G.P = Snacks.picker.files({
      on_show = function() _G.shown_flag = true end,
      on_close = function() _G.closed_flag = true end,
    })]])
    assert(T.wait(10000, function() return exec(chan, "return P.shown == true") end), "the picker never showed")
    T.eq(exec(chan, "return _G.shown_flag"), true)
    set_busy(chan, true)
    T.eq(T.wait(400, function() return child_flow_count(chan) == 4 end), true)
    exec(chan, "P:close()")
    T.eq(exec(chan, "return _G.closed_flag"), true)
    T.eq(T.wait(400, function() return child_flow_count(chan) == 0 end), true)
  end)
end)

T.test("a layout with only partial borders does not flow", function()
  with_child(function(chan)
    exec(chan, "_G.P = Snacks.picker.lines()")
    assert(T.wait(10000, function() return exec(chan, "return P.shown == true") end), "the picker never showed")
    set_busy(chan, true)
    vim.wait(500)
    T.eq(child_flow_count(chan), 0)
  end)
end)

T.run()
