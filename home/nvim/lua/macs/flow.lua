-- A colour that flows around a frame, blue to purple to cyan and back, one lap
-- every two seconds. Used to mark busy things: float borders and the git card.
local M = {}

M.STEPS = 48
local LAP = 2 -- seconds
local TICK = 50 -- ms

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

-- MacsFlow0..47: three legs of 16 steps, base0D to base0E to base0C to base0D.
local function define()
  local p = require("macs.palette")
  local stops = {}
  for _, slot in ipairs({ "base0D", "base0E", "base0C", "base0D" }) do
    table.insert(stops, tonumber(p[slot]:sub(2), 16))
  end
  local leg = M.STEPS / 3
  for i = 0, M.STEPS - 1 do
    local n = math.floor(i / leg)
    local fg = mix(stops[n + 1], stops[n + 2], (i - n * leg) / leg)
    vim.api.nvim_set_hl(0, "MacsFlow" .. i, { fg = fg, bold = true })
  end
end

function M.setup()
  define()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("macs.flow", { clear = true }),
    callback = define,
  })
end

-- The group for border cell i (0-based, clockwise) of a frame of perim cells.
function M.group(i, perim, t)
  return "MacsFlow" .. math.floor(((i / perim - t / LAP) % 1) * M.STEPS)
end

local CHARS = {
  rounded = { "╭", "─", "╮", "│", "╯", "─", "╰", "│" },
  single = { "┌", "─", "┐", "│", "┘", "─", "└", "│" },
  double = { "╔", "═", "╗", "║", "╝", "═", "╚", "║" },
  solid = { "█", "█", "█", "█", "█", "█", "█", "█" },
}

-- tl, top, tr, right, br, bottom, bl, left
local function border_chars(border)
  if type(border) == "table" then
    local out = {}
    for i = 1, 8 do
      local c = border[(i - 1) % #border + 1]
      out[i] = type(c) == "table" and c[1] or c
    end
    return out
  end
  return CHARS[border] or CHARS.rounded
end

local ns = vim.api.nvim_create_namespace("macs.flow")

-- Opens four one-cell-thick floats over win's outer border and animates them.
-- Returns stop(), which closes them and the timer.
function M.overlay(win)
  local cfg = vim.api.nvim_win_get_config(win)
  local float = cfg.relative ~= ""
  local bordered = float and cfg.border ~= nil and cfg.border ~= "none" and cfg.border ~= ""
  local pos = vim.api.nvim_win_get_position(win)
  local w, h = vim.api.nvim_win_get_width(win), vim.api.nvim_win_get_height(win)
  local top, left = pos[1], pos[2]
  if bordered then
    top, left, w, h = top - 1, left - 1, w + 2, h + 2
  end
  local chars = border_chars(bordered and cfg.border or "rounded")
  local zindex = (float and cfg.zindex or 50) + 1

  -- Cells run clockwise from the top left: top row, right side, bottom row
  -- (right to left), left side (bottom to top). Sides exclude the corners.
  local sides = h - 2
  local perim = 2 * w + 2 * sides
  local parts = {
    { row = top, col = left, width = w, height = 1, first = 0, dir = 1 },
    { row = top + 1, col = left + w - 1, width = 1, height = sides, first = w, dir = 1 },
    { row = top + h - 1, col = left, width = w, height = 1, first = w + sides + w - 1, dir = -1 },
    { row = top + 1, col = left, width = 1, height = sides, first = perim - 1, dir = -1 },
  }

  local wins = {}
  for n, part in ipairs(parts) do
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    local lines = {}
    if part.height == 1 then
      local row = {}
      for c = 1, part.width do
        row[c] = c == 1 and chars[n == 1 and 1 or 7] or c == part.width and chars[n == 1 and 3 or 5] or chars[n == 1 and 2 or 6]
      end
      lines[1] = table.concat(row)
    else
      for r = 1, part.height do
        lines[r] = chars[n == 2 and 4 or 8]
      end
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    part.buf = buf
    local f = vim.api.nvim_open_win(buf, false, {
      relative = "editor",
      row = part.row,
      col = part.col,
      width = part.width,
      height = part.height,
      focusable = false,
      noautocmd = true,
      style = "minimal",
      border = "none",
      zindex = zindex,
    })
    vim.w[f].macs_flow = true
    table.insert(wins, f)
  end

  local function paint()
    local t = vim.uv.hrtime() / 1e9
    for _, part in ipairs(parts) do
      if vim.api.nvim_buf_is_valid(part.buf) then
        local count = part.height == 1 and part.width or part.height
        vim.api.nvim_buf_clear_namespace(part.buf, ns, 0, -1)
        for k = 0, count - 1 do
          local i = (part.first + part.dir * k) % perim
          local row, col = 0, k
          if part.height > 1 then
            row, col = k, 0
          end
          local line = vim.api.nvim_buf_get_lines(part.buf, row, row + 1, false)[1]
          local width = #vim.fn.strcharpart(line, col, 1)
          local from = vim.str_byteindex(line, "utf-32", col)
          vim.api.nvim_buf_set_extmark(part.buf, ns, row, from, {
            end_col = from + width,
            hl_group = M.group(i, perim, t),
          })
        end
      end
    end
  end

  local timer = vim.uv.new_timer()
  local stopped = false
  local autocmd
  local function stop()
    if stopped then
      return
    end
    stopped = true
    timer:stop()
    timer:close()
    if autocmd then
      pcall(vim.api.nvim_del_autocmd, autocmd)
    end
    for _, f in ipairs(wins) do
      if vim.api.nvim_win_is_valid(f) then
        pcall(vim.api.nvim_win_close, f, true)
      end
    end
  end

  autocmd = vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      vim.schedule(stop)
    end,
  })
  paint()
  timer:start(TICK, TICK, vim.schedule_wrap(function()
    if not stopped then
      paint()
    end
  end))
  return stop
end

return M
