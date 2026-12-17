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
