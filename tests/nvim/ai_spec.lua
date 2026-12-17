local T = require("helpers")

local function wait_for(what, fn)
  assert(T.wait(5000, fn), "timed out waiting for " .. what)
end

T.test("claudecode is set up", function()
  assert(pcall(require, "claudecode"), "claudecode cannot be required")
  for _, cmd in ipairs({
    "ClaudeCode",
    "ClaudeCodeFocus",
    "ClaudeCodeAdd",
    "ClaudeCodeSend",
    "ClaudeCodeTreeAdd",
    "ClaudeCodeDiffAccept",
    "ClaudeCodeDiffDeny",
  }) do
    assert(vim.fn.exists(":" .. cmd) == 2, cmd .. " is not a command")
  end
end)

T.test("keys", function()
  for _, key in ipairs({ "ac", "af", "ar", "ab", "aa", "ad" }) do
    local m = vim.fn.maparg("<leader>" .. key, "n", false, true)
    assert(m.desc and m.desc ~= "", "<leader>" .. key .. " has no desc in normal mode")
  end
  local v = vim.fn.maparg("<leader>as", "v", false, true)
  assert(v.desc and v.desc ~= "", "<leader>as has no desc in visual mode")

  -- The file tree adds the file under the cursor instead.
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(buf)
  vim.bo[buf].filetype = "snacks_picker_list"
  local tree = vim.fn.maparg("<leader>as", "n", false, true)
  assert(tree.buffer == 1, "<leader>as is not mapped in the tree buffer")
  assert(tree.desc and tree.desc ~= "", "<leader>as has no desc in the tree")
  assert(tree.rhs:find("ClaudeCodeTreeAdd"), "tree <leader>as is " .. tostring(tree.rhs))

  local found
  for _, m in ipairs(require("which-key.config").mappings) do
    if m.lhs == "<leader>a" or m.lhs == vim.g.mapleader .. "a" then
      found = m
    end
  end
  assert(found, "no which-key spec for <leader>a")
  T.eq(found.group, true)
  T.eq(found.desc, "AI")
end)

T.test("no Claude at startup", function()
  for _, pid in ipairs(vim.api.nvim_get_proc_children(vim.fn.getpid())) do
    local name = (vim.api.nvim_get_proc(pid) or {}).name
    assert(name ~= "claude", "claude is running as pid " .. pid)
  end
end)

T.test("the Claude split opens on the right", function()
  -- There is no claude binary here; cat stands in for it.
  require("claudecode.terminal").setup({}, "cat", {})
  local editor = vim.api.nvim_get_current_win()
  vim.cmd("ClaudeCode")
  local term
  wait_for("the Claude terminal", function()
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(w)].buftype == "terminal" then
        term = w
        return true
      end
    end
  end)
  assert(vim.api.nvim_win_get_position(term)[2] > vim.api.nvim_win_get_position(editor)[2], "the terminal is not to the right")
  -- split_width_percentage = 0.4 of the columns, give or take the separator.
  local cols = vim.o.columns
  assert(math.abs(vim.api.nvim_win_get_width(term) - cols * 0.4) <= 1, "the terminal is " .. vim.api.nvim_win_get_width(term) .. " of " .. cols .. " columns wide")
  -- Leave the editor focused, as it was; quitting from the terminal hangs.
  vim.api.nvim_set_current_win(editor)
end)

-- Both sit on the right, side by side. Snacks takes its splits on one side
-- for a stack and halves their heights, which grew the command line instead.
T.test("the tree and the Claude split share the right at full height", function()
  local terminal = require("claudecode.terminal")
  terminal.setup({}, "cat", {})
  local editor = vim.api.nvim_get_current_win()
  local cmdheight = vim.o.cmdheight
  local function check(order)
    -- Snacks resizes its splits on the next tick.
    vim.wait(300)
    local tree, term
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(w)
      if vim.bo[buf].filetype == "snacks_layout_box" then
        tree = w
      elseif vim.bo[buf].buftype == "terminal" then
        term = w
      end
    end
    assert(tree and term, order .. ": the tree or Claude is not shown")
    T.eq(vim.o.cmdheight, cmdheight)
    local height = vim.api.nvim_win_get_height(editor)
    T.eq(vim.api.nvim_win_get_height(tree), height)
    T.eq(vim.api.nvim_win_get_height(term), height)
    vim.api.nvim_set_current_win(editor)
  end
  local function close_tree()
    Snacks.picker.get({ source = "explorer" })[1]:close()
    vim.wait(100)
  end

  terminal.close()
  Snacks.explorer()
  wait_for("the tree", function()
    return Snacks.picker.get({ source = "explorer" })[1]
  end)
  terminal.open()
  check("tree, then Claude")
  close_tree()
  terminal.close()

  terminal.open()
  vim.api.nvim_set_current_win(editor)
  Snacks.explorer()
  check("Claude, then the tree")
  close_tree()
  terminal.close()
  vim.o.cmdheight = cmdheight
end)

-- Claude writes files behind open buffers: edits it makes without a diff,
-- the format hook, sed. Coming back to a window has to pick them up.
T.test("a file Claude changed on disk reloads when its window is entered", function()
  local path = T.project({ ["f.txt"] = "old" }) .. "/f.txt"
  vim.cmd.edit(path)
  local win = vim.api.nvim_get_current_win()
  vim.cmd("vsplit | enew")
  vim.fn.writefile({ "new" }, path)
  local later = os.time() + 5
  vim.uv.fs_utime(path, later, later)
  vim.api.nvim_set_current_win(win)
  -- checktime from an autocmd reloads at the next safe moment.
  T.wait(1000, function()
    return vim.fn.getline(1) == "new"
  end)
  T.eq(vim.fn.getline(1), "new")
  vim.cmd("only")
end)

T.test("more keys", function()
  for _, key in ipairs({ "am", "aC" }) do
    local m = vim.fn.maparg("<leader>" .. key, "n", false, true)
    assert(m.desc and m.desc ~= "", "<leader>" .. key .. " has no desc")
  end
end)

-- Stands in for a connected Claude; returns what it sent and a restore.
local function connected()
  local cc = require("claudecode")
  local was, broadcast = cc.is_claude_connected, cc._broadcast_at_mention
  local sent = {}
  cc.is_claude_connected = function()
    return true
  end
  cc._broadcast_at_mention = function(file)
    table.insert(sent, file)
    return true, nil, { file_path = file }
  end
  return sent, function()
    cc.is_claude_connected, cc._broadcast_at_mention = was, broadcast
  end
end

local function terminal_wins()
  local wins = {}
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(w)].buftype == "terminal" then
      table.insert(wins, w)
    end
  end
  return wins
end

T.test("sending to the Claude split moves to it", function()
  local terminal = require("claudecode.terminal")
  terminal.setup({}, "cat", {})
  terminal.open()
  wait_for("the Claude terminal", function()
    return #terminal_wins() == 1
  end)
  local term = terminal_wins()[1]
  vim.cmd("wincmd h")
  local editor = vim.api.nvim_get_current_win()
  local sent, restore = connected()
  local ok, err = pcall(require("claudecode").send_at_mention, "a.txt", nil, nil, "test")
  restore()
  assert(ok, err)
  T.eq(sent, { "a.txt" })
  T.eq(vim.api.nvim_get_current_win(), term)
  vim.cmd("stopinsert")
  vim.api.nvim_set_current_win(editor)
  terminal.close()
end)

-- A Claude in a tmux pane connects by itself. Sends go to it: no second
-- Claude opens in nvim, and tmux moves to its pane.
T.test("sending to a Claude in a tmux pane goes to that pane", function()
  local claude = require("macs.claude")
  local terminal = require("claudecode.terminal")
  terminal.close()
  local pane, select = claude.tmux_pane, claude.select_pane
  local selected = {}
  claude.tmux_pane = function()
    return "%9"
  end
  claude.select_pane = function(id)
    table.insert(selected, id)
  end
  local sent, restore = connected()
  local ok, err = pcall(require("claudecode").send_at_mention, "a.txt", nil, nil, "test")
  restore()
  claude.tmux_pane, claude.select_pane = pane, select
  assert(ok, err)
  T.eq(sent, { "a.txt" })
  T.eq(#terminal_wins(), 0)
  T.eq(terminal.get_active_terminal_bufnr(), nil)
  T.eq(selected, { "%9" })
end)

T.test("the Claude pane is the one in this window, else in this session", function()
  local pick = require("macs.claude").pick
  T.eq(pick({ "1 %1 nvim", "0 %2 claude", "1 %3 claude" }, "%1"), "%3")
  T.eq(pick({ "1 %1 nvim", "0 %2 .claude-wrapped" }, "%1"), "%2")
  T.eq(pick({ "1 %1 claude" }, "%1"), nil)
  T.eq(pick({ "1 %1 nvim", "1 %2 zsh" }, "%1"), nil)
end)

T.test("the status line calls the Claude split Claude", function()
  local ext
  for _, e in ipairs(require("lualine").get_config().extensions or {}) do
    if type(e) == "table" and vim.tbl_contains(e.filetypes or {}, "snacks_terminal") then
      ext = e
    end
  end
  assert(ext, "no lualine extension for snacks_terminal")
  local label = require("macs.claude").label
  local terminal = require("claudecode.terminal")
  terminal.setup({}, "cat", {})
  terminal.open()
  wait_for("the Claude terminal", function()
    return terminal.get_active_terminal_bufnr() ~= nil
  end)
  vim.api.nvim_set_current_buf(terminal.get_active_terminal_bufnr())
  T.eq(label(), "Claude")
  vim.cmd("stopinsert")
  vim.cmd("wincmd h")
  terminal.close()
  vim.cmd("enew")
  T.eq(label(), "Terminal")
end)

-- Keys typed in terminal mode only take the real input path with a UI
-- attached; headless feedkeys reads them in normal mode instead, where the
-- global maps would hide a broken terminal map. So this runs in a child.
T.test("Ctrl-h/j/k/l leave the Claude split from terminal mode", function()
  local chan = vim.fn.jobstart({ T.nvim_bin(), "--embed", "--headless" }, {
    rpc = true,
    env = { XDG_DATA_HOME = vim.fn.tempname() },
  })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 120, 40, {})
  wait_for("the child to start", function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  local function lua(code)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, {})
  end
  -- There is no claude binary here; cat stands in for it.
  lua([[require("claudecode.terminal").setup({}, "cat", {}) vim.cmd("enew") vim.cmd("ClaudeCode")]])
  wait_for("the Claude terminal", function()
    return lua("return vim.bo.buftype") == "terminal"
  end)
  local term = lua("return vim.api.nvim_get_current_win()")
  lua("vim.cmd('wincmd h')")
  local editor = lua("return vim.api.nvim_get_current_win()")
  assert(editor ~= term, "no editor window left of the Claude split")
  lua("vim.api.nvim_set_current_win(" .. term .. ") vim.cmd('belowright split')")
  local below = lua("return vim.api.nvim_get_current_win()")

  for _, case in ipairs({ { "<C-h>", editor }, { "<C-j>", below } }) do
    lua("vim.api.nvim_set_current_win(" .. term .. ")")
    vim.rpcrequest(chan, "nvim_input", "i")
    wait_for("terminal mode", function()
      return vim.rpcrequest(chan, "nvim_get_mode").mode == "t"
    end)
    vim.rpcrequest(chan, "nvim_input", case[1])
    assert(T.wait(3000, function()
      return lua("return vim.api.nvim_get_current_win()") == case[2]
    end), case[1] .. " did not leave the Claude split")
  end
  -- qall! can't end it while its terminal job runs; stop it outright.
  vim.fn.jobstop(chan)
  vim.fn.jobwait({ chan }, 5000)
end)
-- Inside tmux, vim-tmux-navigator's own terminal maps are Vim's (<C-w>:…) and
-- type "TmuxNavigateDown" into the terminal under Neovim; none may exist.
T.test("inside tmux no terminal map types into the terminal", function()
  local r = T.spawn({
    "-c",
    [[lua for _, k in ipairs({ "<C-h>", "<C-j>", "<C-k>", "<C-l>" }) do io.stdout:write(k .. "=" .. vim.fn.maparg(k, "t") .. "\n") end]],
    "-c",
    "qa!",
  }, { env = { TMUX = "/tmp/fake-tmux,1,0" } })
  for _, k in ipairs({ "<C-h>", "<C-j>", "<C-k>", "<C-l>" }) do
    assert(r.stdout:find(k .. "=\n", 1, true), "global terminal map for " .. k .. " in tmux:\n" .. r.stdout .. r.stderr)
  end
end)

T.run()
