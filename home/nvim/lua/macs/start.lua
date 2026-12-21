-- The start screen: the logo, a Start card of keys, a Recent card of files
-- under the working directory, a Git card, the tip line and the footer. It is
-- one snacks dashboard section that reserves blank rows and draws everything
-- over them as overlay marks, each border and field at a fixed window column
-- of its own, so a glyph the terminal draws wider than nvim thinks cannot push
-- the borders out of line.
local flow = require("macs.flow")
local session = require("macs.session")

local M = {}

M.NS = vim.api.nvim_create_namespace("macs.start")

local START_W, RECENT_W, GAP = 28, 32, 3
local LOGO_W, LOGO_H = 64, 6
local RECENT = 6 -- rows of the Recent card, and keys 1-6
local BANDS, SHINE = 16, 8
local SEL = 32 -- steps of the selection bar's breath
local FRAME = 50 -- ms between frames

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
  set("MacsStartPillDim", { fg = p.base0D, bold = true })
  set("MacsStartFooter", { fg = mix(p.base05, p.base00, 0.5) })
  set("MacsTipCursor", { fg = p.base0E })
  -- The Git card's status letters; "clean" is green too.
  set("MacsGitM", { fg = p.base0A, bold = true })
  set("MacsGitA", { fg = p.base0B, bold = true })
  set("MacsGitU", { fg = p.base08, bold = true })
  -- guicursor in this group hides the cursor (blend 100, see :h tui-cursor).
  set("MacsStartHidden", { blend = 100, nocombine = true })
  -- The selected row's bar breathes from base01 faded 55% into the background
  -- (step 0) up to base01 (step 31), eased.
  for i = 0, SEL - 1 do
    local bg = mix(mix(p.base01, p.base00, 0.55), p.base01, 0.5 - 0.5 * math.cos(i / (SEL - 1) * math.pi))
    set("MacsStartSel" .. i, { bg = bg })
    set("MacsStartSelText" .. i, { fg = p.base05, bg = bg, bold = true })
    set("MacsStartSelIcon" .. i, { fg = p.base0E, bg = bg })
  end
  for band = 0, BANDS - 1 do
    local base = mix(p.base0D, p.base0E, band / (BANDS - 1))
    for j = 0, SHINE - 1 do
      set(("MacsShine%d_%d"):format(band, j), { fg = mix(base, 0xffffff, j / (SHINE - 1) * 0.8), bold = true })
    end
  end
end

local defined = false
local function ensure()
  if not defined then
    defined = true
    define()
  end
end

require("macs.tips").setup()
local augroup = vim.api.nvim_create_augroup("macs.start", { clear = true })
vim.api.nvim_create_autocmd("ColorScheme", {
  group = augroup,
  callback = function()
    defined = true
    define()
  end,
})

local START_TEXT = START_W - 11 -- cells an entry's text may use

-- The longest start or end of s that fits in cells display cells.
local function head(s, cells)
  local out = ""
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    if vim.fn.strdisplaywidth(out .. ch) > cells then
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
    if vim.fn.strdisplaywidth(chars[i] .. out) > cells then
      break
    end
    out = chars[i] .. out
  end
  return out
end

-- The restore entry's label for another directory, in width cells: the whole
-- path if it fits, else …/ and as many trailing components as fit, else, as a
-- last resort, the last component cut at its end with ….
local function restore_label(dir, width)
  local prefix, path = "Restore ", vim.fn.fnamemodify(dir, ":~")
  local dw = vim.fn.strdisplaywidth
  if dw(prefix .. path) <= width then
    return prefix .. path
  end
  local parts = vim.split(path, "/", { trimempty = true })
  local label
  for n = 1, #parts do
    local tailpath = "…/" .. table.concat(parts, "/", #parts - n + 1)
    if dw(prefix .. tailpath) > width then
      break
    end
    label = tailpath
  end
  return prefix .. (label or head(parts[#parts] or path, width - dw(prefix) - 1) .. "…")
end

-- How many terminals have a job still running.
local function running_terminals()
  local n = 0
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local job = vim.bo[buf].buftype == "terminal" and vim.b[buf].terminal_job_id
    if job and vim.fn.jobwait({ job }, 0)[1] == -1 then
      n = n + 1
    end
  end
  return n
end

-- The Start card's entries, in order.
function M.entries()
  local out = {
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
  local choice = session.choice(vim.uv.cwd() or "")
  if choice then
    table.insert(out, #out, {
      key = "s",
      icon = "\u{f099b}",
      text = choice.here and "Restore session" or restore_label(choice.cwd, START_TEXT),
      -- The screen goes first, so the session's windows replace it cleanly; a
      -- session that cannot be read leaves the screen drawn again.
      action = function()
        -- Reading a session wipes every buffer, running terminals included.
        local running = running_terminals()
        if
          running > 0
          and vim.fn.confirm(
            ("Restoring the session closes %d running terminal(s). Continue?"):format(running),
            "&Restore\n&Cancel",
            2
          ) ~= 1
        then
          return
        end
        local s = M.release()
        local ok = session.restore(choice.cwd)
        if not ok and s and vim.api.nvim_buf_is_valid(s.buf) and vim.api.nvim_win_is_valid(s.win) then
          s.dash:update()
        end
      end,
    })
  end
  return out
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

-- Parses `git status --porcelain=v1 --branch -z`: the branch, how far it is
-- ahead and behind, and each changed file's status letter and path. With -z
-- entries end in NUL and paths are never quoted; a rename or copy is followed
-- by an entry of its own holding the old path.
local function parse(out)
  local entries = vim.split(out, "\0", { plain = true, trimempty = true })
  local head = (entries[1] or ""):match("^## (.*)$")
  if not head then
    return nil
  end
  local track = head:match("%[(.*)%]$") or ""
  local branch = head:match("^No commits yet on (.+)$") or head:match("^Initial commit on (.+)$") or head
  if branch:match("^HEAD %(no branch%)") then
    branch = "HEAD"
  else
    branch = branch:match("^(.-)%.%.%.") or branch:match("^%S+")
  end
  local status = {
    branch = branch,
    ahead = tonumber(track:match("ahead (%d+)")) or 0,
    behind = tonumber(track:match("behind (%d+)")) or 0,
    files = {},
  }
  local i = 2
  while i <= #entries do
    local xy, path = entries[i]:sub(1, 2), entries[i]:sub(4)
    if xy:find("[RC]") and entries[i + 1] then
      path = entries[i + 1] .. " -> " .. path
      i = i + 1
    end
    table.insert(status.files, { status = xy == "??" and "?" or vim.trim(xy):sub(1, 1), path = path })
    i = i + 1
  end
  return status
end

-- Runs git status in cwd, off the main loop, and calls cb on it with the
-- parsed status, or nil when cwd is not in a repo or git fails.
function M.git_status(cwd, cb)
  local cmd = { "git", "--no-optional-locks", "status", "--porcelain=v1", "--branch", "-z" }
  local ok = pcall(vim.system, cmd, { cwd = cwd, text = true }, function(out)
    vim.schedule(function()
      cb(out.code == 0 and parse(out.stdout or "") or nil)
    end)
  end)
  if not ok then
    vim.schedule(function()
      cb(nil)
    end)
  end
end

local state -- the live screen, nil when closed
local player -- the tip line, kept while the screen is open
local kept -- what a re-layout keeps of the screen before it: { sel }
-- The Git card's source, kept across re-layouts and dropped on Closed: cwd;
-- known once the first status came back; status, nil outside a repo; since,
-- the hrtime the running refresh started; at, when the last one started.
local repo
local epoch = vim.uv.hrtime() -- the animations' clock starts here

function M.current()
  return state
end

-- Draws one mark; into, if given, collects its id for an animated layer.
local function put(s, row, col, chunks, priority, into)
  local id = vim.api.nvim_buf_set_extmark(s.buf, M.NS, s.top + row, 0, {
    virt_text = chunks,
    virt_text_win_col = col,
    virt_text_pos = "overlay",
    priority = priority or 100,
  })
  if into then
    table.insert(into, id)
  end
end

-- Removes an animated layer's marks and returns it, empty, to draw again.
local function layer(s, name)
  for _, id in ipairs(s.marks[name]) do
    vim.api.nvim_buf_del_extmark(s.buf, M.NS, id)
  end
  s.marks[name] = {}
  return s.marks[name]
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

-- One card row: key pill, icon and text, each at its own column. With b set
-- the row is selected: a bar of breath step b behind it, and the pill filled
-- if full.
local function entry(s, it, into, b, full)
  local row, col = it.row, it.col
  local icon_hl, text = "MacsStartIcon", it.text
  if b then
    put(s, row, col + 1, { { (" "):rep(it.width - 2), "MacsStartSel" .. b } }, 95, into)
    icon_hl, text = "MacsStartSelIcon" .. b, {}
    for i, chunk in ipairs(it.text) do
      text[i] = { chunk[1], "MacsStartSelText" .. b }
    end
  end
  put(s, row, col + 2, { { " " .. it.key .. " ", full and "MacsStartPill" or "MacsStartPillDim" } }, 120, into)
  if it.icon ~= "" then
    put(s, row, col + 6, { { it.icon, icon_hl } }, 120, into)
  end
  put(s, row, col + 9, text, 120, into)
end

-- Every row of both cards; the bar is drawn on the rows within one of shown.
local function selection(s, t)
  local into = layer(s, "sel")
  local breath = math.floor((0.5 + 0.5 * math.sin(t * 2 * math.pi / 2.4)) * (SEL - 1) + 0.5)
  for i, it in ipairs(s.items) do
    local d = math.abs(s.shown - i)
    if d < 1 then
      entry(s, it, into, math.floor(breath * (1 - d)), d < 0.5)
    else
      entry(s, it, into)
    end
  end
end

local banner -- the banner split into characters
local function logo(s, t)
  if not banner then
    banner = {}
    for r, line in ipairs(vim.g.macs_banner or {}) do
      banner[r] = vim.fn.split(line, "\\zs")
    end
  end
  -- Every 6 s a white band sweeps across in 0.9 s; between sweeps the logo
  -- stands still and keeps its marks.
  local cycle = t % 6
  local shining = cycle < 0.9
  if not (shining or s.shone or #s.marks.logo == 0) then
    return
  end
  s.shone = shining
  local into = layer(s, "logo")
  for r, chars in ipairs(banner) do
    local chunks = {}
    for c, ch in ipairs(chars) do
      c = c - 1
      local j = 0
      if shining then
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
    put(s, s.layout.rows.logo + r - 1, s.layout.logo_col, chunks, 100, into)
  end
end

-- The tip line, centred, with its cursor: steady while typing, blinking at
-- 1 Hz while the line is held. It keeps its cell when it is off, or the line
-- would be centred anew with every blink.
local function tip(s, t)
  local into = layer(s, "tip")
  local chunks = player:chunks()
  local on = not player:holding() or math.floor(t * 2) % 2 == 0
  table.insert(chunks, { on and "▏" or " ", "MacsTipCursor" })
  local w = 0
  for _, c in ipairs(chunks) do
    w = w + vim.fn.strdisplaywidth(c[1])
  end
  put(s, s.layout.rows.tip, math.max(0, math.floor((s.layout.cols - w) / 2)), chunks, 120, into)
end

-- Redraws the animated rows only: logo, card rows and tip.
local function paint(s, t)
  if s.layout.logo then
    logo(s, t)
  end
  selection(s, t)
  tip(s, t)
end

-- The footer's clock; a tick redraws the footer when it changes.
function M.clock()
  return os.date("%H:%M")
end

local function footer(s)
  -- Measured once, so a redraw does not make it grow.
  if not vim.g.macs_started_ms then
    vim.g.macs_started_ms = math.floor((vim.uv.hrtime() - vim.g.macs_start_ns) / 1e6 + 0.5)
  end
  local host = (vim.uv.os_gethostname() or ""):match("^[^.]+") or ""
  s.clock = M.clock()
  local text = ("%s · started in %d ms · %s"):format(host, vim.g.macs_started_ms, s.clock)
  local col = math.max(0, math.floor((s.layout.cols - vim.fn.strdisplaywidth(text)) / 2))
  put(s, s.layout.rows.footer, col, { { text, "MacsStartFooter" } }, 120, layer(s, "footer"))
end

local function now()
  return (vim.uv.hrtime() - epoch) / 1e9
end

local GIT_HL = { M = "MacsGitM", A = "MacsGitA", ["?"] = "MacsGitU", D = "MacsGitU", U = "MacsGitU" }

-- Appends text to chunks, joining it to the last chunk if the group matches.
local function add(chunks, text, group)
  local last = chunks[#chunks]
  if last and last[2] == group then
    last[1] = last[1] .. text
  else
    chunks[#chunks + 1] = { text, group }
  end
end

-- The Git card's title and its one row of changes: as many files as fit in
-- width cells, then +n more.
local function git_view(status, width)
  local dw = vim.fn.strdisplaywidth
  local title = "Git · " .. status.branch
  if status.ahead > 0 then
    title = title .. " ↑" .. status.ahead
  end
  if status.behind > 0 then
    title = title .. " ↓" .. status.behind
  end
  -- The top border keeps a corner and a dash on either side of the title.
  if dw(title) > width - 2 then
    while dw(title) > width - 3 do
      title = vim.fn.strcharpart(title, 0, vim.fn.strchars(title) - 1)
    end
    title = title .. "…"
  end
  if #status.files == 0 then
    return title, { { "clean", "MacsGitA" } }
  end
  local row, used, shown = {}, 0, 0
  for i, f in ipairs(status.files) do
    local w = (i > 1 and 3 or 0) + 2 + dw(f.path)
    local left = #status.files - i
    local more = left > 0 and 3 + dw(("+%d more"):format(left)) or 0
    if used + w + more > width then
      break
    end
    if i > 1 then
      add(row, "   ", "MacsStartText")
    end
    add(row, f.status, GIT_HL[f.status] or "MacsGitM")
    add(row, " " .. f.path, "MacsStartText")
    used, shown = used + w, i
  end
  if shown < #status.files then
    add(row, (shown > 0 and "   " or "") .. ("+%d more"):format(#status.files - shown), "MacsStartDir")
  end
  return title, row
end

-- The Git card, a layer of its own. With t set its border flows: cell i,
-- counted clockwise from the top-left corner, takes flow.group(i, perim, t).
local function gitcard(s, t)
  local L = s.layout
  local into = layer(s, "git")
  local row, col, w = L.rows.git, L.left, L.width
  local perim = 2 * w + 2
  local function hl(i)
    return t and flow.group(i, perim, t) or "MacsStartBorder"
  end
  local tw = vim.fn.strdisplaywidth(s.git_title)
  local top = {}
  add(top, "╭", hl(0))
  add(top, "─", hl(1))
  add(top, " ", hl(2))
  add(top, s.git_title, "MacsStartTitle")
  add(top, " ", hl(3 + tw))
  for k = 4 + tw, w - 2 do
    add(top, "─", hl(k))
  end
  add(top, "╮", hl(w - 1))
  local bottom = {}
  for k = 0, w - 1 do
    add(bottom, k == 0 and "╰" or k == w - 1 and "╯" or "─", hl(2 * w - k))
  end
  put(s, row, col, top, 100, into)
  put(s, row + 1, col, { { "│", hl(2 * w + 1) }, { (" "):rep(w - 2), "MacsStartText" } }, 90, into)
  put(s, row + 1, col + w - 1, { { "│", hl(w) } }, 110, into)
  put(s, row + 1, col + 2, s.git_row, 120, into)
  put(s, row + 2, col, bottom, 100, into)
end

-- The rows j and k move over: Start's entries, then the recent files.
local function items(s)
  local L, out = s.layout, {}
  for i, e in ipairs(s.entries) do
    table.insert(out, {
      row = L.rows.cards + i,
      col = L.left,
      width = START_W,
      key = e.key,
      icon = e.icon,
      text = { { e.text, "MacsStartText" } },
      run = e.action,
    })
  end
  if L.recent then
    for i, file in ipairs(s.files) do
      table.insert(out, {
        row = L.rows.recent + i,
        col = L.recent_col,
        width = L.recent_width,
        key = tostring(i),
        icon = vim.trim(Snacks.util.icon(file, "file") or ""),
        text = M.format_file(file, L.recent_width - 11),
        run = function()
          vim.cmd.edit(vim.fn.fnameescape(file))
        end,
      })
    end
  end
  return out
end

local function draw(s)
  local L = s.layout
  vim.api.nvim_buf_clear_namespace(s.buf, M.NS, 0, -1)
  s.marks = { logo = {}, sel = {}, tip = {}, footer = {}, git = {} }
  frame(s, L.rows.cards, L.left, START_W, L.inner + 2, "Start")
  if L.recent then
    frame(s, L.rows.recent, L.recent_col, L.recent_width, L.recent_inner + 2, "Recent")
    if #s.files == 0 then
      put(s, L.rows.recent + 1, L.recent_col + 2, { { "Nothing here yet", "MacsStartDir" } }, 120)
    end
  end
  if L.git and s.repo.status then
    s.git_title, s.git_row = git_view(s.repo.status, L.width - 4)
    gitcard(s)
  end
  footer(s)
  paint(s, now())
end

-- Whether the screen's window shows it in the current tab.
local function visible(s)
  return vim.api.nvim_win_is_valid(s.win)
    and vim.api.nvim_win_get_buf(s.win) == s.buf
    and vim.api.nvim_win_get_tabpage(s.win) == vim.api.nvim_get_current_tabpage()
end

local function pause(s)
  if s.timer and not s.timer:is_closing() then
    s.timer:stop()
  end
end

local function stop(s)
  if s.timer and not s.timer:is_closing() then
    s.timer:stop()
    s.timer:close()
  end
end

-- Starts a git status for the screen's directory unless one is running.
-- When it comes back: a card appearing or going re-lays out the screen, the
-- way a resize does; a changed status repaints the card; a card whose border
-- flowed gets its plain border back. Nothing is touched once the screen is
-- closed or shows another directory.
local function refresh()
  local r = repo
  if not r or r.since then
    return
  end
  r.since, r.at = vim.uv.hrtime(), now()
  M.git_status(r.cwd, function(status)
    if repo ~= r then
      return
    end
    r.since = nil
    local changed = not r.known or not vim.deep_equal(r.status, status)
    r.known, r.status = true, status
    local s = state
    if not s or s.repo ~= r or not vim.api.nvim_buf_is_valid(s.buf) then
      return
    end
    if (status ~= nil) ~= s.want_git then
      if vim.api.nvim_win_is_valid(s.win) then
        s.dash:update()
      end
    elseif s.layout.git and (changed or s.flowing) then
      if changed then
        s.git_title, s.git_row = git_view(status, s.layout.width - 4)
      end
      s.flowing = false
      gitcard(s)
    end
  end)
end

-- One frame: glide the bar, step the tip line, repaint, and time it.
local function animate(s)
  local start = vim.uv.hrtime()
  local dt = math.min(0.1, (start - s.last) / 1e9)
  s.last = start
  s.shown = s.shown + (s.sel - s.shown) * math.min(1, dt * 14)
  if math.abs(s.sel - s.shown) < 0.02 then
    s.shown = s.sel
  end
  player:tick(dt)
  local t = now()
  paint(s, t)
  if M.clock() ~= s.clock then
    footer(s)
  end
  -- The Git card's border flows while a refresh has run over 150 ms.
  local busy = s.repo.since ~= nil and start - s.repo.since > 150e6
  if s.layout.git and s.git_title and (busy or s.flowing) then
    s.flowing = busy
    gitcard(s, busy and t or nil)
  end
  if s.repo.at and t - s.repo.at >= 10 then
    refresh()
  end
  table.insert(s.costs, (vim.uv.hrtime() - start) / 1e6)
  if #s.costs > 20 then
    table.remove(s.costs, 1)
  end
  local sum = 0
  for _, ms in ipairs(s.costs) do
    sum = sum + ms
  end
  s.frame_ms = sum / #s.costs
end

-- A frame, if the screen is on show. A frame that fails stops the timer for
-- good, so the error is reported once and not 20 times a second.
local function tick(s)
  if state ~= s or not vim.api.nvim_buf_is_valid(s.buf) then
    return
  end
  if not visible(s) then
    pause(s)
    return
  end
  local ok, err = pcall(animate, s)
  if not ok then
    stop(s)
    vim.notify("start screen: " .. tostring(err), vim.log.levels.ERROR)
  end
end

-- Starts or resumes the screen's timer while it is on show.
local function run(s)
  if not s.timer then
    s.timer = vim.uv.new_timer()
    s.tick = vim.schedule_wrap(function()
      tick(s)
    end)
  end
  if visible(s) and not s.timer:is_closing() and not s.timer:is_active() then
    s.last = vim.uv.hrtime()
    s.timer:start(FRAME, FRAME, s.tick)
  end
end

-- The cursor is hidden while the start screen's window is current, and the
-- saved guicursor is put back as soon as it is not.
local saved_cursor
local function cursor()
  local s = state
  local on = s ~= nil
    and vim.api.nvim_win_is_valid(s.win)
    and vim.api.nvim_get_current_win() == s.win
    and vim.api.nvim_win_get_buf(s.win) == s.buf
  if on and not saved_cursor then
    saved_cursor = vim.o.guicursor
    vim.o.guicursor = (saved_cursor == "" and "" or saved_cursor .. ",") .. "n-v:MacsStartHidden"
  elseif not on and saved_cursor then
    vim.o.guicursor, saved_cursor = saved_cursor, nil
  end
end

-- One drawing's autocmds: the cursor and the timer follow the window, the tab
-- and git refresh. clear() deletes them with the drawing.
local function watch(s, group)
  local function add(events, fn)
    table.insert(s.autocmds, vim.api.nvim_create_autocmd(events, { group = group, callback = fn }))
  end
  add({ "WinEnter", "BufEnter", "TabEnter" }, function()
    cursor()
    if visible(s) then
      run(s)
    else
      pause(s)
    end
  end)
  add("FocusGained", function()
    if visible(s) then
      refresh()
    end
  end)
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
  local function move(by)
    s.sel = math.max(1, math.min(#s.items, s.sel + by))
  end
  for _, lhs in ipairs({ "j", "<Down>" }) do
    set(lhs, function() move(1) end)
  end
  for _, lhs in ipairs({ "k", "<Up>" }) do
    set(lhs, function() move(-1) end)
  end
  set("<CR>", function()
    s.items[s.sel].run()
  end)
  if s.layout.recent then
    for i, file in ipairs(s.files) do
      set(tostring(i), function()
        vim.cmd.edit(vim.fn.fnameescape(file))
      end)
    end
  end
end

-- Clears the marks, keys and timer of one drawing, at once, so nothing of it
-- is ever drawn over what replaces it.
local function clear(s)
  stop(s)
  for _, id in ipairs(s.autocmds) do
    pcall(vim.api.nvim_del_autocmd, id)
  end
  s.autocmds = {}
  if vim.api.nvim_buf_is_valid(s.buf) then
    vim.api.nvim_buf_clear_namespace(s.buf, M.NS, 0, -1)
    for _, lhs in ipairs(s.keys) do
      pcall(vim.keymap.del, "n", lhs, { buffer = s.buf })
    end
  end
  if state == s then
    state = nil
  end
  cursor()
end

-- Clears the live drawing, if any, for whatever is about to replace the
-- screen, and returns it.
function M.release()
  local s = state
  if s then
    clear(s)
  end
  return s
end

-- The dashboard section: blank rows the height of the layout, drawn over once
-- snacks has written its lines (writing them would move our marks).
function M.section()
  return function(dash)
    ensure()
    local cwd = vim.uv.cwd() or ""
    if not repo or repo.cwd ~= cwd then
      repo = { cwd = cwd, known = false }
    end
    -- No card until the first status says this is a repo.
    local want_git = repo.status ~= nil
    local layout = M.layout(dash._size.width, dash._size.height, { git = want_git, recent = RECENT })
    return {
      text = ("\n"):rep(layout.height - 1),
      render = function(_, pos)
        local s = {
          dash = dash,
          repo = repo,
          want_git = want_git,
          buf = dash.buf,
          win = dash.win,
          layout = layout,
          top = pos[1] - 1,
          entries = M.entries(),
          files = M.recent(cwd, RECENT),
          keys = {},
          autocmds = {},
          costs = {},
        }
        s.items = items(s)
        -- A re-layout keeps the selection, clamped to the rows it still has.
        s.sel = math.min(kept and kept.sel or 1, #s.items)
        s.shown = s.sel
        dash.on("UpdatePost", function()
          if vim.api.nvim_buf_is_valid(s.buf) then
            state = s
            player = player or require("macs.tips").new({ tips = require("macs.tips").from_keymaps() })
            draw(s)
            map(s)
            watch(s, dash.augroup)
            cursor()
            vim.schedule(function()
              if state == s then
                run(s)
              end
            end)
            if not s.repo.known then
              refresh()
            end
          end
          return true
        end, dash.augroup)
        dash.on("UpdatePre", function()
          kept = { sel = s.sel }
          clear(s)
          return true
        end, dash.augroup)
        dash.on("Closed", function()
          kept, player, repo = nil, nil, nil
          clear(s)
          return true
        end, dash.augroup)
      end,
    }
  end
end

return M
