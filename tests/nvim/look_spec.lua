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
local function child_with_ui()
  local chan = vim.fn.jobstart({ T.nvim_bin(), "--embed", "--headless" }, { rpc = true })
  assert(chan > 0, "could not start the child nvim")
  vim.rpcrequest(chan, "nvim_ui_attach", 120, 40, {})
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

T.test("the ruler survives 2000 random edits, undos and scrolls", function()
  local chan = child_with_ui()
  exec(chan, OPEN_MARKDOWN)
  exec(chan, [[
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
        -- Fences stay intact: with one broken, the junk below it becomes an
        -- unbounded Nix or Rust block and Neovim's own treesitter injection
        -- parse stalls, with or without the ruler.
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
  ]])
  -- The child is still there and answers.
  T.eq(vim.rpcrequest(chan, "nvim_eval", "1 + 1"), 2)
  vim.fn.jobstop(chan)
end)

T.run()
