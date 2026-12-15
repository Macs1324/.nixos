local T = require("helpers")

local function git(dir, ...)
  local r = vim.system({ "git", ... }, { cwd = dir, text = true }):wait()
  assert(r.code == 0, "git failed: " .. (r.stderr or ""))
  return r.stdout
end

local function write(path, lines)
  local f = assert(io.open(path, "w"))
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()
end

local function numbered()
  local lines = {}
  for i = 1, 30 do
    lines[i] = "line " .. i
  end
  return lines
end

-- Opens f.txt after edit(lines) changed it from the committed 30 numbered
-- lines, and waits until gitsigns reports nhunks hunks. Returns the repo dir.
local function open_project(edit, nhunks)
  local dir = T.project({})
  local path = dir .. "/f.txt"
  write(path, numbered())
  git(dir, "add", "f.txt")
  git(dir, "commit", "-q", "-m", "init")
  write(path, edit(numbered()))
  vim.cmd("cd " .. vim.fn.fnameescape(dir))
  vim.cmd("edit " .. vim.fn.fnameescape(path))
  assert(T.wait(5000, function()
    local hunks = require("gitsigns").get_hunks()
    return hunks and #hunks == nhunks
  end), "timed out waiting for hunks")
  return dir
end

-- Lines 3-5 changed, line 20 changed.
local function two_changes()
  return open_project(function(l)
    l[3], l[4], l[5], l[20] = "new 3", "new 4", "new 5", "new 20"
    return l
  end, 2)
end

-- Lines 10-11 deleted, line 20 changed.
local function middle_deletion()
  return open_project(function(l)
    l[20] = "new 20"
    table.remove(l, 11)
    table.remove(l, 10)
    return l
  end, 2)
end

-- Line 1 deleted, line 20 changed.
local function top_deletion()
  return open_project(function(l)
    l[20] = "new 20"
    table.remove(l, 1)
    return l
  end, 2)
end

local function keys(seq)
  vim.cmd("normal " .. vim.api.nvim_replace_termcodes(seq, true, true, true))
end

local function cursor()
  return vim.api.nvim_win_get_cursor(0)[1]
end

-- Hunk motions may finish asynchronously, so wait for the cursor to arrive.
local function jump(seq, line)
  keys(seq)
  T.wait(3000, function()
    return cursor() == line
  end)
  T.eq(cursor(), line)
end

local function cached(dir)
  return git(dir, "diff", "--cached", "-U0")
end

local function staged_changes(dir)
  local out = {}
  for line in cached(dir):gmatch("[^\n]+") do
    if line:match("^[+-]") and not line:match("^[+-][+-]") then
      table.insert(out, line)
    end
  end
  return out
end

T.test("]h and [h move between hunks", function()
  two_changes()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  jump("]h", 3)
  jump("]h", 20)
  jump("[h", 3)
end)

T.test("]H and [H jump to the last and first hunk", function()
  two_changes()
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  jump("]H", 20)
  jump("[H", 3)
end)

T.test("ghgh stages only the hunk under the cursor", function()
  local dir = two_changes()
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keys("ghgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 3", "-line 4", "-line 5", "+new 3", "+new 4", "+new 5" })
end)

T.test("ghG stages both hunks", function()
  local dir = two_changes()
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  keys("ghG")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) >= 8
  end), true)
  T.eq(#staged_changes(dir), 8)
  T.eq(cached(dir):find("new 20", 1, true) ~= nil, true)
end)

T.test("gHgh restores the hunk's text", function()
  two_changes()
  vim.api.nvim_win_set_cursor(0, { 20, 0 })
  keys("gHgh")
  T.eq(T.wait(3000, function()
    return vim.api.nvim_buf_get_lines(0, 19, 20, false)[1] == "line 20"
  end), true)
  T.eq(vim.api.nvim_buf_get_lines(0, 2, 3, false)[1], "new 3")
end)

T.test("visual gh stages only the selected lines", function()
  local dir = two_changes()
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keys("Vgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 4", "+new 4" })
end)

T.test("a deletion hunk is jumped to and staged on its own", function()
  local dir = middle_deletion()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  keys("]h")
  local at = cursor()
  T.eq(at == 9 or at == 10, true)
  keys("ghgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 10", "-line 11" })
end)

T.test("gHgh restores a deleted hunk", function()
  middle_deletion()
  vim.api.nvim_win_set_cursor(0, { 9, 0 })
  keys("gHgh")
  T.eq(T.wait(3000, function()
    return vim.api.nvim_buf_get_lines(0, 9, 11, false)[1] == "line 10"
  end), true)
  T.eq(vim.api.nvim_buf_get_lines(0, 9, 11, false), { "line 10", "line 11" })
  T.eq(vim.api.nvim_buf_get_lines(0, 19, 20, false)[1], "new 20")
end)

T.test("a deletion at the top of the file is navigated and staged", function()
  local dir = top_deletion()
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  keys("[h")
  T.eq(cursor(), 1)
  keys("ghgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 1" })
end)

T.test("gHgh restores a deletion at the top of the file", function()
  top_deletion()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  keys("gHgh")
  T.eq(T.wait(3000, function()
    return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "line 1"
  end), true)
end)

T.test("visual ]h extends the selection to the next hunk", function()
  two_changes()
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  keys("v]h<Esc>")
  T.eq(cursor(), 20)
  T.eq(vim.fn.line("'<"), 10)
end)

T.test("d]h deletes linewise up to the next hunk's start", function()
  two_changes()
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  keys("d]h")
  T.eq(vim.api.nvim_buf_line_count(0), 30 - 11)
  T.eq(vim.api.nvim_buf_get_lines(0, 8, 10, false), { "line 9", "line 21" })
end)

T.test("d]h and d[h do nothing without a target hunk", function()
  two_changes()
  local before = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  vim.api.nvim_win_set_cursor(0, { 25, 0 })
  keys("d]h")
  T.eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), before)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  keys("d[h")
  T.eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), before)
end)

T.test("gHG from line 1 restores a top deletion and a later change", function()
  local dir = top_deletion()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  keys("gHG")
  T.eq(T.wait(3000, function()
    return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "line 1"
      and vim.api.nvim_buf_get_lines(0, 19, 20, false)[1] == "line 20"
  end), true)
  vim.cmd("silent write")
  T.eq(git(dir, "diff"), "")
end)

T.run()
