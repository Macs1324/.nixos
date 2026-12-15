-- What <leader>r runs for a buffer: the project's own run command where it has
-- one, otherwise the file itself. First match wins.
local M = {}

local JS = { javascript = true, javascriptreact = true, typescript = true, typescriptreact = true, svelte = true }

-- Interpreters that run a single file, by filetype.
local INTERPRETERS = {
  python = "python3",
  sh = "bash",
  bash = "bash",
  nu = "nu",
  java = "java",
}

local LOCKFILES = {
  { "bun.lock", "bun" },
  { "bun.lockb", "bun" },
  { "pnpm-lock.yaml", "pnpm" },
}

-- The directory above dir (inclusive) holding one of names, or nil.
local function find_root(dir, names)
  local found = vim.fs.find(names, { upward = true, path = dir, limit = 1 })[1]
  return found and vim.fs.dirname(found) or nil
end

-- The git root above dir, or dir itself outside git: searches stop there.
local function top(dir)
  return find_root(dir, ".git") or dir
end

-- Directories from dir up to and including limit.
local function ancestors(dir, limit)
  local dirs = { dir }
  while dir ~= limit and vim.fs.dirname(dir) ~= dir do
    dir = vim.fs.dirname(dir)
    table.insert(dirs, dir)
  end
  return dirs
end

local function has_dev_script(dir)
  local f = io.open(dir .. "/package.json", "r")
  if not f then
    return false
  end
  local ok, pkg = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and type(pkg) == "table" and type(pkg.scripts) == "table" and pkg.scripts.dev ~= nil
end

-- The nearest package directory with a dev script, not above the git root.
local function dev_package(dir)
  for _, d in ipairs(ancestors(dir, top(dir))) do
    if has_dev_script(d) then
      return d
    end
  end
end

-- The nearest lockfile decides, searching up to the git root so a workspace's
-- packages find the lockfile at its root.
local function package_manager(dir)
  for _, d in ipairs(ancestors(dir, top(dir))) do
    for _, lock in ipairs(LOCKFILES) do
      if vim.uv.fs_stat(d .. "/" .. lock[1]) then
        return lock[2]
      end
    end
  end
  return "npm"
end

-- Returns {cmd, cwd} for the buffer, or nil and "Nothing to run for <ft>".
function M.command(bufnr)
  local ft = vim.bo[bufnr].filetype
  local file = vim.api.nvim_buf_get_name(bufnr)
  local dir = file ~= "" and vim.fs.dirname(file) or nil

  if dir then
    if ft == "rust" then
      local root = find_root(dir, "Cargo.toml")
      if root then
        return { cmd = { "cargo", "run" }, cwd = root }
      end
    elseif ft == "go" then
      if find_root(dir, "go.mod") then
        return { cmd = { "go", "run", "." }, cwd = dir }
      end
    elseif ft == "zig" then
      local root = find_root(dir, "build.zig")
      if root then
        return { cmd = { "zig", "build", "run" }, cwd = root }
      end
      return { cmd = { "zig", "run", file }, cwd = dir }
    elseif JS[ft] then
      local root = dev_package(dir)
      if root then
        return { cmd = { package_manager(root), "run", "dev" }, cwd = root }
      end
      if ft ~= "svelte" then
        return { cmd = { "bun", file }, cwd = dir }
      end
    elseif INTERPRETERS[ft] then
      return { cmd = { INTERPRETERS[ft], file }, cwd = dir }
    elseif ft == "lua" then
      return { cmd = { "nvim", "-l", file }, cwd = dir }
    elseif ft == "c" or ft == "cpp" then
      local root = find_root(dir, { "Makefile", "makefile", "GNUmakefile" })
      if root then
        return { cmd = { "make" }, cwd = root }
      end
    elseif ft == "tex" or ft == "plaintex" then
      return { cmd = { "latexmk", "-pdf", file }, cwd = dir }
    end
  end
  if not dir then
    return nil, "Give the buffer a file name to run it"
  end
  return nil, "Nothing to run for " .. (ft ~= "" and ft or "this buffer")
end

-- Saves the file, then runs its command in a terminal at the bottom that stays
-- open after the command exits. A rerun replaces the previous terminal.
function M.run()
  local bufnr = vim.api.nvim_get_current_buf()
  local run, message = M.command(bufnr)
  if not run then
    vim.notify(message, vim.log.levels.INFO)
    return
  end
  if vim.fn.executable(run.cmd[1]) ~= 1 then
    vim.notify(run.cmd[1] .. " not found", vim.log.levels.WARN)
    return
  end
  if vim.bo[bufnr].modifiable and vim.bo[bufnr].buftype == "" then
    vim.cmd("silent update")
  end
  local opts = { cwd = run.cwd, interactive = false, auto_close = false, win = { position = "bottom" } }
  local previous = Snacks.terminal.get(run.cmd, vim.tbl_extend("force", opts, { create = false }))
  if previous then
    previous:close()
  end
  local terminal = Snacks.terminal.open(run.cmd, opts)
  -- On exit snacks closes the terminal's window. For a command that has
  -- already finished that leaves a hidden terminal buffer with a dead job,
  -- and nvim 0.12 then hangs while shutting down (`:terminal true | close`
  -- does the same). Leaving the window open at exit avoids it.
  vim.api.nvim_clear_autocmds({ group = terminal.augroup, event = "ExitPre" })
end

return M
