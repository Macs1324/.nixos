-- The typed line under the start screen logo: a tip about one of the leader
-- keymaps or a joke, typed out, held, erased, and followed by the next one.
-- The start screen calls `tick` every 50 ms and draws `chunks`.
local M = {}

local TYPE_MIN, TYPE_MAX = 35, 90 -- ms per typed character
local HOLD = 3.2 -- s
local ERASE = 0.012 -- s per erased character
local GAP = 0.6 -- s before the next line
local TIP_CHANCE = 6 -- out of 10

M.JOKES = {
  { { type = "Nah, I'd win" }, { pause = 0.9 }, { back = 3 }, { type = "vim" } },
  { { type = "I use NixOS, btw" } },
  { { type = "All your base are belong to vim" }, { pause = 0.7 }, { back = 18 }, { type = "d are belong to vim" } },
  { { type = "Now playing: Darude – Sandstorm" } },
  { { type = "Works on my machine. Reproducibly." } },
}

local function colours()
  local p = require("macs.palette")
  vim.api.nvim_set_hl(0, "MacsTip", { fg = p.base0D, italic = true })
  vim.api.nvim_set_hl(0, "MacsTipKey", { fg = p.base0E, bold = true })
end

function M.setup()
  colours()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("macs.tips", { clear = true }),
    callback = colours,
  })
end

-- Normal-mode leader maps that have a short description.
function M.from_keymaps()
  local leader = vim.g.mapleader or "\\"
  local found = {}
  for _, map in ipairs(vim.api.nvim_get_keymap("n")) do
    local desc = map.desc
    if
      desc
      and desc ~= ""
      and vim.fn.strchars(desc) < 40
      and #map.lhs > #leader
      and map.lhs:sub(1, #leader) == leader
    then
      table.insert(found, { lhs = "<leader>" .. map.lhs:sub(#leader + 1), desc = desc })
    end
  end
  table.sort(found, function(a, b)
    return a.lhs < b.lhs
  end)
  return found
end

local function tip_script(tip)
  return {
    { type = "Tip: " },
    { type = tip.lhs, hl = "MacsTipKey" },
    { type = "  " .. tip.desc:lower() },
  }
end

-- Flattens a script into one operation per character typed or erased.
local function steps(script)
  local out = {}
  for _, s in ipairs(script) do
    if s.type then
      for _, ch in ipairs(vim.fn.split(s.type, "\\zs")) do
        table.insert(out, { ch = ch, hl = s.hl or "MacsTip" })
      end
    elseif s.pause then
      table.insert(out, { pause = s.pause })
    elseif s.back then
      for _ = 1, s.back do
        table.insert(out, { back = true })
      end
    end
  end
  return out
end

local function plain(script)
  local out = {}
  for _, s in ipairs(script) do
    if s.type then
      table.insert(out, s.type)
    elseif s.back then
      out = { table.concat(out):sub(1, -s.back - 1) }
    end
  end
  return table.concat(out)
end

local Player = {}
Player.__index = Player

function M.new(opts)
  opts = opts or {}
  return setmetatable({
    tips = opts.tips or M.from_keymaps(),
    random = opts.random or math.random,
    state = "idle",
    wait = 0,
    typed = {}, -- the characters on screen: { ch, hl }
    ops = {},
    at = 1,
    last = nil, -- the finished text of the previous line
  }, Player)
end

-- Picks the next script, never the one played last.
function Player:pick()
  local pool = M.JOKES
  local make = function(x)
    return x
  end
  if #self.tips > 0 and self.random(1, 10) <= TIP_CHANCE then
    pool, make = self.tips, tip_script
  end
  local i = self.random(1, #pool)
  local script = make(pool[i])
  if plain(script) == self.last then
    script = make(pool[i % #pool + 1])
  end
  if plain(script) == self.last then
    -- A pool of one: the only way not to repeat is a joke.
    script = M.JOKES[self.random(1, #M.JOKES)]
  end
  self.last = plain(script)
  return script
end

function Player:delay()
  return self.random(TYPE_MIN, TYPE_MAX) / 1000
end

-- Does one step of the state machine; sets how long to wait before the next.
function Player:step()
  if self.state == "idle" then
    self.ops, self.at, self.state = steps(self:pick()), 1, "typing"
  elseif self.state == "typing" then
    local op = self.ops[self.at]
    if not op then
      self.state, self.wait = "hold", self.wait + HOLD
      return
    end
    self.at = self.at + 1
    if op.pause then
      self.wait = self.wait + op.pause
    elseif op.back then
      table.remove(self.typed)
      self.wait = self.wait + ERASE
    else
      table.insert(self.typed, op)
      self.wait = self.wait + self:delay()
    end
  elseif self.state == "hold" then
    self.state = "erasing"
  elseif self.state == "erasing" then
    if #self.typed == 0 then
      self.state, self.wait = "idle", self.wait + GAP
    else
      table.remove(self.typed)
      self.wait = self.wait + ERASE
    end
  end
end

function Player:tick(dt)
  self.wait = self.wait - dt
  while self.wait <= 0 do
    self:step()
  end
end

function Player:chunks()
  local out = {}
  for _, c in ipairs(self.typed) do
    local last = out[#out]
    if last and last[2] == c.hl then
      last[1] = last[1] .. c.ch
    else
      table.insert(out, { c.ch, c.hl })
    end
  end
  return out
end

function Player:holding()
  return self.state == "hold"
end

return M
