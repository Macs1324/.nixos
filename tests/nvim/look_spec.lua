local T = require("helpers")
-- The palette this editor was built with (generated from Stylix).
local p = require("macs.palette")

local function hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

local function fg(name)
  return hl(name).fg
end

local function rgb(hex)
  return tonumber(hex:sub(2), 16)
end

-- The groups the editor strips of their background, plus the others it owns.
local TRANSPARENT = {
  "LineNr", "LineNrAbove", "LineNrBelow", "CursorLineNr",
  "CursorLine", "CursorLineSign", "CursorLineFold",
  "SignColumn", "FoldColumn",
  "StatusLine", "StatusLineNC", "WinBar", "WinBarNC",
  "TabLine", "TabLineFill", "TabLineSel",
  "MiniTablineCurrent", "MiniTablineVisible", "MiniTablineHidden",
  "MiniTablineTrunc",
  "GitSignsAdd", "GitSignsChange", "GitSignsDelete", "GitSignsUntracked",
}
local BORDERS = { "FloatBorder", "SnacksPickerBorder", "BlinkCmpMenuBorder", "NoiceCmdlinePopupBorder" }

-- Everything the look defines, as one comparable snapshot.
local function snapshot()
  local out = { name = vim.g.colors_name, Normal = hl("Normal"), FloatTitle = hl("FloatTitle") }
  for _, g in ipairs(TRANSPARENT) do out[g] = hl(g) end
  for _, g in ipairs(BORDERS) do out[g] = hl(g) end
  return out
end

T.test("the colorscheme is named stylix", function()
  T.eq(vim.g.colors_name, "stylix")
end)

T.test("float borders share one colour, base03", function()
  for _, g in ipairs(BORDERS) do
    T.eq({ g, fg(g) }, { g, rgb(p.base03) })
  end
end)

T.test("float titles use base0E", function()
  T.eq(fg("FloatTitle"), rgb(p.base0E))
end)

T.test("floats are as transparent as the editor", function()
  T.eq(hl("NormalFloat").bg, hl("Normal").bg)
  T.eq(hl("FloatBorder").bg, nil)
end)

T.test("gutter, statusline and tabline have no background", function()
  for _, g in ipairs(TRANSPARENT) do
    T.eq({ g, hl(g).bg }, { g, nil })
  end
  T.eq(hl("CursorLineNr").bold, true)
end)

T.test("switching away and back restores the look", function()
  local before = snapshot()
  vim.cmd.colorscheme("habamax")
  T.eq(vim.g.colors_name, "habamax")
  assert(not vim.deep_equal(snapshot(), before), "habamax changed nothing")
  vim.cmd.colorscheme("stylix")
  T.eq(snapshot(), before)
end)

T.test("virt-column is gone", function()
  T.eq(package.loaded["virt-column"], nil)
  T.eq(pcall(require, "virt-column"), false)
end)

T.test("lualine shows the planned sections", function()
  local s = require("lualine").get_config().sections
  T.eq(s.lualine_a, { "mode" })
  T.eq(s.lualine_b, { "branch", "diff" })
  T.eq(#s.lualine_c, 0)
  T.eq(#s.lualine_x, 3)
  T.eq(#s.lualine_z, 1)
end)

T.test("the lualine LSP component names the attached clients", function()
  local x = require("lualine").get_config().sections.lualine_x
  local component = x[2]
  T.eq(type(component), "function")
  T.eq(component(), "")
  -- An in-process server that only answers initialize.
  local function fake_server()
    return {
      request = function(method, _, callback)
        if method == "initialize" then
          callback(nil, { capabilities = {} })
        end
        return true, 1
      end,
      notify = function() return true end,
      is_closing = function() return false end,
      terminate = function() end,
    }
  end
  local id = vim.lsp.start({ name = "fake-ls", cmd = fake_server, root_dir = vim.fn.getcwd() }, { bufnr = 0 })
  T.wait(2000, function() return component() ~= "" end)
  T.eq(component(), "fake-ls")
  vim.lsp.stop_client(id, true)
end)

-- Headless nvim draws nothing, so the ruler is tested in a child that has a UI
-- attached. Returns the rpc channel; the child lives until the spec exits.
local function child_with_ui(env, ui)
  local chan = vim.fn.jobstart({ T.nvim_bin(), "--embed", "--headless" }, { rpc = true, env = env })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 120, 40, ui or {})
  local ready = T.wait(20000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  assert(ready, "the child never finished starting")
  return chan
end

local function exec(chan, code, ...)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, { ... })
end

-- A Markdown file with Nix and Rust code blocks, open in the child.
local OPEN_MARKDOWN = [[
  local lines = {}
  for i = 1, 40 do
    table.insert(lines, ("# Heading %d and some prose that is fairly long to reach past the eightieth column of it"):format(i))
    table.insert(lines, "")
    table.insert(lines, "```nix")
    table.insert(lines, "{ pkgs, ... }: { environment.systemPackages = [ pkgs.git ]; }")
    table.insert(lines, "```")
    table.insert(lines, "```rust")
    table.insert(lines, "fn main() { let x: Vec<u8> = Vec::new(); println!(\"{:?}\", x); }")
    table.insert(lines, "```")
  end
  local file = vim.fn.tempname() .. ".md"
  vim.fn.writefile(lines, file)
  vim.cmd.edit(file)
  return vim.api.nvim_get_current_buf()
]]

T.test("the ruler draws on short lines only", function()
  local chan = child_with_ui()
  exec(chan, OPEN_MARKDOWN)
  local cell = exec(chan, [[
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, 3, false, { "short", "", ("x"):rep(100) })
    vim.cmd("redraw")
    local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    -- Screen cells count from 1, the text starts after the gutter, and the
    -- ruler sits just past the last column a line may fill.
    local col = info.wincol + info.textoff + require("macs.ruler").column
    local row = info.winrow
    return { vim.fn.screenstring(row, col), vim.fn.screenstring(row + 1, col), vim.fn.screenstring(row + 2, col) }
  ]])
  T.eq(cell[1], "│")
  T.eq(cell[2], "│")
  assert(cell[3] ~= "│", "a long line must not get a ruler")
  -- Not drawn in a buffer that is not a file.
  local scratch = exec(chan, [[
    vim.cmd("enew")
    vim.bo.buftype = "nofile"
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "short", "" })
    vim.cmd("redraw")
    local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    local col = info.wincol + info.textoff + 80
    return vim.fn.screenstring(info.winrow, col)
  ]])
  assert(scratch ~= "│", "a scratch buffer must not get a ruler")
  vim.fn.jobstop(chan)
end)

-- Runs code in the child without waiting on its reply, and fails the test if
-- it has not finished in `ms`: a stalled child must not hang the parent. The
-- code runs under pcall and its result goes through a file.
local function exec_bounded(chan, code, ms)
  local out = vim.fn.tempname()
  local wrapped = ([[
    local ok, result = pcall(function()
%s
    end)
    vim.fn.writefile({ vim.json.encode({ ok = ok, result = result }) }, %q)
  ]]):format(code, out)
  vim.rpcnotify(chan, "nvim_exec_lua", wrapped, {})
  local done = T.wait(ms, function() return vim.uv.fs_stat(out) ~= nil end)
  if not done then
    vim.fn.jobstop(chan)
    error(("the child did not finish within %d ms"):format(ms))
  end
  local r = vim.json.decode(table.concat(vim.fn.readfile(out), "\n"))
  assert(r.ok, "the child raised: " .. tostring(r.result))
  return r.result
end

T.test("the ruler survives 2000 random edits, undos and scrolls", function()
  local chan = child_with_ui()
  exec(chan, OPEN_MARKDOWN)
  local result = exec_bounded(chan, [=[
    local buf = vim.api.nvim_get_current_buf()
    vim.cmd("set undolevels=1000")
    math.randomseed(20261214)
    local words = { "x", "let y = 1;", "  ", "│", "ünï", string.rep("w", 90), "\t" }
    for _ = 1, 2000 do
      local kind = math.random(1, 6)
      local count = vim.api.nvim_buf_line_count(buf)
      local row = math.random(0, count - 1)
      if kind == 1 then
        local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
        local col = math.random(0, #line)
        -- Cut at a character boundary, as a typed edit would.
        if col < #line then col = col + vim.str_utf_start(line, col + 1) end
        -- Fences stay intact: an edit to a fence's info string can stall
        -- for minutes in Neovim's LanguageTree:is_valid once render-markdown
        -- has parsed every injection (also on master and with --clean; see
        -- the final fix report), with or without the ruler.
        if not vim.startswith(line, "```") then
          vim.api.nvim_buf_set_text(buf, row, col, row, col, { words[math.random(#words)] })
        end
      elseif kind == 2 then
        vim.api.nvim_buf_set_lines(buf, row, row, false, { words[math.random(#words)], "" })
      elseif kind == 3 and count > 20 then
        local last = math.min(row + math.random(1, 3), count)
        local doomed = vim.api.nvim_buf_get_lines(buf, row, last, false)
        local fenced = vim.iter(doomed):any(function(l) return vim.startswith(l, "```") end)
        if not fenced then vim.api.nvim_buf_set_lines(buf, row, last, false, {}) end
      elseif kind == 4 then
        vim.cmd("silent! undo")
      elseif kind == 5 then
        vim.api.nvim_win_set_cursor(0, { row + 1, 0 })
        vim.cmd("silent! normal! zt")
      else
        vim.cmd("silent! normal! " .. math.random(1, 5) .. (math.random() < 0.5 and "\5" or "\25"))
      end
      vim.cmd("redraw")
    end
    return vim.api.nvim_buf_is_valid(buf)
]=], 90000)
  T.eq(result, true)
  -- The provider is still alive: it would have been switched off by an error.
  local after = exec(chan, [[
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "short" })
    vim.cmd("redraw")
    local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    return {
      vim.fn.screenstring(info.winrow, info.wincol + info.textoff + 80),
      vim.fn.execute("messages"),
    }
  ]])
  T.eq(after[1], "│")
  assert(not after[2]:find("ecoration provider"), "a decoration provider failed:\n" .. after[2])
  vim.fn.jobstop(chan)
end)

-- Opens lines in a fresh file buffer of the child and returns the probe: the
-- screen cells at window text column `at` for the first rows of the window.
local PROBE = [[
  _G.probe = function(win, at, rows)
    local info = vim.fn.getwininfo(win)[1]
    local out = {}
    for i = 0, rows - 1 do
      out[#out + 1] = vim.fn.screenstring(info.winrow + i, info.wincol + info.textoff + at)
    end
    return out
  end
  _G.scan = function(win, row)
    local info = vim.fn.getwininfo(win)[1]
    for c = info.wincol + info.textoff, info.wincol + info.width - 1 do
      if vim.fn.screenstring(info.winrow + row, c) == "│" then return true end
    end
    return false
  end
  _G.open = function(lines)
    local file = vim.fn.tempname() .. ".txt"
    vim.fn.writefile(lines, file)
    vim.cmd.edit(file)
    vim.cmd("redraw")
    return vim.api.nvim_get_current_win()
  end
]]

local function ruler_child()
  local chan = child_with_ui()
  exec(chan, PROBE)
  return chan
end

T.test("the ruler follows a sideways scroll and hides when off screen", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    vim.o.wrap = false
    local win = open({ "short", "", ("x"):rep(300) })
    -- The cursor sits on the long line, so the scroll holds.
    vim.fn.winrestview({ lnum = 3, col = 30, leftcol = 10 })
    vim.cmd("redraw")
    local near = { probe(win, 70, 2), probe(win, 80, 2) }
    vim.fn.winrestview({ lnum = 3, col = 150, leftcol = 100 })
    vim.cmd("redraw")
    return { near, scan(win, 0) }
  ]])
  T.eq(r[1][1], { "│", "│" })
  assert(r[1][2][1] ~= "│", "the ruler stayed at screen column 80")
  T.eq(r[2], false)
  vim.fn.jobstop(chan)
end)

T.test("the ruler is quiet in a narrow window", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    local win = open({ "short", "" })
    vim.cmd("vsplit")
    vim.cmd("vertical resize 30")
    vim.cmd("redraw")
    local small = vim.api.nvim_get_current_win()
    return { scan(small, 0), vim.fn.execute("messages") }
  ]])
  T.eq(r[1], false)
  assert(not r[2]:find("rror"), r[2])
  vim.fn.jobstop(chan)
end)

T.test("the ruler measures tabs and wide characters by display width", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    vim.o.tabstop = 8
    local win = open({
      ("\t"):rep(10),         -- 80 columns: drawn
      ("\t"):rep(11),         -- 88 columns: not drawn
      ("字"):rep(40),         -- 80 columns, 120 bytes: drawn
      ("字"):rep(41),         -- 82 columns: not drawn
    })
    vim.cmd("redraw")
    return { scan(win, 0), scan(win, 1), scan(win, 2), scan(win, 3) }
  ]])
  T.eq(r, { true, false, true, false })
  vim.fn.jobstop(chan)
end)

T.test("the ruler copes with a NUL in the line", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    local win = open({ "short" })
    vim.v.errmsg = ""
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { "a\0b" })
    vim.cmd("redraw")
    return { vim.v.errmsg, scan(win, 0) }
  ]])
  T.eq(r, { "", true })
  vim.fn.jobstop(chan)
end)

T.test("the ruler draws on the line after a fold", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    local win = open({ "a", "b", "c", "d", "e" })
    vim.wo.foldmethod = "manual"
    vim.cmd("1,3fold")
    vim.cmd("redraw")
    return { scan(win, 1), vim.fn.execute("messages") }
  ]])
  T.eq(r[1], true)
  assert(not r[2]:find("rror"), r[2])
  vim.fn.jobstop(chan)
end)

T.test("the ruler stays out of floating windows", function()
  local chan = ruler_child()
  local r = exec(chan, [[
    open({ "short" })
    local buf = vim.api.nvim_create_buf(false, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "short", "short" })
    local float = vim.api.nvim_open_win(buf, false, {
      relative = "editor", row = 10, col = 0, width = 110, height = 2, border = "none",
    })
    vim.cmd("redraw")
    return { vim.bo[buf].buftype, scan(float, 0), scan(float, 1) }
  ]])
  T.eq(r, { "", false, false })
  vim.fn.jobstop(chan)
end)

T.test("the ruler keeps a colour under another colorscheme", function()
  vim.cmd.colorscheme("habamax")
  local ruler = vim.api.nvim_get_hl(0, { name = "MacsRuler", link = false })
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  vim.cmd.colorscheme("stylix")
  assert(ruler.fg, "MacsRuler has no colour under habamax")
  assert(ruler.fg ~= normal.fg, "MacsRuler is plain text under habamax")
end)

T.test("floats have rounded borders, one cell of title padding, and the tree none", function()
  local ROUNDED = { "╭", "─", "╮", "│", "╯", "─", "╰", "│" }
  -- A plain float picks the border up from 'winborder'.
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, false, { relative = "editor", row = 2, col = 2, width = 10, height = 2 })
  T.eq(vim.api.nvim_win_get_config(win).border, ROUNDED)
  vim.api.nvim_win_close(win, true)
  -- The completion menu.
  -- blink loads on InsertEnter; load it now.
  require("lz.n").trigger_load("blink.cmp")
  T.eq(require("blink.cmp.config").completion.menu.border, "rounded")
  -- A picker: its outer float is rounded and its title is " Title ".
  vim.api.nvim_exec_autocmds("UIEnter", {})
  Snacks.picker.pick("buffers")
  T.wait(3000, function() return Snacks.picker.get({ source = "buffers" })[1] ~= nil end)
  local picker = Snacks.picker.get({ source = "buffers" })[1]
  local box = vim.api.nvim_win_get_config(picker.layout.box_wins[1].win)
  T.eq(box.border, ROUNDED)
  local title = vim.iter(box.title):map(function(part) return part[1] end):join("")
  assert(title:find("^ %S.* $") and not title:find("^  ") and not title:find("  $"),
    ("title %q is not padded by one cell"):format(title))
  picker:close()
  -- The tree is a plain side window with no border.
  Snacks.explorer()
  T.wait(3000, function() return Snacks.picker.get({ source = "explorer" })[1] ~= nil end)
  local tree = Snacks.picker.get({ source = "explorer" })[1]
  T.eq(vim.api.nvim_win_get_config(tree.list.win.win).border, "none")
  tree:close()
end)

T.test("floats open without a dimmed backdrop", function()
  local win = Snacks.win({ position = "float", width = 10, height = 2, enter = false })
  T.eq(win.backdrop, nil)
  win:close()
  vim.api.nvim_exec_autocmds("UIEnter", {})
  Snacks.picker.pick("buffers")
  T.wait(3000, function() return Snacks.picker.get({ source = "buffers" })[1] ~= nil end)
  local picker = Snacks.picker.get({ source = "buffers" })[1]
  T.eq(picker.layout.box_wins[1].backdrop, nil)
  picker:close()
end)

T.test("outside tmux nvim keeps its own status line", function()
  assert(#vim.api.nvim_get_runtime_file("autoload/tpipeline.vim", false) == 1, "vim-tpipeline is not installed")
  local chan = child_with_ui()
  -- A file, not the start screen, which hides the status line itself.
  local r = exec(chan, [[
    vim.cmd.edit(vim.fn.tempname() .. ".txt")
    -- The start screen gives the line back shortly after it closes.
    vim.wait(1000, function() return vim.o.laststatus > 0 end)
    return { vim.env.TMUX or "", vim.g.loaded_tpipeline or 0, vim.o.laststatus }
  ]])
  T.eq(r[1], "")
  T.eq(r[2], 0)
  assert(r[3] > 0, "the status line is hidden outside tmux")
  vim.fn.jobstop(chan)
end)

-- nvim 0.13 rejects the two-cell filler vim-tpipeline 1.1 pads the line with,
-- which raised an error on every status line update inside tmux.
T.test("inside tmux the status line renders for the tmux bar", function()
  -- The plugin writes its files next to this socket path.
  local chan = child_with_ui({ TMUX = vim.fn.tempname() .. ",1,0" }, { stdout_tty = true })
  -- It only loads with a terminal UI attached, which this child gets after
  -- startup; without stdout_tty nvim takes the UI for a GUI.
  local r = exec(chan, [[
    vim.g.tpipeline_size = 40
    vim.cmd("runtime plugin/tpipeline.vim")
    vim.g.tpipeline_statusline = "left%=right"
    local ok, res = pcall(function() return require("tpipeline.main").update() end)
    return { vim.g.loaded_tpipeline or 0, ok, tostring(res), vim.fn.execute("messages") }
  ]])
  vim.fn.jobstop(chan)
  T.eq(r[1], 1)
  assert(r[2], r[3])
  assert(r[3]:find("left%%=.*right"), "unexpected line: " .. r[3])
  assert(not r[4]:find("tpipeline"), r[4])
end)

T.run()

-- Opens which-key on <leader> in a child with a UI of the given size and
-- returns the frame of its float (border included), in 1-based screen cells,
-- and the cursor's screen cell before which-key opened. prep is Lua run
-- first, in a new buffer of 100 lines with scrolloff 0.
local function which_key_frame(cols, lines, prep)
  local chan = vim.fn.jobstart({ T.nvim_bin(), "--embed", "--headless" }, { rpc = true })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", cols, lines, {})
  local ready = T.wait(20000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end)
  assert(ready, "the child never finished starting")
  local cur_row, cur_col
  if prep then
    local cell = exec(chan, "vim.cmd.enew(); vim.o.scrolloff = 0; vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(function(i) return i .. string.rep('x', 40) end, vim.fn.range(100))); vim.cmd('normal! 10|'); " .. prep .. "; vim.cmd.redraw(); local p = vim.api.nvim_win_get_position(0); return { p[1] + vim.fn.winline(), p[2] + vim.fn.wincol() }")
    cur_row, cur_col = cell[1], cell[2]
  end
  -- show() waits for a key press, so it is started without waiting on its
  -- reply and the window is looked up once it has opened.
  vim.rpcnotify(chan, "nvim_exec_lua", [[require("which-key").show({ keys = "<leader>", loop = false })]], {})
  local find = [=[
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      -- The key hint bar below it is a second wk window, relative to the first.
      if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "wk" and vim.api.nvim_win_get_config(w).relative == "editor" then
        local c = vim.api.nvim_win_get_config(w)
        local b = c.border
        local has_border = type(b) == "table" and #b > 0
        local bw = has_border and 2 or 0
        return {
          border = has_border,
          col = math.floor(c.col) + 1,
          row = math.floor(c.row) + 1,
          width = c.width + bw,
          height = c.height + bw,
          lines = vim.o.lines,
          cmdheight = vim.o.cmdheight,
        }
      end
    end
  ]=]
  local frame
  T.wait(10000, function()
    frame = exec(chan, find)
    if frame == vim.NIL then frame = nil end
    return frame ~= nil
  end)
  vim.fn.jobstop(chan)
  assert(frame, "which-key did not open")
  frame.cur_row, frame.cur_col = cur_row, cur_col
  return frame
end

T.test("which-key opens as a small box bottom-left", function()
  local f = which_key_frame(120, 40)
  T.eq(f.border, true)
  -- One empty cell to the left and one empty row below the frame.
  T.eq(f.col, 2)
  T.eq(f.row + f.height - 1, f.lines - f.cmdheight - 1)
  assert(f.width <= 62, "which-key is " .. f.width .. " wide")
end)

T.test("which-key still fits a 60-column screen", function()
  local f = which_key_frame(60, 30)
  assert(f.width <= 58, "which-key is " .. f.width .. " wide")
  T.eq(f.col, 2)
end)

T.test("which-key has no backgrounds on keys or arrows", function()
  T.eq(hl("WhichKeySeparator").bg, nil)
  T.eq(hl("WhichKey").bg, nil)
  T.eq(vim.api.nvim_get_hl(0, { name = "WhichKeyFloat" }).link, "NormalFloat")
end)

T.test("no tildes past the end of a buffer", function()
  assert(vim.o.fillchars:find("eob: ", 1, true), "fillchars is " .. vim.o.fillchars)
end)

local function contains(f, row, col)
  return row >= f.row and row <= f.row + f.height - 1 and col >= f.col and col <= f.col + f.width - 1
end

for name, prep in pairs({
  ["on the last screen row"] = "vim.cmd('normal! G10|')",
  ["a few rows above the bottom"] = "vim.cmd('normal! G'); vim.cmd('normal! 4k')",
}) do
  T.test("which-key moves to the top-left when the cursor is " .. name, function()
    local f = which_key_frame(120, 40, prep)
    assert(not contains(f, f.cur_row, f.cur_col), vim.inspect(f))
    T.eq(f.col, 2)
    T.eq(f.row, 2)
  end)
end

T.test("which-key stays bottom-left when the cursor is at the top", function()
  local f = which_key_frame(120, 40, "vim.cmd('normal! gg')")
  assert(not contains(f, f.cur_row, f.cur_col), vim.inspect(f))
  T.eq(f.col, 2)
  T.eq(f.row + f.height - 1, f.lines - f.cmdheight - 1)
end)
