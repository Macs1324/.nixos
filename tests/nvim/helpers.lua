-- Shared helpers for the nvim specs. Each spec runs in its own headless nvim.
local T = {}

local tests = {}
local startup_err = vim.v.errmsg

-- Errors the current config raises at startup that are harmless. nvim-tree
-- clears netrw's autocmd group before netrw has loaded. Delete the entry
-- when nvim-tree is removed.
local known_errors = { "^E216: No such group or event: FileExplorer" }

local function unexpected(msg)
  for _, pat in ipairs(known_errors) do
    if msg:find(pat) then
      return ""
    end
  end
  return msg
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

-- Runs every registered test, prints the result, and exits non-zero on failure.
function T.run()
  local failed = 0
  for _, t in ipairs(tests) do
    local ok, err = xpcall(t.fn, debug.traceback)
    if ok then
      io.stdout:write("ok   " .. t.name .. "\n")
    else
      failed = failed + 1
      io.stdout:write("FAIL " .. t.name .. "\n" .. tostring(err) .. "\n")
    end
  end
  local errmsg = unexpected(startup_err)
  if errmsg == "" then
    errmsg = unexpected(vim.v.errmsg)
  end
  if errmsg ~= "" then
    failed = failed + 1
    io.stdout:write("FAIL v:errmsg is empty\n" .. errmsg .. "\n")
  end
  io.stdout:write(("%d tests, %d failed\n"):format(#tests + 1, failed))
  io.stdout:flush()
  vim.cmd(failed == 0 and "qall!" or "cquit 1")
end

return T
