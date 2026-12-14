-- File operations for the snacks file tree. Snacks has no cut, pastes only
-- plain files, and its move and rename overwrite whatever has the new name.
local M = {}

local uv = vim.uv

-- Paths waiting for a paste.
local clipboard = { cut = {}, copy = {} }

-- lstat, because a dangling link is a file that can be overwritten too.
local function lstat(path)
  return uv.fs_lstat(path)
end

-- The path with symlinks in its parents resolved, existing or not.
local function real(path)
  local parent = vim.fs.dirname(path)
  if parent == path then
    return path
  end
  return vim.fs.joinpath(uv.fs_realpath(parent) or real(parent), vim.fs.basename(path))
end

local function short(path)
  return vim.fn.fnamemodify(path, ":~:.")
end

local function is_within(path, dir)
  return path == dir or vim.startswith(path, dir .. "/")
end

local function absolute(path)
  return vim.fs.normalize(vim.fs.abspath(path), { expand_env = false })
end

-- Buffers for path and anything below it, with the rest of their name. Snacks
-- looks buffers up by pattern, which can find "a.txt" when asked for "a".
local function buffers_within(path)
  local found, roots = {}, { path, real(path) }
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    for _, root in ipairs(roots) do
      if is_within(name, root) then
        found[buf] = name:sub(#root + 1)
        break
      end
    end
  end
  return found
end

local function wipe(buf)
  if #vim.fn.win_findbuf(buf) > 0 then
    Snacks.bufdelete({ buf = buf, wipe = true, force = true })
  else
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end

-- Points a buffer at its file's new path. Without the reload, `:w` would refuse
-- to write there. Unsaved text is put back, still unsaved.
local function retarget(buf, path)
  local unsaved = vim.bo[buf].modified and vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  vim.api.nvim_buf_set_name(buf, path)
  if not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  vim.api.nvim_buf_call(buf, function()
    local view = vim.fn.winsaveview()
    local ok, err = pcall(vim.cmd, "silent edit!")
    if unsaved then
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, unsaved)
    end
    vim.fn.winrestview(view)
    if not ok then
      error(err, 0)
    end
  end)
end

-- Replaces a file at dest, so callers check that first.
local function move(src, dest)
  local buffers = buffers_within(src)
  local ok, err = uv.fs_rename(src, dest)
  if not ok then
    return false, err
  end
  for buf in pairs(buffers_within(dest)) do
    wipe(buf)
  end
  for buf, rest in pairs(buffers) do
    local done, reason = pcall(retarget, buf, dest .. rest)
    if not done then
      Snacks.notify.error(("Could not reload `%s`: %s"):format(short(dest .. rest), reason))
    end
  end
  return true
end

-- Copies links as links, so a link to a parent directory cannot recurse.
local function copy_new(src, dest)
  local stat, err = lstat(src)
  if not stat then
    return false, err
  end
  if stat.type == "file" then
    return uv.fs_copyfile(src, dest, { excl = true, ficlone = true })
  elseif stat.type == "link" then
    local target
    target, err = uv.fs_readlink(src)
    if not target then
      return false, err
    end
    return uv.fs_symlink(target, dest)
  elseif stat.type ~= "directory" then
    return false, "cannot copy a " .. stat.type
  end

  local entries
  entries, err = uv.fs_scandir(src)
  if not entries then
    return false, err
  end
  -- Writable even when the original is not, or it could not be filled.
  local ok
  ok, err = uv.fs_mkdir(dest, bit.bor(stat.mode, tonumber("700", 8)))
  if not ok then
    return false, err
  end
  for name in uv.fs_scandir_next, entries do
    ok, err = copy_new(vim.fs.joinpath(src, name), vim.fs.joinpath(dest, name))
    if not ok then
      return false, err
    end
  end
  return true
end

local function copy(src, dest)
  if not lstat(dest) then
    return copy_new(src, dest)
  end
  -- Copy beside it first: a copy that fails halfway must not cost the old file.
  local temp = ("%s.%d.tmp"):format(dest, uv.hrtime())
  local ok, err = copy_new(src, temp)
  if ok then
    ok, err = uv.fs_rename(temp, dest)
  end
  if not ok then
    vim.fn.delete(temp, "rf")
    return false, err
  end
  vim.cmd("silent! checktime")
  return true
end

-- Moves or copies src to dest, asking first when dest exists. Calls
-- done(dest) when it worked and done() when it did not.
local function place(op, src, dest, done)
  local function fail(reason)
    Snacks.notify.error(("Could not %s `%s`: %s"):format(op == move and "move" or "copy", short(src), reason))
    done()
  end

  local function perform()
    for buf in pairs(buffers_within(dest)) do
      if vim.bo[buf].modified then
        return fail(("`%s` has unsaved changes"):format(short(dest)))
      end
    end
    local ok, err = pcall(vim.fn.mkdir, vim.fs.dirname(dest), "p")
    if ok then
      ok, err = op(src, dest)
    end
    if not ok then
      return fail(err)
    end
    done(dest)
  end

  local function ask_name()
    vim.ui.input({ prompt = "Rename to ", default = dest, completion = "file" }, function(name)
      if not name or name == "" then
        return done()
      end
      place(op, src, absolute(name), done)
    end)
  end

  local stat = lstat(src)
  if not stat then
    return fail("it no longer exists")
  end
  local from, to = real(src), real(dest)
  if from == to then
    return ask_name()
  end
  if stat.type == "directory" and is_within(to, from) then
    return fail("a directory cannot go inside itself")
  end
  local existing = lstat(dest)
  if not existing then
    return perform()
  end

  local choices = { "Skip", "Rename" }
  -- Replacing a whole directory is never what a paste means.
  if existing.type ~= "directory" then
    table.insert(choices, "Overwrite")
  end
  vim.ui.select(choices, { prompt = short(dest) .. " already exists" }, function(choice)
    if choice == "Overwrite" then
      perform()
    elseif choice == "Rename" then
      ask_name()
    else
      done()
    end
  end)
end

-- The selected paths, or the current one. Never the root of the tree.
local function targets(picker)
  local paths = {}
  for _, item in ipairs(picker:selected({ fallback = true })) do
    local path = Snacks.picker.util.path(item)
    if path and path ~= picker:cwd() then
      table.insert(paths, path)
    end
  end
  return paths
end

-- Rereads the directories of the changed paths and moves the cursor to target.
local function refresh(picker, changed, target)
  if picker.closed then
    return
  end
  local Tree = require("snacks.explorer.tree")
  for _, path in ipairs(changed) do
    Tree:refresh(vim.fs.dirname(path))
  end
  if target then
    Tree:show(target)
  end
  picker.list:set_selected()
  require("snacks.explorer.actions").update(picker, { target = target, refresh = true })
end

local function remove(list, path)
  for i, other in ipairs(list) do
    if other == path then
      return table.remove(list, i)
    end
  end
end

-- Adds the targets to one clipboard, or takes them off it again.
local function toggle(picker, action)
  local list, other = clipboard[action], clipboard[action == "cut" and "copy" or "cut"]
  for _, path in ipairs(targets(picker)) do
    remove(other, path)
    if not remove(list, path) then
      table.insert(list, path)
    end
  end
  picker.list:set_selected()
  local names = vim.tbl_map(vim.fs.basename, list)
  Snacks.notify.info(("To %s: %s"):format(action, #names > 0 and table.concat(names, ", ") or "nothing"))
end

function M.cut(picker)
  toggle(picker, "cut")
end

function M.copy(picker)
  toggle(picker, "copy")
end

-- Pastes what was cut, or else what was copied, into the current directory.
function M.paste(picker)
  local action = #clipboard.cut > 0 and "cut" or "copy"
  local pending = clipboard[action]
  if #pending == 0 then
    return Snacks.notify.warn("Nothing to paste")
  end
  clipboard[action] = {}

  local dir = picker:dir()
  local changed, last = {}, nil
  -- One at a time, because each may wait for an answer.
  local function next_file(i)
    local src = pending[i]
    if not src then
      return refresh(picker, changed, last)
    end
    place(action == "cut" and move or copy, src, vim.fs.joinpath(dir, vim.fs.basename(src)), function(dest)
      vim.list_extend(changed, { src, dest })
      last = dest or last
      next_file(i + 1)
    end)
  end
  next_file(1)
end

function M.rename(picker)
  local item = picker:current()
  local src = item and Snacks.picker.util.path(item)
  if not src or src == picker:cwd() then
    return
  end
  local name = vim.fs.basename(src)
  vim.ui.input({ prompt = "Rename to ", default = name, completion = "file" }, function(value)
    if not value or value == "" or value == name then
      return
    end
    local dest = absolute(vim.fs.joinpath(vim.fs.dirname(src), value))
    if lstat(dest) then
      return Snacks.notify.warn(("`%s` already exists"):format(short(dest)))
    end
    -- Lets language servers update imports.
    Snacks.rename.on_rename_file(src, dest, function()
      place(move, src, dest, function(moved)
        refresh(picker, { src, moved }, moved)
      end)
    end)
  end)
end

function M.delete(picker)
  local paths = targets(picker)
  if #paths == 0 then
    return
  end
  local what = #paths == 1 and short(paths[1]) or #paths .. " files"
  vim.ui.select({ "No", "Yes" }, { prompt = ("Delete %s?"):format(what) }, function(choice)
    if choice ~= "Yes" then
      return
    end
    for _, path in ipairs(paths) do
      local buffers = buffers_within(path)
      local ok, err = require("snacks.explorer.actions").trash(path)
      if ok then
        for buf in pairs(buffers) do
          wipe(buf)
        end
      else
        Snacks.notify.error(("Could not delete `%s`: %s"):format(short(path), err))
      end
    end
    refresh(picker, paths)
  end)
end

-- Shows or hides dotfiles and git-ignored files together.
function M.toggle_filtered(picker)
  local show = not picker.opts.hidden
  picker.opts.hidden, picker.opts.ignored = show, show
  picker.list:set_target()
  picker:find()
end

return M
