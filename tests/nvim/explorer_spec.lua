local T = require("helpers")

local function wait_for(what, fn)
  assert(T.wait(5000, fn), "timed out waiting for " .. what)
end

local function read(path)
  local f = io.open(path)
  if not f then
    return nil
  end
  local text = f:read("a")
  f:close()
  return text
end

local function exists(path)
  return vim.uv.fs_lstat(path) ~= nil
end

local function explorer()
  return Snacks.picker.get({ source = "explorer" })[1]
end

local function settle()
  wait_for("the tree to open", explorer)
  local picker = explorer()
  -- Git status arrives later and refreshes the list once more.
  vim.wait(150)
  wait_for("the tree", function()
    return not picker:is_active()
  end)
  return picker
end

local function shown()
  local names = {}
  local picker = settle()
  for item in picker:iter() do
    if item.file ~= picker:cwd() then
      table.insert(names, vim.fs.relpath(picker:cwd(), item.file))
    end
  end
  return names
end

local function go_to(path)
  local picker = settle()
  for item, i in picker:iter() do
    if item.file == path then
      picker.list:view(i)
      return
    end
  end
  error(path .. " is not in the tree: " .. vim.inspect(shown()))
end

-- Types keys in the tree, as a user would.
local function press(keys)
  settle().list.win:focus()
  vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

-- Answers prompts in order, and records them.
local prompts
local function answer(...)
  local answers = { ... }
  prompts = {}
  local function reply(kind)
    return function(a, b, c)
      local opts, callback = kind == "select" and b or a, kind == "select" and c or b
      table.insert(prompts, { kind = kind, prompt = opts.prompt, choices = kind == "select" and a or nil })
      local value = table.remove(answers, 1)
      if type(value) == "function" then
        value = value()
      end
      callback(value)
    end
  end
  vim.ui.select, vim.ui.input = reply("select"), reply("input")
end

-- Opens the tree on a new project, runs fn(dir), and cleans up.
local function in_tree(files, fn)
  local before = vim.fn.getcwd()
  local dir = vim.uv.fs_realpath(T.project(files))
  vim.cmd.cd(dir)
  answer()
  Snacks.explorer()
  local ok, err = xpcall(fn, debug.traceback, dir)
  -- Empty both clipboards.
  local picker = explorer()
  if picker then
    picker:close()
  end
  package.loaded["macs.explorer"] = nil
  vim.cmd("silent! %bwipeout!")
  vim.cmd.cd(before)
  assert(ok, err)
end

T.test("the tree is a 30-column split on the right with line numbers", function()
  in_tree({ ["a.txt"] = "a" }, function()
    local win = settle().list.win.win
    T.eq(vim.api.nvim_win_get_width(win), 30)
    T.eq(vim.wo[win].number, true)
    T.eq(vim.wo[win].relativenumber, true)
    T.eq(vim.fn.win_screenpos(win)[2] + 30 - 1, vim.o.columns)
  end)
end)

T.test("H shows dotfiles and ignored files together", function()
  in_tree({
    [".gitignore"] = "ignored.txt\n",
    ["ignored.txt"] = "",
    ["plain.txt"] = "",
    ["x.ipynb"] = "",
    ["data/a.txt"] = "",
    ["__pycache__/c.pyc"] = "",
  }, function()
    T.eq(shown(), { "data", "plain.txt", "x.ipynb" })
    press("H")
    T.eq(shown(), { ".git", "data", ".gitignore", "ignored.txt", "plain.txt", "x.ipynb" })
    press("H")
    T.eq(shown(), { "data", "plain.txt", "x.ipynb" })
  end)
end)

T.test("l opens, h closes and z closes all", function()
  in_tree({ ["one/two/a.txt"] = "a", ["three/b.txt"] = "b" }, function(dir)
    go_to(dir .. "/one")
    press("l")
    go_to(dir .. "/one/two")
    press("<CR>")
    T.eq(shown(), { "one", "one/two", "one/two/a.txt", "three" })
    go_to(dir .. "/one/two/a.txt")
    press("h")
    T.eq(shown(), { "one", "one/two", "three" })
    press("l")
    press("z")
    T.eq(shown(), { "one", "three" })
    go_to(dir .. "/three")
    press("l")
    go_to(dir .. "/three/b.txt")
    press("l")
    wait_for("the file", function()
      return vim.api.nvim_buf_get_name(0) == dir .. "/three/b.txt"
    end)
    assert(explorer(), "the tree stays open")
  end)
end)

T.test("window and escape keys keep their global meaning in the tree", function()
  in_tree({ ["a.txt"] = "a" }, function()
    local buf = settle().list.win.buf
    local mapped = {}
    for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
      mapped[map.lhs] = true
    end
    for _, lhs in ipairs({ "<C-H>", "<C-J>", "<C-K>", "<C-L>", "<Esc>", "m", "c" }) do
      T.eq({ lhs, mapped[lhs] }, { lhs, nil })
    end
  end)
end)

T.test("a adds and d deletes after confirming", function()
  in_tree({ ["a.txt"] = "a", ["a.txt.bak"] = "b" }, function(dir)
    local input = Snacks.input
    Snacks.input = function(_, callback)
      callback("new/file.txt")
    end
    go_to(dir .. "/a.txt")
    press("a")
    Snacks.input = input
    T.eq(read(dir .. "/new/file.txt"), "")

    -- Deleting a file must leave the buffer of a longer name alone.
    vim.fn.bufload(vim.fn.bufadd(dir .. "/a.txt.bak"))
    local other = vim.fn.bufnr(dir .. "/a.txt.bak")
    vim.api.nvim_buf_set_lines(other, 0, -1, false, { "unsaved" })

    go_to(dir .. "/a.txt")
    answer("No")
    press("d")
    T.eq(read(dir .. "/a.txt"), "a")
    answer("Yes")
    press("d")
    T.eq(exists(dir .. "/a.txt"), false)
    T.eq(vim.api.nvim_buf_get_lines(other, 0, -1, false), { "unsaved" })
  end)
end)

T.test("deleting a link leaves what it points to", function()
  in_tree({ ["real/a.txt"] = "a" }, function(dir)
    vim.uv.fs_symlink(dir .. "/real", dir .. "/link")
    press("u")
    go_to(dir .. "/link")
    answer("Yes")
    press("d")
    T.eq(exists(dir .. "/link"), false)
    T.eq(read(dir .. "/real/a.txt"), "a")
  end)
end)

T.test("r renames but never onto another file", function()
  in_tree({ ["a.txt"] = "a", ["b.txt"] = "b" }, function(dir)
    go_to(dir .. "/a.txt")
    answer("b.txt")
    press("r")
    T.eq({ read(dir .. "/a.txt"), read(dir .. "/b.txt") }, { "a", "b" })
    answer("sub/c.txt")
    press("r")
    T.eq({ read(dir .. "/a.txt"), read(dir .. "/sub/c.txt") }, { nil, "a" })
  end)
end)

T.test("cut then paste moves files and directories", function()
  in_tree({ ["a.txt"] = "a", ["dir/b.txt"] = "b", ["into/x"] = "" }, function(dir)
    go_to(dir .. "/a.txt")
    press("x")
    T.eq(read(dir .. "/a.txt"), "a")
    go_to(dir .. "/dir")
    press("x")
    go_to(dir .. "/into")
    press("p")
    T.eq(exists(dir .. "/a.txt"), false)
    T.eq(exists(dir .. "/dir"), false)
    T.eq(read(dir .. "/into/a.txt"), "a")
    T.eq(read(dir .. "/into/dir/b.txt"), "b")
    T.eq(prompts, {})
    assert(vim.tbl_contains(shown(), "into/a.txt"), "the tree shows the moved file")
    -- A second paste has nothing left to move.
    press("p")
    T.eq(read(dir .. "/into/a.txt"), "a")
  end)
end)

T.test("x twice takes a file off the clipboard", function()
  in_tree({ ["a.txt"] = "a", ["into/x"] = "" }, function(dir)
    go_to(dir .. "/a.txt")
    press("x")
    press("x")
    go_to(dir .. "/into")
    press("p")
    T.eq(read(dir .. "/a.txt"), "a")
  end)
end)

T.test("y then p copies files, directories and links", function()
  in_tree({ ["a.txt"] = "a", ["dir/sub/b.txt"] = "b", ["into/x"] = "" }, function(dir)
    -- Following this link would never end.
    vim.uv.fs_symlink(dir .. "/dir", dir .. "/dir/loop")
    go_to(dir .. "/a.txt")
    press("y")
    go_to(dir .. "/dir")
    press("y")
    go_to(dir .. "/into")
    press("p")
    T.eq({ read(dir .. "/a.txt"), read(dir .. "/into/a.txt") }, { "a", "a" })
    T.eq({ read(dir .. "/dir/sub/b.txt"), read(dir .. "/into/dir/sub/b.txt") }, { "b", "b" })
    T.eq(vim.uv.fs_readlink(dir .. "/into/dir/loop"), dir .. "/dir")
  end)
end)

for _, case in ipairs({ { key = "x", name = "cut" }, { key = "y", name = "copy" } }) do
  T.test(case.name .. " onto an existing file waits for confirmation", function()
    in_tree({ ["a.txt"] = "new", ["into/a.txt"] = "old" }, function(dir)
      local src, dest = dir .. "/a.txt", dir .. "/into/a.txt"
      local during
      local function look()
        during = { read(src), read(dest) }
        return "Skip"
      end
      go_to(src)
      press(case.key)
      go_to(dir .. "/into")
      answer(look)
      press("p")
      T.eq(during, { "new", "old" })
      T.eq({ read(src), read(dest) }, { "new", "old" })
      T.eq(prompts[1].choices, { "Skip", "Rename", "Overwrite" })

      -- Dismissing the prompt is not a yes either.
      go_to(src)
      press(case.key)
      go_to(dir .. "/into")
      answer(nil)
      press("p")
      T.eq({ read(src), read(dest) }, { "new", "old" })

      go_to(src)
      press(case.key)
      go_to(dir .. "/into")
      answer("Overwrite")
      press("p")
      T.eq({ read(src), read(dest) }, { case.key == "y" and "new" or nil, "new" })
      T.eq(vim.fn.readdir(dir .. "/into"), { "a.txt" })
    end)
  end)
end

T.test("Rename pastes beside the existing file", function()
  in_tree({ ["a.txt"] = "new", ["into/a.txt"] = "old", ["into/b.txt"] = "other" }, function(dir)
    go_to(dir .. "/a.txt")
    press("x")
    go_to(dir .. "/into")
    -- The first name is taken as well, so it asks again.
    answer("Rename", dir .. "/into/b.txt", "Rename", dir .. "/into/c.txt")
    press("p")
    T.eq(exists(dir .. "/a.txt"), false)
    T.eq(read(dir .. "/into/a.txt"), "old")
    T.eq(read(dir .. "/into/b.txt"), "other")
    T.eq(read(dir .. "/into/c.txt"), "new")
  end)
end)

T.test("a directory is never offered for overwriting", function()
  in_tree({ ["a/a/inner.txt"] = "inner", ["a/keep.txt"] = "keep" }, function(dir)
    go_to(dir .. "/a")
    press("l")
    go_to(dir .. "/a/a")
    press("x")
    -- Moving a/a up would replace its own parent.
    local picker = settle()
    for item, i in picker:iter() do
      if item.file == dir then
        picker.list:view(i)
      end
    end
    answer("Skip")
    press("p")
    T.eq(prompts[1].choices, { "Skip", "Rename" })
    T.eq(read(dir .. "/a/a/inner.txt"), "inner")
    T.eq(read(dir .. "/a/keep.txt"), "keep")
  end)
end)

T.test("a vanished source leaves the target alone and does not prompt", function()
  in_tree({ ["a.txt"] = "new", ["into/a.txt"] = "old" }, function(dir)
    go_to(dir .. "/a.txt")
    press("x")
    vim.uv.fs_unlink(dir .. "/a.txt")
    go_to(dir .. "/into")
    answer("Overwrite")
    press("p")
    T.eq(prompts, {})
    T.eq(read(dir .. "/into/a.txt"), "old")
  end)
end)

T.test("a source that vanishes during the prompt leaves the target alone", function()
  for _, key in ipairs({ "x", "y" }) do
    in_tree({ ["a.txt"] = "new", ["into/a.txt"] = "old" }, function(dir)
      go_to(dir .. "/a.txt")
      press(key)
      go_to(dir .. "/into")
      answer(function()
        vim.uv.fs_unlink(dir .. "/a.txt")
        return "Overwrite"
      end)
      press("p")
      T.eq(read(dir .. "/into/a.txt"), "old")
      T.eq(vim.fn.readdir(dir .. "/into"), { "a.txt" })
    end)
  end
end)

T.test("pasting into the same directory asks for a new name", function()
  in_tree({ ["a.txt"] = "a" }, function(dir)
    for _, key in ipairs({ "x", "y" }) do
      go_to(dir .. "/a.txt")
      press(key)
      answer(nil)
      press("p")
      T.eq(prompts[1].kind, "input")
      T.eq(read(dir .. "/a.txt"), "a")
    end
    press("y")
    answer(dir .. "/copy.txt")
    press("p")
    T.eq({ read(dir .. "/a.txt"), read(dir .. "/copy.txt") }, { "a", "a" })
  end)
end)

T.test("a directory cannot go into itself or its child", function()
  in_tree({ ["dir/child/a.txt"] = "a" }, function(dir)
    vim.uv.fs_symlink(dir .. "/dir/child", dir .. "/link")
    press("u")
    for _, key in ipairs({ "x", "y" }) do
      go_to(dir .. "/dir")
      press("l")
      for _, target in ipairs({ "/dir", "/dir/child", "/link" }) do
        go_to(dir .. "/dir")
        press(key)
        go_to(dir .. target)
        press("p")
        T.eq(read(dir .. "/dir/child/a.txt"), "a")
        T.eq(vim.fn.readdir(dir .. "/dir"), { "child" })
        T.eq(vim.fn.readdir(dir .. "/dir/child"), { "a.txt" })
      end
      go_to(dir .. "/dir")
      press("h")
    end
  end)
end)

T.test("open buffers follow a moved file and keep unsaved text", function()
  in_tree({ ["dir/a.txt"] = "saved\n", ["into/x"] = "" }, function(dir)
    local buf = vim.fn.bufadd(dir .. "/dir/a.txt")
    vim.fn.bufload(buf)
    vim.bo[buf].buflisted = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
    go_to(dir .. "/dir")
    press("x")
    go_to(dir .. "/into")
    press("p")

    local moved = dir .. "/into/dir/a.txt"
    T.eq(vim.api.nvim_buf_get_name(buf), moved)
    T.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "unsaved" })
    T.eq(vim.bo[buf].modified, true)
    T.eq(read(moved), "saved\n")
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd write")
    end)
    T.eq(read(moved), "unsaved\n")
    T.eq(exists(dir .. "/dir"), false)

    -- And back again, over the name the buffer had before.
    go_to(dir .. "/into/dir")
    press("x")
    go_to(dir .. "/into")
    press("h")
    local picker = settle()
    for item, i in picker:iter() do
      if item.file == dir then
        picker.list:view(i)
      end
    end
    press("p")
    T.eq(vim.api.nvim_buf_get_name(buf), dir .. "/dir/a.txt")
  end)
end)

T.test("a target with unsaved changes is not overwritten", function()
  in_tree({ ["a.txt"] = "new", ["into/a.txt"] = "old" }, function(dir)
    local buf = vim.fn.bufadd(dir .. "/into/a.txt")
    vim.fn.bufload(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
    go_to(dir .. "/a.txt")
    press("x")
    go_to(dir .. "/into")
    answer("Overwrite")
    press("p")
    T.eq({ read(dir .. "/a.txt"), read(dir .. "/into/a.txt") }, { "new", "old" })
    T.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "unsaved" })
  end)
end)

T.test("the tree follows a change of directory", function()
  in_tree({ ["a.txt"] = "a" }, function()
    local picker = settle()
    local other = vim.uv.fs_realpath(T.project({ ["elsewhere.txt"] = "" }))
    vim.cmd.cd(other)
    wait_for("the tree to follow", function()
      return picker:cwd() == other
    end)
    T.eq(shown(), { "elsewhere.txt" })
  end)
end)

T.test("nvim <dir> opens the tree and plain nvim does not", function()
  local dir = T.project({ ["a.txt"] = "a" })
  local report = "+lua vim.defer_fn(function() "
    .. 'io.stdout:write(#Snacks.picker.get({ source = "explorer" }) .. "|" .. vim.v.errmsg) vim.cmd("qall!") end, 500)'
  T.eq(T.spawn({ report, dir }).stdout, "1|")
  T.eq(T.spawn({ report }, { cwd = dir }).stdout, "0|")
  -- Netrw must not answer first when the directory comes later.
  T.eq(T.spawn({ "+edit " .. dir, report }).stdout, "1|")
end)

T.run()
