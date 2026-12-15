local T = require("helpers")

-- Completion reacts to TextChangedI and friends, which only fire while the main
-- loop reads typed keys. A Lua callback never gets there, so the typing tests
-- drive a child nvim of the same package over RPC and read its state back.
local chan

local function start_child()
  local sock = vim.fn.tempname()
  vim.system({ T.nvim_bin(), "--headless", "--listen", sock })
  assert(T.wait(15000, function()
    local ok, id = pcall(vim.fn.sockconnect, "pipe", sock, { rpc = true })
    if ok and id > 0 then
      chan = id
    end
    return chan ~= nil
  end), "could not connect to the child nvim")
  -- Startup is done once a request is answered after VimEnter.
  assert(T.wait(15000, function()
    return vim.rpcrequest(chan, "nvim_eval", "v:vim_did_enter") == 1
  end), "child nvim did not finish starting")
end

-- Runs Lua in the child and returns what it returns.
local function eval(code, ...)
  return vim.rpcrequest(chan, "nvim_exec_lua", code, { ... })
end

-- Types keys in the child and waits until it has read them all.
local function type_keys(keys)
  vim.rpcrequest(chan, "nvim_input", keys)
  assert(T.wait(5000, function()
    return vim.rpcrequest(chan, "nvim_eval", "getchar(1)") == 0
  end), "child did not read " .. keys)
end

local function wait_for(what, code, ...)
  local args = { ... }
  assert(T.wait(5000, function()
    return eval(code, unpack(args))
  end), "timed out waiting for " .. what)
end

local function wait_menu(open)
  wait_for(open and "the menu to open" or "the menu to close", "return require('blink.cmp').is_visible() == ...", open)
end

local function wait_lines(expected)
  assert(T.wait(5000, function()
    return vim.deep_equal(eval("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), expected)
  end), "buffer is " .. vim.inspect(eval("return vim.api.nvim_buf_get_lines(0, 0, -1, false)")))
end

-- A new file buffer (the buffer source skips scratch ones) holding word on
-- line 1, then insert mode on a new line 2.
local function insert_below(word)
  eval([[
    vim.cmd("edit! " .. vim.fn.tempname())
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })
  ]], word)
  type_keys("o")
  wait_for("insert mode", "return vim.api.nvim_get_mode().mode == 'i'")
end

local function leave_insert()
  type_keys("<Esc>")
  wait_menu(false)
end

T.test("nvim-cmp and luasnip are gone", function()
  T.eq(pcall(require, "cmp"), false)
  T.eq(pcall(require, "luasnip"), false)
  T.eq(package.loaded["cmp"], nil)
  T.eq(package.loaded["luasnip"], nil)
end)

T.test("a child nvim starts for the typing tests", function()
  start_child()
end)

T.test("typing a prefix shows the menu with nothing selected", function()
  insert_below("foobarbaz")
  type_keys("foo")
  wait_menu(true)
  T.eq(eval("return require('blink.cmp').get_selected_item() == nil"), true)
  leave_insert()
end)

T.test("<CR> with nothing selected inserts a newline", function()
  insert_below("foobarbaz")
  type_keys("foo")
  wait_menu(true)
  type_keys("<CR>")
  wait_lines({ "foobarbaz", "foo", "" })
  leave_insert()
end)

T.test("<Tab> then <CR> accepts the first item", function()
  insert_below("foobarbaz")
  type_keys("foo")
  wait_menu(true)
  type_keys("<Tab>")
  -- Late batches from slower sources refresh the list, so wait until the
  -- selection is the expected word and auto_insert has put it in the buffer.
  wait_for(
    "foobarbaz to be selected and inserted",
    [[local item = require('blink.cmp').get_selected_item()
    return item ~= nil and item.label == "foobarbaz" and vim.api.nvim_get_current_line() == "foobarbaz"]]
  )
  type_keys("<CR>")
  wait_lines({ "foobarbaz", "foobarbaz" })
  leave_insert()
end)

T.test("friendly-snippets show up as snippets and expand", function()
  insert_below("x")
  eval("vim.bo.filetype = 'lua'")
  type_keys("elsei")
  wait_for(
    "the elseif snippet to be selectable",
    [[for _, item in ipairs(require('blink.cmp.completion.list').items) do
      if item.label == "elseif" and item.source_id == "snippets" then
        return true
      end
    end]]
  )
  type_keys("<Tab>")
  wait_for(
    "elseif to be selected",
    [[local item = require('blink.cmp').get_selected_item()
    return item ~= nil and item.label == "elseif" and item.source_id == "snippets"]]
  )
  type_keys("<CR>")
  wait_for("the snippet to expand", "return vim.snippet.active() and vim.api.nvim_get_current_line() == 'elseif true then'")
  type_keys("<Esc>")
  eval("vim.snippet.stop()")
end)

T.test("the Rust fuzzy matcher is the one in use", function()
  T.eq(eval("return require('blink.cmp.fuzzy').implementation_type"), "rust")
  T.eq(eval("return require('blink.cmp.config').fuzzy.prebuilt_binaries.download"), false)
end)

T.test("<leader>tc stops the menu in this buffer only and restores it", function()
  insert_below("foobarbaz")
  leave_insert()
  local first = eval("return vim.api.nvim_get_current_buf()")
  type_keys("<Space>tc")
  wait_for("completion to be off", "return vim.b.completion == false")
  type_keys("ofoo")
  T.eq(T.wait(700, function()
    return eval("return require('blink.cmp').is_visible()")
  end), false)
  type_keys("<Esc>")

  insert_below("foobarbaz")
  type_keys("foo")
  wait_menu(true)
  leave_insert()

  eval("vim.api.nvim_set_current_buf(...)", first)
  type_keys("<Space>tc")
  wait_for("completion to be on", "return vim.b.completion ~= false")
  type_keys("ofoo")
  wait_menu(true)
  leave_insert()
end)

T.test("snippet jump keys are mapped in insert and select mode", function()
  insert_below("x")
  local missing = eval([[
    local missing = {}
    for _, mode in ipairs({ "i", "s" }) do
      for _, lhs in ipairs({ "<C-j>", "<C-k>" }) do
        if vim.fn.maparg(lhs, mode, false, true).buffer ~= 1 then
          table.insert(missing, mode .. " " .. lhs)
        end
      end
    end
    return missing
  ]])
  T.eq(missing, {})
  leave_insert()
end)

T.test("<Tab>, <S-Tab>, <C-j> and <C-k> move through a snippet", function()
  eval("vim.cmd('enew!')")
  type_keys("i")
  eval("vim.snippet.expand('a${1:x}b${2:y}c')")
  local function selected()
    return eval("return vim.fn.mode() == 's' and vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'))[1] or vim.fn.mode()")
  end
  T.eq(selected(), "x")
  type_keys("<Tab>")
  T.eq(selected(), "y")
  type_keys("<S-Tab>")
  T.eq(selected(), "x")
  type_keys("<C-j>")
  T.eq(selected(), "y")
  type_keys("<C-k>")
  T.eq(selected(), "x")
end)

T.test("the child nvim raised no errors", function()
  local messages = eval("return vim.fn.execute('messages')")
  T.eq(messages:match("E%d+:") or messages:match("Error") or messages:match("[Ww]arning"), nil)
  pcall(vim.rpcnotify, chan, "nvim_command", "qall!")
end)

T.run()
