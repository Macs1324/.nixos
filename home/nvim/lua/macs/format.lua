-- Which formatter a buffer gets and whether saving runs it. formatting.nix
-- wires these into conform.
--
-- A project that configures a formatter always wins, and saving then formats
-- that file. Without one, saving formats only the languages that have a
-- standard formatter (SAVE_DEFAULT); everything else is formatted on demand
-- with <leader>lf.
local M = {}

-- Filetypes formatted on save with no project configuration.
local SAVE_DEFAULT = { rust = true, go = true, zig = true, nix = true }

-- Formatters for <leader>lf with no project configuration. Filetypes missing
-- here (svelte, c, cpp, zig, java and the like) use their language server.
local DEFAULTS = {
  javascript = { "prettier" },
  javascriptreact = { "prettier" },
  typescript = { "prettier" },
  typescriptreact = { "prettier" },
  css = { "prettier" },
  scss = { "prettier" },
  less = { "prettier" },
  html = { "prettier" },
  json = { "prettier" },
  jsonc = { "prettier" },
  yaml = { "prettier" },
  ["yaml.ansible"] = { "prettier" },
  markdown = { "prettier" },
  python = { "ruff_format" },
  go = { "goimports" },
  nix = { "alejandra" },
  sh = { "shfmt" },
  bash = { "shfmt" },
  toml = { "taplo" },
  lua = { "stylua" },
  sql = { "sqlfluff" },
  tex = { "tex-fmt" },
  plaintex = { "tex-fmt" },
  bib = { "tex-fmt" },
  gdscript = { "gdformat" },
  rust = { "rustfmt" },
}

local WEB = {
  "javascript", "javascriptreact", "typescript", "typescriptreact", "svelte",
  "css", "scss", "less", "html", "json", "jsonc",
}

-- What biome formats. It wins over prettier for these where a project has
-- both; prettier keeps the rest.
local BIOME = {
  "javascript", "javascriptreact", "typescript", "typescriptreact", "css", "json", "jsonc",
}

local function set(list)
  local s = {}
  for _, v in ipairs(list) do
    s[v] = true
  end
  return s
end

-- What a project can choose, the conform formatter that runs, the filetypes it
-- applies to and the files that choose it: exact names in files, name
-- prefixes in prefixes. Order is the order tried within one directory, so
-- biome wins over prettier. server_only lists filetypes the choice counts for
-- (saving formats) but whose formatting is left to the language server: the
-- bundled prettier has no svelte plugin, and the svelte server applies the
-- project's own prettier config.
local CHOICES = {
  {
    name = "biome",
    formatter = "biome",
    filetypes = set(vim.list_extend(vim.deepcopy(BIOME), { "svelte" })),
    files = { "biome.json", "biome.jsonc" },
    server_only = set({ "svelte" }),
  },
  {
    name = "prettier",
    formatter = "prettier",
    filetypes = set(vim.list_extend(vim.deepcopy(WEB), { "yaml", "yaml.ansible", "markdown" })),
    prefixes = { ".prettierrc", "prettier.config." },
    in_package_json = "prettier",
    server_only = set({ "svelte" }),
  },
  {
    name = "ruff",
    formatter = "ruff_format",
    filetypes = set({ "python" }),
    files = { "ruff.toml", ".ruff.toml" },
    in_pyproject = "[tool.ruff",
  },
  { name = "stylua", formatter = "stylua", filetypes = set({ "lua" }), files = { "stylua.toml", ".stylua.toml" } },
  { name = "taplo", formatter = "taplo", filetypes = set({ "toml" }), files = { "taplo.toml", ".taplo.toml" } },
  { name = "sqlfluff", formatter = "sqlfluff", filetypes = set({ "sql" }), files = { ".sqlfluff" } },
  { name = "clang-format", formatter = "clang-format", filetypes = set({ "c", "cpp" }), files = { ".clang-format" } },
  { name = "treefmt", formatter = "treefmt", filetypes = set({ "nix" }), files = { "treefmt.toml" } },
}

local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local text = f:read("*a")
  f:close()
  return text
end

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

-- Whether dir holds a file that chooses this formatter. Names are compared as
-- plain text: a directory like routes/[slug] must not act as a glob.
local function chooses(dir, choice)
  for _, name in ipairs(choice.files or {}) do
    if exists(dir .. "/" .. name) then
      return true
    end
  end
  if choice.prefixes then
    local ok, entries = pcall(vim.fs.dir, dir)
    if ok and entries then
      for name in entries do
        for _, prefix in ipairs(choice.prefixes) do
          if vim.startswith(name, prefix) then
            return true
          end
        end
      end
    end
  end
  if choice.in_package_json then
    local text = read(dir .. "/package.json")
    local ok, json = pcall(vim.json.decode, text or "")
    if ok and type(json) == "table" and json[choice.in_package_json] ~= nil then
      return true
    end
  end
  if choice.in_pyproject then
    local text = read(dir .. "/pyproject.toml")
    if text and text:find(choice.in_pyproject, 1, true) then
      return true
    end
  end
  return false
end

-- The directories that count for a file: its own and every parent up to the
-- git root. Outside git, only its own.
local function search_dirs(path)
  local dir = vim.fs.dirname(path)
  local root = vim.fs.root(path, ".git")
  local dirs = { dir }
  if root then
    for parent in vim.fs.parents(path) do
      if parent == dir then
        goto continue
      end
      if #parent < #root then
        break
      end
      table.insert(dirs, parent)
      ::continue::
    end
  end
  return dirs
end

local function choice_for(bufnr)
  local path = vim.api.nvim_buf_get_name(bufnr)
  if path == "" then
    return nil
  end
  local ft = vim.bo[bufnr].filetype
  for _, dir in ipairs(search_dirs(vim.fs.normalize(path))) do
    for _, choice in ipairs(CHOICES) do
      if choice.filetypes[ft] and chooses(dir, choice) then
        return choice
      end
    end
  end
  return nil
end

-- The formatter the buffer's project chose for its filetype, or nil.
function M.project_choice(bufnr)
  local choice = choice_for(bufnr)
  return choice and choice.name or nil
end

-- Whether saving the buffer formats it: auto format is on and the filetype
-- has a standard formatter or the project chose one.
function M.on_save(bufnr)
  if not vim.g.auto_format then
    return false
  end
  if SAVE_DEFAULT[vim.bo[bufnr].filetype] then
    return true
  end
  return choice_for(bufnr) ~= nil
end

-- conform formatter names for the buffer. Empty means its language server.
function M.formatters(bufnr)
  local choice = choice_for(bufnr)
  if choice then
    if choice.server_only and choice.server_only[vim.bo[bufnr].filetype] then
      return {}
    end
    return { choice.formatter }
  end
  return vim.deepcopy(DEFAULTS[vim.bo[bufnr].filetype] or {})
end

-- Whether dir configures sqlfluff itself: a .sqlfluff, or a section in one of
-- the shared config files. Others (a pyproject.toml for ruff, say) say
-- nothing about the dialect.
local function sqlfluff_configured(dir)
  if exists(dir .. "/.sqlfluff") then
    return true
  end
  for _, name in ipairs({ "pyproject.toml", "setup.cfg", "tox.ini", "pep8.ini" }) do
    local text = read(dir .. "/" .. name)
    if text and (text:find("[sqlfluff", 1, true) or text:find("[tool.sqlfluff", 1, true)) then
      return true
    end
  end
  return false
end

-- conform's sqlfluff cwd: the project directory that configures sqlfluff, or
-- nil, which makes conform pass the fallback dialect (postgres).
function M.sqlfluff_cwd(_, ctx)
  for _, dir in ipairs(search_dirs(vim.fs.normalize(ctx.filename))) do
    if sqlfluff_configured(dir) then
      return dir
    end
  end
  return nil
end

-- conform's formatters_by_ft: every filetype that can have a formatter, each
-- deciding per buffer.
function M.formatters_by_ft()
  local fts = {}
  for ft in pairs(DEFAULTS) do
    fts[ft] = true
  end
  for _, choice in ipairs(CHOICES) do
    for ft in pairs(choice.filetypes) do
      fts[ft] = true
    end
  end
  local by_ft = {}
  for ft in pairs(fts) do
    by_ft[ft] = M.formatters
  end
  return by_ft
end

-- conform's format_on_save: nothing unless the buffer qualifies. A formatter that takes over a second is given up on; the file is
-- written as it was.
function M.format_on_save(bufnr)
  if not M.on_save(bufnr) then
    return nil
  end
  return { timeout_ms = 1000, lsp_format = "fallback" }
end

return M
