local T = require("helpers")
local run = require("macs.run")
local tools = require("macs.tools")

-- A buffer for path with its filetype set, as `:edit` would; FileType is not
-- fired so no server starts.
local function open(path)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, path)
  vim.api.nvim_buf_call(buf, function()
    vim.cmd("noautocmd setlocal filetype=" .. vim.filetype.match({ filename = path }))
  end)
  return buf
end

-- Project with name and extra files; returns the buffer for name and the dir.
local function project(name, extra)
  local dir = T.project(vim.tbl_extend("force", { [name] = "" }, extra or {}))
  return open(dir .. "/" .. name), dir
end

local function case(name, extra, cmd, cwd_rel)
  local buf, dir = project(name, extra)
  local got = run.command(buf)
  T.eq({ name, got and got.cmd }, { name, cmd })
  if cwd_rel then
    T.eq({ name, got.cwd }, { name, dir .. cwd_rel })
  end
end

T.test("rust runs cargo from the Cargo.toml directory", function()
  case("src/main.rs", { ["Cargo.toml"] = "" }, { "cargo", "run" }, "")
end)

T.test("go runs the package in the file's directory", function()
  case("cmd/a.go", { ["go.mod"] = "" }, { "go", "run", "." }, "/cmd")
end)

T.test("zig builds with build.zig and runs the file without", function()
  case("src/a.zig", { ["build.zig"] = "" }, { "zig", "build", "run" }, "")
  local buf, dir = project("a.zig")
  T.eq(run.command(buf), { cmd = { "zig", "run", dir .. "/a.zig" }, cwd = dir })
end)

T.test("a dev script runs through the lockfile's package manager", function()
  local pkg = '{"scripts":{"dev":"vite"}}'
  case("src/a.ts", { ["package.json"] = pkg, ["bun.lock"] = "" }, { "bun", "run", "dev" }, "")
  case("a.js", { ["package.json"] = pkg, ["bun.lockb"] = "" }, { "bun", "run", "dev" }, "")
  case("a.svelte", { ["package.json"] = pkg, ["pnpm-lock.yaml"] = "" }, { "pnpm", "run", "dev" }, "")
  case("a.ts", { ["package.json"] = pkg, ["package-lock.json"] = "" }, { "npm", "run", "dev" }, "")
  case("a.tsx", { ["package.json"] = pkg }, { "npm", "run", "dev" }, "")
end)

T.test("js and ts without a dev script run with bun", function()
  for _, name in ipairs({ "a.js", "a.ts" }) do
    local buf, dir = project(name, { ["package.json"] = '{"scripts":{"build":"x"}}' })
    T.eq(run.command(buf), { cmd = { "bun", dir .. "/" .. name }, cwd = dir })
  end
  local buf, dir = project("b.ts")
  T.eq(run.command(buf).cmd, { "bun", dir .. "/b.ts" })
end)

T.test("svelte without a dev script has nothing to run", function()
  local buf = project("a.svelte")
  local cmd, message = run.command(buf)
  T.eq({ cmd, message }, { nil, "Nothing to run for svelte" })
end)

T.test("scripts run with their interpreter", function()
  local interpreters = {
    ["a.py"] = "python3", ["a.sh"] = "bash", ["a.nu"] = "nu", ["A.java"] = "java",
  }
  for name, bin in pairs(interpreters) do
    local buf, dir = project(name)
    T.eq(run.command(buf), { cmd = { bin, dir .. "/" .. name }, cwd = dir })
  end
  local buf, dir = project("a.lua")
  T.eq(run.command(buf).cmd, { "nvim", "-l", dir .. "/a.lua" })
end)

T.test("c and c++ run make where there is a Makefile", function()
  case("a.c", { ["Makefile"] = "" }, { "make" }, "")
  case("sub/a.cpp", { ["Makefile"] = "" }, { "make" }, "")
  local cmd, message = run.command((project("a.c")))
  T.eq({ cmd, message }, { nil, "Nothing to run for c" })
end)

T.test("latex runs latexmk", function()
  local buf, dir = project("a.tex")
  T.eq(run.command(buf).cmd, { "latexmk", "-pdf", dir .. "/a.tex" })
end)

T.test("anything else has nothing to run", function()
  local cmd, message = run.command((project("a.md")))
  T.eq({ cmd, message }, { nil, "Nothing to run for markdown" })
  local rust = run.command((project("a.rs")))
  T.eq(rust, nil)
end)

T.test("a missing server is reported as missing", function()
  local buf = open(vim.fn.tempname() .. ".nix")
  local before = tools.report(buf)
  assert(vim.tbl_contains(before.active, "nixd"), "nixd should be active: " .. vim.inspect(before))
  local path = vim.env.PATH
  local empty = vim.fn.tempname()
  vim.fn.mkdir(empty, "p")
  vim.env.PATH = empty
  local ok, err = pcall(function()
    local after = tools.report(buf)
    T.eq(vim.tbl_contains(after.missing, "nixd"), true)
    T.eq(vim.tbl_contains(after.active, "nixd"), false)
    -- Tools count too.
    T.eq(vim.tbl_contains(after.missing, "alejandra"), true)
  end)
  vim.env.PATH = path
  assert(ok, err)
end)

T.test("report takes each server's executable from its configuration", function()
  -- ts_ls is a server name; its executable is typescript-language-server.
  local buf = open(vim.fn.tempname() .. ".ts")
  local report = tools.report(buf)
  T.eq(vim.tbl_contains(report.active, "ts_ls"), true)
  local rs = tools.report(open(vim.fn.tempname() .. ".rs"))
  T.eq(vim.tbl_contains(rs.active, "rust-analyzer"), true)
end)

T.test("biome is listed wherever it attaches and formats", function()
  for _, name in ipairs({ "a.json", "a.jsonc", "a.css", "a.ts", "a.svelte" }) do
    local report = tools.report(open(vim.fn.tempname() .. "/" .. name))
    T.eq({ name, vim.tbl_contains(report.active, "biome") }, { name, true })
  end
  -- biome has no scss or less support.
  local scss = tools.report(open(vim.fn.tempname() .. "/a.scss"))
  T.eq(vim.tbl_contains(scss.active, "biome"), false)
end)

T.test("a filetype with no entry has an empty report", function()
  T.eq(tools.report(open(vim.fn.tempname() .. ".txt")), { active = {}, missing = {} })
end)

T.test("<leader>r saves, runs in a bottom terminal and leaves it open", function()
  local dir = T.project({ ["a.sh"] = "echo before\n" })
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a.sh"))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "echo ran-from-macs; exit 3" })
  vim.api.nvim_feedkeys(vim.keycode("<leader>r"), "x", false)
  local term
  assert(T.wait(10000, function()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.bo[b].buftype == "terminal" then
        term = b
      end
    end
    return term and table.concat(vim.api.nvim_buf_get_lines(term, 0, -1, false), "\n"):find("ran-from-macs", 1, true)
  end), "the command's output did not show up")
  T.eq(vim.fn.readfile(dir .. "/a.sh"), { "echo ran-from-macs; exit 3" })
  -- Wait for the process to exit, then the window must still be there.
  assert(T.wait(5000, function()
    return vim.fn.jobwait({ vim.bo[term].channel }, 0)[1] ~= -1
  end), "the command did not exit")
  vim.wait(300)
  local wins = vim.fn.win_findbuf(term)
  T.eq(#wins, 1)
  T.eq(vim.fn.winlayout()[1], "col")
  assert(vim.api.nvim_win_get_position(wins[1])[1] > 0, "the terminal is not below the editor")
end)

T.test("<leader>r with nothing to run says so", function()
  local dir = T.project({ ["a.md"] = "x\n" })
  vim.cmd("only")
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a.md"))
  local seen
  local notify = vim.notify
  vim.notify = function(msg)
    seen = msg
  end
  local ok, err = pcall(vim.api.nvim_feedkeys, vim.keycode("<leader>r"), "x", false)
  vim.notify = notify
  assert(ok, err)
  T.eq(seen, "Nothing to run for markdown")
end)

T.test("a workspace package finds the lockfile at the git root", function()
  local pkg = '{"scripts":{"dev":"vite"}}'
  case("packages/web/src/a.ts", { ["packages/web/package.json"] = pkg, ["pnpm-lock.yaml"] = "" },
    { "pnpm", "run", "dev" }, "/packages/web")
  case("packages/web/a.ts", { ["packages/web/package.json"] = "{}", ["package.json"] = pkg, ["bun.lock"] = "" },
    { "bun", "run", "dev" }, "")
end)

T.test("a nested package.json without dev defers to one above that has it", function()
  case("pkg/a.js", { ["pkg/package.json"] = '{"name":"x"}', ["package.json"] = '{"scripts":{"dev":"x"}}' },
    { "npm", "run", "dev" }, "")
end)

T.test("nothing above the git root counts", function()
  local outer = vim.fn.tempname()
  vim.fn.mkdir(outer .. "/repo", "p")
  local f = assert(io.open(outer .. "/package.json", "w"))
  f:write('{"scripts":{"dev":"x"}}')
  f:close()
  f = assert(io.open(outer .. "/bun.lock", "w"))
  f:close()
  vim.system({ "git", "init", "-q" }, { cwd = outer .. "/repo" }):wait()
  f = assert(io.open(outer .. "/repo/a.ts", "w"))
  f:close()
  T.eq(run.command(open(outer .. "/repo/a.ts")).cmd, { "bun", outer .. "/repo/a.ts" })
end)

T.test("a buffer with no file name asks for one", function()
  local buf = vim.api.nvim_create_buf(true, false)
  vim.bo[buf].filetype = "python"
  local cmd, message = run.command(buf)
  T.eq({ cmd, message }, { nil, "Give the buffer a file name to run it" })
end)

T.test("<leader>r names a missing program and opens no window", function()
  local dir = T.project({ ["a.tex"] = "x\n" })
  vim.cmd("only")
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a.tex"))
  local wins = #vim.api.nvim_list_wins()
  local seen
  local notify = vim.notify
  vim.notify = function(msg)
    seen = msg
  end
  local path = vim.env.PATH
  vim.env.PATH = vim.fn.tempname()
  local ok, err = pcall(vim.api.nvim_feedkeys, vim.keycode("<leader>r"), "x", false)
  vim.env.PATH = path
  vim.notify = notify
  assert(ok, err)
  T.eq(seen, "latexmk not found")
  T.eq(#vim.api.nvim_list_wins(), wins)
end)

T.test("nvim quits after <leader>r ran a command that has finished", function()
  local dir = T.project({ ["a.sh"] = "echo hi\n" })
  local child = vim.system({
    T.nvim_bin(), "--headless", "+edit " .. dir .. "/a.sh",
    "+lua require('macs.run').run()",
    "+lua vim.defer_fn(function() vim.cmd('qall!') end, 1500)",
  }, { text = true })
  local result = child:wait(10000)
  T.eq(result.code, 0)
end)

-- The run terminal dismissed the way a user would, with its `q` (snacks'
-- hide) or :close, once the command has exited; then nvim must still quit.
T.test("nvim quits after the finished run terminal is hidden", function()
  local dir = T.project({ ["a.sh"] = "echo hi\n" })
  for _, hide in ipairs({ "vim.api.nvim_feedkeys('q', 'x', false)", "vim.cmd('close')" }) do
    local marker = vim.fn.tempname()
    local child = vim.system({
      T.nvim_bin(), "--headless", "+edit " .. dir .. "/a.sh",
      "+lua require('macs.run').run()",
      "+lua vim.defer_fn(function()"
        .. " local term = vim.api.nvim_get_current_buf()"
        .. " assert(vim.bo[term].buftype == 'terminal')"
        .. " assert(vim.fn.jobwait({ vim.bo[term].channel }, 3000)[1] ~= -1)"
        .. " vim.cmd.stopinsert() " .. hide
        .. " vim.fn.writefile({ #vim.fn.win_findbuf(term) .. '' }, " .. ("%q"):format(marker) .. ")"
        .. " vim.cmd('qall!') end, 500)",
    }, { text = true })
    local result = child:wait(10000)
    T.eq({ hide, result.code }, { hide, 0 })
    -- The terminal's window really was gone before quitting.
    T.eq({ hide, vim.fn.readfile(marker) }, { hide, { "0" } })
  end
end)

T.test("the new keys are mapped", function()
  for _, lhs in ipairs({ "<leader>r", "<leader>lI", "<leader>ln", "<leader>la", "<leader>lx" }) do
    T.eq({ lhs, T.has_map("n", lhs) }, { lhs, true })
  end
end)

-- lsp_spec checks that the cursor line shows its diagnostic.
T.test("diagnostics stay off the line end", function()
  T.eq(vim.diagnostic.config().virtual_text, false)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.diagnostic.set(vim.api.nvim_create_namespace("run_spec"), buf, {
    { lnum = 0, col = 0, message = "x", severity = vim.diagnostic.severity.ERROR },
  })
  T.eq(vim.diagnostic.config().virtual_text, false)
end)

T.test("IncRename is the real command, with a live preview, from the start", function()
  local command = vim.api.nvim_get_commands({}).IncRename
  T.eq(command ~= nil and command.preview ~= nil and command.preview ~= false, true)
end)

T.run()
