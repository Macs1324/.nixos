local T = require("helpers")
local tips = require("macs.tips")

tips.setup()

local function text(player)
  local out = {}
  for _, c in ipairs(player:chunks()) do
    table.insert(out, c[1])
  end
  return table.concat(out)
end

-- Ticks until the player holds a finished line; returns its text.
local function until_held(player)
  for _ = 1, 2000 do
    player:tick(0.05)
    if player:holding() then
      return text(player)
    end
  end
  error("the player never held a line")
end

-- Passes the hold and the erase, stopping when the line is gone.
local function until_erased(player)
  for _ = 1, 2000 do
    player:tick(0.05)
    if not player:holding() and text(player) == "" then
      return true
    end
  end
  return false
end

-- A `random` that gives a tip (or a joke) and then always picks `pick`.
local function forced(want_tip, pick)
  return function(m, n)
    if n == 10 then
      return want_tip and 1 or 10
    end
    return pick
  end
end

local finished = {}
for _, script in ipairs(tips.JOKES) do
  local line = {}
  for _, step in ipairs(script) do
    if step.type then
      table.insert(line, step.type)
    elseif step.back then
      line = { table.concat(line):sub(1, -step.back - 1) }
    end
  end
  finished[table.concat(line)] = true
end

T.test("the jokes come out right", function()
  local p = tips.new({ tips = {}, random = forced(false, 1) })
  T.eq(until_held(p), "Nah, I'd vim")
  p = tips.new({ tips = {}, random = forced(false, 3) })
  T.eq(until_held(p), "All your based are belong to vim")
end)

T.test("tips come from the keymaps", function()
  local p = tips.new({ tips = { { lhs = "<leader>lf", desc = "Format file" } }, random = forced(true, 1) })
  T.eq(until_held(p), "Tip: <leader>lf  format file")
  local chunks = p:chunks()
  local key
  for _, c in ipairs(chunks) do
    if c[1] == "<leader>lf" then
      key = c[2]
    end
  end
  T.eq(key, "MacsTipKey")
  T.eq(chunks[1][2], "MacsTip")
end)

T.test("no keymap tips means jokes only", function()
  local p = tips.new({ tips = {} })
  for _ = 1, 50 do
    local held = until_held(p)
    T.eq(finished[held], true)
    T.eq(until_erased(p), true)
  end
end)

T.test("never the same line twice in a row", function()
  local p = tips.new({ tips = {}, random = function(m, n)
    return m
  end })
  local last
  for _ = 1, 6 do
    local held = until_held(p)
    T.eq(held ~= last, true)
    last = held
    T.eq(until_erased(p), true)
  end
end)

T.test("a single tip is never played twice in a row", function()
  local p = tips.new({
    tips = { { lhs = "<leader>lf", desc = "Format file" } },
    random = function(m, n)
      if n == 10 then
        return 1
      end
      return m
    end,
  })
  local last
  for _ = 1, 6 do
    local held = until_held(p)
    T.eq(held ~= last, true)
    last = held
    T.eq(until_erased(p), true)
  end
end)

T.test("it erases back to nothing", function()
  local p = tips.new({ tips = {} })
  until_held(p)
  T.eq(p:holding(), true)
  T.eq(until_erased(p), true)
  T.eq(p:chunks(), {})
end)

T.test("keymap tips are leader maps with short descriptions", function()
  vim.keymap.set("n", "<leader>zz", "<Nop>", { desc = "Zed zed" })
  vim.keymap.set("n", "<leader>zy", "<Nop>", { desc = "x" .. ("y"):rep(60) })
  vim.keymap.set("n", "<leader>zx", "<Nop>")
  vim.keymap.set("n", "gz", "<Nop>", { desc = "Not leader" })
  local found = {}
  for _, t in ipairs(tips.from_keymaps()) do
    found[t.lhs] = t.desc
  end
  T.eq(found["<leader>zz"], "Zed zed")
  T.eq(found["<leader>zy"], nil)
  T.eq(found["<leader>zx"], nil)
  T.eq(found["gz"], nil)
end)

T.run()
