local T = require("helpers")

-- Fixtures live in the read-only store; servers may write next to the files,
-- so each run works on a copy.
local spec_dir = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
local fixtures = vim.fn.tempname()
vim.system({ "cp", "-r", spec_dir .. "/fixtures", fixtures }):wait()
vim.system({ "chmod", "-R", "u+w", fixtures }):wait()

-- A server has 30 s from the moment its file opens to attach.
local ATTACH_MS = 30000

-- fixture path -> servers that must attach to it.
local cases = {
  { "typescript/main.ts", { "ts_ls" } },
  { "svelte/App.svelte", { "svelte" } },
  { "html/index.html", { "html" } },
  { "css/style.css", { "cssls" } },
  { "tailwind/index.html", { "html", "tailwindcss" } },
  { "rust/main.rs", { "rust-analyzer" } },
  { "python/main.py", { "basedpyright", "ruff" } },
  { "go/main.go", { "gopls" } },
  { "nix/default.nix", { "nixd" } },
  { "bash/script.sh", { "bashls" } },
  { "nushell/script.nu", { "nushell" } },
  { "yaml/config.yaml", { "yamlls" } },
  { "json/data.json", { "jsonls" } },
  { "toml/config.toml", { "taplo" } },
  { "ansible/playbooks/deploy.yml", { "ansiblels" } },
  { "c/main.c", { "clangd" } },
  { "zig/main.zig", { "zls" } },
  { "java/Main.java", { "jdtls" } },
  { "sql/query.sql", { "sqls" } },
  { "markdown/README.md", { "marksman" } },
  { "latex/doc.tex", { "texlab" } },
  { "lua/init.lua", { "lua_ls" } },
  { "cucumber/greeting.feature", { "cucumber_language_server" } },
  { "eslint/main.js", { "ts_ls", "eslint" } },
  { "biome/main.ts", { "ts_ls", "biome" } },
}

local function client(buf, name)
  local c = vim.lsp.get_clients({ bufnr = buf, name = name })[1]
  return c and c.initialized and c or nil
end

-- Waits until name has attached to buf and initialized, at most until deadline.
local function wait_attached(buf, name, deadline)
  return T.wait(math.max(deadline - vim.uv.now(), 0), function()
    return client(buf, name) ~= nil
  end)
end

-- Opens every fixture at once so the servers start in parallel. Returns
-- fixture path -> { buf, opened }.
local opened = {}
local function open_all()
  if next(opened) then
    return opened
  end
  for _, case in ipairs(cases) do
    vim.cmd("edit " .. vim.fn.fnameescape(fixtures .. "/" .. case[1]))
    opened[case[1]] = { buf = vim.api.nvim_get_current_buf(), at = vim.uv.now() }
  end
  return opened
end

for _, case in ipairs(cases) do
  local path, servers = case[1], case[2]
  T.test(path .. " attaches " .. table.concat(servers, " and "), function()
    local o = open_all()[path]
    local missing = {}
    for _, name in ipairs(servers) do
      if not wait_attached(o.buf, name, o.at + ATTACH_MS) then
        table.insert(missing, name)
      end
    end
    local attached = vim.tbl_map(function(c)
      return c.name
    end, vim.lsp.get_clients({ bufnr = o.buf }))
    assert(#missing == 0, ("missing %s; filetype %q, attached %s"):format(
      table.concat(missing, ", "),
      vim.bo[o.buf].filetype,
      vim.inspect(attached)
    ))
  end)
end

T.test("GDScript is configured for the running Godot editor", function()
  T.eq(vim.lsp.config.gdscript ~= nil, true)
  T.eq(vim.lsp.is_enabled("gdscript"), true)
end)

T.test("ruff leaves hover to basedpyright", function()
  local buf = open_all()["python/main.py"].buf
  local ruff = assert(client(buf, "ruff"), "ruff is not attached")
  T.eq(ruff.server_capabilities.hoverProvider, false)
  T.eq(assert(client(buf, "basedpyright")).server_capabilities.hoverProvider ~= nil, true)
end)

T.test("lua_ls knows the vim global", function()
  local buf = open_all()["lua/init.lua"].buf
  local function messages()
    return vim.tbl_map(function(d)
      return d.message
    end, vim.diagnostic.get(buf))
  end
  -- The fixture also uses an undefined global, so diagnostics have arrived
  -- once that one is reported. lua_ls only diagnoses inside a workspace, which
  -- the fixture's empty .luarc.json marks.
  assert(T.wait(ATTACH_MS, function()
    return vim.iter(messages()):any(function(m)
      return m:find("not_defined_anywhere", 1, true) ~= nil
    end)
  end), "lua_ls reported no diagnostics: " .. vim.inspect(messages()))
  for _, m in ipairs(messages()) do
    assert(not m:find("`vim`", 1, true), "lua_ls flags vim: " .. m)
  end
end)

T.test("server settings", function()
  T.eq(vim.lsp.config.gopls.settings.gopls.staticcheck, true)
  T.eq(vim.tbl_contains(vim.lsp.config.clangd.cmd, "--clang-tidy"), true)
  T.eq(vim.g.rustaceanvim.server.default_settings["rust-analyzer"].check.command, "clippy")
  local yaml = vim.lsp.config.yamlls.settings.yaml
  T.eq(yaml.schemaStore.enable, false)
  T.eq(vim.tbl_count(yaml.schemas) > 100, true)
  T.eq(#vim.lsp.config.jsonls.settings.json.schemas > 100, true)
  T.eq(vim.tbl_contains(vim.lsp.config.lua_ls.settings.Lua.diagnostics.globals, "vim"), true)
end)

T.test("Ansible files get the yaml.ansible filetype", function()
  local function ft(path)
    return vim.filetype.match({ filename = path, buf = 0 })
  end
  for _, path in ipairs({
    "/p/playbooks/deploy.yml",
    "/p/playbooks/nested/deploy.yaml",
    "/p/roles/web/tasks/main.yml",
    "/p/roles/web/handlers/main.yml",
    "/p/roles/web/defaults/main.yaml",
    "/p/roles/web/vars/main.yml",
    "/p/site.yml",
  }) do
    T.eq({ path, ft(path) }, { path, "yaml.ansible" })
  end
  for _, path in ipairs({ "/p/config.yml", "/p/roles/web/meta/main.yml", "/p/website.yml" }) do
    T.eq({ path, ft(path) }, { path, "yaml" })
  end
end)

T.test("nixd reads options for the host it runs on", function()
  local host = vim.uv.os_gethostname()
  local nixd = vim.lsp.config.nixd.settings.nixd
  local function has(s, sub)
    return s:find(sub, 1, true) ~= nil
  end
  T.eq(has(nixd.nixpkgs.expr, "getFlake"), true)
  T.eq(has(nixd.nixpkgs.expr, ".inputs.nixpkgs"), true)
  T.eq(has(nixd.options.nixos.expr, 'nixosConfigurations."' .. host .. '".options'), true)
  T.eq(has(nixd.options["home-manager"].expr, 'homeConfigurations."macs@' .. host .. '".options'), true)
end)

T.test("statix lints Nix files", function()
  T.eq(require("lint").linters_by_ft.nix, { "statix" })
  vim.cmd("edit " .. vim.fn.fnameescape(fixtures .. "/nix/empty-let.nix"))
  local buf = vim.api.nvim_get_current_buf()
  local ns = require("lint").get_namespace("statix")
  assert(T.wait(10000, function()
    return #vim.diagnostic.get(buf, { namespace = ns }) > 0
  end), "statix reported nothing")
end)

T.test("direnv is wired in", function()
  T.eq(vim.fn.exists(":DirenvExport"), 2)
  T.eq(vim.fn.executable("direnv"), 1)
end)

T.test("vim.g.macs_tools lists servers and tools per filetype", function()
  local tools = vim.g.macs_tools
  T.eq(type(tools), "table")
  for ft, entry in pairs(tools) do
    T.eq({ ft, type(entry.servers), type(entry.tools) }, { ft, "table", "table" })
  end
  T.eq(vim.tbl_contains(tools.nix.servers, "nixd"), true)
  T.eq(vim.tbl_contains(tools.nix.tools, "statix"), true)
  T.eq(vim.tbl_contains(tools.python.servers, "ruff"), true)
  T.eq(vim.tbl_contains(tools.rust.servers, "rust-analyzer"), true)
  T.eq(vim.tbl_contains(tools.typescript.servers, "biome"), true)
  T.eq(vim.tbl_contains(tools["yaml.ansible"].tools, "ansible-lint"), true)
end)

-- The rest runs in child nvims, so their errors and PATH are their own.
T.test("the fixture servers stop", function()
  vim.lsp.stop_client(vim.lsp.get_clients(), true)
  T.wait(5000, function()
    return #vim.lsp.get_clients() == 0
  end)
end)

-- Starts a child nvim of the same package with extra environment and returns
-- an RPC channel to it once it has finished starting.
local function child(env)
  local sock = vim.fn.tempname()
  vim.system({ T.nvim_bin(), "--headless", "--listen", sock }, { env = env })
  local chan
  assert(T.wait(15000, function()
    local ok, id = pcall(vim.fn.sockconnect, "pipe", sock, { rpc = true })
    if ok and id > 0 then
      chan = id
    end
    return chan ~= nil
  end), "could not connect to the child nvim")
  assert(T.wait(15000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end), "child nvim did not finish starting")
  return chan
end

local function in_child(chan, code, ...)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, { ... })
end

-- Each case's file alone in an empty directory, plus a lone GDScript file.
T.test("a lone file of each language raises no error", function()
  local chan = child()
  local lone = { { "godot/player.gd", {} } }
  for _, case in ipairs(cases) do
    local servers = vim.tbl_filter(function(s)
      return s ~= "eslint" and s ~= "biome" and s ~= "tailwindcss"
    end, case[2])
    table.insert(lone, { case[1], servers })
  end
  local bufs = {}
  for _, case in ipairs(lone) do
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local path = dir .. "/" .. vim.fs.basename(case[1])
    -- Ansible files are only recognised under playbooks/ and the like.
    if case[1]:find("/playbooks/") then
      path = dir .. "/playbooks/" .. vim.fs.basename(case[1])
    end
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(vim.fn.readfile(fixtures .. "/" .. case[1]), path)
    bufs[case[1]] = in_child(chan, [[
      vim.cmd("edit " .. vim.fn.fnameescape(...))
      return vim.api.nvim_get_current_buf()
    ]], path)
  end
  local deadline = vim.uv.now() + ATTACH_MS
  local missing = {}
  for _, case in ipairs(lone) do
    for _, name in ipairs(case[2]) do
      local ok = T.wait(math.max(deadline - vim.uv.now(), 0), function()
        return in_child(chan, [[
          local c = vim.lsp.get_clients({ bufnr = select(1, ...), name = select(2, ...) })[1]
          return c ~= nil and c.initialized == true
        ]], bufs[case[1]], name)
      end)
      if not ok then
        table.insert(missing, case[1] .. " " .. name)
      end
    end
  end
  -- Let late notifications from the servers arrive.
  vim.wait(3000)
  local unwanted = in_child(chan, [[
    local found = {}
    for _, buf in ipairs(...) do
      for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
        if c.name == "eslint" or c.name == "biome" or c.name == "tailwindcss" then
          table.insert(found, c.name .. " in " .. vim.api.nvim_buf_get_name(buf))
        end
      end
    end
    return found
  ]], vim.tbl_values(bufs))
  local errmsg = in_child(chan, "return vim.v.errmsg")
  local messages = in_child(chan, "return vim.fn.execute('messages')")
  pcall(vim.rpcnotify, chan, "nvim_command", "qall!")
  T.eq({ missing = missing, unwanted = unwanted, errmsg = errmsg }, { missing = {}, unwanted = {}, errmsg = "" })
  T.eq(messages:match("E%d+:") or messages:match("Error"), nil)
end)

T.test("a gopls earlier on PATH is the one started", function()
  local bin = vim.fn.tempname()
  vim.fn.mkdir(bin, "p")
  local marker = vim.fn.tempname()
  local fake = bin .. "/gopls"
  vim.fn.writefile({
    "#!" .. vim.fn.exepath("sh"),
    "echo started > " .. vim.fn.shellescape(marker),
  }, fake)
  vim.fn.setfperm(fake, "rwxr-xr-x")
  local chan = child({ PATH = bin .. ":" .. vim.env.PATH })
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile(vim.fn.readfile(fixtures .. "/go/main.go"), dir .. "/main.go")
  in_child(chan, "vim.cmd('edit ' .. vim.fn.fnameescape(...))", dir .. "/main.go")
  local started = T.wait(10000, function()
    return vim.uv.fs_stat(marker) ~= nil
  end)
  pcall(vim.rpcnotify, chan, "nvim_command", "qall!")
  T.eq(started, true)
end)

T.run()
