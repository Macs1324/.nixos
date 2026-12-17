-- Shared helpers for the nvim specs. Each spec runs in its own headless nvim.
local T = {}

local tests = {}

-- v:errmsg only holds the last error, so also read the whole :messages history.
local function collect_errors()
  local found = {}
  local function add(line)
    line = vim.trim(line)
    if line ~= "" then
      table.insert(found, line)
    end
  end
  for _, line in ipairs(vim.split(vim.fn.execute("messages"), "\n")) do
    if line:find("^%s*E%d+:") or line:find("^%s*Error") or line:find("^%s*Lua:") then
      add(line)
    end
  end
  add(vim.v.errmsg)
  return found
end

function T.test(name, fn)
  table.insert(tests, { name = name, fn = fn })
end

function T.eq(actual, expected)
  if not vim.deep_equal(actual, expected) then
    error(("expected %s, got %s"):format(vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

-- Pumps the event loop until fn() is truthy or the timeout passes.
function T.wait(ms, fn)
  return vim.wait(ms, fn, 20)
end

-- Creates a git repo in a temp dir. files maps relative paths to contents.
function T.project(files)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  for path, content in pairs(files) do
    local full = dir .. "/" .. path
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    local f = assert(io.open(full, "w"))
    f:write(content)
    f:close()
  end
  vim.system({ "git", "init", "-q" }, { cwd = dir }):wait()
  return dir
end

-- Lua's `mode` list entries are passed through, so "n", "i", "x", "s", "o", "t", "c" all work.
function T.has_map(mode, lhs)
  local m = vim.fn.maparg(lhs, mode, false, true)
  return type(m) == "table" and next(m) ~= nil
end

-- Path of the nvim under test; specs use it to start child instances.
function T.nvim_bin()
  return assert(os.getenv("NVIM_BIN"), "NVIM_BIN is not set")
end

-- Runs a child nvim of the same package. args is the argv after the binary.
-- It is isolated from the user's state by the XDG variables the runner set.
function T.spawn(args, opts)
  local cmd = { T.nvim_bin(), "--headless" }
  vim.list_extend(cmd, args)
  return vim.system(cmd, vim.tbl_extend("force", { text = true }, opts or {})):wait(30000)
end

-- What a child nvim's start screen shows: its current buffer's lines with the
-- text of every `macs.start` overlay mark written in at its window column, by
-- display cell, lowest priority first. Rows are joined by "\n".
function T.dashboard_text(chan)
  return vim.rpcrequest(chan, "nvim_exec_lua", [[
    local rows = {}
    for r, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
      local cells = {}
      local col = 0
      for _, ch in ipairs(vim.fn.split(line, "\\zs")) do
        cells[col] = ch
        local w = vim.fn.strdisplaywidth(ch)
        for k = 1, w - 1 do cells[col + k] = "" end
        col = col + w
      end
      rows[r] = cells
    end
    local ns = vim.api.nvim_get_namespaces()["macs.start"]
    local marks = ns and vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true }) or {}
    table.sort(marks, function(a, b)
      local pa, pb = a[4].priority or 0, b[4].priority or 0
      if pa ~= pb then return pa < pb end
      return a[1] < b[1]
    end)
    for _, m in ipairs(marks) do
      local d, cells = m[4], rows[m[2] + 1]
      if cells and d.virt_text and d.virt_text_win_col then
        local col = d.virt_text_win_col
        for _, chunk in ipairs(d.virt_text) do
          for _, ch in ipairs(vim.fn.split(chunk[1], "\\zs")) do
            cells[col] = ch
            local w = vim.fn.strdisplaywidth(ch)
            for k = 1, w - 1 do cells[col + k] = "" end
            col = col + w
          end
        end
      end
    end
    local out = {}
    for r, cells in ipairs(rows) do
      local last = -1
      for c in pairs(cells) do last = math.max(last, c) end
      local parts = {}
      for c = 0, last do parts[#parts + 1] = cells[c] or " " end
      out[r] = table.concat(parts)
    end
    return table.concat(out, "\n")
  ]], {})
end

local function run_all()
  local failed = 0
  local total = #tests
  for _, t in ipairs(tests) do
    local ok, err = xpcall(t.fn, debug.traceback)
    if ok then
      io.stdout:write("ok   " .. t.name .. "\n")
    else
      failed = failed + 1
      io.stdout:write("FAIL " .. t.name .. "\n" .. tostring(err) .. "\n")
    end
    -- A spec killed by the runner's timeout still shows how far it got.
    io.stdout:flush()
  end
  -- Checked last so errors from VimEnter, lazy loads and the tests all count.
  local errors = collect_errors()
  total = total + 1
  if #errors > 0 then
    failed = failed + 1
    io.stdout:write("FAIL no errors were raised\n" .. table.concat(errors, "\n") .. "\n")
  else
    io.stdout:write("ok   no errors were raised\n")
  end
  io.stdout:write(("%d tests, %d failed\n"):format(total, failed))
  io.stdout:flush()
  return failed
end

-- Runs every registered test once startup has settled (after VimEnter and the
-- callbacks it scheduled), prints the result, and exits non-zero on failure.
-- The runner checks vim.g.nvim_test_registered and the NVIM_TEST_DONE file, so
-- a spec that never gets here, or quits early, fails the build.
function T.run()
  vim.g.nvim_test_registered = true
  local function go()
    local ok, failed = xpcall(run_all, debug.traceback)
    if not ok then
      io.stdout:write("FAIL harness error\n" .. tostring(failed) .. "\n")
      failed = 1
    end
    local done = os.getenv("NVIM_TEST_DONE")
    if done then
      local f = assert(io.open(done, "w"))
      f:write("done\n")
      f:close()
    end
    vim.cmd(failed == 0 and "qall!" or "cquit 1")
  end
  local function later()
    vim.defer_fn(go, 300)
  end
  if vim.v.vim_did_enter == 1 then
    later()
  else
    vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = later })
  end
end

return T
