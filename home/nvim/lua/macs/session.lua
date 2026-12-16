-- One session per working directory. Quitting with a file of the directory
-- open writes it through mini.sessions, into its global directory; the start
-- screen's `s` reads it back.
local M = {}

-- The session's file name: the directory with every / as %.
function M.name(cwd)
  return (cwd:gsub("/", "%%")) .. ".vim"
end

function M.exists(cwd)
  return MiniSessions ~= nil and MiniSessions.detected[M.name(cwd)] ~= nil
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
-- buffers are not.
local function worth(buf, cwd)
  local name = vim.api.nvim_buf_get_name(buf)
  return vim.bo[buf].buflisted
    and name ~= ""
    and vim.bo[buf].buftype == ""
    and vim.fn.filereadable(name) == 1
    and under(real(name), cwd)
end

-- The VimLeavePre handler. Nothing is written under a skipped prefix
-- (vim.g.macs_session_skip, else /tmp) or without a file worth coming back to.
function M.save()
  if MiniSessions == nil then
    return
  end
  local cwd = real(vim.uv.cwd() or "")
  for _, prefix in ipairs(vim.g.macs_session_skip or { "/tmp" }) do
    if under(cwd, real(prefix)) then
      return
    end
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if worth(buf, cwd) then
      pcall(MiniSessions.write, M.name(vim.uv.cwd()), { force = true, verbose = false })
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
    MiniSessions.read(M.name(cwd), { force = true, verbose = false })
  end)
  if not ok then
    vim.notify("session: " .. tostring(err), vim.log.levels.WARN)
  end
  return ok
end

function M.setup()
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("macs.session", { clear = true }),
    callback = M.save,
  })
end

return M
