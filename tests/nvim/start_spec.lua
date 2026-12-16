local T = require("helpers")

-- Headless nvim draws nothing and snacks then skips the start screen, so each
-- case runs in a child with a UI attached. args is the child's argv; cwd is
-- the directory it starts in.
local function child(args, rows, cols, cwd)
  local cmd = { T.nvim_bin(), "--embed", "--headless" }
  vim.list_extend(cmd, args)
  local chan = vim.fn.jobstart(cmd, { rpc = true, cwd = cwd })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", cols or 120, rows or 50, {})
  local ready = T.wait(20000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  assert(ready, "the child never finished starting")
  return chan
end

local function exec(chan, code)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, {})
end

local function stop(chan)
  pcall(vim.rpcrequest, chan, "nvim_command", "qall!")
end

-- Everything already scheduled in the child has run once this returns.
local function settle(chan)
  assert(exec(chan, [[local done = false
    vim.schedule(function() vim.schedule(function() done = true end) end)
    vim.wait(2000, function() return done end)
    return done]]), "the child never settled")
end

-- The footer is the last thing drawn, so the screen is complete once it is there.
local function wait_screen(chan)
  assert(T.wait(10000, function()
    return T.dashboard_text(chan):find("started in %d+ ms") ~= nil
  end), "the start screen never finished drawing")
end

local function lines(chan)
  return vim.split(T.dashboard_text(chan), "\n")
end

-- The first row containing every one of the given strings, and its index.
local function row_with(rows, ...)
  local want = { ... }
  for i, row in ipairs(rows) do
    local all = true
    for _, w in ipairs(want) do
      all = all and row:find(w, 1, true) ~= nil
    end
    if all then
      return row, i
    end
  end
end

-- Display columns (0-based) of every `│` in a row.
local function bars(row)
  local out, from = {}, 1
  while true do
    local at = row:find("│", from, true)
    if not at then
      return out
    end
    table.insert(out, vim.fn.strdisplaywidth(row:sub(1, at - 1)))
    from = at + 1
  end
end

T.test("the cards show every entry in frames", function()
  local chan = child({})
  wait_screen(chan)
  local text = T.dashboard_text(chan)
  for _, want in ipairs({ "╭─ Start", "╭─ Recent", "Find file", "Find text", "Projects", "NixOS config", "Quit" }) do
    assert(text:find(want, 1, true), want .. " is missing from:\n" .. text)
  end
  local row = row_with(vim.split(text, "\n"), "│  f ", "Find file")
  assert(row, "no Find file row in:\n" .. text)
  local left = exec(chan, 'return require("macs.start").current().layout.left')
  local b = bars(row)
  T.eq({ b[1], b[2] }, { left, left + 27 })
  stop(chan)
end)

T.test("recent files are listed relative, newest first", function()
  local dir = vim.uv.fs_realpath(T.project({ ["src/main.rs"] = "fn main() {}\n", ["a.txt"] = "a\n" }))
  local outside = vim.fn.tempname() .. ".txt"
  vim.fn.writefile({ "x" }, outside)
  local old = ("let v:oldfiles = ['%s', '%s', '%s']"):format(dir .. "/src/main.rs", outside, dir .. "/a.txt")
  local chan = child({ "--cmd", old }, 50, 120, dir)
  wait_screen(chan)
  local rows = lines(chan)
  local main, i = row_with(rows, "src/main.rs")
  local a, j = row_with(rows, "a.txt")
  assert(main and a, "recent files missing from:\n" .. table.concat(rows, "\n"))
  T.eq(i < j, true)
  T.eq(i, j - 1)
  assert(not table.concat(rows, "\n"):find(vim.fn.fnamemodify(outside, ":t"), 1, true), "the outside file is listed")
  vim.rpcrequest(chan, "nvim_feedkeys", "1", "m", false)
  assert(T.wait(10000, function()
    return exec(chan, "return vim.api.nvim_buf_get_name(0)") == dir .. "/src/main.rs"
  end), "1 did not open src/main.rs")
  stop(chan)
end)

T.test("no recent files says so", function()
  local dir = vim.uv.fs_realpath(T.project({ ["a.txt"] = "a\n" }))
  local chan = child({ "--cmd", "let v:oldfiles = []" }, 50, 120, dir)
  wait_screen(chan)
  local text = T.dashboard_text(chan)
  assert(text:find("Nothing here yet", 1, true), "no empty note in:\n" .. text)
  stop(chan)
end)

T.test("a narrow window stacks the cards", function()
  local chan = child({}, 50, 60)
  wait_screen(chan)
  local rows = lines(chan)
  local _, start = row_with(rows, "╭─ Start")
  local _, recent = row_with(rows, "╭─ Recent")
  assert(start and recent, "a card is missing from:\n" .. table.concat(rows, "\n"))
  local bottom
  for i = start + 1, #rows do
    if rows[i]:find("╰", 1, true) then
      bottom = i
      break
    end
  end
  assert(bottom and recent > bottom, "Recent is not below Start:\n" .. table.concat(rows, "\n"))
  stop(chan)
end)

-- Rows: logo 6 + 1 gap; cards 2 + 6 (Start's five entries padded to Recent's
-- six); git 3; gap, tip, gap, footer 4. So 22 in all, 15 without the logo, 12
-- without git, 11 for Start alone; the screen must fit in lines - 2.
T.test("short windows drop logo, git, then recent", function()
  local start = require("macs.start")
  local function shown(cols, rows)
    local l = start.layout(cols, rows, { git = true, recent = 6 })
    return { logo = l.logo, git = l.git, recent = l.recent, stacked = l.stacked }
  end
  T.eq(shown(120, 50), { logo = true, git = true, recent = true, stacked = false })
  T.eq(shown(120, 28), { logo = true, git = true, recent = true, stacked = false })
  T.eq(shown(120, 27), { logo = false, git = true, recent = true, stacked = false })
  T.eq(shown(120, 16), { logo = false, git = false, recent = true, stacked = false })
  T.eq(shown(120, 13), { logo = false, git = false, recent = false, stacked = false })
  T.eq(shown(60, 30).stacked, true)
  T.eq(shown(64, 50).stacked, true)
  T.eq(shown(65, 50).stacked, false)
  -- Start, the tip line and the footer always fit at 16 rows.
  for _, cols in ipairs({ 60, 120 }) do
    local l = start.layout(cols, 16, { git = true, recent = 6 })
    assert(l.height <= 14, ("%d columns: %d rows do not fit in 16"):format(cols, l.height))
    T.eq(l.rows.footer, l.height - 1)
  end
  -- Without git the layout never shows it.
  T.eq(start.layout(120, 50, { git = false, recent = 6 }).git, false)
end)

T.test("resizing redraws without leftovers", function()
  local chan = child({})
  wait_screen(chan)
  local function stacked()
    return exec(chan, 'local s = require("macs.start").current() return s and s.layout.stacked')
  end
  vim.rpcrequest(chan, "nvim_ui_try_resize", 60, 30)
  assert(T.wait(10000, function() return stacked() == true end), "the narrow window did not stack")
  vim.rpcrequest(chan, "nvim_ui_try_resize", 120, 50)
  assert(T.wait(10000, function() return stacked() == false end), "the wide window did not unstack")
  settle(chan)
  local text = T.dashboard_text(chan)
  local _, count = text:gsub("─ Start", "")
  T.eq(count, 1)
  T.eq(exec(chan, "return vim.v.errmsg"), "")
  stop(chan)
end)

T.test("opening a file leaves nothing of ours", function()
  local chan = child({})
  wait_screen(chan)
  local r = exec(chan, [[
    local start = require("macs.start")
    vim.cmd.edit(vim.fn.tempname() .. ".txt")
    local marks = 0
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      marks = marks + #vim.api.nvim_buf_get_extmarks(b, start.NS, 0, -1, {})
    end
    return { marks, start.current() == nil, vim.fn.maparg("f", "n") }
  ]])
  T.eq(r, { 0, true, "" })
  stop(chan)
end)

T.run()
