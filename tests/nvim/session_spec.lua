local T = require("helpers")

-- Every child shares this runner's XDG_DATA_HOME, so the sessions one child
-- writes are the ones the next child finds.
local NO_SKIP = { "--cmd", "let g:macs_session_skip = []" }

-- Data directories made by this spec, removed when it ends, however it ends,
-- so no session outlives it for another spec to find.
local made = {}
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    for _, d in ipairs(made) do
      vim.fn.delete(d, "rf")
    end
  end,
})

local function fresh_data()
  local d = vim.fn.tempname()
  table.insert(made, d)
  return d
end

-- The data directory of children that are not given one.
local SPEC_DATA = fresh_data()

-- A child nvim with a UI attached (snacks skips the start screen without one),
-- started in cwd.
local function child(args, cwd, data)
  local cmd = { T.nvim_bin(), "--embed", "--headless" }
  vim.list_extend(cmd, args)
  local chan = vim.fn.jobstart(cmd, { rpc = true, cwd = cwd, env = { XDG_DATA_HOME = data or SPEC_DATA } })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 120, 50, {})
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

local function settle(chan)
  assert(exec(chan, [[local done = false
    vim.schedule(function() vim.schedule(function() done = true end) end)
    vim.wait(2000, function() return done end)
    return done]]), "the child never settled")
end

local function wait_screen(chan)
  assert(T.wait(10000, function()
    return T.dashboard_text(chan):find("started in %d+ ms") ~= nil
  end), "the start screen never finished drawing")
end

local function keys(chan, k)
  exec(chan, ([[vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(%q, true, false, true), "mx", false)]]):format(k))
end

-- A fresh directory holding a.txt, not a repo.
local function dir_with_file()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ "hello" }, dir .. "/a.txt")
  return dir
end

-- Fires the child's VimLeavePre, as quitting would, and says whether a
-- session now exists for its directory.
local function leave(chan)
  return exec(chan, [[
    vim.cmd("doautocmd VimLeavePre")
    return require("macs.session").exists(vim.uv.cwd())
  ]])
end

-- Writes a session for dir with a.txt open.
local function save_in(dir, data)
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt" }), dir, data)
  assert(leave(chan), "no session was written for " .. dir)
  stop(chan)
end

T.test("the name is the directory with / as %", function()
  local session = require("macs.session")
  T.eq(session.name("/home/me/my proj"), "%home%me%my proj.vim")
end)

T.test("quitting with a file writes a session", function()
  local dir = dir_with_file()
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt" }), dir)
  T.eq(leave(chan), true)
  local cwd = exec(chan, "return vim.uv.cwd()")
  stop(chan)
  -- In mini.sessions' global directory, never in the project.
  local name = require("macs.session").name(cwd)
  T.eq(vim.fn.filereadable(SPEC_DATA .. "/nvim/session/" .. name), 1)
  T.eq(vim.fn.readdir(dir), { "a.txt" })
end)

T.test("no file, no session", function()
  local dir = dir_with_file()
  local chan = child(NO_SKIP, dir)
  wait_screen(chan)
  T.eq(leave(chan), false)
  stop(chan)
  -- Help, an unnamed buffer, a scratch buffer and a file from elsewhere do not count.
  chan = child(NO_SKIP, dir)
  wait_screen(chan)
  local other = vim.fn.tempname()
  vim.fn.writefile({ "x" }, other)
  exec(chan, ([[
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
    local scratch = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(scratch, vim.uv.cwd() .. "/a.txt")
    vim.cmd("help")
    vim.cmd.edit(%q)
  ]]):format(other))
  T.eq(leave(chan), false)
  stop(chan)
end)

T.test("a deleted working directory writes nothing and does not throw", function()
  local dir = dir_with_file()
  -- A file that outlives the directory, so there is something to save.
  local other = dir_with_file() .. "/a.txt"
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt", other }), dir)
  local r = exec(chan, [[
    vim.fn.delete(vim.uv.cwd(), "rf")
    vim.v.errmsg = ""
    local ok, err = pcall(vim.cmd, "doautocmd VimLeavePre")
    return { ok, tostring(err or ""), vim.v.errmsg }
  ]])
  T.eq(r, { true, "", "" })
  stop(chan)
  T.eq(vim.fn.filereadable(SPEC_DATA .. "/nvim/session/" .. require("macs.session").name(dir)), 0)
end)

-- The editor git starts for a commit message is not a session of the project.
T.test("a commit message alone writes nothing", function()
  local dir = dir_with_file()
  vim.fn.mkdir(dir .. "/.git", "p")
  vim.fn.writefile({ "msg" }, dir .. "/.git/COMMIT_EDITMSG")
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { ".git/COMMIT_EDITMSG" }), dir)
  T.eq(leave(chan), false)
  stop(chan)
  chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt", ".git/COMMIT_EDITMSG" }), dir)
  T.eq(leave(chan), true)
  stop(chan)
end)

T.test("a skipped prefix writes nothing", function()
  local dir = dir_with_file()
  local parent = vim.fn.fnamemodify(dir, ":h")
  local chan = child({ "--cmd", ("let g:macs_session_skip = [%q]"):format(parent), "a.txt" }, dir)
  T.eq(leave(chan), false)
  stop(chan)
end)

-- A directory under /tmp: the temp dir if it is there (the runner's), else one
-- made directly in /tmp. nil when /tmp cannot be used.
local function under_tmp()
  local dir = vim.fn.tempname()
  local real = vim.uv.fs_realpath(vim.fn.fnamemodify(dir, ":h")) or ""
  if real:sub(1, 5) ~= "/tmp/" then
    dir = "/tmp/macs-session-" .. vim.fn.getpid()
  end
  if not pcall(vim.fn.mkdir, dir, "p") or vim.fn.isdirectory(dir) == 0 then
    return nil
  end
  if vim.fn.writefile({ "hello" }, dir .. "/a.txt") ~= 0 then
    return nil
  end
  return dir
end

T.test("under /tmp nothing is written", function()
  local dir = under_tmp()
  assert(dir, "no directory under /tmp could be made for this test")
  local chan = child({ "a.txt" }, dir)
  T.eq(leave(chan), false)
  stop(chan)
end)

T.test("s restores it", function()
  local dir = dir_with_file()
  save_in(dir)
  local chan = child(NO_SKIP, dir)
  wait_screen(chan)
  local rows = vim.split(T.dashboard_text(chan), "\n")
  local at = {}
  for i, row in ipairs(rows) do
    for _, want in ipairs({ "NixOS config", "Restore session", "Quit" }) do
      if row:find(want, 1, true) then
        at[want] = i
      end
    end
  end
  assert(at["Restore session"], "no Restore session in:\n" .. table.concat(rows, "\n"))
  T.eq(at["NixOS config"] + 1 == at["Restore session"] and at["Restore session"] + 1 == at["Quit"], true)
  T.eq(exec(chan, [[return vim.fn.maparg("s", "n") ~= ""]]), true)
  exec(chan, [[_G.start_timer = require("macs.start").current().timer]])
  keys(chan, "s")
  assert(T.wait(5000, function()
    return exec(chan, [[return vim.fn.expand("%:t")]]) == "a.txt"
  end), "the session was not restored")
  settle(chan)
  local r = exec(chan, [[
    local start = require("macs.start")
    local marks = 0
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      marks = marks + #vim.api.nvim_buf_get_extmarks(b, start.NS, 0, -1, {})
    end
    local left = {}
    for _, a in ipairs(vim.api.nvim_get_autocmds({})) do
      local src = type(a.callback) == "function" and debug.getinfo(a.callback, "S").source or ""
      if src:find("macs/start.lua", 1, true) and a.event ~= "ColorScheme" then
        table.insert(left, a.event)
      end
    end
    return { marks, start.current() == nil, _G.start_timer:is_closing(), vim.fn.maparg("s", "n"), left,
      vim.api.nvim_buf_get_lines(0, 0, -1, false) }
  ]])
  T.eq(r, { 0, true, true, "", {}, { "hello" } })
  stop(chan)
end)

T.test("no session, no s", function()
  -- A data directory of its own: no session of another directory to offer.
  local chan = child(NO_SKIP, dir_with_file(), fresh_data())
  wait_screen(chan)
  local text = T.dashboard_text(chan)
  assert(not text:find("Restore session", 1, true), "Restore session listed without a session:\n" .. text)
  T.eq(exec(chan, [[return { vim.bo.filetype, vim.fn.maparg("s", "n") }]]), { "snacks_dashboard", "" })
  stop(chan)
end)

T.test("a vanished file restores as an empty buffer", function()
  local dir = dir_with_file()
  save_in(dir)
  vim.fn.delete(dir .. "/a.txt")
  local chan = child(NO_SKIP, dir)
  wait_screen(chan)
  keys(chan, "s")
  settle(chan)
  local errmsg = exec(chan, "return vim.v.errmsg")
  assert(not errmsg:find("E5108", 1, true), errmsg)
  T.eq(exec(chan, [[return vim.fn.expand("%:t")]]), "a.txt")
  stop(chan)
end)

T.test("a session gone before s warns and keeps the screen", function()
  local dir = dir_with_file()
  save_in(dir)
  local chan = child(NO_SKIP, dir)
  wait_screen(chan)
  local cwd = exec(chan, "return vim.uv.cwd()")
  vim.fn.delete(SPEC_DATA .. "/nvim/session/" .. require("macs.session").name(cwd))
  exec(chan, [[
    _G.notes = {}
    local notify = vim.notify
    vim.notify = function(msg, level, opts)
      table.insert(_G.notes, { msg = msg, level = level })
      return notify(msg, level, opts)
    end
  ]])
  keys(chan, "s")
  settle(chan)
  local errmsg = exec(chan, "return vim.v.errmsg")
  assert(not errmsg:find("E5108", 1, true), errmsg)
  local notes = exec(chan, "return _G.notes")
  local warned = vim.tbl_filter(function(n)
    return n.level == vim.log.levels.WARN and n.msg:find("session", 1, true) ~= nil
  end, notes)
  T.eq(#warned, 1)
  -- The screen is drawn again, live.
  wait_screen(chan)
  T.eq(exec(chan, [[return { vim.bo.filetype, require("macs.start").current() ~= nil }]]), { "snacks_dashboard", true })
  stop(chan)
end)

-- :mksession with `blank` saves a nofile window (the explorer) as an empty split.
T.test("restoring after the explorer was open brings back one window", function()
  local dir = dir_with_file()
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt" }), dir)
  exec(chan, [[Snacks.explorer()]])
  settle(chan)
  assert(exec(chan, [[return #vim.api.nvim_tabpage_list_wins(0) > 1]]), "the explorer never opened")
  assert(leave(chan), "no session was written")
  stop(chan)
  chan = child(NO_SKIP, dir)
  wait_screen(chan)
  keys(chan, "s")
  assert(T.wait(5000, function()
    return exec(chan, [[return vim.fn.bufname("a.txt") ~= "" and #vim.api.nvim_tabpage_list_wins(0) > 0
      and vim.fn.bufwinnr("a.txt") > 0]]) == true
  end), "the session was not restored")
  settle(chan)
  local r = exec(chan, [[return vim.tbl_map(function(w)
    return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)), ":t")
  end, vim.api.nvim_tabpage_list_wins(0))]])
  T.eq(r, { "a.txt" })
  stop(chan)
end)

-- Without `terminal` in sessionoptions a terminal split (Claude's) is left
-- out, instead of restoring as a term:// buffer that starts its command again
-- outside claudecode.nvim.
T.test("restoring after a terminal was open starts no command and brings back one window", function()
  local dir = dir_with_file()
  local marker = vim.fn.tempname()
  local chan = child(vim.list_extend(vim.deepcopy(NO_SKIP), { "a.txt" }), dir)
  exec(chan, ([[Snacks.terminal.open(%q, { win = { position = "right" } })]]):format(
    "touch " .. vim.fn.shellescape(marker) .. "; sleep 300"
  ))
  assert(T.wait(5000, function()
    return vim.uv.fs_stat(marker) ~= nil
  end), "the terminal never ran")
  assert(leave(chan), "no session was written")
  -- :qall! from a focused snacks terminal only closes the terminal.
  vim.fn.jobstop(chan)
  vim.fn.jobwait({ chan }, 5000)
  vim.fn.delete(marker)
  chan = child(NO_SKIP, dir)
  wait_screen(chan)
  keys(chan, "s")
  assert(T.wait(5000, function()
    return exec(chan, [[return vim.fn.bufwinnr("a.txt") > 0]]) == true
  end), "the session was not restored")
  settle(chan)
  vim.wait(500)
  T.eq(vim.uv.fs_stat(marker) ~= nil, false)
  local r = exec(chan, [[return vim.tbl_map(function(w)
    return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)), ":t")
  end, vim.api.nvim_tabpage_list_wins(0))]])
  T.eq(r, { "a.txt" })
  stop(chan)
end)

T.test("s keeps unsaved text in another buffer", function()
  local dir = dir_with_file()
  save_in(dir)
  local chan = child(NO_SKIP, dir)
  wait_screen(chan)
  exec(chan, [[
    _G.notes = {}
    local notify = vim.notify
    vim.notify = function(msg, level, opts)
      table.insert(_G.notes, { msg = msg, level = level })
      return notify(msg, level, opts)
    end
    _G.dash = vim.api.nvim_get_current_win()
    vim.cmd("vnew")
    _G.scratch = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "precious" })
    vim.api.nvim_set_current_win(_G.dash)
  ]])
  keys(chan, "s")
  settle(chan)
  local errmsg = exec(chan, "return vim.v.errmsg")
  assert(not errmsg:find("E5108", 1, true), errmsg)
  T.eq(exec(chan, [[return vim.api.nvim_buf_is_valid(_G.scratch) and vim.api.nvim_buf_get_lines(_G.scratch, 0, -1, false)]]), { "precious" })
  local warned = vim.tbl_filter(function(n)
    return n.level == vim.log.levels.WARN and n.msg:find("session", 1, true) ~= nil
  end, exec(chan, "return _G.notes"))
  T.eq(#warned, 1)
  stop(chan)
end)

-- Sessions for two directories in a data directory of their own: A older, B
-- newer. Returns the data dir, A and B.
local function two_sessions()
  local data = fresh_data()
  local a, b = dir_with_file(), dir_with_file()
  save_in(a, data)
  save_in(b, data)
  local session = require("macs.session")
  local now = os.time()
  vim.uv.fs_utime(data .. "/nvim/session/" .. session.name(vim.uv.fs_realpath(a)), now - 100, now - 100)
  vim.uv.fs_utime(data .. "/nvim/session/" .. session.name(vim.uv.fs_realpath(b)), now, now)
  return data, vim.uv.fs_realpath(a), vim.uv.fs_realpath(b)
end

local function choice(chan)
  return exec(chan, [[return require("macs.session").choice(vim.uv.cwd())]])
end

T.test("choice prefers this directory", function()
  local data, a = two_sessions()
  local chan = child(NO_SKIP, a, data)
  T.eq(choice(chan), { cwd = a, here = true })
  stop(chan)
end)

T.test("choice falls back to the newest other session", function()
  local data, _, b = two_sessions()
  local chan = child(NO_SKIP, dir_with_file(), data)
  T.eq(choice(chan), { cwd = b, here = false })
  stop(chan)
end)

T.test("choice skips a session whose directory is gone, and is nil without sessions", function()
  local data, a, b = two_sessions()
  vim.fn.delete(b, "rf")
  local chan = child(NO_SKIP, dir_with_file(), data)
  T.eq(choice(chan), { cwd = a, here = false })
  stop(chan)
  chan = child(NO_SKIP, dir_with_file(), fresh_data())
  T.eq(choice(chan), vim.NIL)
  stop(chan)
end)

T.run()
