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

-- Runs fn and returns the errors it notified about.
local function errors_from(fn)
  local errors, notify = {}, Snacks.notify.error
  Snacks.notify.error = function(msg)
    table.insert(errors, msg)
  end
  local ok, err = xpcall(fn, debug.traceback)
  Snacks.notify.error = notify
  assert(ok, err)
  return errors
end

for _, case in ipairs({ { key = "x", name = "cut" }, { key = "y", name = "copy" } }) do
  T.test(case.name .. " never offers to overwrite a file with itself", function()
    in_tree({ ["real/f.txt"] = "text", ["l/keep"] = "", ["hard/keep"] = "" }, function(dir)
      vim.uv.fs_symlink("../real/f.txt", dir .. "/l/f.txt")
      vim.uv.fs_link(dir .. "/real/f.txt", dir .. "/hard/f.txt")
      for _, from in ipairs({ "/l", "/hard" }) do
        go_to(dir .. from)
        press("l")
        go_to(dir .. from .. "/f.txt")
        press(case.key)
        go_to(dir .. "/real")
        answer("Overwrite")
        press("p")
        T.eq(prompts[1].choices, { "Skip", "Rename" })
        T.eq(vim.uv.fs_lstat(dir .. "/real/f.txt").type, "file")
        T.eq(read(dir .. "/real/f.txt"), "text")
        T.eq(read(dir .. from .. "/f.txt"), "text")
      end
    end)
  end)
end

T.test("a directory copy that fails leaves nothing behind", function()
  in_tree({ ["dir/a.txt"] = "a", ["dir/sub/b.txt"] = "b", ["into/keep.txt"] = "keep", ["top.txt"] = "" }, function(dir)
    vim.fn.system({ "mkfifo", dir .. "/dir/sub/pipe" })
    T.eq(vim.v.shell_error, 0)
    go_to(dir .. "/dir")
    press("y")
    go_to(dir .. "/into")
    local errors = errors_from(function()
      press("p")
    end)
    T.eq(vim.fn.readdir(dir .. "/into"), { "keep.txt" })
    T.eq(#errors, 1)
    assert(errors[1]:find("pipe", 1, true), errors[1])
    T.eq(read(dir .. "/dir/a.txt"), "a")

    -- Nor the directories made for a new name. Pasting beside a file pastes
    -- into its directory, which is where dir already is.
    go_to(dir .. "/dir")
    press("y")
    go_to(dir .. "/top.txt")
    answer(dir .. "/new/deep/dir")
    errors_from(function()
      press("p")
    end)
    T.eq(prompts[1].kind, "input")
    T.eq(exists(dir .. "/new"), false)
  end)
end)

T.test("a failed copy keeps files that others put there", function()
  in_tree({ ["dir/a.txt"] = "a", ["into/keep.txt"] = "keep" }, function(dir)
    local copyfile = vim.uv.fs_copyfile
    vim.uv.fs_copyfile = function(_, dest)
      vim.fn.writefile({ "theirs" }, vim.fs.dirname(dest) .. "/theirs.txt")
      return nil, "disk full"
    end
    go_to(dir .. "/dir")
    press("y")
    go_to(dir .. "/into")
    local errors = errors_from(function()
      press("p")
    end)
    vim.uv.fs_copyfile = copyfile
    T.eq(read(dir .. "/into/dir/theirs.txt"), "theirs\n")
    -- The directory could not go, so it has to be mentioned.
    assert(errors[1]:find("disk full", 1, true) and errors[1]:find("into/dir", 1, true), errors[1])
  end)
end)

T.test("a bare new name lands in the paste directory", function()
  in_tree({ ["a.txt"] = "new", ["q/a.txt"] = "old" }, function(dir)
    go_to(dir .. "/a.txt")
    press("x")
    go_to(dir .. "/q")
    answer("Rename", "b")
    press("p")
    T.eq(read(dir .. "/q/b"), "new")
    T.eq(read(dir .. "/q/a.txt"), "old")
    T.eq(exists(dir .. "/b"), false)
  end)
end)

T.test("a paste that partly fails still pastes the rest", function()
  in_tree({ ["a.txt"] = "a", ["b.txt"] = "b", ["c.txt"] = "c", ["into/x"] = "" }, function(dir)
    for _, name in ipairs({ "a.txt", "b.txt", "c.txt" }) do
      go_to(dir .. "/" .. name)
      press("x")
    end
    vim.uv.fs_unlink(dir .. "/b.txt")
    go_to(dir .. "/into")
    local errors = errors_from(function()
      press("p")
    end)
    T.eq(#errors, 1)
    assert(errors[1]:find("b.txt", 1, true), errors[1])
    T.eq(vim.fn.readdir(dir .. "/into"), { "a.txt", "c.txt", "x" })
    T.eq(shown(), { "into", "into/a.txt", "into/c.txt", "into/x" })
  end)
end)

T.test("Tab selects several files for x and p", function()
  in_tree({ ["a.txt"] = "a", ["b.txt"] = "b", ["c.txt"] = "c", ["into/x"] = "" }, function(dir)
    go_to(dir .. "/a.txt")
    press("<Tab>")
    press("<Tab>")
    press("x")
    go_to(dir .. "/into")
    press("p")
    T.eq(vim.fn.readdir(dir .. "/into"), { "a.txt", "b.txt", "x" })
    T.eq({ exists(dir .. "/a.txt"), exists(dir .. "/b.txt"), read(dir .. "/c.txt") }, { false, false, "c" })
  end)
end)

T.test("the delete prompt names files with unsaved changes", function()
  in_tree({ ["a.txt"] = "a", ["dir/sub/b.txt"] = "b", ["dir/c.txt"] = "c" }, function(dir)
    for _, path in ipairs({ "/a.txt", "/dir/sub/b.txt" }) do
      local buf = vim.fn.bufadd(dir .. path)
      vim.fn.bufload(buf)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
    end
    vim.fn.bufload(vim.fn.bufadd(dir .. "/dir/c.txt"))
    go_to(dir .. "/a.txt")
    answer("No")
    press("d")
    assert(prompts[1].prompt:find("[Uu]nsaved changes in a.txt"), prompts[1].prompt)
    go_to(dir .. "/dir")
    answer("No")
    local warned
    local warn = Snacks.notify.warn
    Snacks.notify.warn = function(msg)
      warned = msg
    end
    press("d")
    Snacks.notify.warn = warn
    -- The prompt may be cut off, so the full list is shown as well.
    T.eq(warned, "Unsaved changes in:\ndir/sub/b.txt")
    assert(prompts[1].prompt:find("[Uu]nsaved changes in dir/sub/b.txt"), prompts[1].prompt)
    T.eq(prompts[1].prompt:find("c.txt", 1, true), nil)
    T.eq(read(dir .. "/dir/sub/b.txt"), "b")
  end)
end)

-- Starts a language server that answers a rename with edits(params), and
-- returns the rename messages it receives.
local function rename_server(edits)
  local log = {}
  local id = vim.lsp.start({
    name = "renames",
    cmd = function()
      local closing = false
      return {
        request = function(method, params, callback)
          if method == "initialize" then
            local filter = { filters = { { pattern = { glob = "**" } } } }
            callback(nil, {
              capabilities = { workspace = { fileOperations = { willRename = filter, didRename = filter } } },
            })
          elseif method == "workspace/willRenameFiles" then
            table.insert(log, "will")
            callback(nil, edits(params.files[1]))
          else
            callback(nil, nil)
          end
          return true, 1
        end,
        notify = function(method)
          if method == "workspace/didRenameFiles" then
            table.insert(log, "did")
          end
          return true
        end,
        is_closing = function()
          return closing
        end,
        terminate = function()
          closing = true
        end,
      }
    end,
  }, { attach = false })
  wait_for("the server", function()
    return vim.lsp.get_client_by_id(id).initialized
  end)
  return log, function()
    vim.lsp.get_client_by_id(id):stop(true)
  end
end

local function prefix(text)
  local start = { line = 0, character = 0 }
  return { { range = { start = start, ["end"] = start }, newText = text } }
end

T.test("r tells language servers only about renames that happen", function()
  in_tree({ ["a.txt"] = "a", ["user.txt"] = "user", ["locked/b.txt"] = "b" }, function(dir)
    local user = vim.uri_from_fname(dir .. "/user.txt")
    local log, stop = rename_server(function(file)
      return {
        changes = { [user] = prefix("edited ") },
        documentChanges = {
          { textDocument = { uri = user, version = vim.NIL }, edits = prefix("edited ") },
          { textDocument = { uri = file.oldUri, version = vim.NIL }, edits = prefix("moved ") },
        },
      }
    end)
    local function text(path)
      local buf = vim.fn.bufnr("^" .. path .. "$")
      return buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or nil
    end
    local ok, err = xpcall(function()
      -- Refused: the new name has unsaved text.
      local taken = vim.fn.bufadd(dir .. "/taken.txt")
      vim.fn.bufload(taken)
      vim.api.nvim_buf_set_lines(taken, 0, -1, false, { "unsaved" })
      go_to(dir .. "/a.txt")
      answer("taken.txt")
      T.eq(#errors_from(function()
        press("r")
      end), 1)
      T.eq({ read(dir .. "/a.txt"), text(dir .. "/user.txt"), log }, { "a", nil, {} })

      -- Failed: a file cannot leave a read-only directory.
      go_to(dir .. "/locked")
      press("l")
      vim.uv.fs_chmod(dir .. "/locked", tonumber("555", 8))
      go_to(dir .. "/locked/b.txt")
      answer("../b.txt")
      local errors = errors_from(function()
        press("r")
      end)
      vim.uv.fs_chmod(dir .. "/locked", tonumber("755", 8))
      T.eq(#errors, 1)
      T.eq({ read(dir .. "/locked/b.txt"), text(dir .. "/user.txt") }, { "b", nil })
      T.eq(vim.tbl_contains(log, "did"), false)

      -- Done: the edits for the renamed file follow it.
      for i in ipairs(log) do
        log[i] = nil
      end
      go_to(dir .. "/a.txt")
      answer("z.txt")
      press("r")
      T.eq(log, { "will", "did" })
      T.eq(read(dir .. "/z.txt"), "a")
      T.eq({ text(dir .. "/user.txt"), text(dir .. "/z.txt") }, { "edited user", "moved a" })
      T.eq(text(dir .. "/a.txt"), nil)
    end, debug.traceback)
    stop()
    assert(ok, err)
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
