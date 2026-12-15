local T = require("helpers")
local format = require("macs.format")

local spec_dir = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))

local function write(path, content)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

local function read(path)
  local f = assert(io.open(path, "r"))
  local text = f:read("*a")
  f:close()
  return text
end

-- A buffer for path with its filetype set, as `:edit` would. FileType is not
-- fired, so no language server starts in this nvim: these tests only ask what
-- the formatting module decides.
local function open(path)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, path)
  vim.api.nvim_buf_call(buf, function()
    vim.cmd("noautocmd setlocal filetype=" .. vim.filetype.match({ filename = path }))
  end)
  return buf
end

-- A git project with a file of the given name; extra maps paths to contents.
local function project_file(name, extra)
  local files = vim.tbl_extend("force", { [name] = "" }, extra or {})
  local dir = T.project(files)
  return dir .. "/" .. name
end

local save_by_default = { "a.rs", "a.go", "a.zig", "a.nix" }
local left_alone = {
  "a.ts", "a.svelte", "a.py", "a.lua", "a.sh", "a.md", "a.yaml", "a.c", "A.java",
}

T.test("rust, go, zig and nix format on save with no markers", function()
  for _, name in ipairs(save_by_default) do
    T.eq({ name, format.on_save(open(project_file(name))) }, { name, true })
  end
end)

T.test("other languages are left alone on save with no markers", function()
  for _, name in ipairs(left_alone) do
    T.eq({ name, format.on_save(open(project_file(name))) }, { name, false })
  end
end)

-- file, marker files (path -> content), the choice they make.
local marked = {
  { "a.ts", { [".prettierrc"] = "{}" }, "prettier" },
  { "a.svelte", { [".prettierrc.json"] = "{}" }, "prettier" },
  { "a.svelte", { ["biome.json"] = "{}" }, "biome" },
  { "a.md", { ["prettier.config.js"] = "module.exports = {}" }, "prettier" },
  { "a.yaml", { ["package.json"] = '{"name":"x","prettier":{"semi":false}}' }, "prettier" },
  { "a.ts", { ["biome.json"] = "{}" }, "biome" },
  { "a.ts", { ["biome.jsonc"] = "{}" }, "biome" },
  { "a.py", { ["ruff.toml"] = "" }, "ruff" },
  { "a.py", { [".ruff.toml"] = "" }, "ruff" },
  { "a.py", { ["pyproject.toml"] = "[tool.ruff]\nline-length = 100\n" }, "ruff" },
  { "a.lua", { ["stylua.toml"] = "" }, "stylua" },
  { "a.lua", { [".stylua.toml"] = "" }, "stylua" },
  { "a.toml", { ["taplo.toml"] = "" }, "taplo" },
  { "a.toml", { [".taplo.toml"] = "" }, "taplo" },
  { "a.sql", { [".sqlfluff"] = "" }, "sqlfluff" },
  { "a.c", { [".clang-format"] = "" }, "clang-format" },
  { "a.nix", { ["treefmt.toml"] = "" }, "treefmt" },
}

T.test("a project's own formatter makes saving format", function()
  for _, case in ipairs(marked) do
    local path = project_file(case[1], case[2])
    local buf = open(path)
    local label = case[1] .. " with " .. next(case[2])
    T.eq({ label, format.project_choice(buf) }, { label, case[3] })
    T.eq({ label, format.on_save(buf) }, { label, true })
  end
end)

T.test("a project's choice replaces the default formatters", function()
  local buf = open(project_file("a.ts", { ["biome.json"] = "{}" }))
  T.eq(format.formatters(buf), { "biome" })
  buf = open(project_file("b.ts"))
  T.eq(format.formatters(buf), { "prettier" })
  T.eq(format.project_choice(buf), nil)
end)

T.test("svelte stays with its server under a prettier or biome project", function()
  for _, marker in ipairs({ { [".prettierrc"] = "{}" }, { ["biome.json"] = "{}" } }) do
    local buf = open(project_file("a.svelte", marker))
    local label = next(marker)
    T.eq({ label, format.on_save(buf) }, { label, true })
    T.eq({ label, format.formatters(buf) }, { label, {} })
  end
  -- Without a marker svelte also goes to its server.
  T.eq(format.formatters(open(project_file("b.svelte"))), {})
end)

T.test("biome wins over prettier where it formats, prettier keeps the rest", function()
  local files = { [".prettierrc"] = "{}", ["biome.json"] = "{}" }
  for _, name in ipairs({ "a.js", "a.jsx", "a.ts", "a.tsx", "a.json", "a.jsonc", "a.css" }) do
    local buf = open(project_file(name, files))
    T.eq({ name, format.project_choice(buf), format.formatters(buf) }, { name, "biome", { "biome" } })
  end
  for _, name in ipairs({ "a.md", "a.yaml", "a.html", "a.scss" }) do
    local buf = open(project_file(name, files))
    T.eq({ name, format.project_choice(buf), format.formatters(buf) }, { name, "prettier", { "prettier" } })
  end
end)

T.test("biome alone does not choose a formatter for html, yaml or markdown", function()
  for _, name in ipairs({ "a.md", "a.yaml", "a.html" }) do
    T.eq({ name, format.project_choice(open(project_file(name, { ["biome.json"] = "{}" }))) }, { name, nil })
  end
end)

T.test("glob characters in directory names are plain text", function()
  local path = project_file("routes/[slug]/a.ts", { ["routes/[slug]/.prettierrc"] = "{}" })
  T.eq(format.project_choice(open(path)), "prettier")
  -- A marker in a sibling the brackets would match is not found.
  path = project_file("routes/[ab]/a.ts", { ["routes/a/.prettierrc"] = "{}" })
  T.eq(format.project_choice(open(path)), nil)
end)

T.test("a pyproject without [tool.ruff does not choose ruff", function()
  local buf = open(project_file("a.py", { ["pyproject.toml"] = "[project]\nname = 'x'\n" }))
  T.eq({ format.project_choice(buf), format.on_save(buf) }, { nil, false })
end)

T.test("a marker for another language does not count", function()
  local buf = open(project_file("a.py", { [".prettierrc"] = "{}" }))
  T.eq(format.on_save(buf), false)
end)

T.test("the nearest marker wins", function()
  local path = project_file("sub/a.ts", { [".prettierrc"] = "{}", ["sub/biome.json"] = "{}" })
  T.eq(format.project_choice(open(path)), "biome")
end)

T.test("a marker above the git root does not count", function()
  local outer = vim.fn.tempname()
  write(outer .. "/.prettierrc", "{}")
  local inner = outer .. "/repo"
  write(inner .. "/a.ts", "")
  vim.system({ "git", "init", "-q" }, { cwd = inner }):wait()
  local buf = open(inner .. "/a.ts")
  T.eq({ format.project_choice(buf), format.on_save(buf) }, { nil, false })
end)

T.test("a marker between the file and the git root counts", function()
  local path = project_file("pkg/src/a.ts", { ["pkg/.prettierrc"] = "{}" })
  T.eq(format.project_choice(open(path)), "prettier")
end)

T.test("outside git only the file's own directory counts", function()
  local dir = vim.fn.tempname()
  write(dir .. "/.prettierrc", "{}")
  write(dir .. "/sub/a.ts", "")
  write(dir .. "/b.ts", "")
  T.eq(format.project_choice(open(dir .. "/sub/a.ts")), nil)
  T.eq(format.project_choice(open(dir .. "/b.ts")), "prettier")
end)

T.test("<leader>tf turns saving's formatting off and back on", function()
  local buf = open(project_file("a.rs"))
  local before = vim.g.auto_format
  local ok, err = pcall(function()
    T.eq(format.on_save(buf), true)
    vim.api.nvim_feedkeys(vim.keycode("<leader>tf"), "x", false)
    T.eq(format.on_save(buf), false)
    vim.api.nvim_feedkeys(vim.keycode("<leader>tf"), "x", false)
    T.eq(format.on_save(buf), true)
  end)
  vim.g.auto_format = before
  assert(ok, err)
end)

T.test("<leader>lf is mapped", function()
  T.eq(T.has_map("n", "<leader>lf"), true)
end)

-- Starts a child nvim of the same package, waits until it has started and
-- calls fn with an RPC channel to it. It is told to quit afterwards.
local function with_child(env, fn)
  local sock = vim.fn.tempname()
  vim.system({ T.nvim_bin(), "--headless", "--listen", sock }, { env = env })
  local chan
  local ok, err = pcall(function()
    assert(T.wait(15000, function()
      local connected, id = pcall(vim.fn.sockconnect, "pipe", sock, { rpc = true })
      if connected and id > 0 then
        chan = id
      end
      return chan ~= nil
    end), "could not connect to the child nvim")
    assert(T.wait(15000, function()
      return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
    end), "child nvim did not finish starting")
    fn(chan)
  end)
  if chan then
    pcall(vim.rpcnotify, chan, "nvim_command", "qall!")
  end
  if not ok then
    error(err, 0)
  end
end

local function in_child(chan, code, ...)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, { ... })
end

-- Opens path in the child, replaces its text, saves with :w, and returns
-- how long the save took in ms and what the child printed meanwhile.
local function save(chan, path, text)
  return in_child(chan, [[
    local path, text = ...
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(text:gsub("\n$", ""), "\n", { plain = true }))
    vim.cmd("messages clear")
    local started = vim.uv.hrtime()
    vim.cmd("silent write")
    local ms = (vim.uv.hrtime() - started) / 1e6
    -- conform notifies on the next loop turn.
    vim.wait(300)
    return { ms, vim.fn.execute("messages") }
  ]], path, text)
end

-- Runs <leader>lf in the child's current buffer.
local function format_on_demand(chan)
  in_child(chan, [[vim.api.nvim_feedkeys(vim.keycode("<leader>lf"), "x", false)]])
end

local function buffer_text(chan)
  return in_child(chan, [[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")]])
end

local function fresh_file(name)
  local dir = vim.fn.tempname()
  write(dir .. "/" .. name, "")
  return dir .. "/" .. name
end

local ugly_nix = "{a=1;\n  b   =   2;}\n"

T.test("badly formatted nix is formatted on :w", function()
  with_child(nil, function(chan)
    local path = fresh_file("a.nix")
    save(chan, path, ugly_nix)
    local on_disk = read(path)
    assert(on_disk ~= ugly_nix, "nix was written unformatted: " .. vim.inspect(on_disk))
    T.eq(on_disk:find("a = 1;", 1, true) ~= nil, true)
  end)
end)

T.test("python is not formatted on :w, but <leader>lf formats it", function()
  with_child(nil, function(chan)
    local path = fresh_file("a.py")
    local ugly = "x=1\nif   x:\n  print( x )\n"
    save(chan, path, ugly)
    T.eq(read(path), ugly)
    format_on_demand(chan)
    local formatted = 'x = 1\nif x:\n    print(x)'
    T.wait(10000, function()
      return buffer_text(chan) == formatted
    end)
    T.eq(buffer_text(chan), formatted)
  end)
end)

T.test("rust with a syntax error is written unchanged", function()
  with_child(nil, function(chan)
    local path = fresh_file("a.rs")
    local broken = "fn main( {\n"
    local result = save(chan, path, broken)
    T.eq(read(path), broken)
    T.eq(result[2]:find("E%d+:") == nil, true)
  end)
end)

T.test("a formatter that takes 5 s does not hold :w for more than a second", function()
  local bin = vim.fn.tempname()
  write(bin .. "/alejandra", "#!/bin/sh\nsleep 5\ncat\n")
  vim.fn.setfperm(bin .. "/alejandra", "rwxr-xr-x")
  with_child({ PATH = bin .. ":" .. os.getenv("PATH") }, function(chan)
    local path = fresh_file("a.nix")
    local result = save(chan, path, ugly_nix)
    assert(result[1] < 1500, ("the save took %d ms"):format(result[1]))
    T.eq(read(path), ugly_nix)
    T.eq(result[2]:find("E%d+:") == nil, true)
  end)
end)

T.test("a filetype with no formatter gives no message", function()
  with_child(nil, function(chan)
    local path = fresh_file("notes.txt")
    local result = save(chan, path, "hello\n")
    T.eq(result[2], "")
    in_child(chan, [[vim.cmd("messages clear")]])
    format_on_demand(chan)
    vim.wait(300)
    T.eq(in_child(chan, [[return vim.fn.execute("messages")]]), "")
  end)
end)

T.test("<leader>lf formats a svelte file through its server", function()
  with_child(nil, function(chan)
    local ugly = "<script>\n    let   a  =  1\n</script>\n\n<div   class='x'>{a}</div>\n"
    local dir = T.project({ ["App.svelte"] = ugly })
    in_child(chan, [[vim.cmd("edit " .. vim.fn.fnameescape(...))]], dir .. "/App.svelte")
    assert(T.wait(30000, function()
      return in_child(chan, [[
        local c = vim.lsp.get_clients({ bufnr = 0, name = "svelte" })[1]
        return c ~= nil and c.initialized == true
      ]])
    end), "the svelte server did not attach")
    -- A timed-out request finds nothing to apply, so ask again a few times.
    local changed = false
    for _ = 1, 5 do
      format_on_demand(chan)
      changed = T.wait(4000, function()
        return buffer_text(chan) ~= ugly:gsub("\n$", "")
      end)
      if changed then
        break
      end
    end
    assert(changed, "the svelte server did not change the badly formatted file")
  end)
end)

T.test("<leader>lf does not hold nvim while a formatter runs", function()
  local bin = vim.fn.tempname()
  write(bin .. "/alejandra", "#!/bin/sh\nsleep 3\ncat\n")
  vim.fn.setfperm(bin .. "/alejandra", "rwxr-xr-x")
  with_child({ PATH = bin .. ":" .. os.getenv("PATH") }, function(chan)
    local path = fresh_file("a.nix")
    save(chan, path, "{a=1;}")
    local ms = in_child(chan, [[
      local started = vim.uv.hrtime()
      vim.api.nvim_feedkeys(vim.keycode("<leader>lf"), "x", false)
      return (vim.uv.hrtime() - started) / 1e6
    ]])
    assert(ms < 1000, ("<leader>lf held nvim for %d ms"):format(ms))
  end)
end)

local ugly_sql = "select   a,b from   t where x=1\n"
local formatted_sql = "select\n    a,\n    b\nfrom t\nwhere x = 1"

-- A .sql file in a project with the given extra files, formatted with
-- <leader>lf. Returns the buffer text afterwards.
local function format_sql(extra, expected)
  expected = expected or formatted_sql
  local files = vim.tbl_extend("force", { ["query.sql"] = ugly_sql }, extra or {})
  local dir = T.project(files)
  local text
  with_child(nil, function(chan)
    in_child(chan, [[vim.cmd("edit " .. vim.fn.fnameescape(...))]], dir .. "/query.sql")
    format_on_demand(chan)
    T.wait(10000, function()
      return buffer_text(chan) == expected
    end)
    text = buffer_text(chan)
  end)
  return text
end

T.test("sql formats with the postgres dialect beside a pyproject that is not sqlfluff's", function()
  T.eq(format_sql({ ["pyproject.toml"] = "[tool.ruff]\nline-length = 100\n" }), formatted_sql)
  T.eq(format_sql({ ["setup.cfg"] = "[metadata]\nname = x\n" }), formatted_sql)
end)

T.test("sql formats with a project's own sqlfluff configuration", function()
  T.eq(format_sql({ [".sqlfluff"] = "[sqlfluff]\ndialect = postgres\n" }), formatted_sql)
  T.eq(format_sql({ ["pyproject.toml"] = "[tool.sqlfluff.core]\ndialect = \"postgres\"\n" }), formatted_sql)
end)

T.test("sql with violations sqlfluff cannot fix is still formatted", function()
  local expected = "select\n    a,\n    b\nfrom t\ngroup by 1, b"
  T.eq(format_sql({ ["query.sql"] = "select   a,b from   t group by 1, b\n" }, expected), expected)
end)

T.run()
