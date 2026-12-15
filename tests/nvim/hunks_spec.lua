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

-- Two hunks: lines 3-5 changed, line 20 changed. Returns the repo dir.
local function open_project()
  local dir = T.project({})
  local path = dir .. "/f.txt"
  write(path, numbered())
  git(dir, "add", "f.txt")
  git(dir, "commit", "-q", "-m", "init")
  local changed = numbered()
  changed[3], changed[4], changed[5], changed[20] = "new 3", "new 4", "new 5", "new 20"
  write(path, changed)
  vim.cmd("cd " .. vim.fn.fnameescape(dir))
  vim.cmd("edit " .. vim.fn.fnameescape(path))
  -- Wait for whichever engine is active to see both hunks.
  assert(T.wait(5000, function()
    local d = vim.b.gitsigns_status_dict
    if d and d.changed and d.changed + (d.added or 0) + (d.removed or 0) > 0 then
      return true
    end
    local ok, data = pcall(function()
      return MiniDiff.get_buf_data(0)
    end)
    return ok and data and data.hunks and #data.hunks == 2
  end), "timed out waiting for hunks")
  -- Let gitsigns finish its full diff.
  vim.wait(300)
  return dir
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
  open_project()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  jump("]h", 3)
  jump("]h", 20)
  jump("[h", 3)
end)

T.test("]H and [H jump to the last and first hunk", function()
  open_project()
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  jump("]H", 20)
  jump("[H", 3)
end)

T.test("ghgh stages only the hunk under the cursor", function()
  local dir = open_project()
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keys("ghgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 3", "-line 4", "-line 5", "+new 3", "+new 4", "+new 5" })
end)

T.test("ghG stages both hunks", function()
  local dir = open_project()
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  keys("ghG")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) >= 8
  end), true)
  T.eq(#staged_changes(dir), 8)
  T.eq(cached(dir):find("new 20", 1, true) ~= nil, true)
end)

T.test("gHgh restores the hunk's text", function()
  open_project()
  vim.api.nvim_win_set_cursor(0, { 20, 0 })
  keys("gHgh")
  T.eq(T.wait(3000, function()
    return vim.api.nvim_buf_get_lines(0, 19, 20, false)[1] == "line 20"
  end), true)
  T.eq(vim.api.nvim_buf_get_lines(0, 2, 3, false)[1], "new 3")
end)

T.test("visual gh stages only the selected lines", function()
  local dir = open_project()
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keys("Vgh")
  T.eq(T.wait(3000, function()
    return #staged_changes(dir) > 0
  end), true)
  T.eq(staged_changes(dir), { "-line 4", "+new 4" })
end)

T.run()
