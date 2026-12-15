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

local function has_dev_script(dir)
  local f = io.open(dir .. "/package.json", "r")
  if not f then
    return false
  end
  local ok, pkg = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and type(pkg) == "table" and type(pkg.scripts) == "table" and pkg.scripts.dev ~= nil
end

local function package_manager(dir)
  for _, lock in ipairs(LOCKFILES) do
    if vim.uv.fs_stat(dir .. "/" .. lock[1]) then
      return lock[2]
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
      local root = find_root(dir, "package.json")
      if root and has_dev_script(root) then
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
  if vim.bo[bufnr].modifiable and vim.bo[bufnr].buftype == "" then
    vim.cmd("silent update")
  end
  local opts = { cwd = run.cwd, interactive = false, auto_close = false, win = { position = "bottom" } }
  local previous = Snacks.terminal.get(run.cmd, vim.tbl_extend("force", opts, { create = false }))
  if previous then
    previous:close()
  end
  local terminal = Snacks.terminal.open(run.cmd, opts)
  -- On exit snacks hides the window of a terminal whose command has finished,
  -- and nvim then hangs while shutting down. Leaving the window alone is fine.
  vim.api.nvim_clear_autocmds({ group = terminal.augroup, event = "ExitPre" })
end

return M
