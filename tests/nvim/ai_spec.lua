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

  local buf = vim.api.nvim_win_get_buf(term)
  vim.api.nvim_set_current_win(term)
  local h = vim.api.nvim_buf_call(buf, function()
    return vim.fn.maparg("<C-h>", "t", false, true)
  end)
  assert(h.buffer == 1, "<C-h> is not mapped in the Claude buffer")
  local j = vim.api.nvim_buf_call(buf, function()
    return vim.fn.maparg("<C-j>", "t", false, true)
  end)
  assert(next(j) == nil, "<C-j> is mapped in the Claude buffer: " .. vim.inspect(j))

  vim.cmd("startinsert")
  vim.api.nvim_feedkeys(vim.keycode("<C-h>"), "tx", false)
  wait_for("<C-h> to leave the terminal", function()
    return vim.api.nvim_get_current_win() == editor
  end)
end)

T.run()
