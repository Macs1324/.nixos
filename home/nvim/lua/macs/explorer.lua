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

-- Removes the created paths again, newest first. A directory that has gained
-- something else stays, and is named in the returned text.
local function undo(created)
  local kept = ""
  for i = #created, 1, -1 do
    local stat = lstat(created[i])
    local remove = stat and stat.type == "directory" and uv.fs_rmdir or uv.fs_unlink
    if stat and not remove(created[i]) then
      kept = kept .. ("; could not remove `%s`"):format(short(created[i]))
    end
  end
  return kept
end

local function make_dirs(dir, created)
  if lstat(dir) then
    return true
  end
  local ok, err = make_dirs(vim.fs.dirname(dir), created)
  if ok then
    ok, err = uv.fs_mkdir(dir, tonumber("755", 8))
  end
  if ok then
    table.insert(created, dir)
  end
  return ok, err
end

-- Copies to a free path and adds everything it makes to created. Copies links
-- as links, so a link to a parent directory cannot recurse.
local function copy_new(src, dest, created)
  local stat, err = lstat(src)
  if not stat then
    return false, err
  end
  local ok, entries
  if stat.type == "file" then
    ok, err = uv.fs_copyfile(src, dest, { excl = true, ficlone = true })
  elseif stat.type == "link" then
    local target
    target, err = uv.fs_readlink(src)
    if target then
      ok, err = uv.fs_symlink(target, dest)
    end
  elseif stat.type == "directory" then
    entries, err = uv.fs_scandir(src)
    if entries then
      -- Writable even when the original is not, or it could not be filled.
      ok, err = uv.fs_mkdir(dest, bit.bor(stat.mode, tonumber("700", 8)))
    end
  else
    err = ("`%s` is a %s"):format(short(src), stat.type)
  end
  if not ok then
    return false, err
  end
  table.insert(created, dest)

  if entries then
    for name in uv.fs_scandir_next, entries do
      ok, err = copy_new(vim.fs.joinpath(src, name), vim.fs.joinpath(dest, name), created)
      if not ok then
        return false, err
      end
    end
  end
  return true
end

local function copy(src, dest)
  local created = {}
  local replacing = lstat(dest) ~= nil
  -- Copy beside an existing file first: a copy that fails halfway must not cost
  -- the old one.
  local path = replacing and ("%s.%d.tmp"):format(dest, uv.hrtime()) or dest
  local ok, err = copy_new(src, path, created)
  if ok and replacing then
    ok, err = uv.fs_rename(path, dest)
  end
  if not ok then
    return false, err .. undo(created)
  end
  if replacing then
    vim.cmd("silent! checktime")
  end
  return true
end

-- Points a server's edits for src, or files below it, at their new paths.
local function follow_move(edit, src, dest)
  local function moved(uri)
    local path = vim.startswith(uri, "file:") and vim.uri_to_fname(uri)
    if path and is_within(path, src) then
      return vim.uri_from_fname(dest .. path:sub(#src + 1))
    end
  end
  local changes = {}
  for uri, edits in pairs(edit.changes or {}) do
    changes[moved(uri) or uri] = edits
  end
  edit.changes = edit.changes and changes
  for _, change in ipairs(edit.documentChanges or {}) do
    local document = change.textDocument
    local uri = document and moved(document.uri)
    if uri then
      -- The buffer was reloaded, so the old version number means nothing.
      document.uri, document.version = uri, nil
    end
  end
  return edit
end

-- A move that lets language servers update imports. Snacks applies their edits
-- before the move, so they would stay if it failed.
local function move_with_servers(src, dest)
  local params = { files = { { oldUri = vim.uri_from_fname(src), newUri = vim.uri_from_fname(dest) } } }
  local clients, edits = vim.lsp.get_clients(), {}
  for _, client in ipairs(clients) do
    if client:supports_method("workspace/willRenameFiles") then
      local response = client:request_sync("workspace/willRenameFiles", params, 1000, 0)
      if response and type(response.result) == "table" then
        table.insert(edits, { client = client, edit = response.result })
      end
    end
  end
  -- Waiting for an answer lets other things happen.
  if lstat(dest) then
    return false, ("`%s` already exists"):format(short(dest))
  end

  local ok, err = move(src, dest)
  if not ok then
    return false, err
  end
  for _, item in ipairs(edits) do
    local applied, reason = pcall(function()
      vim.lsp.util.apply_workspace_edit(follow_move(item.edit, src, dest), item.client.offset_encoding)
    end)
    if not applied then
      Snacks.notify.error(("Could not apply the edits from %s: %s"):format(item.client.name, reason))
    end
  end
  for _, client in ipairs(clients) do
    if client:supports_method("workspace/didRenameFiles") then
      client:notify("workspace/didRenameFiles", params)
    end
  end
  return true
end

-- Moves or copies src to dest, asking first when dest exists. Calls
-- done(dest) when it worked and done() when it did not. New names are relative
-- to dir.
local function place(op, src, dest, dir, done)
  local function fail(reason)
    Snacks.notify.error(("Could not %s `%s`: %s"):format(op == copy and "copy" or "move", short(src), reason))
    done()
  end

  local function perform()
    for buf in pairs(buffers_within(dest)) do
      if vim.bo[buf].modified then
        return fail(("`%s` has unsaved changes"):format(short(dest)))
      end
    end
    local parents = {}
    local ok, err = make_dirs(vim.fs.dirname(dest), parents)
    if ok then
      ok, err = op(src, dest)
    end
    if not ok then
      return fail(err .. undo(parents))
    end
    done(dest)
  end

  local function ask_name()
    vim.ui.input({ prompt = "Rename to ", default = dest, completion = "file" }, function(name)
      if not name or name == "" then
        return done()
      end
      if not name:find("^[/~]") then
        name = vim.fs.joinpath(dir, name)
      end
      place(op, src, absolute(name), dir, done)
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
  if not lstat(dest) then
    return perform()
  end

  -- Replacing a whole directory is never what a paste means. Replacing a file
  -- with a link to itself destroys it.
  local function replaceable()
    local old, source, target = lstat(dest), uv.fs_stat(src), uv.fs_stat(dest)
    local same = source and target and source.dev == target.dev and source.ino == target.ino
    return not same and not (old and old.type == "directory")
  end

  local choices = { "Skip", "Rename" }
  if replaceable() then
    table.insert(choices, "Overwrite")
  end
  vim.ui.select(choices, { prompt = short(dest) .. " already exists" }, function(choice)
    if choice == "Overwrite" then
      -- Asked again, because the files may have changed in the meantime.
      if replaceable() then
        perform()
      else
        fail(("it cannot replace `%s`"):format(short(dest)))
      end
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
    place(action == "cut" and move or copy, src, vim.fs.joinpath(dir, vim.fs.basename(src)), dir, function(dest)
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
    local dir = vim.fs.dirname(src)
    local dest = absolute(vim.fs.joinpath(dir, value))
    if lstat(dest) then
      return Snacks.notify.warn(("`%s` already exists"):format(short(dest)))
    end
    place(move_with_servers, src, dest, dir, function(moved)
      refresh(picker, { src, moved }, moved)
    end)
  end)
end

function M.delete(picker)
  local paths = targets(picker)
  if #paths == 0 then
    return
  end
  local unsaved = {}
  for _, path in ipairs(paths) do
    for buf in pairs(buffers_within(path)) do
      if vim.bo[buf].modified then
        table.insert(unsaved, short(vim.api.nvim_buf_get_name(buf)))
      end
    end
  end
  table.sort(unsaved)
  local prompt = ("Delete %s?"):format(#paths == 1 and short(paths[1]) or #paths .. " files")
  if #unsaved > 0 then
    prompt = ("Unsaved changes in %s will be lost. %s"):format(table.concat(unsaved, ", "), prompt)
    -- A long title loses its start, so also list them in full.
    Snacks.notify.warn("Unsaved changes in:\n" .. table.concat(unsaved, "\n"))
  end
  vim.ui.select({ "No", "Yes" }, { prompt = prompt }, function(choice)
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
