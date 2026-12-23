-- What waits for the user, in the order to go through it: the agent's Replies,
-- then the Co-reviewer's Suggestions, then Hunks not approved yet. Pure.
local comments = require("iz.session.comments")
local hunks = require("iz.git.hunks")

local M = {}

M.REPLY, M.SUGGESTION, M.HUNK = 1, 2, 3

---@class iz.QueuePos
---@field group integer
---@field file integer Position in the file list; 0 for the whole Session.
---@field line integer

---@class iz.QueueItem : iz.QueuePos
---@field comment? iz.Comment
---@field path? string

---@param a iz.QueuePos
---@param b iz.QueuePos
local function before(a, b)
  if a.group ~= b.group then
    return a.group < b.group
  elseif a.file ~= b.file then
    return a.file < b.file
  end
  return a.line < b.line
end

--- Whether the user already commented on `hunk` and the agent hasn't answered:
--- there is nothing to decide on it now.
---@param list iz.Comment[] Comments of the Hunk's file
---@param hunk iz.DiffHunk
local function with_agent(list, hunk)
  for _, c in ipairs(list) do
    if c.line and comments.awaiting_agent(c) then
      local side = c.side == "old" and "old" or "new"
      local count = (c.end_line or c.line) - c.line + 1
      if hunks.overlaps(c.line, count, hunk[side .. "_start"], hunk[side .. "_count"]) then
        return true
      end
    end
  end
  return false
end

---@param session iz.Session
---@param files iz.FileView[] in the order the file list shows them
---@return iz.QueueItem[]
function M.build(session, files)
  local out, position = {}, {}
  for i, f in ipairs(files) do
    position[f.path] = i
  end
  for _, c in ipairs(session.data.comments) do
    local group = comments.awaiting_user(c) and M.REPLY
      or comments.suggested(c) and M.SUGGESTION
      or nil
    if group then
      -- A file that is no longer in the diff goes after the ones that are.
      local file = c.file and (position[c.file] or #files + 1) or 0
      out[#out + 1] = { group = group, file = file, line = c.line or 0, comment = c, path = c.file }
    end
  end
  for i, f in ipairs(files) do
    local list = comments.for_file(session, f.path)
    for _, h in ipairs(f.hunks) do
      if h.state == "unstaged" and not with_agent(list, h) then
        local line = math.max(h.new_start, 1)
        out[#out + 1] = { group = M.HUNK, file = i, line = line, path = f.path }
      end
    end
    -- Binary and mode-only changes have no Hunks; the file is the unit.
    if #f.hunks == 0 and f.unstaged > 0 then
      out[#out + 1] = { group = M.HUNK, file = i, line = 1, path = f.path }
    end
  end
  -- table.sort isn't stable: several Comments can share a line.
  for i, item in ipairs(out) do
    item.index = i
  end
  table.sort(out, function(a, b)
    if before(a, b) or before(b, a) then
      return before(a, b)
    end
    return a.index < b.index
  end)
  return out
end

--- The item after `from`, starting over at the end. `from` may be gone by now:
--- a resolved Comment or a Staged Hunk still marks where the user was.
---@param items iz.QueueItem[]
---@param from? iz.QueuePos nil starts at the beginning
---@return iz.QueueItem?
function M.next(items, from)
  if not from then
    return items[1]
  end
  -- Several Comments on one line: step through them by identity.
  for i, item in ipairs(items) do
    if from.comment and item.comment == from.comment then
      return items[i + 1] or items[1]
    end
  end
  for _, item in ipairs(items) do
    local tied = not before(item, from) and not before(from, item)
    if before(from, item) or (tied and item.comment and from.comment) then
      return item
    end
  end
  return items[1]
end

return M
