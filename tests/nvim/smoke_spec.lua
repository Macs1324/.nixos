local T = require("helpers")
local keys = require("keys")

T.test("mapleader is space", function()
  T.eq(vim.g.mapleader, " ")
end)

T.test(":messages is empty after start", function()
  T.eq(vim.trim(vim.fn.execute("messages")), "")
end)

T.test("every recorded mapping exists", function()
  local missing = {}
  for _, k in ipairs(keys) do
    if not T.has_map(k[1], k[2]) then
      table.insert(missing, k[1] .. " " .. k[2])
    end
  end
  T.eq(missing, {})
end)

T.test("each recorded mapping is listed once", function()
  local seen, twice = {}, {}
  for _, k in ipairs(keys) do
    local id = k[1] .. " " .. k[2]
    if seen[id] then
      table.insert(twice, id)
    end
    seen[id] = true
  end
  T.eq(twice, {})
end)

T.test("C-h moves between splits and tmux panes, without wrapping", function()
  T.eq(vim.g.tmux_navigator_no_wrap, 1)
  T.eq(vim.fn.maparg("<C-h>", "n", false, true).rhs:lower():find("tmuxnavigateleft", 1, true) ~= nil, true)
end)

T.test("child nvim of the same package runs", function()
  local r = T.spawn({ "--cmd", "echo 1 | qall!" })
  T.eq(r.code, 0)
end)

T.run()
