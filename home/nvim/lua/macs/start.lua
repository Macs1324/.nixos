-- The start screen: the logo, a Start card of keys, a Recent card of files
-- under the working directory, a Git card, the tip line and the footer. It is
-- one snacks dashboard section that reserves blank rows and draws everything
-- over them as overlay marks, each border and field at a fixed window column
-- of its own, so a glyph the terminal draws wider than nvim thinks cannot push
-- the borders out of line.
local M = {}

M.NS = vim.api.nvim_create_namespace("macs.start")

local START_W, RECENT_W, GAP = 28, 32, 3
local LOGO_W, LOGO_H = 64, 6
local RECENT = 6 -- rows of the Recent card, and keys 1-6
local BANDS, SHINE = 16, 8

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

-- Every group the screen uses, from the palette. MacsShine<band>_<j>: the logo
-- runs blue to purple across 16 bands; j 0..7 is the shimmer, 7 nearest white.
local function define()
  local p = {}
  for k, v in pairs(require("macs.palette")) do
    p[k] = tonumber(v:sub(2), 16)
  end
  local function set(name, spec)
    vim.api.nvim_set_hl(0, name, spec)
  end
  set("MacsStartBorder", { fg = mix(p.base03, p.base00, 0.25) })
  set("MacsStartTitle", { fg = p.base0E, bold = true })
  set("MacsStartText", { fg = mix(p.base05, p.base00, 0.15) })
  set("MacsStartDir", { fg = mix(p.base05, p.base00, 0.5) })
  set("MacsStartIcon", { fg = p.base0D })
  set("MacsStartPill", { fg = p.base00, bg = p.base0D, bold = true })
  set("MacsStartPillDim", { fg = p.base0D, bg = mix(p.base01, p.base00, 0.4), bold = true })
  set("MacsStartFooter", { fg = mix(p.base05, p.base00, 0.5) })
  for band = 0, BANDS - 1 do
    local base = mix(p.base0D, p.base0E, band / (BANDS - 1))
    for j = 0, SHINE - 1 do
      set(("MacsShine%d_%d"):format(band, j), { fg = mix(base, 0xffffff, j / (SHINE - 1) * 0.8), bold = true })
    end
  end
end

define()
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("macs.start", { clear = true }),
  callback = define,
})

-- The Start card's entries, in order.
function M.entries()
  return {
    { key = "f", icon = "\u{f021e}", text = "Find file", action = function() Snacks.picker.files() end },
    { key = "w", icon = "\u{f0284}", text = "Find text", action = function() Snacks.picker.grep() end },
    { key = "p", icon = "\u{f401}", text = "Projects", action = function() Snacks.picker.projects() end },
    {
      key = "c",
      icon = "\u{f313}",
      text = "NixOS config",
      -- The same directory the projects picker lists, opened the same way.
      action = function()
        vim.cmd("cd " .. vim.fn.fnameescape(vim.fn.expand("~/.nixos")))
        Snacks.picker.files()
      end,
    },
    { key = "q", icon = "\u{f0206}", text = "Quit", action = function() vim.cmd("qa") end },
  }
end

-- Up to limit readable files from v:oldfiles under cwd, newest first.
function M.recent(cwd, limit)
  local root = vim.fs.normalize(cwd)
  root = root:sub(-1) == "/" and root or root .. "/"
  local out, seen = {}, {}
  for _, file in ipairs(vim.v.oldfiles) do
    file = vim.fs.normalize(file)
    if not seen[file] and file:sub(1, #root) == root and vim.fn.filereadable(file) == 1 then
      seen[file] = true
      table.insert(out, file)
      if #out >= limit then
        break
      end
    end
  end
  return out
end

-- A file relative to the working directory, its directory dimmed. Long paths
-- keep their file name and lose the middle.
function M.format_file(path, width)
  local name = vim.fn.fnamemodify(path, ":.")
  local dw = vim.fn.strdisplaywidth
  -- The longest start or end of s that fits in cells display cells.
  local function head(s, cells)
    local out = ""
    for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
      if dw(out .. ch) > cells then
        break
      end
      out = out .. ch
    end
    return out
  end
  local function tail(s, cells)
    local out = ""
    local chars = vim.fn.split(s, "\\zs")
    for i = #chars, 1, -1 do
      if dw(chars[i] .. out) > cells then
        break
      end
      out = chars[i] .. out
    end
    return out
  end
  if width and dw(name) > width then
    local file = vim.fn.fnamemodify(name, ":t")
    local keep = width - dw(file) - 2
    if keep > 0 then
      name = head(vim.fn.fnamemodify(name, ":h"), keep) .. "…/" .. file
    else
      name = "…" .. tail(file, width - 1)
    end
  end
  local dir, file = name:match("^(.*/)(.+)$")
  return dir and { { dir, "MacsStartDir" }, { file, "MacsStartText" } } or { { name, "MacsStartText" } }
end

-- Where everything goes in a window cols wide and lines tall (the height
-- snacks centres in). Rows
-- are counted from the top of the section. opts.git: whether a Git card is
-- possible; opts.recent: the Recent card's rows; opts.entries: the Start
-- card's. Sections go, logo first, then Git, then Recent, until it fits.
function M.layout(cols, lines, opts)
  opts = opts or {}
  local entries = opts.entries or #M.entries()
  local recent = opts.recent or RECENT
  local L = {
    stacked = cols < START_W + GAP + RECENT_W + 2,
    logo = lines >= 28 and cols >= LOGO_W + 2,
    git = opts.git and true or false,
    recent = true,
  }
  local function measure()
    -- Side by side, both cards are as tall as the taller.
    L.inner = (L.recent and not L.stacked) and math.max(entries, recent) or entries
    L.recent_inner = L.stacked and recent or L.inner
    local rows, h = {}, 0
    if L.logo then
      rows.logo, h = 0, LOGO_H + 1
    end
    rows.cards, h = h, h + L.inner + 2
    if L.recent then
      if L.stacked then
        rows.recent, h = h, h + recent + 2
      else
        rows.recent = rows.cards
      end
    end
    if L.git then
      rows.git, h = h, h + 3
    end
    rows.tip, rows.footer, h = h + 1, h + 3, h + 4
    L.rows, L.height = rows, h
  end
  measure()
  while L.height > lines - 2 do
    if L.logo then
      L.logo = false
    elseif L.git then
      L.git = false
    elseif L.recent then
      L.recent = false
    else
      break
    end
    measure()
  end
  L.width = (L.stacked or not L.recent) and START_W or START_W + GAP + RECENT_W
  L.left = math.max(0, math.floor((cols - L.width) / 2))
  L.recent_col = L.stacked and L.left or L.left + START_W + GAP
  L.recent_width = L.stacked and START_W or RECENT_W
  L.logo_col = math.max(0, math.floor((cols - LOGO_W) / 2))
  L.cols = cols
  return L
end

local state -- the live screen, nil when closed

function M.current()
  return state
end

local function put(s, row, col, chunks, priority)
  vim.api.nvim_buf_set_extmark(s.buf, M.NS, s.top + row, 0, {
    virt_text = chunks,
    virt_text_win_col = col,
    virt_text_pos = "overlay",
    priority = priority or 100,
  })
end

-- A rounded frame with a title, its inside blanked.
local function frame(s, row, col, width, height, title)
  local tw = vim.fn.strdisplaywidth(title)
  put(s, row, col, {
    { "╭─ ", "MacsStartBorder" },
    { title, "MacsStartTitle" },
    { " " .. ("─"):rep(width - 5 - tw) .. "╮", "MacsStartBorder" },
  })
  for r = 1, height - 2 do
    put(s, row + r, col, { { "│", "MacsStartBorder" }, { (" "):rep(width - 2), "MacsStartText" } }, 90)
    put(s, row + r, col + width - 1, { { "│", "MacsStartBorder" } }, 110)
  end
  put(s, row + height - 1, col, { { "╰" .. ("─"):rep(width - 2) .. "╯", "MacsStartBorder" } })
end

-- One card row: key pill, icon and text, each at its own column.
local function entry(s, row, col, key, icon, text)
  put(s, row, col + 2, { { " " .. key .. " ", "MacsStartPillDim" } }, 120)
  if icon ~= "" then
    put(s, row, col + 6, { { icon, "MacsStartIcon" } }, 120)
  end
  put(s, row, col + 9, text, 120)
end

local function logo(s, t)
  local banner = vim.g.macs_banner or {}
  for r, line in ipairs(banner) do
    local chunks = {}
    for c, ch in ipairs(vim.fn.split(line, "\\zs")) do
      c = c - 1
      local j = 0
      local cycle = t % 6
      if cycle < 0.9 then
        local centre = -10 + (LOGO_W + 20) * cycle / 0.9 - (r - 1) * 1.5
        j = math.max(0, SHINE - 1 - math.floor(math.abs(c - centre) / 1.2))
      end
      local group = ("MacsShine%d_%d"):format(math.min(BANDS - 1, math.floor(c / LOGO_W * BANDS)), j)
      local last = chunks[#chunks]
      if last and last[2] == group then
        last[1] = last[1] .. ch
      else
        chunks[#chunks + 1] = { ch, group }
      end
    end
    put(s, s.layout.rows.logo + r - 1, s.layout.logo_col, chunks)
  end
end

local function footer(s)
  -- Measured once, so a redraw does not make it grow.
  if not vim.g.macs_started_ms then
    vim.g.macs_started_ms = math.floor((vim.uv.hrtime() - vim.g.macs_start_ns) / 1e6 + 0.5)
  end
  local host = (vim.uv.os_gethostname() or ""):match("^[^.]+") or ""
  local text = ("%s · started in %d ms · %s"):format(host, vim.g.macs_started_ms, os.date("%H:%M"))
  local col = math.max(0, math.floor((s.layout.cols - vim.fn.strdisplaywidth(text)) / 2))
  put(s, s.layout.rows.footer, col, { { text, "MacsStartFooter" } }, 120)
end

local function draw(s)
  local L = s.layout
  vim.api.nvim_buf_clear_namespace(s.buf, M.NS, 0, -1)
  if L.logo then
    logo(s, 0)
  end
  frame(s, L.rows.cards, L.left, START_W, L.inner + 2, "Start")
  for i, e in ipairs(s.entries) do
    entry(s, L.rows.cards + i, L.left, e.key, e.icon, { { e.text, "MacsStartText" } })
  end
  if L.recent then
    local col, width = L.recent_col, L.recent_width
    frame(s, L.rows.recent, col, width, L.recent_inner + 2, "Recent")
    if #s.files == 0 then
      put(s, L.rows.recent + 1, col + 2, { { "Nothing here yet", "MacsStartDir" } }, 120)
    end
    for i, file in ipairs(s.files) do
      local icon = Snacks.util.icon(file, "file")
      entry(s, L.rows.recent + i, col, tostring(i), vim.trim(icon or ""), M.format_file(file, width - 11))
    end
  end
  footer(s)
end

-- Our buffer-local keys: each entry's own, and 1-6 for the recent files.
local function map(s)
  local function set(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = s.buf, nowait = true, desc = "Start screen" })
    table.insert(s.keys, lhs)
  end
  for _, e in ipairs(s.entries) do
    set(e.key, e.action)
  end
  if s.layout.recent then
    for i, file in ipairs(s.files) do
      set(tostring(i), function()
        vim.cmd.edit(vim.fn.fnameescape(file))
      end)
    end
  end
end

-- Clears the marks and keys of one drawing, at once, so nothing of it is ever
-- drawn over what replaces it.
local function clear(s)
  if vim.api.nvim_buf_is_valid(s.buf) then
    vim.api.nvim_buf_clear_namespace(s.buf, M.NS, 0, -1)
    for _, lhs in ipairs(s.keys) do
      pcall(vim.keymap.del, "n", lhs, { buffer = s.buf })
    end
  end
  if state == s then
    state = nil
  end
end

-- The dashboard section: blank rows the height of the layout, drawn over once
-- snacks has written its lines (writing them would move our marks).
function M.section()
  return function(dash)
    local cwd = vim.uv.cwd() or ""
    local layout = M.layout(dash._size.width, dash._size.height, { git = false, recent = RECENT })
    return {
      text = ("\n"):rep(layout.height - 1),
      render = function(_, pos)
        local s = {
          buf = dash.buf,
          win = dash.win,
          layout = layout,
          top = pos[1] - 1,
          sel = 1,
          entries = M.entries(),
          files = M.recent(cwd, RECENT),
          keys = {},
        }
        dash.on("UpdatePost", function()
          if vim.api.nvim_buf_is_valid(s.buf) then
            state = s
            draw(s)
            map(s)
          end
          return true
        end, dash.augroup)
        local function close()
          clear(s)
          return true
        end
        dash.on("UpdatePre", close, dash.augroup)
        dash.on("Closed", close, dash.augroup)
      end,
    }
  end
end

return M
