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
  T.eq(vim.lsp.config.yamlls.settings.yaml.schemaStore.enable, false)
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
  local languages = require("macs.languages")
  local nixd = vim.lsp.config.nixd.settings.nixd
  local flake = nixd.nixpkgs.expr:match('getFlake "([^"]+)"')
  T.eq(vim.endswith(flake or "", "/.nixos"), true)
  T.eq(nixd, languages.nixd_settings(flake, "macs", vim.uv.os_gethostname()))
  local function has(s, sub)
    return s:find(sub, 1, true) ~= nil
  end
  T.eq(has(nixd.nixpkgs.expr, 'import (builtins.getFlake "' .. flake .. '").inputs.nixpkgs { }'), true)

  -- A fully qualified hostname names the host by its first label.
  local fqdn = languages.nixd_settings("/f", "macs", "workdesktop.lan.example")
  T.eq(fqdn.options.nixos.expr, '(builtins.getFlake "/f").nixosConfigurations."workdesktop".options or { }')
  T.eq(
    fqdn.options["home-manager"].expr,
    '(builtins.getFlake "/f").homeConfigurations."macs@workdesktop".options or { }'
  )
  -- A host the flake does not know falls back to no options.
  local unknown = languages.nixd_settings("/f", "macs", "elsewhere")
  T.eq(unknown.options.nixos.expr, '(builtins.getFlake "/f").nixosConfigurations."elsewhere".options or { }')
  T.eq(
    unknown.options["home-manager"].expr,
    '(builtins.getFlake "/f").homeConfigurations."macs@elsewhere".options or { }'
  )
end)

-- Puts a fake cargo first on PATH for fn. Its `clippy --version` exits with
-- clippy_code.
local function with_fake_cargo(clippy_code, fn)
  local bin = vim.fn.tempname()
  vim.fn.mkdir(bin, "p")
  vim.fn.writefile({
    "#!" .. vim.fn.exepath("sh"),
    'if [ "$1" = clippy ]; then exit ' .. clippy_code .. "; fi",
    "exit 0",
  }, bin .. "/cargo")
  vim.fn.setfperm(bin .. "/cargo", "rwxr-xr-x")
  local path = vim.env.PATH
  vim.env.PATH = bin .. ":" .. path
  local ok, result = pcall(fn)
  vim.env.PATH = path
  assert(ok, result)
  return result
end

T.test("rust-analyzer checks with clippy only when the toolchain has it", function()
  local languages = require("macs.languages")
  local defaults = { ["rust-analyzer"] = { cargo = { allFeatures = true } } }
  local function command(clippy_code)
    return with_fake_cargo(clippy_code, function()
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, "p")
      return languages.rust_settings(root, defaults)["rust-analyzer"]
    end)
  end
  T.eq(command(0), { cargo = { allFeatures = true }, check = { command = "clippy" } })
  T.eq(command(1), { cargo = { allFeatures = true }, check = { command = "check" } })
  -- No cargo at all.
  local path = vim.env.PATH
  vim.env.PATH = vim.fn.tempname()
  local ok, settings = pcall(languages.rust_settings, nil, nil)
  vim.env.PATH = path
  assert(ok, settings)
  T.eq(settings["rust-analyzer"].check.command, "check")
  -- The defaults are not changed in place.
  T.eq(defaults["rust-analyzer"].check, nil)

  -- The running rust-analyzer got the decision for its project.
  local buf = open_all()["rust/main.rs"].buf
  local ra = assert(client(buf, "rust-analyzer"), "rust-analyzer is not attached")
  local expected = languages.has_clippy(ra.root_dir) and "clippy" or "check"
  T.eq(ra.settings["rust-analyzer"].check.command, expected)
end)

T.test("a rustup proxy without rust-analyzer gives way to the built one", function()
  local cmd = require("macs.languages").rust_analyzer_cmd("/fallback/rust-analyzer")
  -- bin/rust-analyzer links to a fake rustup whose `which` exits with code.
  local function with_proxy(code)
    local bin = vim.fn.tempname()
    vim.fn.mkdir(bin, "p")
    vim.fn.writefile({ "#!" .. vim.fn.exepath("sh"), "exit " .. code }, bin .. "/rustup")
    vim.fn.setfperm(bin .. "/rustup", "rwxr-xr-x")
    vim.uv.fs_symlink(bin .. "/rustup", bin .. "/rust-analyzer")
    local path = vim.env.PATH
    vim.env.PATH = bin .. ":" .. path
    local ok, result = pcall(cmd)
    vim.env.PATH = path
    assert(ok, result)
    return result[1], bin .. "/rust-analyzer"
  end
  local got = with_proxy(1)
  T.eq(got, "/fallback/rust-analyzer")
  local got2, proxy = with_proxy(0)
  T.eq(got2, proxy)
  -- Nothing on PATH.
  local path = vim.env.PATH
  vim.env.PATH = vim.fn.tempname()
  local ok, result = pcall(cmd)
  vim.env.PATH = path
  assert(ok, result)
  T.eq(result, { "/fallback/rust-analyzer" })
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

T.test("direnv is wired in and quiet", function()
  T.eq(vim.fn.exists(":DirenvExport"), 2)
  T.eq(vim.g.direnv_silent_load, 1)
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
  assert(T.wait(5000, function()
    return #vim.lsp.get_clients() == 0
  end), "still running: " .. vim.inspect(vim.tbl_map(function(c)
    return c.name
  end, vim.lsp.get_clients())))
end)

-- Starts a child nvim of the same package with extra environment, waits until
-- it has finished starting and calls fn with an RPC channel to it. The child
-- is told to quit whether fn succeeds or not.
local function with_child(env, fn, args)
  local sock = vim.fn.tempname()
  vim.system(vim.list_extend({ T.nvim_bin(), "--headless", "--listen", sock }, args or {}), { env = env })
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

-- Copies a fixture alone into a new directory and returns its path there.
local function lone_copy(fixture)
  local dir = vim.fn.tempname()
  local path = dir .. "/" .. vim.fs.basename(fixture)
  -- Ansible files are only recognised under playbooks/ and the like.
  if fixture:find("/playbooks/") then
    path = dir .. "/playbooks/" .. vim.fs.basename(fixture)
  end
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(vim.fn.readfile(fixtures .. "/" .. fixture), path)
  return path
end

-- Each case's file alone in an empty directory, plus a lone GDScript file.
T.test("a lone file of each language raises no error", function()
  with_child(nil, function(chan)
    local lone = { { "godot/player.gd", {} } }
    for _, case in ipairs(cases) do
      local servers = vim.tbl_filter(function(s)
        return s ~= "eslint" and s ~= "biome" and s ~= "tailwindcss"
      end, case[2])
      table.insert(lone, { case[1], servers })
    end
    local bufs = {}
    for _, case in ipairs(lone) do
      bufs[case[1]] = in_child(chan, [[
        vim.cmd("edit " .. vim.fn.fnameescape(...))
        return vim.api.nvim_get_current_buf()
      ]], lone_copy(case[1]))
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
    T.eq({ missing = missing, unwanted = unwanted, errmsg = errmsg }, { missing = {}, unwanted = {}, errmsg = "" })
    T.eq(messages:match("E%d+:") or messages:match("Error"), nil)
  end)
end)

T.test("SchemaStore loads only when yamlls or jsonls starts", function()
  with_child(nil, function(chan)
    T.eq(in_child(chan, "return package.loaded.schemastore == nil"), true)
    local counts = {}
    for _, f in ipairs({ { "json/data.json", "jsonls", "json" }, { "yaml/config.yaml", "yamlls", "yaml" } }) do
      local buf = in_child(chan, [[
        vim.cmd("edit " .. vim.fn.fnameescape(...))
        return vim.api.nvim_get_current_buf()
      ]], lone_copy(f[1]))
      local attached = T.wait(ATTACH_MS, function()
        return in_child(chan, [[
          local c = vim.lsp.get_clients({ bufnr = select(1, ...), name = select(2, ...) })[1]
          return c ~= nil and c.initialized == true
        ]], buf, f[2])
      end)
      assert(attached, f[2] .. " did not attach")
      counts[f[2]] = in_child(chan, [[
        local c = vim.lsp.get_clients({ bufnr = select(1, ...), name = select(2, ...) })[1]
        return vim.tbl_count(c.settings[select(3, ...)].schemas or {})
      ]], buf, f[2], f[3])
    end
    T.eq(in_child(chan, "return package.loaded.schemastore ~= nil"), true)
    T.eq({ json = counts.jsonls > 100, yaml = counts.yamlls > 100 }, { json = true, yaml = true })
  end)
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
  with_child({ PATH = bin .. ":" .. vim.env.PATH }, function(chan)
    in_child(chan, "vim.cmd('edit ' .. vim.fn.fnameescape(...))", lone_copy("go/main.go"))
    local started = T.wait(10000, function()
      return vim.uv.fs_stat(marker) ~= nil
    end)
    T.eq(started, true)
  end)
end)

T.test("the file nvim opens with shows its diagnostic on the cursor line", function()
  -- Invalid JSON: jsonls, the only source, reports it right after attaching.
  local file = vim.fn.tempname() .. ".json"
  vim.fn.writefile({ '{ "a": }' }, file)
  with_child(nil, function(chan)
    local lnum
    assert(T.wait(ATTACH_MS, function()
      lnum = in_child(chan, "local d = vim.diagnostic.get(0)[1] return d and d.lnum or false")
      return lnum ~= false
    end), "jsonls reported no diagnostic")
    in_child(chan, "vim.api.nvim_win_set_cursor(0, { select(1, ...) + 1, 0 })", lnum)
    local shown = T.wait(5000, function()
      return in_child(chan, [[
        local ns = vim.api.nvim_get_namespaces().TinyInlineDiagnostic
        return ns ~= nil and #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) > 0
      ]])
    end)
    T.eq(shown, true)
  end, { file })
end)

T.run()
