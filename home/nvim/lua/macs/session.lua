-- One session per working directory. Quitting with a file of the directory
-- open writes it through mini.sessions, into its global directory; the start
-- screen's `s` reads it back, with the Claude conversations that were open
-- beside it (macs.claude).
local M = {}

-- The session's file name: the directory with every / as %.
function M.name(cwd)
  return (cwd:gsub("/", "%%")) .. ".vim"
end

function M.exists(cwd)
  return MiniSessions ~= nil and MiniSessions.detected[M.name(cwd)] ~= nil
end

-- What to restore from cwd: its own session ({ cwd, here = true }), else the
-- most recently written one whose directory still exists. nil when there is
-- none. A file name maps back to its directory by turning each % into /.
function M.choice(cwd)
  if M.exists(cwd) then
    return { cwd = cwd, here = true }
  end
  if MiniSessions == nil then
    return nil
  end
  local best, newest
  for name, s in pairs(MiniSessions.detected) do
    local dir = name:match("^(.*)%.vim$")
    dir = dir and dir:gsub("%%", "/")
    if dir and dir:sub(1, 1) == "/" and vim.fn.isdirectory(dir) == 1 and (not newest or s.modify_time > newest) then
      best, newest = dir, s.modify_time
    end
  end
  return best and { cwd = best, here = false } or nil
end

local function real(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local function under(path, root)
  root = root:gsub("/+$", "")
  return path == root or path:sub(1, #root + 1) == root .. "/"
end

-- A file worth coming back to: listed, named, a normal buffer, on disk, and
-- inside the working directory. Explorer, picker, help, terminal and unnamed
-- buffers are not, nor anything under a .git directory (the editor git starts
-- for a commit message).
local function worth(buf, cwd)
  local name = vim.api.nvim_buf_get_name(buf)
  local file = vim.bo[buf].buflisted and name ~= "" and vim.bo[buf].buftype == ""
  if not file or vim.fn.filereadable(name) == 0 then
    return false
  end
  local path = real(name)
  return under(path, cwd) and not (path .. "/"):find("/.git/", 1, true)
end

-- The VimLeavePre handler. Nothing is written under a skipped prefix
-- (vim.g.macs_session_skip, else /tmp) or without a file worth coming back to.
function M.save()
  if MiniSessions == nil then
    return
  end
  -- nil once the working directory has been deleted.
  local raw = vim.uv.cwd()
  if not raw then
    return
  end
  local cwd = real(raw)
  for _, prefix in ipairs(vim.g.macs_session_skip or { "/tmp" }) do
    if under(cwd, real(prefix)) then
      return
    end
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if worth(buf, cwd) then
      pcall(MiniSessions.write, M.name(raw), { force = true, verbose = false })
      pcall(require("macs.claude").remember, raw)
      return
    end
  end
end

-- Reads the directory's session. A session that cannot be read is reported,
-- not thrown; returns whether it was read.
function M.restore(cwd)
  local ok, err = pcall(function()
    -- mini.sessions only prints a message when it detects no session at all.
    local path = MiniSessions.config.directory .. "/" .. M.name(cwd)
    if vim.fn.filereadable(path) == 0 then
      error("no session for " .. cwd, 0)
    end
    MiniSessions.read(M.name(cwd), { force = false, verbose = false })
  end)
  if not ok then
    vim.notify("session: " .. tostring(err), vim.log.levels.WARN)
    return false
  end
  -- The files are back either way.
  local resumed, why = pcall(require("macs.claude").resume, cwd)
  if not resumed then
    vim.notify("claude: " .. tostring(why), vim.log.levels.WARN)
  end
  return true
end

function M.setup()
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("macs.session", { clear = true }),
    callback = M.save,
  })
end

return M
