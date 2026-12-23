-- What happened to the code since the user last wrote on a Comment: the file as
-- it was then is kept next to the Session, and compared with the working tree.
local hunks = require("iz.git.hunks")
local storage = require("iz.storage")

local M = {}

---@class iz.CodeChange
---@field lines string[] Changed lines, prefixed with `-` or `+`; "" between places.
---@field elsewhere integer Changed places in the file that don't touch the Comment's lines.

---@param session iz.Session
---@param c iz.Comment
local function path_of(session, c)
  return ("%s/snapshots/%s.json"):format(storage.session_dir(session.root, session.id), c.id)
end

--- Whether a "before" makes sense: old-side Comments point at the Base, which
--- never changes, and Session Comments at no file.
---@param c iz.Comment
local function comparable(c)
  return c.file ~= nil and c.side ~= "old"
end

--- Remembers the Comment's file as it is now. Called whenever the user has the
--- last word, so the next look shows only what the agent did about it.
---@param session iz.Session
---@param c iz.Comment
function M.capture(session, c)
  if not comparable(c) then
    return
  end
  local content = storage.read_file(session.root .. "/" .. c.file)
  -- Not text: no lines to compare.
  if not content or content:find("\0", 1, true) then
    return M.forget(session, c)
  end
  local path = path_of(session, c)
  storage.mkdirp(vim.fs.dirname(path))
  storage.write_json(path, { line = c.line, end_line = c.end_line, content = content })
end

--- For a Comment moved to other code: the old "before" is about something else.
---@param session iz.Session
---@param c iz.Comment
function M.forget(session, c)
  os.remove(path_of(session, c))
end

--- Whether a change of old lines `start..start+count` touches `first..last`.
--- Lines added right above or below count: that is where a guard or a missing
--- case lands.
local function touches(start, count, first, last)
  if count == 0 then
    return first - 1 <= start and start <= last
  end
  return hunks.overlaps(start, count, first, last - first + 1)
end

---@param session iz.Session
---@param c iz.Comment
---@return iz.CodeChange? nil when there is nothing to compare with
function M.since(session, c)
  if not comparable(c) then
    return nil
  end
  local ok, snapshot = pcall(storage.read_json, path_of(session, c))
  if not ok or type(snapshot) ~= "table" or type(snapshot.content) ~= "string" then
    return nil
  end
  local now = storage.read_file(session.root .. "/" .. c.file) or ""
  -- Renamed in Neovim 0.12.
  local diff = vim.text and vim.text.diff or vim.diff ---@diagnostic disable-line: deprecated
  local places = diff(snapshot.content, now, { result_type = "indices" }) --[[@as integer[][] ]]
  local before = vim.split(snapshot.content, "\n", { plain = true })
  local after = vim.split(now, "\n", { plain = true })
  local change = { lines = {}, elsewhere = 0 }
  for _, p in ipairs(places) do
    local old_start, old_count, new_start, new_count = unpack(p)
    local last = snapshot.end_line or snapshot.line
    if snapshot.line and not touches(old_start, old_count, snapshot.line, last) then
      change.elsewhere = change.elsewhere + 1
    else
      if #change.lines > 0 then
        table.insert(change.lines, "")
      end
      for i = old_start, old_start + old_count - 1 do
        table.insert(change.lines, "-" .. before[i])
      end
      for i = new_start, new_start + new_count - 1 do
        table.insert(change.lines, "+" .. after[i])
      end
    end
  end
  return change
end

return M
