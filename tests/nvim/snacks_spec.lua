local T = require("helpers")

-- Headless nvim has no UI, so start what snacks sets up once one attaches.
local function attach_ui()
  vim.api.nvim_exec_autocmds("UIEnter", {})
end

-- Runs the action of a normal-mode mapping.
local function press(lhs)
  local map = vim.fn.maparg(lhs, "n", false, true)
  assert(map.callback, lhs .. " is not mapped to a function")
  map.callback()
end

local function wait_for(what, fn)
  assert(T.wait(5000, fn), "timed out waiting for " .. what)
end

local function current_picker(source)
  wait_for(source, function()
    return Snacks.picker.get({ source = source })[1]
  end)
  local picker = Snacks.picker.get({ source = source })[1]
  wait_for(source .. " to finish", function()
    return not picker:is_active()
  end)
  return picker
end

-- The sorted, unique files a picker found, relative to the current directory.
local function files_in(picker)
  local seen = {}
  for _, item in ipairs(picker.finder.items) do
    local path = Snacks.picker.util.path(item)
    seen[vim.fs.relpath(vim.fn.getcwd(), path) or path] = true
  end
  local found = vim.tbl_keys(seen)
  table.sort(found)
  return found
end

local function found_by(source, opts)
  Snacks.picker.pick(source, opts)
  local picker = current_picker(source)
  local found = files_in(picker)
  picker:close()
  return found
end

local function in_project(files, fn)
  local before = vim.fn.getcwd()
  local dir = vim.uv.fs_realpath(T.project(files))
  vim.cmd.cd(dir)
  local ok, err = xpcall(fn, debug.traceback, dir)
  for _, picker in ipairs(Snacks.picker.get()) do
    picker:close()
  end
  vim.cmd("silent! %bwipeout!")
  vim.cmd.cd(before)
  assert(ok, err)
end

T.test("the replaced plugins are gone", function()
  local loaded = {}
  for _, name in ipairs({
    "telescope",
    "nvim-tree",
    "notify",
    "ibl",
    "neoscroll",
  }) do
    if pcall(require, name) then
      table.insert(loaded, name)
    end
  end
  T.eq(loaded, {})
  T.eq(vim.fn.exists(":LazyGit"), 0)
  -- mini.nvim ships every module, so these are only left unused.
  T.eq(_G.MiniStarter, nil)
  T.eq(_G.MiniIndentscope, nil)
end)

T.test("the wanted modules are on, and nothing opens by itself", function()
  attach_ui()
  local off = {}
  for _, name in ipairs({
    "picker",
    "explorer",
    "notifier",
    "indent",
    "scroll",
    "lazygit",
    "bufdelete",
    "statuscolumn",
    "bigfile",
    "quickfile",
    "words",
    "input",
  }) do
    if not Snacks.config[name].enabled then
      table.insert(off, name)
    end
  end
  T.eq(off, {})
  -- The start screen is the one thing that opens by itself (dashboard_spec).
  T.eq(Snacks.config.dashboard.enabled, true)
  T.eq(Snacks.config.scroll.animate.duration.total, 150)
  T.eq(#Snacks.picker.get(), 0)
  T.eq(#vim.api.nvim_list_wins(), 1)
end)

T.test("scroll animation is left to Neovide", function()
  local r = T.spawn({
    "--cmd",
    "let g:neovide = v:true",
    "+lua io.stdout:write(tostring(Snacks.config.scroll.enabled))",
    "+qall!",
  })
  T.eq(r.stdout, "false")
end)

T.test("the tools snacks runs come from Nix", function()
  local missing = {}
  for _, tool in ipairs({ "fd", "rg", "git", "lazygit" }) do
    if not vim.startswith(vim.fn.exepath(tool), "/nix/store/") then
      table.insert(missing, tool)
    end
  end
  T.eq(missing, {})
end)

T.test("each picker key opens its source with its options", function()
  local everything = { hidden = true, ignored = true }
  local visible = { hidden = false, ignored = false }
  local expected = {
    ["<leader>sP"] = { "pickers" },
    ["<leader>ss"] = { "files", visible },
    ["<leader>s:"] = { "command_history" },
    ["<leader>s,"] = { "buffers" },
    ["<leader>sh"] = { "help" },
    ["<leader>sk"] = { "keymaps" },
    ["<leader>su"] = { "undo" },
    ["<leader>st"] = { "todo_comments" },
    ["<leader>sT"] = { "todo_comments", { keywords = { "TODO", "FIX", "FIXME" } } },
    ["<leader>ff"] = { "files", visible },
    ["<leader>fF"] = { "files", everything },
    ["<leader>fw"] = { "grep", { live = true } },
    ["<leader>fW"] = { "grep", everything },
    ["<leader>fr"] = { "recent" },
    ["<leader>fp"] = { "projects", { dev = { "~/Code", "~/uxtream" }, patterns = { ".git" } } },
    ["<leader>gL"] = { "git_log" },
    ["<leader>gb"] = { "git_branches", { all = true } },
    ["<leader>gs"] = { "git_status" },
    ["<leader>gS"] = { "git_stash" },
    ["<leader>fR"] = { "lsp_references" },
    ["<leader>ld"] = { "lsp_definitions" },
    ["<leader>lD"] = { "lsp_type_definitions" },
    ["<leader>li"] = { "lsp_implementations" },
    ["<leader>ls"] = { "lsp_symbols" },
    ["<leader>lS"] = { "lsp_workspace_symbols" },
    ["<leader>sm"] = { "marks" },
    ["<leader>sj"] = { "jumps" },
    ["<leader>sr"] = { "registers" },
    ["<leader>sc"] = { "colorschemes" },
    ["<leader>ut"] = { "colorschemes" },
    ["<leader>un"] = { "notifications" },
    ["<leader>sw"] = { "grep_word", { live = false } },
    ["<leader>e"] = { "explorer", visible },
  }
  local pick = Snacks.picker.pick
  for lhs, want in pairs(expected) do
    local opened
    Snacks.picker.pick = function(source, opts)
      opened = Snacks.picker.config.get(vim.tbl_extend("force", opts or {}, { source = source }))
    end
    local ok, err = pcall(press, lhs)
    Snacks.picker.pick = pick
    assert(ok, err)
    local got = { opened.source }
    for option in pairs(want[2] or {}) do
      got[2] = got[2] or {}
      got[2][option] = opened[option]
    end
    if not vim.deep_equal(got, want) then
      error(("%s: expected %s, got %s"):format(lhs, vim.inspect(want), vim.inspect(got)))
    end
    assert(rawget(Snacks.picker.sources, want[1]), want[1] .. " is not a source")
  end
end)

T.test("exclusions are anchored in the files and grep pickers", function()
  in_project({
    ["data/a.txt"] = "needle",
    ["output/o.txt"] = "needle",
    ["src/data/b.txt"] = "needle",
    ["__pycache__/c.txt"] = "needle",
    [".mypy_cache/d.txt"] = "needle",
    ["x.ipynb"] = "needle",
  }, function()
    press("<leader>ff")
    local picker = current_picker("files")
    T.eq(files_in(picker), { "src/data/b.txt" })
    picker:close()

    for _, cmd in ipairs({ "fd", "rg" }) do
      for _, all in ipairs({ false, true }) do
        T.eq(found_by("files", { cmd = cmd, hidden = all, ignored = all }), { "src/data/b.txt" })
      end
    end
    for _, all in ipairs({ false, true }) do
      T.eq(found_by("grep", { search = "needle", hidden = all, ignored = all }), { "src/data/b.txt" })
    end
  end)
end)

T.test("fF and fW reach hidden and ignored files", function()
  in_project({
    [".gitignore"] = "skipped.txt\n",
    [".hidden.txt"] = "needle",
    ["skipped.txt"] = "needle",
    ["plain.txt"] = "needle",
  }, function()
    press("<leader>ff")
    local picker = current_picker("files")
    T.eq(files_in(picker), { "plain.txt" })
    picker:close()

    press("<leader>fF")
    picker = current_picker("files")
    T.eq(files_in(picker), { ".gitignore", ".hidden.txt", "plain.txt", "skipped.txt" })
    picker:close()

    T.eq(found_by("grep", { search = "needle" }), { "plain.txt" })
    press("<leader>fW")
    picker = current_picker("grep")
    picker.input:set(nil, "needle")
    picker:find()
    wait_for("grep results", function()
      return #files_in(picker) == 3
    end)
    T.eq(files_in(picker), { ".hidden.txt", "plain.txt", "skipped.txt" })
  end)
end)

T.test("sT finds only TODO, FIX and FIXME", function()
  in_project({
    ["a.lua"] = "-- TODO: one\n",
    ["b.lua"] = "-- FIXME: two\n",
    ["c.lua"] = "-- FIX: three\n",
    ["d.lua"] = "-- HACK: four\n",
  }, function()
    press("<leader>sT")
    local picker = current_picker("todo_comments")
    T.eq(files_in(picker), { "a.lua", "b.lua", "c.lua" })
    picker:close()

    press("<leader>st")
    picker = current_picker("todo_comments")
    T.eq(files_in(picker), { "a.lua", "b.lua", "c.lua", "d.lua" })
  end)
end)

T.test("closing a buffer keeps the splits", function()
  in_project({ ["a.txt"] = "a", ["b.txt"] = "b" }, function()
    vim.cmd.edit("b.txt")
    vim.cmd.edit("a.txt")
    vim.cmd.vsplit()
    T.eq(#vim.api.nvim_list_wins(), 2)
    press("<leader>c")
    T.eq(#vim.api.nvim_list_wins(), 2)
    T.eq(vim.fn.buflisted("a.txt"), 0)
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      T.eq(vim.fs.basename(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))), "b.txt")
    end
    vim.cmd.only()
  end)
end)

T.test("choosing a project moves later searches there", function()
  local home = vim.env.HOME
  local project = home .. "/Code/some project"
  vim.fn.mkdir(project .. "/.git", "p")
  vim.fn.mkdir(home .. "/Code/not-a-project", "p")
  vim.fn.mkdir(home .. "/.nixos/.git", "p")
  vim.fn.writefile({ "x" }, project .. "/inside.txt")

  local before = vim.fn.getcwd()
  press("<leader>fp")
  local picker = current_picker("projects")
  local dirs = vim.tbl_map(Snacks.picker.util.path, picker.finder.items)
  table.sort(dirs)
  T.eq(dirs, { home .. "/.nixos", project })
  for i, item in ipairs(picker:items()) do
    if item.file == project then
      picker.list:view(i)
    end
  end
  picker:action("confirm")

  local files = current_picker("files")
  T.eq(vim.fn.getcwd(), project)
  T.eq(files_in(files), { "inside.txt" })
  files:close()
  press("<leader>ff")
  files = current_picker("files")
  T.eq(files_in(files), { "inside.txt" })
  files:close()
  vim.cmd.cd(before)
end)

T.test("notifications go to snacks and can be listed", function()
  vim.notify("hello from the spec", vim.log.levels.WARN)
  wait_for("the notification", function()
    return vim.iter(Snacks.notifier.get_history()):any(function(n)
      return n.msg:find("hello from the spec", 1, true)
    end)
  end)
  Snacks.notifier.hide()
end)

T.test("cancelling the colorscheme picker changes nothing", function()
  local function look()
    local out = { vim.g.colors_name or "none" }
    for _, name in ipairs({ "Normal", "FloatBorder", "FloatTitle", "CursorLineNr", "SnacksPickerBorder" }) do
      table.insert(out, vim.api.nvim_get_hl(0, { name = name }))
    end
    return out
  end
  local before = look()
  T.eq(before[1], "stylix")
  press("<leader>ut")
  local picker = current_picker("colorschemes")
  vim.wait(200)
  picker.list:move(1)
  vim.wait(200)
  -- The preview shows the highlighted scheme; cancelling takes it back.
  assert(vim.g.colors_name ~= "stylix", "the preview did not change the scheme")
  picker:action("cancel")
  vim.wait(200)
  T.eq(look(), before)
end)

T.test("sw finds the word inside longer ones", function()
  in_project({ ["a.txt"] = "foo\n", ["b.txt"] = "xfoobar\n", ["c.txt"] = "other\n" }, function()
    vim.cmd.edit("a.txt")
    press("<leader>sw")
    T.eq(files_in(current_picker("grep_word")), { "a.txt", "b.txt" })
  end)
end)

T.test("s: runs the chosen command on Enter", function()
  vim.g.ran = 0
  vim.fn.histadd("cmd", "let g:ran += 1")
  press("<leader>s:")
  local picker = current_picker("command_history")
  T.eq(picker:current().text, "let g:ran += 1")
  picker:action("confirm")
  vim.wait(300)
  T.eq(vim.g.ran, 1)
  T.eq(vim.fn.mode(), "n")
end)

T.test("su yanks the added lines on Enter and restores on C-r", function()
  vim.fn.mkdir(vim.fn.stdpath("cache"), "p")
  local clipboard = vim.o.clipboard
  -- Use the unnamed register; v:register only follows after a command.
  vim.o.clipboard = ""
  vim.cmd.enew()
  vim.cmd("normal! 0")
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].undolevels = vim.bo[buf].undolevels
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one" })
  vim.bo[buf].undolevels = vim.bo[buf].undolevels
  vim.api.nvim_buf_set_lines(buf, 1, 1, false, { "two", "three" })
  local function open_on(seq)
    press("<leader>su")
    local picker = current_picker("undo")
    for i, item in ipairs(picker:items()) do
      if item.seq == seq then
        picker.list:view(i)
      end
    end
    T.eq(picker:current().seq, seq)
    return picker
  end
  local function type_in(picker, keys)
    picker.input.win:focus()
    vim.cmd.stopinsert()
    vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
    wait_for("the picker to close", function()
      return picker.closed
    end)
    vim.wait(100)
  end

  type_in(open_on(2), "<CR>")
  T.eq(vim.fn.getreg('"'), "two\nthree\n")
  T.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "one", "two", "three" })
  type_in(open_on(1), "<C-r>")
  T.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "one" })
  vim.o.clipboard = clipboard
  vim.cmd("bwipeout!")
end)

T.test("gg runs lazygit, which opens files in this nvim", function()
  in_project({ ["a.txt"] = "a" }, function()
    vim.fn.mkdir(vim.fn.stdpath("cache"), "p")
    local opened
    local terminal = Snacks.terminal
    Snacks.terminal = function(cmd)
      opened = cmd
    end
    local ok, err = pcall(press, "<leader>gg")
    Snacks.terminal = terminal
    assert(ok, err)
    T.eq(opened[1], "lazygit")
    local config = table.concat(vim.fn.readfile(vim.fn.stdpath("cache") .. "/lazygit-theme.yml"), "\n")
    assert(config:find("nvim-remote", 1, true), config)
  end)
end)

T.test("scope keys select whole lines by indentation", function()
  vim.cmd.enew()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "if x then", "  one()", "  two()", "end" })
  local function at_line_2(keys)
    vim.api.nvim_win_set_cursor(0, { 2, 2 })
    vim.fn.setreg("z", "")
    vim.api.nvim_feedkeys(keys, "mx", false)
    vim.wait(50)
  end
  at_line_2('"zyii')
  T.eq(vim.fn.getreg("z"), "  one()\n  two()\n")
  at_line_2('"zyai')
  T.eq(vim.fn.getreg("z"), "if x then\n  one()\n  two()\nend\n")
  at_line_2("[i")
  T.eq(vim.fn.line("."), 1)
  at_line_2("]i")
  T.eq(vim.fn.line("."), 4)
  vim.cmd("bwipeout!")
end)

T.run()
