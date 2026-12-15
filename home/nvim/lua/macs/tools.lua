-- The language servers and tools a buffer's filetype relies on, and whether
-- each is installed. vim.g.macs_tools comes from languages.nix.
local M = {}

-- Servers whose lspconfig command is a function, which cannot be read without
-- starting them (they look in node_modules or the project first). false means
-- nothing is installed: gdscript connects to the running Godot editor.
local EXECUTABLES = {
  ts_ls = "typescript-language-server",
  eslint = "vscode-eslint-language-server",
  biome = "biome",
  tailwindcss = "tailwindcss-language-server",
  svelte = "svelteserver",
  html = "vscode-html-language-server",
  cssls = "vscode-css-language-server",
  jsonls = "vscode-json-language-server",
  yamlls = "yaml-language-server",
  jdtls = "jdtls",
  gdscript = false,
}

-- The executable a server name stands for: the table above, else the command
-- of its lspconfig entry, else the name itself (rust-analyzer, which
-- rustaceanvim starts, has no entry).
local function server_executable(name)
  local known = EXECUTABLES[name]
  if known ~= nil then
    return known
  end
  local config = vim.lsp.config[name]
  local cmd = config and config.cmd
  if type(cmd) == "table" and type(cmd[1]) == "string" then
    return cmd[1]
  end
  return name
end

-- Returns {active = names, missing = names}, servers first. A name is active
-- when its executable is on PATH.
function M.report(bufnr)
  local entry = (vim.g.macs_tools or {})[vim.bo[bufnr].filetype] or {}
  local active, missing = {}, {}
  local function check(name, executable)
    local found = executable == false or vim.fn.executable(executable) == 1
    table.insert(found and active or missing, name)
  end
  for _, name in ipairs(entry.servers or {}) do
    check(name, server_executable(name))
  end
  for _, name in ipairs(entry.tools or {}) do
    check(name, name)
  end
  return { active = active, missing = missing }
end

-- Shows the report in a float.
function M.show()
  local bufnr = vim.api.nvim_get_current_buf()
  local ft = vim.bo[bufnr].filetype
  local report = M.report(bufnr)
  local lines = { "Tools for " .. (ft ~= "" and ft or "this buffer"), "" }
  if #report.active + #report.missing == 0 then
    table.insert(lines, "Nothing configured.")
  end
  for _, name in ipairs(report.active) do
    table.insert(lines, "active   " .. name)
  end
  for _, name in ipairs(report.missing) do
    table.insert(lines, "missing  " .. name)
  end
  vim.lsp.util.open_floating_preview(lines, "text", { border = "rounded", focus_id = "macs_tools" })
end

return M
