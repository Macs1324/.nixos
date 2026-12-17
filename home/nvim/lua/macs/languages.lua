-- Language server decisions that wait until a server starts. languages.nix
-- wires these in.
local M = {}

-- Whether the toolchain cargo finds in dir has clippy. Without a directory
-- there, cargo runs from nvim's working directory.
function M.has_clippy(dir)
  if dir and vim.fn.isdirectory(dir) == 0 then
    dir = nil
  end
  local ok, proc = pcall(vim.system, { "cargo", "clippy", "--version" }, { cwd = dir, text = true })
  if not ok then
    return false
  end
  local result = proc:wait(5000)
  return result.code == 0
end

-- rustaceanvim's server.settings: rust-analyzer checks with clippy when the
-- project's toolchain has it, and with plain `cargo check` otherwise.
function M.rust_settings(project_root, default_settings)
  local settings = vim.deepcopy(default_settings or {})
  settings["rust-analyzer"] = settings["rust-analyzer"] or {}
  settings["rust-analyzer"].check = settings["rust-analyzer"].check or {}
  settings["rust-analyzer"].check.command = M.has_clippy(project_root) and "clippy" or "check"
  return settings
end

-- rustaceanvim's server.cmd. The rust-analyzer on PATH, so a project's own
-- wins, unless it is rustup's proxy (installed system-wide) for a toolchain
-- without the component, which fails to start. Then fallback, the one built
-- with nvim.
function M.rust_analyzer_cmd(fallback)
  return function()
    local found = vim.fn.exepath("rust-analyzer")
    local real = found ~= "" and vim.fn.resolve(found) or ""
    if vim.fs.basename(real) == "rustup" then
      local ok, proc = pcall(vim.system, { real, "which", "rust-analyzer" }, { text = true })
      if not ok or proc:wait(5000).code ~= 0 then
        found = ""
      end
    end
    return { found ~= "" and found or fallback }
  end
end

-- nixd's settings for the given flake, user and host. Only the hostname's
-- first label names the host, and a host the flake does not know leaves its
-- options empty instead of failing.
function M.nixd_settings(flake_path, user, hostname)
  local host = hostname:match("^[^.]+") or hostname
  local flake = ("(builtins.getFlake %q)"):format(flake_path)
  return {
    nixpkgs = { expr = ("import %s.inputs.nixpkgs { }"):format(flake) },
    options = {
      nixos = { expr = ('%s.nixosConfigurations."%s".options or { }'):format(flake, host) },
      ["home-manager"] = {
        expr = ('%s.homeConfigurations."%s@%s".options or { }'):format(flake, user, host),
      },
    },
  }
end

-- A before_init that loads the SchemaStore catalogue for section ("json" or
-- "yaml") once the server starts, so nvim does not load it at startup. It
-- fills the settings table in place: the client already holds that table.
function M.schemas_before_init(section)
  return function(_, config)
    config.settings = config.settings or {}
    config.settings[section] = config.settings[section] or {}
    config.settings[section].schemas = require("schemastore")[section].schemas()
  end
end

return M
