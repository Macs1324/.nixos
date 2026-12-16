-- The start screen logo: the BASEDVIM banner as a picture where the terminal
-- can show one (kitty, also through tmux), and as the same banner in text,
-- coloured blue to purple, everywhere else (Neovide, other terminals).
local M = {}

-- Set by dashboard.nix: the picture and the banner it was drawn from.
M.file = vim.g.macs_logo_file
M.banner = vim.g.macs_logo_banner or {}

M.width = 64
M.height = 7

local ns = vim.api.nvim_create_namespace("macs.logo")
local STEPS = 8

local function mix(a, b, t)
  local function ch(x, shift)
    return math.floor(x / 2 ^ shift) % 256
  end
  local out = 0
  for _, shift in ipairs({ 16, 8, 0 }) do
    local v = ch(a, shift) + (ch(b, shift) - ch(a, shift)) * t
    out = out + math.floor(v + 0.5) * 2 ^ shift
  end
  return out
end

-- MacsLogo1..8, from the palette's blue to its purple.
local function gradient()
  local p = require("macs.palette")
  local from, to = tonumber(p.base0D:sub(2), 16), tonumber(p.base0E:sub(2), 16)
  for i = 1, STEPS do
    vim.api.nvim_set_hl(0, "MacsLogo" .. i, { fg = mix(from, to, (i - 1) / (STEPS - 1)), bold = true })
  end
end

-- Whether to show the picture rather than the text.
function M.picture()
  return M.file ~= nil and Snacks.image.supports_terminal()
end

-- Fills buf with the text banner, coloured in vertical bands.
local function text(buf)
  gradient()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.banner)
  for row, line in ipairs(M.banner) do
    local cells = vim.fn.strchars(line)
    for c = 0, cells - 1 do
      local band = math.min(STEPS, math.floor(c / M.width * STEPS) + 1)
      local from = vim.str_byteindex(line, "utf-32", c)
      local to = vim.str_byteindex(line, "utf-32", c + 1)
      vim.api.nvim_buf_set_extmark(buf, ns, row - 1, from, { end_col = to, hl_group = "MacsLogo" .. band })
    end
  end
end

-- Opens the logo in a float anchored at a dashboard position, centred on a
-- column `width` cells wide. Returns the window; the caller closes it.
function M.open(parent, pos, width)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "win",
    win = parent,
    bufpos = { pos[1] - 1, 0 },
    row = 0,
    col = math.floor((width - M.width) / 2) + pos[2],
    width = M.width,
    height = M.height,
    focusable = false,
    noautocmd = true,
    style = "minimal",
    border = "none",
    zindex = Snacks.config.styles.dashboard.zindex + 1,
  })
  vim.w[win].macs_logo = true
  vim.wo[win].winhighlight = "NormalFloat:Normal"
  if M.picture() then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(("\n"):rep(M.height - 1), "\n"))
    Snacks.image.placement.new(buf, M.file, { inline = true, pos = { 1, 0 }, width = M.width, height = M.height })
  else
    text(buf)
  end
  vim.bo[buf].modifiable = false
  return win
end

-- A dashboard section that reserves the rows and draws the logo over them.
function M.section(opts)
  return function(dash)
    return {
      text = ("\n"):rep(M.height - 1),
      render = function(_, pos)
        local win = M.open(dash.win, pos, dash.opts.width)
        -- Closed at once, so a file opened over the start screen is never
        -- drawn with the logo still on top; deferred only if not allowed now.
        local function close()
          if not pcall(vim.api.nvim_win_close, win, true) then
            vim.schedule(function() pcall(vim.api.nvim_win_close, win, true) end)
          end
          return true
        end
        dash.on("UpdatePre", close, dash.augroup)
        dash.on("Closed", close, dash.augroup)
      end,
      padding = opts and opts.padding,
    }
  end
end

return M
