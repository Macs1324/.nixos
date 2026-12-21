-- Claude Code in nvim (claudecode.nvim) and in tmux panes.
local M = {}

-- The pane running Claude among `tmux list-panes -s` lines of
-- "#{window_active} #{pane_id} #{pane_current_command}": the one in the
-- current window first, else the first in the session. Never `self`.
function M.pick(lines, self)
  local first
  for _, line in ipairs(lines) do
    local active, id, cmd = line:match("^(%d) (%S+) (.*)$")
    if id and id ~= self and cmd:match("^%.?claude") then
      if active == "1" then
        return id
      end
      first = first or id
    end
  end
  return first
end

function M.tmux_pane()
  if not vim.env.TMUX then
    return nil
  end
  local lines = vim.fn.systemlist({
    "tmux",
    "list-panes",
    "-s",
    "-F",
    "#{window_active} #{pane_id} #{pane_current_command}",
  })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  return M.pick(lines, vim.env.TMUX_PANE)
end

function M.select_pane(id)
  vim.fn.system({ "tmux", "select-window", "-t", id, ";", "select-pane", "-t", id })
end

-- The status line label for snacks terminals.
function M.label()
  local claude = require("claudecode.terminal").get_active_terminal_bufnr()
  return vim.api.nvim_get_current_buf() == claude and "Claude" or "Terminal"
end

-- Snacks takes its splits on one side for a stack and halves their heights.
-- The tree and Claude sit side by side on the right, so with cmdheight=0
-- the command line got those rows. Only even out splits that share a column
-- (or a row, for top and bottom).
local function side_by_side_splits()
  local Win = require("snacks.win")
  local equalize = Win.equalize
  Win.equalize = function(self)
    local across = (self.opts.position == "left" or self.opts.position == "right") and 2 or 1
    local at
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local s = vim.w[w].snacks_win
      if s and s.relative == self.opts.relative and s.position == self.opts.position then
        local p = vim.api.nvim_win_get_position(w)[across]
        if at and p ~= at then
          return
        end
        at = p
      end
    end
    return equalize(self)
  end
end

-- A Claude in a tmux pane connects to this nvim by itself. The plugin still
-- opens its own split after every send, which starts a second Claude; skip
-- that when Claude runs elsewhere, and move tmux to its pane instead.
local function sends_reach_tmux()
  local cc = require("claudecode")
  local terminal = require("claudecode.terminal")
  local send = cc.send_at_mention
  cc.send_at_mention = function(...)
    if terminal.get_active_terminal_bufnr() or not cc.is_claude_connected() then
      return send(...)
    end
    local open, visible = terminal.open, terminal.ensure_visible
    terminal.open, terminal.ensure_visible = function() end, function() end
    local ok, sent, err = pcall(send, ...)
    terminal.open, terminal.ensure_visible = open, visible
    if not ok then
      error(sent, 0)
    end
    if sent then
      local pane = M.tmux_pane()
      if pane then
        M.select_pane(pane)
      end
    end
    return sent, err
  end
end

-- Claude Code's own directory. sessions/<pid>.json there describes each
-- running session; it is internal to Claude Code and may change.
local function config_dir()
  return vim.env.CLAUDE_CONFIG_DIR or vim.fs.normalize("~/.claude")
end

local function real(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

-- A process's name and parent, or nil once it is gone.
local function proc(pid)
  local f = io.open("/proc/" .. pid .. "/stat")
  if not f then
    return nil
  end
  local name, parent = (f:read("*a") or ""):match("%((.*)%) %S (%d+)")
  f:close()
  return name, tonumber(parent)
end

-- Whether pid is root or runs under it, with no nvim in between: a Claude in
-- another nvim's split is that nvim's, not its pane's.
local function runs_under(pid, root)
  while pid and pid > 1 do
    if pid == root then
      return true
    end
    local name, parent = proc(pid)
    if not name or name:find("nvim", 1, true) then
      return false
    end
    pid = parent
  end
  return false
end

local function read_json(path)
  local ok, value = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  return ok and type(value) == "table" and value or nil
end

-- The interactive Claude sessions running now, as { pid, sessionId, cwd }.
local function running()
  local out = {}
  local dir = config_dir() .. "/sessions"
  for name in vim.fs.dir(dir) do
    local s = name:match("%.json$") and read_json(dir .. "/" .. name)
    if
      s
      and type(s.pid) == "number"
      and type(s.cwd) == "string"
      and type(s.sessionId) == "string"
      -- It ends up in a command line.
      and s.sessionId:match("^[%w-]+$")
      and (s.kind == nil or s.kind == "interactive")
      -- A file left by a crash may name a pid that is another program now.
      and (proc(s.pid) or ""):find("claude", 1, true)
    then
      table.insert(out, s)
    end
  end
  return out
end

-- The conversation in the Claude split: its id, "" when Claude Code does not
-- say which one it is, nil without a running split.
local function in_split(sessions)
  local buf = require("claudecode.terminal").get_active_terminal_bufnr()
  local job = buf and vim.b[buf].terminal_job_pid
  if not job or not proc(job) then
    return nil
  end
  for _, s in ipairs(sessions) do
    if runs_under(s.pid, job) then
      return s.sessionId
    end
  end
  return ""
end

-- The conversation about cwd in another tmux pane: nvim's own window first,
-- then its session, then any other (each kitty window is a session).
local function in_pane(sessions, cwd)
  local self = vim.env.TMUX and vim.env.TMUX_PANE
  if not self or #sessions == 0 then
    return nil
  end
  local lines = vim.fn.systemlist({
    "tmux",
    "list-panes",
    "-a",
    "-F",
    "#{session_id} #{window_id} #{pane_id} #{pane_pid}",
  })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  local own, panes = {}, {}
  for _, line in ipairs(lines) do
    local session, window, id, pid = line:match("^(%S+) (%S+) (%S+) (%d+)$")
    if id == self then
      own = { session = session, window = window }
    elseif id then
      table.insert(panes, { session = session, window = window, pid = tonumber(pid) })
    end
  end
  local best, rank
  for _, pane in ipairs(panes) do
    local r = pane.window == own.window and 1 or pane.session == own.session and 2 or 3
    for _, s in ipairs(sessions) do
      if (not rank or r < rank) and real(s.cwd) == real(cwd) and runs_under(s.pid, pane.pid) then
        best, rank = s.sessionId, r
      end
    end
  end
  return best
end

-- Beside mini.sessions' directory, not in it: it lists every file there.
local function record_path(cwd)
  return vim.fn.stdpath("data") .. "/claude-sessions/" .. cwd:gsub("/", "%%") .. ".json"
end

-- Records the conversations open beside cwd's session, for M.resume.
function M.remember(cwd)
  local sessions = running()
  local record = { split = in_split(sessions), pane = in_pane(sessions, cwd) }
  local path = record_path(cwd)
  if next(record) == nil then
    vim.fn.delete(path)
    return
  end
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile({ vim.json.encode(record) }, path)
end

-- Reopens the conversations recorded for cwd where they were, leaving the
-- focus alone. One that still runs somewhere is not started twice, and one
-- without a transcript has nothing to resume.
function M.resume(cwd)
  local record = read_json(record_path(cwd))
  if not record then
    return
  end
  local alive = {}
  for _, s in ipairs(running()) do
    alive[s.sessionId] = true
  end
  local function wanted(id)
    if type(id) ~= "string" or alive[id] then
      return nil
    end
    if id == "" or #vim.fn.glob(config_dir() .. "/projects/*/" .. id .. ".jsonl", true, true) > 0 then
      return id
    end
  end
  local split, pane = wanted(record.split), wanted(record.pane)
  if pane and not (vim.env.TMUX and vim.env.TMUX_PANE) then
    split, pane = split or pane, nil
  end
  if split then
    -- The plugin enters a split it opens for the first time even here.
    local win = vim.api.nvim_get_current_win()
    -- Without an id `--resume` opens Claude's picker.
    require("claudecode.terminal").toggle_open_no_focus({}, vim.trim("--resume " .. split))
    vim.api.nvim_set_current_win(win)
  end
  if pane then
    local out = vim.fn.system({
      "tmux",
      "split-window",
      "-d",
      "-h",
      "-l",
      "40%",
      "-t",
      vim.env.TMUX_PANE,
      "-c",
      cwd,
      "claude",
      "--resume",
      pane,
    })
    if vim.v.shell_error ~= 0 then
      error("tmux: " .. vim.trim(out), 0)
    end
  end
end

function M.setup()
  side_by_side_splits()
  sends_reach_tmux()
end

return M
