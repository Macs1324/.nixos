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

function M.setup()
  side_by_side_splits()
  sends_reach_tmux()
end

return M
