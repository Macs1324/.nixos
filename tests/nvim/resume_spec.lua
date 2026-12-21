-- Restoring a session brings back the Claude conversations beside it.
local T = require("helpers")

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/bin", "p")
-- A server name of its own; no user config.
local SOCKET = tmp .. "/tmux"
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    vim.system({ "tmux", "-S", SOCKET, "kill-server" }):wait()
    vim.fn.delete(tmp, "rf")
  end,
})

-- Stands in for Claude Code: logs its arguments and directory, records itself
-- like the real one, and runs until its terminal goes. A conversation started
-- without --resume is called new-<pid>.
vim.fn.writefile({
  "#!/bin/sh",
  [[echo "$PWD: $*" >> "$CLAUDE_CONFIG_DIR/log"]],
  "id=new-$$",
  [=[[ "$1" = --resume ] && id=$2]=],
  [[mkdir -p "$CLAUDE_CONFIG_DIR/sessions" "$CLAUDE_CONFIG_DIR/projects/p"]],
  [[touch "$CLAUDE_CONFIG_DIR/projects/p/$id.jsonl"]],
  [[printf '{"pid":%s,"sessionId":"%s","cwd":"%s","kind":"interactive"}' $$ "$id" "$PWD" > "$CLAUDE_CONFIG_DIR/sessions/$$.json"]],
  "read -r _",
}, tmp .. "/bin/claude")
vim.fn.setfperm(tmp .. "/bin/claude", "rwxr-xr-x")

local function wait_for(what, fn)
  assert(T.wait(10000, fn), "timed out waiting for " .. what)
end

-- A project directory, with data and Claude directories of its own.
local function world()
  local w = { dir = vim.fn.tempname(), data = vim.fn.tempname(), claude = vim.fn.tempname() }
  for _, d in pairs(w) do
    vim.fn.mkdir(d, "p")
  end
  vim.fn.writefile({ "hello" }, w.dir .. "/a.txt")
  w.env = {
    XDG_DATA_HOME = w.data,
    CLAUDE_CONFIG_DIR = w.claude,
    PATH = tmp .. "/bin:" .. vim.env.PATH,
    TMUX = "",
    TMUX_PANE = "",
  }
  function w.log()
    return vim.fn.filereadable(w.claude .. "/log") == 1 and vim.fn.readfile(w.claude .. "/log") or {}
  end
  function w.sessions()
    return vim.fn.glob(w.claude .. "/sessions/*.json", true, true)
  end
  return w
end

local function child(w, args)
  local cmd = { T.nvim_bin(), "--embed", "--headless", "--cmd", "let g:macs_session_skip = []" }
  local chan = vim.fn.jobstart(vim.list_extend(cmd, args or {}), { rpc = true, cwd = w.dir, env = w.env })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 160, 50, {})
  wait_for("the child to start", function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  return chan
end

local function exec(chan, code)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, {})
end

local function leave(chan)
  exec(chan, [[vim.cmd("doautocmd VimLeavePre")]])
  vim.fn.jobstop(chan)
  vim.fn.jobwait({ chan }, 5000)
end

local function restore(chan)
  T.eq(exec(chan, [[return require("macs.session").restore(vim.uv.cwd())]]), true)
end

local function recorded(w)
  local files = vim.fn.glob(w.data .. "/nvim/claude-sessions/*.json", true, true)
  return files[1] and vim.json.decode(table.concat(vim.fn.readfile(files[1]), "\n")) or nil
end

local function focused(chan)
  return exec(chan, [[return { vim.fn.expand("%:t"), vim.api.nvim_get_mode().mode, #vim.api.nvim_tabpage_list_wins(0) }]])
end

local function gone(w)
  wait_for("Claude to exit", function()
    for _, f in ipairs(w.sessions()) do
      if vim.uv.fs_stat("/proc/" .. vim.fn.fnamemodify(f, ":t:r")) then
        return false
      end
    end
    return true
  end)
end

local function quit_with_split(w)
  local chan = child(w, { "a.txt" })
  exec(chan, [[vim.cmd("ClaudeCode")]])
  wait_for("Claude in the split", function()
    return #w.sessions() == 1
  end)
  leave(chan)
  gone(w)
end

T.test("the split comes back on its conversation, focus in the file", function()
  local w = world()
  quit_with_split(w)
  local id = assert(recorded(w), "nothing was recorded").split
  assert(id:match("^new%-%d+$"), "recorded " .. id)
  local chan = child(w)
  restore(chan)
  wait_for("Claude to resume", function()
    return #w.log() == 2
  end)
  T.eq(w.log()[2], vim.uv.fs_realpath(w.dir) .. ": --resume " .. id)
  vim.wait(300)
  T.eq(focused(chan), { "a.txt", "n", 2 })
  leave(chan)
end)

T.test("without a session record the split opens the picker", function()
  local w = world()
  local chan = child(w, { "a.txt" })
  exec(chan, [[vim.cmd("ClaudeCode")]])
  wait_for("Claude in the split", function()
    return #w.sessions() == 1
  end)
  vim.fn.delete(w.claude .. "/sessions", "rf")
  leave(chan)
  T.eq(recorded(w), { split = "" })
  chan = child(w)
  restore(chan)
  wait_for("Claude to resume", function()
    return #w.log() == 2
  end)
  assert(w.log()[2]:find(": %-%-resume$"), w.log()[2])
  leave(chan)
end)

T.test("a conversation without a transcript is not resumed", function()
  local w = world()
  quit_with_split(w)
  vim.fn.delete(w.claude .. "/projects", "rf")
  local chan = child(w)
  restore(chan)
  vim.wait(500)
  T.eq(#w.log(), 1)
  T.eq(focused(chan), { "a.txt", "n", 1 })
  leave(chan)
end)

T.test("quitting without Claude forgets the last one", function()
  local w = world()
  quit_with_split(w)
  assert(recorded(w), "nothing was recorded")
  leave(child(w, { "a.txt" }))
  T.eq(recorded(w), nil)
end)

-- A tmux server with a pane standing in for nvim's, and w's children in it.
local function in_tmux(w)
  local function tmux(...)
    local r = vim.system({ "tmux", "-S", SOCKET, "-f", "/dev/null", ... }, { text = true, env = w.env }):wait()
    assert(r.code == 0, "tmux: " .. r.stderr)
    return vim.trim(r.stdout)
  end
  pcall(tmux, "kill-server")
  local pane = tmux("new-session", "-d", "-x", "200", "-y", "50", "-c", w.dir, "-P", "-F", "#{pane_id}", "cat")
  w.env.TMUX, w.env.TMUX_PANE = SOCKET .. ",1,0", pane
  return tmux, pane
end

T.test("a pane comes back beside nvim, unless its Claude still runs", function()
  local w = world()
  local tmux, pane = in_tmux(w)
  -- One in another directory is not this session's.
  tmux("split-window", "-d", "-t", pane, "-c", tmp, tmp .. "/bin/claude")
  local claude = tmux("split-window", "-d", "-t", pane, "-c", w.dir, "-P", "-F", "#{pane_id} #{pane_pid}", tmp .. "/bin/claude")
  local id, pid = claude:match("^(%S+) (%d+)$")
  wait_for("Claude in the panes", function()
    return #w.sessions() == 2
  end)
  leave(child(w, { "a.txt" }))
  T.eq(recorded(w), { pane = "new-" .. pid })

  local chan = child(w)
  restore(chan)
  vim.wait(500)
  T.eq(#w.log(), 2)
  leave(chan)

  tmux("kill-pane", "-t", id)
  wait_for("Claude to exit", function()
    return vim.uv.fs_stat("/proc/" .. pid) == nil
  end)
  chan = child(w)
  restore(chan)
  wait_for("Claude to resume", function()
    return #w.log() == 3
  end)
  T.eq(w.log()[3], vim.uv.fs_realpath(w.dir) .. ": --resume new-" .. pid)
  T.eq(tmux("display-message", "-p", "#{pane_id}"), pane)
  T.eq(focused(chan), { "a.txt", "n", 1 })
  leave(chan)
end)

-- Each kitty window is a tmux session, so Claude is often in another one.
T.test("a Claude in another tmux session counts, one beside nvim first", function()
  local w = world()
  local tmux, pane = in_tmux(w)
  local far = tmux("new-session", "-d", "-c", w.dir, "-P", "-F", "#{pane_pid}", tmp .. "/bin/claude")
  wait_for("Claude in the other session", function()
    return #w.sessions() == 1
  end)
  leave(child(w, { "a.txt" }))
  T.eq(recorded(w), { pane = "new-" .. far })
  local near = tmux("split-window", "-d", "-t", pane, "-c", w.dir, "-P", "-F", "#{pane_pid}", tmp .. "/bin/claude")
  wait_for("Claude beside nvim", function()
    return #w.sessions() == 2
  end)
  leave(child(w, { "a.txt" }))
  T.eq(recorded(w), { pane = "new-" .. near })
end)

T.test("outside tmux a pane comes back as the split", function()
  local w = world()
  local tmux, pane = in_tmux(w)
  tmux("split-window", "-d", "-t", pane, "-c", w.dir, tmp .. "/bin/claude")
  wait_for("Claude in the pane", function()
    return #w.sessions() == 1
  end)
  leave(child(w, { "a.txt" }))
  local id = recorded(w).pane
  tmux("kill-server")
  gone(w)
  w.env.TMUX, w.env.TMUX_PANE = "", ""
  local chan = child(w)
  restore(chan)
  wait_for("Claude to resume", function()
    return #w.log() == 2
  end)
  assert(w.log()[2]:find("--resume " .. id, 1, true), w.log()[2])
  T.eq(focused(chan)[1], "a.txt")
  leave(chan)
end)

T.run()
