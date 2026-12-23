-- The repository's worktrees and where the review of each one stands. Read-only:
-- looking at a worktree never starts a Session in it or takes its lock.
local async = require("iz.async")
local comments = require("iz.session.comments")
local git = require("iz.git")
local hunks = require("iz.git.hunks")
local inbox = require("iz.inbox")
local lock = require("iz.storage.lock")
local session_mod = require("iz.session")
local storage = require("iz.storage")

local M = {}

---@class iz.Worktree
---@field root string
---@field name string Branch, or the directory and commit when HEAD is detached.

---@class iz.WorktreeStatus : iz.Worktree
---@field files integer
---@field added integer
---@field removed integer
---@field unstaged integer Hunks not approved yet.
---@field replies integer Comments waiting for the user.
---@field suggestions integer Suggestions not sent yet.
---@field session boolean An active Session exists.
---@field finished boolean The agent finished a turn nobody has looked at yet.
---@field elsewhere boolean Another Neovim owns the Session.
---@field error? string Why the counts are missing.

--- Parses `git worktree list --porcelain`; bare and vanished ones are left out.
---@param text string
---@return iz.Worktree[]
function M.parse(text)
  local out = {}
  for _, block in ipairs(vim.split(text, "\n\n", { plain = true, trimempty = true })) do
    local w, skip, head = {}, false, ""
    for line in vim.gsplit(block, "\n", { plain = true }) do
      local key, value = line:match("^(%S+) ?(.*)$")
      if key == "worktree" then
        w.root = value
      elseif key == "HEAD" then
        head = value:sub(1, 7)
      elseif key == "branch" then
        w.name = value:gsub("^refs/heads/", "")
      elseif key == "bare" or key == "prunable" then
        skip = true
      end
    end
    if w.root and not skip then
      w.name = w.name or ("%s (%s)"):format(vim.fs.basename(w.root), head)
      out[#out + 1] = w
    end
  end
  return out
end

--- Async: call inside `async.run`.
---@param root string
---@return iz.Worktree[]
function M.list(root)
  return M.parse(git.run({ "worktree", "list", "--porcelain" }, { cwd = root }))
end

--- Counts what waits for the user, including files iz hasn't taken in yet:
--- only the Neovim that reviews a worktree may consume its inbox.
---@param session iz.Session
---@return integer replies, integer suggestions
local function waiting(session)
  local replied, suggestions = {}, 0
  for _, c in ipairs(session.data.comments) do
    if comments.awaiting_user(c) then
      replied[c.id] = true
    elseif comments.suggested(c) then
      suggestions = suggestions + 1
    end
  end
  for _, entry in ipairs(inbox.peek(storage.inbox_dir(session.root))) do
    local c = type(entry.id) == "string" and comments.find(session, entry.id)
    if c and c.status == "open" and comments.CLAIMS[entry.claim] then
      replied[c.id] = true
    end
  end
  for _, entry in ipairs(inbox.peek(require("iz.coreview").dir(session.root))) do
    if type(entry.body) == "string" then
      suggestions = suggestions + 1
    end
  end
  return vim.tbl_count(replied), suggestions
end

--- Async.
---@param w iz.Worktree
---@return iz.WorktreeStatus
function M.status(w)
  local owner = lock.owner(w.root)
  local s = {
    root = w.root,
    name = w.name,
    files = 0,
    added = 0,
    removed = 0,
    unstaged = 0,
    replies = 0,
    suggestions = 0,
    session = false,
    finished = vim.uv.fs_stat(storage.dir(w.root) .. "/stop") ~= nil,
    elsewhere = owner ~= nil and owner.pid ~= vim.uv.os_getpid(),
  }
  local ok, err = pcall(function()
    local session = session_mod.current(w.root)
    if not session then
      -- What a Session opened now would show: index -> working tree.
      local out = git.run({ "status", "--porcelain", "--untracked-files=all" }, { cwd = w.root })
      for line in vim.gsplit(out, "\n", { plain = true }) do
        -- The second column is the working tree; a space means nothing unstaged.
        if line ~= "" and line:sub(2, 2) ~= " " and not hunks.is_worktree(w.root, line:sub(4)) then
          s.files = s.files + 1
        end
      end
      return
    end
    s.session = true
    s.replies, s.suggestions = waiting(session)
    for _, f in ipairs(hunks.compute(session).files) do
      s.files = s.files + 1
      s.added, s.removed = s.added + f.added, s.removed + f.removed
      s.unstaged = s.unstaged + f.unstaged
    end
  end)
  if not ok then
    s.error = tostring(err):match("^([^\n]*)")
  end
  return s
end

---@param s iz.WorktreeStatus
local function urgency(s)
  if s.replies > 0 then
    return 1
  elseif s.suggestions > 0 then
    return 2
  elseif s.finished then
    return 3
  elseif s.unstaged > 0 then
    return 4
  end
  return s.files > 0 and 5 or 6
end

--- Every worktree with its status, what waits for the user first. Async.
---@param root string any worktree of the repository
---@return iz.WorktreeStatus[]
function M.overview(root)
  local list = M.list(root)
  local out = async.map(list, M.status)
  local order = {}
  for i, s in ipairs(out) do
    order[s.root] = i
  end
  table.sort(out, function(a, b)
    local ua, ub = urgency(a), urgency(b)
    if ua ~= ub then
      return ua < ub
    end
    return order[a.root] < order[b.root]
  end)
  return out
end

return M
