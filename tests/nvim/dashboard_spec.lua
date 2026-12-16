local T = require("helpers")

-- Headless nvim draws nothing and snacks then skips the start screen, so each
-- case runs in a child with a UI attached. args is the child's argv.
local function child(args, rows)
  local cmd = { T.nvim_bin(), "--embed", "--headless" }
  vim.list_extend(cmd, args)
  local chan = vim.fn.jobstart(cmd, { rpc = true })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 120, rows or 50, {})
  local ready = T.wait(20000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  assert(ready, "the child never finished starting")
  return chan
end

local function exec(chan, code)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, {})
end

local function stop(chan)
  pcall(vim.rpcrequest, chan, "nvim_command", "qall!")
end

-- What the child's start screen shows, whole.
local function text(chan)
  return T.dashboard_text(chan)
end

local function filetype(chan)
  return exec(chan, "return vim.bo.filetype")
end

-- Polls the child until code returns something truthy.
local function wait_for(chan, what, code)
  assert(T.wait(10000, function()
    return exec(chan, code)
  end), what)
end

local function wait_dashboard(chan)
  wait_for(chan, "the start screen never opened", 'return vim.bo.filetype == "snacks_dashboard"')
end

-- The footer is the last thing drawn, so the screen is complete once it is there.
local function wait_footer(chan)
  assert(T.wait(10000, function()
    return text(chan):find("started in %d+ ms") ~= nil
  end), "the start screen never got its startup line")
end

-- Everything already scheduled in the child has run once this returns.
local function settle(chan)
  assert(exec(chan, [[local done = false
    vim.schedule(function() vim.schedule(function() done = true end) end)
    vim.wait(2000, function() return done end)
    return done]]), "the child never settled")
end

local function explorer_open(chan)
  return exec(chan, 'return #Snacks.picker.get({ source = "explorer" }) > 0')
end

T.test("plain nvim shows the start screen", function()
  local chan = child({})
  wait_dashboard(chan)
  T.eq(filetype(chan), "snacks_dashboard")
  stop(chan)
end)

T.test("the start screen lists the keys and the host", function()
  local chan = child({})
  wait_dashboard(chan)
  wait_footer(chan)
  local t = text(chan)
  for _, label in ipairs({ "Find file", "Find text", "Projects", "NixOS config", "Quit" }) do
    assert(t:find(label, 1, true), label .. " is missing from:\n" .. t)
  end
  local host = vim.uv.os_gethostname():match("^[^.]+")
  assert(t:find(host .. " · started in %d+ ms"), "no startup line in:\n" .. t)
  stop(chan)
end)

T.test("the startup time is plausible", function()
  local chan = child({})
  wait_dashboard(chan)
  wait_footer(chan)
  local ms = tonumber(text(chan):match("started in (%d+) ms"))
  assert(ms and ms > 0 and ms < 5000, "implausible startup time: " .. tostring(ms))
  stop(chan)
end)

T.test("the keys do what the pickers do", function()
  local chan = child({})
  wait_dashboard(chan)
  vim.rpcrequest(chan, "nvim_feedkeys", vim.keycode("f"), "m", false)
  assert(
    T.wait(10000, function()
      return exec(chan, "return #Snacks.picker.get({ source = 'files' }) > 0")
    end),
    "f did not open the file picker"
  )
  stop(chan)
end)

T.test("c opens the NixOS config as a project", function()
  -- The sandbox has no such directory in its HOME.
  vim.fn.mkdir(vim.fn.expand("~/.nixos"), "p")
  local chan = child({})
  wait_dashboard(chan)
  vim.rpcrequest(chan, "nvim_feedkeys", vim.keycode("c"), "m", false)
  assert(
    T.wait(10000, function()
      return exec(chan, "return #Snacks.picker.get({ source = 'files' }) > 0")
    end),
    "c did not open the file picker"
  )
  T.eq(exec(chan, "return vim.uv.cwd()"), vim.fn.expand("~/.nixos"))
  stop(chan)
end)

T.test("nvim with a file does not show it", function()
  local file = vim.fn.tempname() .. ".txt"
  vim.fn.writefile({ "hello" }, file)
  local chan = child({ file })
  wait_for(chan, "the file never opened", "return vim.api.nvim_buf_get_name(0) ~= ''")
  settle(chan)
  T.eq(filetype(chan), "text")
  T.eq(exec(chan, "return vim.api.nvim_buf_get_name(0)"), file)
  stop(chan)
end)

T.test("nvim with a directory opens the tree, not the start screen", function()
  local dir = vim.uv.fs_realpath(T.project({ ["a.txt"] = "a" }))
  local chan = child({ dir })
  assert(T.wait(10000, function() return explorer_open(chan) end), "the tree did not open")
  settle(chan)
  T.eq(exec(chan, [[return vim.tbl_contains(
    vim.tbl_map(function(b) return vim.bo[b].filetype end, vim.api.nvim_list_bufs()),
    "snacks_dashboard")]]), false)
  stop(chan)
end)

T.test("the tree does not open by itself on plain nvim", function()
  local chan = child({})
  wait_dashboard(chan)
  wait_footer(chan)
  T.eq(explorer_open(chan), false)
  stop(chan)
end)

-- Every key label and the startup line, in whatever the child shows.
local LABELS = { "Find file", "Find text", "Projects", "NixOS config", "Quit", "started in" }

local function missing(t)
  return vim.tbl_filter(function(l) return not t:find(l, 1, true) end, LABELS)
end

T.test("a short window keeps the keys and the startup line", function()
  vim.fn.mkdir(vim.fn.expand("~/.nixos"), "p")
  for _, rows in ipairs({ 24, 20 }) do
    local chan = child({}, rows)
    wait_dashboard(chan)
    wait_footer(chan)
    T.eq({ rows, missing(text(chan)) }, { rows, {} })
    stop(chan)
  end
end)

T.test("the logo shows in a tall window and not in a short one", function()
  local tall = child({}, 50)
  wait_dashboard(tall)
  wait_footer(tall)
  assert(text(tall):find("██████╗", 1, true), "no logo at 50 rows:\n" .. text(tall))
  stop(tall)
  local short = child({}, 24)
  wait_dashboard(short)
  wait_footer(short)
  settle(short)
  T.eq(text(short):find("██████╗", 1, true), nil)
  stop(short)
end)

T.test("opening a file over the start screen removes it at once", function()
  local chan = child({}, 50)
  wait_dashboard(chan)
  wait_footer(chan)
  local r = exec(chan, [[
    local ns = require("macs.start").NS
    local function count()
      local n = 0
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        n = n + #vim.api.nvim_buf_get_extmarks(b, ns, 0, -1, {})
      end
      return n
    end
    local before = count()
    vim.cmd.edit(vim.fn.tempname() .. ".txt")
    return { before > 0, count() }
  ]])
  T.eq(r, { true, 0 })
  stop(chan)
end)

T.test("recent files are shown relative to the directory", function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/src/deep/er", "p")
  local short, long = dir .. "/src/main.rs", dir .. "/src/deep/er/" .. ("x"):rep(10) .. "_long_name.rs"
  vim.fn.writefile({ "" }, short)
  vim.fn.writefile({ "" }, long)
  local chan = child({}, 50)
  local r = exec(chan, ([[
    vim.cmd.cd(%q)
    local function show(file)
      local parts = require("macs.start").format_file(file, 30)
      return table.concat(vim.tbl_map(function(p) return p[1] end, parts))
    end
    return { show(%q), show(%q), show(%q) }
  ]]):format(dir, short, long, dir .. "/" .. ("y"):rep(50) .. ".rs"))
  T.eq(r[1], "src/main.rs")
  -- Too long for the column: the middle of the directory goes.
  T.eq(r[2], "src/d…/xxxxxxxxxx_long_name.rs")
  -- A name longer than the column by itself keeps its end.
  T.eq(vim.fn.strchars(r[3]), 30)
  assert(r[3]:find("^…y+%.rs$"), r[3])
  stop(chan)
end)

T.test("neovide: one opacity source and the new motion", function()
  T.eq(vim.g.neovide_opacity, nil)
  T.eq(vim.g.neovide_cursor_vfx_mode, "pixiedust")
  assert(vim.g.neovide_cursor_vfx_particle_density < 7, "particles are not subtle")
  assert(vim.g.neovide_floating_corner_radius > 0.2, "corners are not larger")
end)

T.run()
