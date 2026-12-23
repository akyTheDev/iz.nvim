local H = require("tests.helpers")
local changes = require("iz.session.changes")
local comments = require("iz.session.comments")
local session = require("iz.session")
local thread = require("iz.ui.thread")

local T = MiniTest.new_set()

local function setup(content)
  local root = H.repo({ ["a.txt"] = content })
  return H.run(function()
    return session.create(root)
  end)
end

local function on(s, first, last, extra)
  return comments.add(s, vim.tbl_extend("force", {
    scope = "line", file = "a.txt", side = "new", line = first, end_line = last or first,
    body = "handle the error",
  }, extra or {}))
end

local function code(s, c)
  local change = assert(changes.since(s, c))
  return change.lines, change.elsewhere
end

T["shows the commented lines before and after, and counts the rest"] = function()
  local s = setup(H.lines(20))
  local c = on(s, 10)
  H.eq({ code(s, c) }, { {}, 0 })
  -- The agent also added a line far above: the numbers no longer match.
  H.write(s.root, "a.txt", "new top\n" .. H.lines(20, { [10] = "ten\nand a guard" }))
  H.eq({ code(s, c) }, { { "-line 10", "+ten", "+and a guard" }, 1 })
end

T["lines added right next to the comment count, a neighbour's edit does not"] = function()
  local s = setup(H.lines(9))
  local c = on(s, 4, 5)
  H.write(s.root, "a.txt", H.lines(9, { [5] = "line 5\nguard" }))
  H.eq(code(s, c), { "+guard" })
  H.write(s.root, "a.txt", H.lines(9, { [3] = "line 3\nguard" }))
  H.eq(code(s, c), { "+guard" })
  H.write(s.root, "a.txt", H.lines(9, { [6] = "six" }))
  H.eq({ code(s, c) }, { {}, 1 })
end

T["starts over from the user's latest message"] = function()
  local s = setup(H.lines(5))
  local c = on(s, 3)
  H.write(s.root, "a.txt", H.lines(5, { [3] = "first try" }))
  comments.agent_reply(s, c, "addressed", "done")
  H.eq(code(s, c), { "-line 3", "+first try" })
  comments.reply(s, c, "not quite")
  H.eq(code(s, c), {})
  H.write(s.root, "a.txt", H.lines(5, { [3] = "second try" }))
  H.eq(code(s, c), { "-first try", "+second try" })
end

T["a suggestion compares from when it was sent, not from when it was written"] = function()
  local s = setup(H.lines(5))
  local c = comments.add_suggestion(s, { scope = "line", file = "a.txt", side = "new", line = 3,
    end_line = 3, body = "x" })
  H.eq(changes.since(s, c), nil)
  H.write(s.root, "a.txt", H.lines(5, { [3] = "mine" }))
  comments.send(s, c)
  H.write(s.root, "a.txt", H.lines(5, { [3] = "agent" }))
  H.eq(code(s, c), { "-mine", "+agent" })
end

T["a file comment shows every change; a deleted file reads as removed"] = function()
  local s = setup("a\nb\nc\n")
  local c = comments.add(s, { scope = "file", file = "a.txt", body = "x" })
  H.write(s.root, "a.txt", "A\nb\nC\n")
  H.eq({ code(s, c) }, { { "-a", "+A", "", "-c", "+C" }, 0 })
  os.remove(s.root .. "/a.txt")
  H.eq(code(s, c), { "-a", "-b", "-c" })
end

T["nothing to compare: session, deleted lines, binary files, older comments"] = function()
  local s = setup("a\nb\n")
  H.write(s.root, "bin", "\0\1\2")
  H.eq(changes.since(s, comments.add(s, { scope = "session", body = "x" })), nil)
  H.eq(changes.since(s, on(s, 1, 1, { side = "old" })), nil)
  H.eq(changes.since(s, comments.add(s, { scope = "file", file = "bin", body = "x" })), nil)
  local c = on(s, 1)
  changes.forget(s, c)
  H.eq(changes.since(s, c), nil)
end

T["bytes that are not UTF-8 survive"] = function()
  local s = setup("caf\233\nb\n")
  local c = on(s, 1)
  H.write(s.root, "a.txt", "cafe\nb\n")
  H.eq(code(s, c), { "-caf\233", "+cafe" })
end

T["moving an answered comment drops the old before; an unanswered one keeps a new one"] = function()
  local s = setup(H.lines(5))
  local lines = vim.split(H.lines(5), "\n")
  local c = on(s, 3)
  comments.move(s, c, lines, 4, 4)
  H.write(s.root, "a.txt", H.lines(5, { [4] = "four" }))
  H.eq(code(s, c), { "-line 4", "+four" })
  comments.agent_reply(s, c, "addressed", "done")
  comments.move(s, c, lines, 1, 1)
  H.eq(changes.since(s, c), nil)
end

T["thread"] = MiniTest.new_set()

local function comment(over)
  return vim.tbl_extend("force", {
    id = "c_1", scope = "line", file = "a.txt", side = "new", line = 3, end_line = 3,
    status = "open", attachments = {},
    anchor = { snippet = "old", context_before = {}, state = "lost" },
    thread = {
      { author = "user", body = "fix" },
      { author = "agent", claim = "addressed", body = "done" },
    },
  }, over or {})
end

T["thread"]["shows the change under the messages, in place of the lost snippet"] = function()
  H.eq(thread.render(comment(), { lines = { "-old", "+new" }, elsewhere = 2 }), {
    "you", "fix", "", "agent · addressed", "done", "",
    "changed since your message · 2 changes elsewhere in this file",
    "```diff", "-old", "+new", "```",
  })
  -- A comment from before iz kept snapshots still shows what it was on.
  H.eq(vim.list_slice(thread.render(comment()), 1, 4), { "Originally on:", "```", "old", "```" })
end

T["thread"]["says when an addressed comment's lines did not change"] = function()
  local none = { lines = {}, elsewhere = 0 }
  local function last(c)
    local lines = thread.render(c, none)
    return lines[#lines]
  end
  H.eq(last(comment()), "these lines didn't change since your message")
  -- Nobody claimed a change: nothing to point out.
  local asked = comment()
  asked.thread[2].claim = "question"
  H.eq(last(asked), "done")
  local waiting = comment()
  table.insert(waiting.thread, { author = "user", body = "again" })
  H.eq(last(waiting), "again")
end

T["thread"]["code with a fence in it can't close the block, and long changes are cut"] = function()
  local lines = thread.render(comment(), { lines = { "+```lua" }, elsewhere = 0 })
  H.eq({ lines[8], lines[10] }, { "````diff", "````" })
  local long = {}
  for i = 1, thread.MAX_CHANGE + 5 do
    long[i] = "+" .. i
  end
  lines = thread.render(comment(), { lines = long, elsewhere = 0 })
  H.eq(lines[#lines], "… 5 more lines in the diff")
end

return T
