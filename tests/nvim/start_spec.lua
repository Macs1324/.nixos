local T = require("helpers")

-- Headless nvim draws nothing and snacks then skips the start screen, so each
-- case runs in a child with a UI attached. args is the child's argv; cwd is
-- the directory it starts in.
local function child(args, rows, cols, cwd, env)
  local cmd = { T.nvim_bin(), "--embed", "--headless" }
  vim.list_extend(cmd, args)
  local chan = vim.fn.jobstart(cmd, { rpc = true, cwd = cwd, env = env or { XDG_DATA_HOME = vim.fn.tempname() } })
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

-- A directory home/sub holding a.txt, with a session written for it in the
-- data directory data, for a nvim whose home is home. Returns its real path.
local function with_session(home, data, sub)
  local dir = home .. "/" .. sub
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ "hello" }, dir .. "/a.txt")
  dir = vim.uv.fs_realpath(dir)
  local chan = child({ "--cmd", "let g:macs_session_skip = []", "a.txt" }, 50, 120, dir, { XDG_DATA_HOME = data, HOME = home })
  exec(chan, 'vim.cmd("doautocmd VimLeavePre")')
  stop(chan)
  return dir
end

local function restore_row(chan)
  return row_with(lines(chan), "│  s ")
end

T.test("restore offers this directory's session, else the last one", function()
  local home, data = vim.fn.tempname(), vim.fn.tempname()
  local a = with_session(home, data, "a")
  local b = with_session(home, data, "b")
  local session = require("macs.session")
  local now = os.time()
  vim.uv.fs_utime(data .. "/nvim/session/" .. session.name(a), now - 100, now - 100)
  vim.uv.fs_utime(data .. "/nvim/session/" .. session.name(b), now, now)
  local env = { XDG_DATA_HOME = data, HOME = home }
  local c = vim.uv.fs_realpath(T.project({ ["c.txt"] = "c\n" }))
  local chan = child({}, 50, 120, c, env)
  wait_screen(chan)
  local row = restore_row(chan)
  assert(row, "no s row in:\n" .. table.concat(lines(chan), "\n"))
  assert(row:find("Restore ~/b", 1, true), row)
  vim.rpcrequest(chan, "nvim_feedkeys", "s", "m", false)
  assert(T.wait(10000, function()
    return exec(chan, "return vim.fn.expand('%:t')") == "a.txt"
  end), "s did not restore B")
  T.eq(exec(chan, "return vim.uv.cwd()"), b)
  stop(chan)
  chan = child({}, 50, 120, a, env)
  wait_screen(chan)
  row = restore_row(chan)
  assert(row and row:find("Restore session", 1, true) and not row:find("~", 1, true), row or "no s row")
  stop(chan)
  chan = child({}, 50, 120, c, { XDG_DATA_HOME = vim.fn.tempname(), HOME = home })
  wait_screen(chan)
  T.eq(restore_row(chan), nil)
  T.eq(exec(chan, [[return vim.fn.maparg("s", "n")]]), "")
  stop(chan)
end)

-- The text of the restore row in a 60-column child started in home/sub, with
-- a session for it, and the column of the Start card's second border.
local function label_for(sub)
  local home, data = vim.fn.tempname(), vim.fn.tempname()
  with_session(home, data, sub)
  local c = vim.uv.fs_realpath(T.project({ ["c.txt"] = "c\n" }))
  local plain = child({}, 50, 60, c, { XDG_DATA_HOME = vim.fn.tempname(), HOME = home })
  wait_screen(plain)
  local _, at = row_with(lines(plain), "Quit")
  local want = bars((lines(plain))[at])[2]
  stop(plain)
  local chan = child({}, 50, 60, c, { XDG_DATA_HOME = data, HOME = home })
  wait_screen(chan)
  local row = restore_row(chan)
  assert(row, "no s row in:\n" .. table.concat(lines(chan), "\n"))
  local text = row:match("(Restore.-)%s*│")
  assert(text, row)
  T.eq(bars(row)[2], want)
  stop(chan)
  return text
end

T.test("a long restore label keeps the end of the path", function()
  -- Leading components go; as many trailing ones as fit stay.
  T.eq(label_for("Code/website"), "Restore …/website")
  T.eq(label_for("alpha-long-directory/beta-long-directory/leaf"), "Restore …/leaf")
end)

T.test("a restore label that fits is shown whole", function()
  T.eq(label_for("Code/fo"), "Restore ~/Code/fo")
end)

T.test("a leaf too long for the restore label is cut at its end", function()
  local text = label_for("a-very-long-project-name")
  assert(text:find("^Restore ") and text:find("…$"), text)
  assert(not text:find("/", 1, true), text)
end)

T.test("restoring keeps a running terminal unless told to close it", function()
  local home, data = vim.fn.tempname(), vim.fn.tempname()
  local b = with_session(home, data, "b")
  local c = vim.uv.fs_realpath(T.project({ ["c.txt"] = "c\n" }))
  local chan = child({}, 50, 120, c, { XDG_DATA_HOME = data, HOME = home })
  wait_screen(chan)
  -- A terminal beside the screen, running cat; confirm is answered from
  -- _G.answer and counted.
  exec(chan, [[
    _G.asked = {}
    _G.answer = 2
    vim.fn.confirm = function(msg)
      table.insert(_G.asked, msg)
      return _G.answer
    end
    vim.cmd("vsplit")
    vim.cmd("terminal cat")
    _G.job = vim.b.terminal_job_id
    vim.cmd("wincmd l")
  ]])
  settle(chan)
  vim.rpcrequest(chan, "nvim_feedkeys", "s", "m", false)
  assert(T.wait(10000, function()
    return #exec(chan, "return _G.asked") == 1
  end), "restoring did not ask")
  assert(exec(chan, "return _G.asked[1]"):find("1 running terminal", 1, true))
  -- Cancel: the job lives and the screen is still drawn.
  settle(chan)
  T.eq(exec(chan, "return vim.fn.jobwait({ _G.job }, 0)[1]"), -1)
  assert(T.dashboard_text(chan):find("Quit", 1, true), "the start screen is gone")
  T.eq(exec(chan, "return vim.uv.cwd()"), c)
  -- Restore: the session is read.
  exec(chan, "_G.answer = 1")
  vim.rpcrequest(chan, "nvim_feedkeys", "s", "m", false)
  assert(T.wait(10000, function()
    return exec(chan, "return vim.fn.expand('%:t')") == "a.txt"
  end), "Restore did not restore the session")
  T.eq(exec(chan, "return vim.uv.cwd()"), b)
  stop(chan)
end)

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
  -- The logo is 64 columns and is never clipped.
  T.eq(shown(64, 50).logo, false)
  T.eq(shown(65, 50).logo, false)
  T.eq(shown(66, 50).logo, true)
  -- Start, the tip line and the footer always fit at 16 rows.
  for _, cols in ipairs({ 60, 120 }) do
    local l = start.layout(cols, 16, { git = true, recent = 6 })
    assert(l.height <= 14, ("%d columns: %d rows do not fit in 16"):format(cols, l.height))
    T.eq(l.rows.footer, l.height - 1)
  end
  -- Without git the layout never shows it.
  T.eq(start.layout(120, 50, { git = false, recent = 6 }).git, false)
end)

T.test("every entry has an icon", function()
  for _, e in ipairs(require("macs.start").entries()) do
    assert(vim.trim(e.icon) ~= "", e.text .. " has no icon")
  end
end)

T.test("long names fit their column by display width", function()
  local start = require("macs.start")
  local dir = vim.fn.tempname()
  for _, file in ipairs({
    dir .. "/src/" .. ("漢"):rep(20) .. ".rs",
    dir .. "/" .. ("字"):rep(12) .. "/" .. ("ディレクトリ"):rep(2) .. "/x.rs",
  }) do
    local text = table.concat(vim.tbl_map(function(p) return p[1] end, start.format_file(file, 30)))
    assert(vim.fn.strdisplaywidth(text) <= 30, ("%q is %d cells"):format(text, vim.fn.strdisplaywidth(text)))
  end
end)

-- The screen is fitted to the window snacks centres it in, not the editor.
T.test("a split window keeps the footer and drops the logo", function()
  local chan = child({}, 36)
  wait_screen(chan)
  T.eq(exec(chan, 'return require("macs.start").current().layout.logo'), true)
  exec(chan, "vim.cmd.split()")
  assert(T.wait(10000, function()
    return exec(chan, 'local s = require("macs.start").current() return s and not s.layout.logo')
  end), "the logo stayed in a split")
  settle(chan)
  local r = exec(chan, [[
    local s = require("macs.start").current()
    return { s.top + s.layout.rows.footer, vim.api.nvim_win_get_height(s.win) }
  ]])
  assert(r[1] < r[2], ("footer row %d is outside a window %d rows tall"):format(r[1], r[2]))
  assert(T.dashboard_text(chan):find("started in %d+ ms"), "no footer")
  stop(chan)
end)

T.test("a redraw that drops Recent takes its keys and marks", function()
  local dir = vim.uv.fs_realpath(T.project({ ["a.txt"] = "a\n" }))
  local chan = child({ "--cmd", ("let v:oldfiles = ['%s']"):format(dir .. "/a.txt") }, 50, 120, dir)
  wait_screen(chan)
  local function state()
    return exec(chan, [[
      local start = require("macs.start")
      local s = start.current()
      local buf = s and s.buf or vim.api.nvim_get_current_buf()
      local seen, dup = {}, 0
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, start.NS, 0, -1, { details = true })) do
        local k = m[2] .. ":" .. m[4].virt_text_win_col .. ":" .. m[4].priority
        dup = dup + (seen[k] and 1 or 0)
        seen[k] = true
      end
      return { s and s.layout.recent, vim.fn.maparg("1", "n") ~= "", dup }
    ]])
  end
  T.eq(state(), { true, true, 0 })
  vim.rpcrequest(chan, "nvim_ui_try_resize", 120, 12)
  assert(T.wait(10000, function() return state()[1] == false end), "Recent was not dropped")
  settle(chan)
  T.eq(state(), { false, false, 0 })
  T.eq(exec(chan, "return vim.bo.filetype"), "snacks_dashboard")
  stop(chan)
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
    -- No autocmd of ours is left in any group, but the ColorScheme one.
    local left = {}
    for _, a in ipairs(vim.api.nvim_get_autocmds({})) do
      local src = type(a.callback) == "function" and debug.getinfo(a.callback, "S").source or ""
      if src:find("macs/start.lua", 1, true) and a.event ~= "ColorScheme" then
        table.insert(left, a.event)
      end
    end
    local group = vim.tbl_map(function(a) return a.event end, vim.api.nvim_get_autocmds({ group = "macs.start" }))
    return { marks, start.current() == nil, vim.fn.maparg("f", "n"), left, group }
  ]])
  T.eq(r, { 0, true, "", {}, { "ColorScheme" } })
  stop(chan)
end)

-- Keys go through the child's mappings, as if typed.
local function keys(chan, k)
  exec(chan, ([[vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(%q, true, false, true), "mx", false)]]):format(k))
end

local function sel(chan)
  return exec(chan, 'return require("macs.start").current().sel')
end

-- The live state's timer once it has started.
local function wait_timer(chan)
  assert(T.wait(5000, function()
    return exec(chan, 'local s = require("macs.start").current() return s and s.timer and s.timer:is_active() or false')
  end), "the timer never started")
end

T.test("j and k move the selection across both cards", function()
  local dir = vim.uv.fs_realpath(T.project({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" }))
  local old = ("let v:oldfiles = ['%s', '%s']"):format(dir .. "/a.txt", dir .. "/b.txt")
  local chan = child({ "--cmd", old }, 50, 120, dir)
  wait_screen(chan)
  T.eq(sel(chan), 1)
  keys(chan, "jjjjj")
  T.eq(sel(chan), 6)
  keys(chan, ("j"):rep(10))
  T.eq(sel(chan), 7)
  keys(chan, "k")
  T.eq(sel(chan), 6)
  keys(chan, "<Up>")
  T.eq(sel(chan), 5)
  keys(chan, "<Down>")
  T.eq(sel(chan), 6)
  keys(chan, "<CR>")
  assert(T.wait(10000, function()
    return exec(chan, "return vim.api.nvim_buf_get_name(0)") == dir .. "/a.txt"
  end), "<CR> did not open a.txt")
  stop(chan)
end)

T.test("the selection breathes", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  -- The bar's group on the selected (first) row, read from the marks.
  local function bar()
    return exec(chan, [[
      local start = require("macs.start")
      local s = start.current()
      local row = s.top + s.layout.rows.cards + 1
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, start.NS, { row, 0 }, { row, -1 }, { details = true })) do
        local g = m[4].virt_text and m[4].virt_text[1][2]
        if g and g:match("^MacsStartSel%d+$") then
          return g
        end
      end
      return false
    ]])
  end
  local seen = {}
  for i = 1, 3 do
    seen[i] = bar()
    assert(seen[i], "no bar on the selected row")
    T.wait(400, function() return false end)
  end
  assert(not (seen[1] == seen[2] and seen[2] == seen[3]), "the bar stayed " .. seen[1])
  stop(chan)
end)

T.test("the logo shimmers", function()
  local chan = child({})
  wait_screen(chan)
  assert(T.wait(7000, function()
    return exec(chan, [[
      local start = require("macs.start")
      local s = start.current()
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, start.NS, 0, -1, { details = true })) do
        for _, chunk in ipairs(m[4].virt_text or {}) do
          if chunk[2]:match("^MacsShine%d+_7$") then
            return true
          end
        end
      end
      return false
    ]])
  end), "the logo never shimmered")
  stop(chan)
end)

T.test("the tip line types", function()
  local chan = child({})
  wait_screen(chan)
  local at = exec(chan, 'local s = require("macs.start").current() return { s.top + s.layout.rows.tip, s.layout.cols }')
  local function tip()
    return lines(chan)[at[1] + 1] or ""
  end
  local width = vim.fn.strdisplaywidth(vim.trim(tip()))
  local row
  assert(T.wait(3000, function()
    row = tip()
    return vim.fn.strdisplaywidth(vim.trim(row)) > width
  end), "the tip line did not grow from " .. width)
  local left = #row:match("^ *")
  local right = at[2] - left - vim.fn.strdisplaywidth(vim.trim(row))
  assert(math.abs(left - right) <= 1, ("%q is not centred: %d left, %d right"):format(row, left, right))
  stop(chan)
end)

T.test("the held tip line stays put while its cursor blinks", function()
  local chan = child({})
  wait_screen(chan)
  local at = exec(chan, 'local s = require("macs.start").current() return s.top + s.layout.rows.tip')
  -- Only every other length moved when the cursor's cell came and went.
  for _, text in ipairs({ "even", "odd" }) do
    exec(chan, ([[
      local Player = getmetatable(require("macs.tips").new({ tips = {} }))
      Player.tick = function() end
      Player.holding = function() return true end
      Player.chunks = function() return { { %q, "MacsTip" } } end
    ]]):format(text))
    assert(T.wait(3000, function()
      return (lines(chan)[at + 1] or ""):find(text, 1, true) ~= nil
    end), text .. " is not shown")
    local cols, blink = {}, {}
    T.wait(1300, function()
      local row = lines(chan)[at + 1]
      cols[row:find(text, 1, true)] = true
      blink[row:find("▏", 1, true) ~= nil] = true
      return false
    end)
    T.eq(vim.tbl_count(blink), 2)
    T.eq(vim.tbl_count(cols), 1)
  end
  stop(chan)
end)

T.test("the timer stops when the screen closes", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  exec(chan, '_G.start_timer = require("macs.start").current().timer')
  T.eq(exec(chan, 'return vim.o.guicursor:find("MacsStartHidden", 1, true) ~= nil'), true)
  exec(chan, "vim.cmd.edit(vim.fn.tempname() .. '.txt')")
  settle(chan)
  T.eq(exec(chan, "return _G.start_timer:is_active()"), false)
  T.eq(exec(chan, 'return vim.o.guicursor:find("MacsStartHidden", 1, true) ~= nil'), false)
  stop(chan)
end)

T.test("unselected keys have no background", function()
  local dir = vim.uv.fs_realpath(T.project({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" }))
  local old = ("let v:oldfiles = ['%s', '%s']"):format(dir .. "/a.txt", dir .. "/b.txt")
  local chan = child({ "--cmd", old }, 50, 120, dir)
  wait_screen(chan)
  local r = exec(chan, [[
    local p = require("macs.palette")
    local dim = vim.api.nvim_get_hl(0, { name = "MacsStartPillDim" })
    local full = vim.api.nvim_get_hl(0, { name = "MacsStartPill" })
    local start = require("macs.start")
    local s = start.current()
    -- The second Recent number is never the selected row.
    local groups = {}
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, start.NS, 0, -1, { details = true })) do
      for _, c in ipairs(m[4].virt_text or {}) do
        if c[1] == " 2 " then table.insert(groups, c[2]) end
      end
    end
    return { dim.bg == nil, dim.fg == tonumber(p.base0D:sub(2), 16), dim.bold == true, full.bg == tonumber(p.base0D:sub(2), 16), groups }
  ]])
  T.eq(r, { true, true, true, true, { "MacsStartPillDim" } })
  stop(chan)
end)

T.test("the animation keeps running without focus", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  exec(chan, 'vim.api.nvim_exec_autocmds("FocusLost", {})')
  T.eq(exec(chan, 'return require("macs.start").current().timer:is_active()'), true)
  local function bar()
    return exec(chan, [[
      local start = require("macs.start")
      local s = start.current()
      local row = s.top + s.layout.rows.cards + 1
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, start.NS, { row, 0 }, { row, -1 }, { details = true })) do
        local g = m[4].virt_text and m[4].virt_text[1][2]
        if g and g:match("^MacsStartSel%d+$") then
          return g
        end
      end
      return false
    ]])
  end
  local seen = {}
  for i = 1, 3 do
    seen[i] = bar()
    assert(seen[i], "no bar on the selected row")
    T.wait(400, function() return false end)
  end
  assert(not (seen[1] == seen[2] and seen[2] == seen[3]), "the bar stayed " .. seen[1])
  stop(chan)
end)

T.test("the animation still stops when hidden or closed", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  local function active()
    return exec(chan, 'local s = require("macs.start").current() return s and s.timer and s.timer:is_active() or false')
  end
  exec(chan, 'vim.api.nvim_exec_autocmds("FocusLost", {})')
  exec(chan, "vim.cmd.tabnew()")
  assert(T.wait(1000, function() return not active() end), "the timer ran in another tab")
  exec(chan, "vim.cmd.tabprevious()")
  assert(T.wait(2000, active), "the timer did not resume on return")
  exec(chan, "vim.cmd.edit('a.txt')")
  assert(T.wait(2000, function()
    return exec(chan, 'return require("macs.start").current() == nil')
  end), "the screen survived opening a file")
  stop(chan)
end)

T.test("a frame is cheap", function()
  local chan = child({})
  wait_screen(chan)
  T.wait(3000, function() return false end)
  local ms = exec(chan, 'return require("macs.start").current().frame_ms')
  assert(type(ms) == "number" and ms < 5, ("a frame took %s ms"):format(tostring(ms)))
  io.stdout:write(("     frame_ms %.3f\n"):format(ms))
  stop(chan)
end)

T.test("the timer stops while the screen is in another tab", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  local function active()
    return exec(chan, 'local s = require("macs.start").current() return s and s.timer and s.timer:is_active() or false')
  end
  exec(chan, "vim.cmd.tabnew()")
  -- The screen lives on in the first tab; only its timer stops.
  assert(T.wait(1000, function()
    return exec(chan, 'local s = require("macs.start").current() return s ~= nil and s.timer ~= nil and not s.timer:is_active()')
  end), "the timer ran in another tab: " .. vim.inspect(exec(chan, [[local s = require("macs.start").current()
    return { s ~= nil, s and s.timer and s.timer:is_active() }]])))
  exec(chan, "vim.cmd.tabprevious()")
  assert(T.wait(2000, active), "the timer did not resume on return")
  stop(chan)
end)

T.test("resizing re-lays out without duplicate timers", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  -- Active timers at the frame rate, ours or not.
  local count = [[local n = 0
    vim.uv.walk(function(h)
      if h:get_type() == "timer" and h:is_active() and h:get_repeat() == 50 then n = n + 1 end
    end)
    return n]]
  local before = exec(chan, count)
  exec(chan, '_G.old_timer = require("macs.start").current().timer')
  vim.rpcrequest(chan, "nvim_ui_try_resize", 100, 40)
  assert(T.wait(5000, function()
    return exec(chan, [[local s = require("macs.start").current()
      return s ~= nil and s.timer ~= nil and s.timer ~= _G.old_timer and s.timer:is_active()]])
  end), "no new timer after the resize")
  T.eq(exec(chan, "return { _G.old_timer:is_closing(), _G.old_timer:is_active() }"), { true, false })
  T.eq(exec(chan, count), before)
  stop(chan)
end)

T.test("the footer clock follows the minute", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  exec(chan, 'require("macs.start").clock = function() return "12:34" end')
  assert(T.wait(200, function()
    return T.dashboard_text(chan):find("ms · 12:34", 1, true) ~= nil
  end), "the footer still shows the old minute")
  stop(chan)
end)

-- Runs git in dir and fails the test if it fails.
local function git(dir, ...)
  local r = vim.system({ "git", ... }, { cwd = dir, text = true }):wait()
  assert(r.code == 0, table.concat({ "git", ... }, " ") .. ": " .. (r.stderr or ""))
end

-- A repo with one commit of files.
local function committed(files)
  local dir = vim.uv.fs_realpath(T.project(files))
  git(dir, "add", ".")
  git(dir, "commit", "-qm", "init")
  return dir
end

-- Whether the screen's first git result has arrived.
local function git_known(chan)
  return T.wait(10000, function()
    return exec(chan, 'local s = require("macs.start").current() return s ~= nil and s.repo.known')
  end)
end

T.test("outside a repo there is no git card", function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local chan = child({}, 50, 120, vim.uv.fs_realpath(dir))
  wait_screen(chan)
  assert(git_known(chan), "the git status never came back")
  settle(chan)
  local text = T.dashboard_text(chan)
  assert(not text:find("Git ·", 1, true), "a git card outside a repo:\n" .. text)
  T.eq(exec(chan, 'return require("macs.start").current().layout.git'), false)
  stop(chan)
end)

T.test("a repo shows its branch and changes", function()
  local dir = committed({ ["a.txt"] = "a\n" })
  vim.fn.writefile({ "changed" }, dir .. "/a.txt")
  vim.fn.writefile({ "b" }, dir .. "/b.txt")
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  local text
  assert(T.wait(10000, function()
    text = T.dashboard_text(chan)
    return text:find("Git · main", 1, true) ~= nil
  end), "no git card in:\n" .. tostring(text))
  assert(text:find("M a.txt", 1, true), "no M a.txt in:\n" .. text)
  assert(text:find("? b.txt", 1, true), "no ? b.txt in:\n" .. text)
  T.eq(exec(chan, 'return require("macs.start").current().layout.git'), true)
  stop(chan)
end)

T.test("a fresh repo and a path with spaces are fine", function()
  local dir = vim.fn.tempname() .. "/with space"
  vim.fn.mkdir(dir, "p")
  dir = vim.uv.fs_realpath(dir)
  git(dir, "init", "-q")
  vim.fn.writefile({ "x" }, dir .. "/x y.txt")
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  local text
  assert(T.wait(10000, function()
    text = T.dashboard_text(chan)
    return text:find("Git · main", 1, true) ~= nil
  end), "no git card in:\n" .. tostring(text))
  assert(text:find("? x y.txt", 1, true), "no ? x y.txt in:\n" .. text)
  T.eq(exec(chan, "return vim.v.errmsg"), "")
  stop(chan)
end)

T.test("the card catches up on focus", function()
  local dir = committed({ ["a.txt"] = "a\n" })
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  assert(T.wait(10000, function()
    return T.dashboard_text(chan):find("clean", 1, true) ~= nil
  end), "a clean tree does not say clean")
  vim.fn.writefile({ "c" }, dir .. "/c.txt")
  exec(chan, 'vim.api.nvim_exec_autocmds("FocusGained", {})')
  assert(T.wait(2000, function()
    return T.dashboard_text(chan):find("? c.txt", 1, true) ~= nil
  end), "c.txt did not appear:\n" .. T.dashboard_text(chan))
  stop(chan)
end)

T.test("a slow refresh flows the border", function()
  local dir = committed({ ["a.txt"] = "a\n" })
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  assert(T.wait(10000, function()
    return T.dashboard_text(chan):find("Git · main", 1, true) ~= nil
  end), "no git card")
  wait_timer(chan)
  -- Whether any mark on the Git card's rows uses a flow colour.
  local function flowing()
    return exec(chan, [[
      local start = require("macs.start")
      local s = start.current()
      local row = s.top + s.layout.rows.git
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, start.NS, { row, 0 }, { row + 2, -1 }, { details = true })) do
        for _, chunk in ipairs(m[4].virt_text or {}) do
          if chunk[2]:match("^MacsFlow%d+$") then
            return true
          end
        end
      end
      return false
    ]])
  end
  T.eq(flowing(), false)
  exec(chan, [[
    local start = require("macs.start")
    local real = start.git_status
    _G.slow_done = false
    start.git_status = function(cwd, cb)
      real(cwd, function(status)
        vim.defer_fn(function()
          cb(status)
          _G.slow_done = true
        end, 400)
      end)
    end
    vim.api.nvim_exec_autocmds("FocusGained", {})
  ]])
  assert(T.wait(300, flowing), "the border did not flow during a slow refresh")
  assert(T.wait(2000, function() return exec(chan, "return _G.slow_done") end), "the slow refresh never finished")
  T.eq(flowing(), false)
  stop(chan)
end)

-- The Git card's title once it shows one starting with "Git · ".
local function git_title(chan)
  local row
  T.wait(10000, function()
    row = row_with(lines(chan), "╭─ Git · ")
    return row ~= nil
  end)
  return row and vim.trim(row:match("╭─ (Git · .-) ─") or row)
end

T.test("a clone of an empty repo names its branch only", function()
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  root = vim.uv.fs_realpath(root)
  git(root, "init", "-q", "--bare", "r.git")
  git(root, "clone", "-q", "r.git", "c")
  local chan = child({}, 50, 120, root .. "/c")
  wait_screen(chan)
  T.eq(git_title(chan), "Git · main")
  stop(chan)
end)

T.test("odd file names show as they are", function()
  local dir = committed({ ["a.txt"] = "a\n" })
  vim.fn.writefile({ "x" }, dir .. "/é.txt")
  vim.fn.writefile({ "x" }, dir .. '/q"x.txt')
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  assert(git_title(chan), "no git card")
  local text = T.dashboard_text(chan)
  assert(text:find("? é.txt", 1, true), "no ? é.txt in:\n" .. text)
  assert(text:find('? q"x.txt', 1, true), 'no ? q"x.txt in:\n' .. text)
  stop(chan)
end)

T.test("the title shows ahead, behind and a detached HEAD", function()
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  root = vim.uv.fs_realpath(root)
  git(root, "init", "-q", "--bare", "r.git")
  git(root, "clone", "-q", "r.git", "one")
  local one, two = root .. "/one", root .. "/two"
  git(one, "commit", "-q", "--allow-empty", "-m", "first")
  git(one, "push", "-q", "origin", "main")
  git(root, "clone", "-q", "r.git", "two")
  git(one, "commit", "-q", "--allow-empty", "-m", "theirs")
  git(one, "push", "-q", "origin", "main")
  git(two, "commit", "-q", "--allow-empty", "-m", "mine 1")
  git(two, "commit", "-q", "--allow-empty", "-m", "mine 2")
  git(two, "fetch", "-q")
  local chan = child({}, 50, 120, two)
  wait_screen(chan)
  T.eq(git_title(chan), "Git · main ↑2 ↓1")
  stop(chan)
  git(one, "checkout", "-q", "--detach")
  chan = child({}, 50, 120, one)
  wait_screen(chan)
  T.eq(git_title(chan), "Git · HEAD")
  stop(chan)
end)

T.test("a repo that goes away takes the card", function()
  local dir = committed({ ["a.txt"] = "a\n" })
  local chan = child({}, 50, 120, dir)
  wait_screen(chan)
  assert(git_title(chan), "no git card")
  exec(chan, [[
    require("macs.start").git_status = function(_, cb)
      vim.schedule(function() cb(nil) end)
    end
    vim.api.nvim_exec_autocmds("FocusGained", {})
  ]])
  assert(T.wait(2000, function()
    return exec(chan, 'local s = require("macs.start").current() return s ~= nil and s.layout.git == false')
  end), "the card stayed in the layout")
  settle(chan)
  local text = T.dashboard_text(chan)
  assert(not text:find("Git ·", 1, true), "the card is still drawn:\n" .. text)
  stop(chan)
end)

T.test("a card that appears keeps the selection", function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local chan = child({}, 50, 120, vim.uv.fs_realpath(dir))
  wait_screen(chan)
  assert(git_known(chan), "the git status never came back")
  keys(chan, "jj")
  T.eq(sel(chan), 3)
  exec(chan, [[
    require("macs.start").git_status = function(_, cb)
      vim.schedule(function() cb({ branch = "main", ahead = 0, behind = 0, files = {} }) end)
    end
    vim.api.nvim_exec_autocmds("FocusGained", {})
  ]])
  T.eq(git_title(chan), "Git · main")
  T.eq(exec(chan, 'return require("macs.start").current().layout.git'), true)
  T.eq(sel(chan), 3)
  stop(chan)
end)

T.test("an error in a frame stops the timer and is reported once", function()
  local chan = child({})
  wait_screen(chan)
  wait_timer(chan)
  exec(chan, [[_G.errors = 0
    local notify = vim.notify
    vim.notify = function(msg, level)
      if level == vim.log.levels.ERROR then _G.errors = _G.errors + 1 end
      return notify(msg, level)
    end
    _G.old_timer = require("macs.start").current().timer
    require("macs.start").clock = function() error("boom") end]])
  assert(T.wait(1000, function() return exec(chan, "return _G.errors") > 0 end), "no error was reported")
  T.wait(300, function() return false end)
  T.eq(exec(chan, "return { _G.errors, _G.old_timer:is_active() }"), { 1, false })
  stop(chan)
end)

T.test("the groups are defined by the screen, not at startup with a file", function()
  local chan = child({ "a.txt" }, 50, 120, (function()
    local d = vim.fn.tempname()
    vim.fn.mkdir(d, "p")
    vim.fn.writefile({ "x" }, d .. "/a.txt")
    return d
  end)())
  T.eq(exec(chan, [[return next(vim.api.nvim_get_hl(0, { name = "MacsStartPill" })) == nil]]), true)
  stop(chan)
  chan = child({})
  wait_screen(chan)
  T.eq(exec(chan, [[return next(vim.api.nvim_get_hl(0, { name = "MacsStartPill" })) ~= nil]]), true)
  stop(chan)
end)

T.run()
