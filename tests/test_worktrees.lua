local H = require("tests.helpers")
local comments = require("iz.session.comments")
local hunks = require("iz.git.hunks")
local list_ui = require("iz.ui.worktrees")
local lock = require("iz.storage.lock")
local session = require("iz.session")
local signal = require("iz.signal")
local storage = require("iz.storage")
local workspace = require("iz.ui.workspace")
local worktrees = require("iz.git.worktrees")

local api = vim.api
local original_notify = vim.notify

local function wait()
  H.eq(vim.wait(10000, workspace.idle, 10), true)
end

local function open(root)
  vim.fn.chdir(root)
  workspace.open()
  wait()
  return assert(workspace.get())
end

local function overview(root)
  local by_name = {}
  local list = H.run(function()
    return worktrees.overview(root)
  end)
  for _, s in ipairs(list) do
    by_name[s.name] = s
  end
  return by_name, vim.tbl_map(function(s)
    return s.name
  end, list)
end

local function new_session(root)
  return H.run(function()
    return session.create(root)
  end)
end

--- Collects iz notifications until the test ends.
local function notifications()
  local seen = {}
  vim.notify = function(msg) ---@diagnostic disable-line: duplicate-set-field
    seen[#seen + 1] = msg
  end
  return seen
end

local T = MiniTest.new_set({
  hooks = {
    post_case = function()
      vim.notify = original_notify
      for _, win in ipairs(api.nvim_list_wins()) do
        if api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative ~= "" then
          pcall(api.nvim_win_close, win, true)
        end
      end
      workspace.close()
      wait()
      signal.stop()
    end,
  },
})

T["the list leaves out bare and vanished worktrees and names detached ones"] = function()
  H.eq(worktrees.parse(table.concat({
    "worktree /r.git\nbare",
    "worktree /r/main\nHEAD 1234567890\nbranch refs/heads/main",
    "worktree /r/a b\nHEAD 1234567890\nbranch refs/heads/feat/login\nlocked",
    "worktree /r/gone\nHEAD 1234567890\nbranch refs/heads/gone\nprunable gitdir file is gone",
    "worktree /r/spike\nHEAD abcdef1234\ndetached",
  }, "\n\n") .. "\n\n"), {
    { root = "/r/main", name = "main" },
    { root = "/r/a b", name = "feat/login" },
    { root = "/r/spike", name = "spike (abcdef1)" },
  })
end

T["the overview counts each worktree on its own and changes none of them"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(20), ["b.txt"] = "b\n" })
  local login, idle = H.worktree(root, "feat/login"), H.worktree(root, "idle")
  local s = new_session(login)
  H.write(login, "a.txt", H.lines(20, { [2] = "two", [15] = "fifteen" }))
  local c = comments.add(s, { scope = "session", body = "x" })
  comments.add(s, { scope = "session", body = "still with the agent" })
  comments.add_suggestion(s, { scope = "session", body = "look here" })
  session.save(s)
  -- Answered while another worktree was under review: not taken in yet.
  local reply = vim.json.encode({ id = c.id, claim = "addressed", note = "done" })
  H.write(login, ".iz/inbox/b_1.jsonl", reply .. "\n")
  H.write(login, ".iz/stop", "1\n")
  H.write(idle, "b.txt", "B\n")
  H.write(idle, "new.txt", "new\n")

  local by_name, order = overview(root)
  H.eq(order, { "feat/login", "idle", "main" })
  local l = by_name["feat/login"]
  H.eq({ l.files, l.added, l.removed, l.unstaged }, { 1, 2, 2, 2 })
  H.eq({ l.replies, l.suggestions, l.session, l.finished }, { 1, 1, true, true })
  H.eq({ by_name.idle.files, by_name.idle.session }, { 2, false })
  H.eq({ by_name.main.files, by_name.main.session }, { 0, false })

  -- Looking is free: no session, no lock, no consumed files.
  H.eq(vim.uv.fs_stat(idle .. "/.iz"), nil)
  H.eq(lock.owner(login), nil)
  H.eq(vim.uv.fs_stat(login .. "/.iz/inbox/b_1.jsonl") ~= nil, true)
  H.eq(vim.uv.fs_stat(login .. "/.iz/stop") ~= nil, true)
end

T["a worktree iz can't read says why instead of hiding the others"] = function()
  local root = H.repo()
  local other = H.worktree(root, "newer")
  local s = new_session(other)
  s.data.schema_version = 99
  session.save(s)
  local by_name = overview(root)
  H.eq(by_name.newer.error:find("schema version 99", 1, true) ~= nil, true)
  H.eq(by_name.main.error, nil)
end

T["a worktree inside another one is not a change to review there"] = function()
  local root = H.repo()
  local inner = H.worktree(root, "inner", root .. "/.claude/worktrees/inner")
  H.write(inner, "README.md", "changed\n")
  H.write(root, "new.txt", "new\n")
  local view = H.run(function()
    return hunks.compute(session.create(root))
  end)
  H.eq(vim.tbl_keys(view.by_path), { "new.txt" })
  H.eq(overview(root).main.files, 1)
end

T["the list lines up its columns and marks the worktree under review"] = function()
  local base = { added = 0, removed = 0, unstaged = 0, replies = 0, suggestions = 0 }
  local function row(over)
    return vim.tbl_extend("force", base, over)
  end
  local lines = list_ui.render({
    row({ root = "/l", name = "feat/login", session = true, files = 6, added = 120, removed = 14,
      unstaged = 4, replies = 2 }),
    row({ root = "/m", name = "main", session = true, files = 1, added = 4, removed = 8 }),
    row({ root = "/s", name = "spike", session = false, files = 9, finished = true }),
  }, "/m")
  H.eq(lines, {
    "   feat/login  6 files  +120 -14  2 replies · 4 hunks left ",
    " ● main        1 file   +4 -8     ✓ all staged ",
    "   spike       9 files            no session · agent finished ",
  })
end

T["picking a worktree moves the review there, and back, with its own comments"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" })
  local login = H.worktree(root, "feat/login")
  H.write(root, "a.txt", "main\n")
  H.write(login, "b.txt", "login\n")
  local first = open(root)
  comments.add(first.session, { scope = "session", body = "on main" })
  local tabs = #api.nvim_list_tabpages()

  -- Real keys from the file list: `w`, down to feat/login, <CR>.
  api.nvim_set_current_win(first.wins.files)
  api.nvim_feedkeys("w", "x", false)
  wait()
  H.eq(vim.bo.filetype, "iz-worktrees")
  local shown = api.nvim_buf_get_lines(0, 0, -1, false)
  for i, l in ipairs(shown) do
    if l:find("feat/login", 1, true) then
      api.nvim_win_set_cursor(0, { i, 0 })
    end
  end
  api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
  wait()

  local ws = assert(workspace.get())
  H.eq(ws.root, login)
  H.eq(ws.path, "b.txt")
  H.eq(#ws.session.data.comments, 0)
  H.eq(api.nvim_buf_get_name(api.nvim_win_get_buf(ws.wins.right)), login .. "/b.txt")
  -- Pickers and grep search the worktree under review.
  H.eq(vim.fn.getcwd(), login)
  H.eq(vim.wo[ws.wins.files].winbar:find("feat/login", 1, true) ~= nil, true)
  -- One review at a time: the first one's tab and lock are gone.
  H.eq(#api.nvim_list_tabpages(), tabs)
  H.eq(lock.owner(root), nil)
  H.eq(lock.owner(login).pid, vim.uv.os_getpid())

  workspace.switch(root)
  wait()
  ws = assert(workspace.get())
  H.eq(ws.root, root)
  H.eq(ws.session.data.comments[1].thread[1].body, "on main")
end

T["a worktree that can't be opened leaves the review where it is"] = function()
  local root = H.repo()
  local other = H.worktree(root, "other")
  local s = new_session(other)
  s.data.schema_version = 99
  session.save(s)
  local ws = open(root)
  local seen = notifications()
  workspace.switch(other)
  wait()
  vim.wait(200, function()
    return #seen > 0
  end, 10)
  H.eq(workspace.get(), ws)
  H.eq(api.nvim_win_is_valid(ws.wins.right), true)
  H.eq(lock.owner(other), nil)
  H.eq(seen[1]:find("schema version 99", 1, true) ~= nil, true)
end

T["work queued for the previous worktree is dropped after a switch"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" })
  local other = H.worktree(root, "other")
  H.write(root, "a.txt", "A\n")
  H.write(other, "b.txt", "B\n")
  local before = open(root)
  api.nvim_set_current_win(before.wins.files)
  workspace.switch(other)
  -- Asked for while the switch is still busy: a.txt has no diff over there.
  workspace.actions.open_under_cursor()
  H.eq(workspace.get(), before)
  wait()
  local ws = assert(workspace.get())
  H.eq({ ws.root, ws.path }, { other, "b.txt" })
  H.eq(vim.tbl_keys(ws.view.by_path), { "b.txt" })
end

T["commands follow the worktree under review"] = function()
  local root = H.repo()
  local other = H.worktree(root, "other")
  open(root)
  workspace.switch(other)
  wait()
  local ws = assert(workspace.get())
  comments.add(ws.session, { scope = "session", body = "for the other agent" })
  workspace.refresh()
  wait()
  vim.cmd("tabnew")
  vim.cmd.tcd(root)
  local seen = notifications()
  require("iz.commands").export()
  vim.wait(3000, function()
    return #seen > 0
  end, 10)
  vim.cmd("tabclose")
  H.eq(seen[1]:find("Brief copied", 1, true) ~= nil, true)
end

T["signals"] = MiniTest.new_set()

--- Starts the listeners and waits until they are up.
local function listen()
  signal.start()
  vim.wait(500)
end

T["signals"]["an agent finishing in another worktree is reported once and kept"] = function()
  local root = H.repo()
  local other = H.worktree(root, "feat/login")
  new_session(other)
  open(root)
  listen()
  local seen = notifications()
  H.write(other, ".iz/stop", "1\n")
  H.eq(vim.wait(3000, function()
    return #seen > 0
  end, 10), true)
  -- One write can raise several events.
  vim.wait(300)
  H.eq(seen, { "iz: agent finished in feat/login · :Iz worktrees to review it" })
  H.eq(vim.uv.fs_stat(other .. "/.iz/stop") ~= nil, true)

  -- Opening that worktree consumes it.
  workspace.switch(other)
  wait()
  H.eq(vim.wait(3000, function()
    return vim.uv.fs_stat(other .. "/.iz/stop") == nil
  end, 10), true)
  wait()
end

T["signals"]["an old signal in another worktree is not news at startup"] = function()
  local root = H.repo()
  local other = H.worktree(root, "other")
  new_session(other)
  H.write(other, ".iz/stop", "1\n")
  vim.fn.chdir(root)
  local seen = notifications()
  listen()
  H.eq(seen, {})
  H.eq(vim.uv.fs_stat(other .. "/.iz/stop") ~= nil, true)
end

T["signals"]["a worktree another Neovim reviews is left to it"] = function()
  local root = H.repo()
  local other = H.worktree(root, "other")
  new_session(other)
  -- PID 1 is always alive and never us.
  storage.write_json(storage.dir(other) .. "/lock", { pid = 1 })
  open(root)
  listen()
  local seen = notifications()
  H.write(other, ".iz/stop", "1\n")
  vim.wait(600)
  H.eq(seen, {})
end

return T
