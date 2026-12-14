-- Shared helpers for the nvim specs. Each spec runs in its own headless nvim.
local T = {}

local tests = {}

-- The one error the current config raises at startup, and it is harmless:
-- nvim-tree clears netrw's autocmd group before netrw has loaded. It is
-- matched as a whole line so nothing else can hide behind it. Delete it when
-- nvim-tree is removed.
local KNOWN_ERROR = "E216: No such group or event: FileExplorer *"

-- v:errmsg only holds the last error, so also read the whole :messages history.
local function collect_errors()
  local found = {}
  local function add(line)
    line = vim.trim(line)
    if line ~= "" and line ~= KNOWN_ERROR then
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
