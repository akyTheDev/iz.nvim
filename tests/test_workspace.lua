local H = require("tests.helpers")
local hl = require("iz.ui.highlights")
local storage = require("iz.storage")
local workspace = require("iz.ui.workspace")

local api = vim.api

local function wait()
  H.eq(vim.wait(10000, workspace.idle, 10), true)
end

local function open(root)
  vim.fn.chdir(root)
  workspace.open()
  wait()
  return assert(workspace.get())
end

local function files_lines(ws)
  return api.nvim_buf_get_lines(ws.files_buf, 0, -1, false)
end

local T = MiniTest.new_set({
  hooks = {
    post_case = function()
      -- A failed case can leave a float open in insert mode; it must not
      -- hang the cases after it.
      vim.cmd("stopinsert")
      for _, win in ipairs(api.nvim_list_wins()) do
        if api.nvim_win_get_config(win).relative ~= "" then
          local buf = api.nvim_win_get_buf(win)
          pcall(function()
            vim.bo[buf].modified = false
          end)
          pcall(api.nvim_win_close, win, true)
        end
      end
      workspace.close()
      wait()
    end,
  },
})

T["opens a tab with the file list and a diff of the first file"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5), ["src/b.txt"] = "b\n" })
  H.write(root, "a.txt", H.lines(5, { [2] = "two" }))
  H.write(root, "src/b.txt", "b\nB\n")
  local ws = open(root)

  H.eq(files_lines(ws), {
    "M a.txt  +1 -1  ● new",
    "src/",
    "  M b.txt  +1 -0  ● new",
  })
  H.eq(ws.path, "a.txt")
  H.eq(api.nvim_buf_get_name(api.nvim_win_get_buf(ws.wins.right)), root .. "/a.txt")
  H.eq(vim.wo[ws.wins.left].diff, true)
  H.eq(vim.wo[ws.wins.right].diff, true)
  H.eq(api.nvim_buf_get_lines(api.nvim_win_get_buf(ws.wins.left), 1, 2, false), { "line 2" })
  -- Named, so tab lines and status lines don't say [Scratch].
  H.eq(api.nvim_buf_get_name(ws.files_buf), "iz://files")
end

T["opens on the first file left to review, in the list too"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" })
  open(root)
  H.write(root, "a.txt", "A\n")
  H.write(root, "b.txt", "B\n")
  H.git(root, { "add", "a.txt" })
  workspace.close()
  local ws = open(root)
  H.eq(ws.path, "b.txt")
  -- With the cursor elsewhere the preview would show that file instead.
  H.eq(ws.line_paths[api.nvim_win_get_cursor(ws.wins.files)[1]], "b.txt")
end

T["? lists the keys of the window, as configured"] = function()
  local help = require("iz.ui.help")
  local config = require("iz.config")
  config.setup({ keymaps = { panel = { ignore = "" } } })
  local lines = help.lines("panel")
  config.setup()
  H.eq(lines[1], " <CR>  open the thread and show its code")
  H.eq(vim.tbl_contains(lines, " i     ignore"), false)

  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "A\n")
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.files)
  api.nvim_feedkeys("?", "x", false)
  H.eq(api.nvim_win_get_config(0).title[1][1], " iz · files ")
  vim.cmd("close")
end

T["opening a file from the list puts the cursor on its first hunk"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = H.lines(9) })
  H.write(root, "a.txt", "A\n")
  H.write(root, "b.txt", H.lines(9, { [6] = "six" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.files)
  api.nvim_win_set_cursor(ws.wins.files, { 2, 0 })
  workspace.actions.open_under_cursor()
  wait()
  H.eq(ws.path, "b.txt")
  H.eq(api.nvim_get_current_win(), ws.wins.right)
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 6)

  workspace.actions.focus_files()
  H.eq(api.nvim_get_current_win(), ws.wins.files)
  H.eq(api.nvim_win_get_cursor(ws.wins.files)[1], 2)
end

T["moving through the file list shows the file under the cursor, focus stays"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = H.lines(30) })
  H.write(root, "a.txt", "A\n")
  H.write(root, "b.txt", H.lines(30, { [20] = "twenty" }))
  local ws = open(root)
  H.eq(ws.path, "a.txt")
  api.nvim_set_current_win(ws.wins.files)
  api.nvim_win_set_cursor(ws.wins.files, { 2, 0 })
  -- Headless Neovim fires CursorMoved only from its main loop, not for feedkeys.
  api.nvim_exec_autocmds("CursorMoved", { buffer = ws.files_buf })
  -- The preview is debounced.
  H.eq(vim.wait(3000, function()
    return ws.path == "b.txt"
  end, 10), true)
  wait()
  H.eq(api.nvim_get_current_win(), ws.wins.files)
  H.eq(api.nvim_buf_get_name(api.nvim_win_get_buf(ws.wins.right)), root .. "/b.txt")
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 20)

  -- <CR> moves into the file already shown.
  workspace.actions.open_under_cursor()
  wait()
  H.eq(api.nvim_get_current_win(), ws.wins.right)
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 20)
end

T["reading tab"] = MiniTest.new_set()

--- Jumps the way `gd` does: the LSP client puts the target in the current window.
---@param path string
---@param line integer 1-based
local function lsp_jump(path, line)
  local pos = { line = line - 1, character = 0 }
  local location = { uri = vim.uri_from_fname(path), range = { start = pos, ["end"] = pos } }
  vim.lsp.util.show_document(location, "utf-8", { focus = true })
end

local function close_reading_tab(ws)
  local reading = api.nvim_get_current_tabpage()
  api.nvim_set_current_tabpage(ws.tab)
  if reading ~= ws.tab and api.nvim_tabpage_is_valid(reading) then
    vim.cmd(api.nvim_tabpage_get_number(reading) .. "tabclose")
  end
end

T["reading tab"]["a jump out of the diff opens in the reading tab and the diff stays"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(10), ["lib.txt"] = H.lines(20) })
  H.write(root, "a.txt", H.lines(10, { [3] = "three" }))
  local ws = open(root)
  local diff_buf = api.nvim_win_get_buf(ws.wins.right)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })

  lsp_jump(root .. "/lib.txt", 12)
  H.eq(vim.wait(2000, function()
    return api.nvim_get_current_tabpage() ~= ws.tab
  end, 10), true)
  -- Reading: the target, at the definition, without the diff's options.
  H.eq(api.nvim_buf_get_name(0), root .. "/lib.txt")
  H.eq(api.nvim_win_get_cursor(0)[1], 12)
  H.eq({ vim.wo.diff, vim.wo.scrollbind, vim.wo.winbar }, { false, false, "" })
  -- Reviewing: untouched.
  H.eq(api.nvim_win_get_buf(ws.wins.right), diff_buf)
  H.eq(vim.wo[ws.wins.right].diff, true)
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 3)

  -- The next jump reuses the reading tab.
  local tabs = #api.nvim_list_tabpages()
  api.nvim_set_current_tabpage(ws.tab)
  api.nvim_set_current_win(ws.wins.right)
  vim.cmd("edit " .. root .. "/lib.txt")
  H.eq(vim.wait(2000, function()
    return api.nvim_get_current_tabpage() ~= ws.tab
  end, 10), true)
  H.eq(#api.nvim_list_tabpages(), tabs)
  H.eq(api.nvim_win_get_buf(ws.wins.right), diff_buf)
  close_reading_tab(ws)
end

T["reading tab"]["the diff comes back and stays clean if something slipped into it"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(10), ["lib.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(10, { [3] = "three" }))
  local ws = open(root)
  local diff_buf = api.nvim_win_get_buf(ws.wins.right)
  -- Without autocommands nothing moves it to the reading tab.
  api.nvim_set_current_win(ws.wins.right)
  vim.cmd("noautocmd edit " .. root .. "/lib.txt")
  local lib = api.nvim_get_current_buf()

  workspace.refresh()
  wait()
  -- A refresh redraws the diff instead of marking the stray buffer.
  H.eq(api.nvim_buf_get_extmarks(lib, hl.ns, 0, -1, {}), {})
  H.eq(api.nvim_win_get_buf(ws.wins.right), diff_buf)

  vim.cmd("noautocmd edit " .. root .. "/lib.txt")
  api.nvim_set_current_win(ws.wins.files)
  api.nvim_win_set_cursor(ws.wins.files, { 1, 0 })
  workspace.actions.open_under_cursor()
  wait()
  H.eq(api.nvim_win_get_buf(ws.wins.right), diff_buf)
end

T["staging from the diff marks the hunk and updates the list"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(20) })
  H.write(root, "a.txt", H.lines(20, { [2] = "two", [15] = "fifteen" }))
  local ws = open(root)

  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 2, 0 })
  workspace.actions.stage()
  wait()

  local file = ws.view.by_path["a.txt"]
  H.eq({ file.hunks[1].state, file.hunks[2].state }, { "staged", "unstaged" })
  H.eq(files_lines(ws), { "M a.txt  +2 -2  ◐ 1/2" })
  H.eq(vim.wo[ws.wins.files].winbar, " iz · 1/2 staged%=? keys ")

  local right = api.nvim_win_get_buf(ws.wins.right)
  local marks = api.nvim_buf_get_extmarks(right, hl.ns, 0, -1, { details = true })
  local staged = vim.tbl_filter(function(m)
    return m[4].hl_group == "IzStaged"
  end, marks)
  H.eq(#staged, 1)
  H.eq(staged[1][2], 1) -- 0-based row of line 2
end

T["next hunk jumps within the file and then to the next file"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(20), ["b.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(20, { [2] = "two", [15] = "fifteen" }))
  H.write(root, "b.txt", H.lines(5, { [4] = "four" }))
  local ws = open(root)

  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 1, 0 })
  workspace.actions.next_hunk()
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 2)
  workspace.actions.next_hunk()
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 15)
  workspace.actions.next_hunk()
  wait()
  H.eq(ws.path, "b.txt")
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 4)
end

T["flow"] = MiniTest.new_set()

--- Two files with three Hunks: a.txt lines 2 and 15, b.txt line 4.
local function three_hunks()
  local root = H.repo({ ["a.txt"] = H.lines(20), ["b.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(20, { [2] = "two", [15] = "fifteen" }))
  H.write(root, "b.txt", H.lines(5, { [4] = "four" }))
  return open(root)
end

local function press(keys)
  api.nvim_feedkeys(api.nvim_replace_termcodes(keys, true, false, true), "x", false)
  wait()
end

--- File and line under review, or the title of the open thread.
local function place(ws)
  local float = api.nvim_win_get_config(0)
  if float.relative ~= "" then
    return vim.trim(float.title[1][1])
  end
  return ws.path .. ":" .. api.nvim_win_get_cursor(ws.wins.right)[1]
end

T["flow"]["stage-and-go walks through every hunk without leaving the diff"] = function()
  local ws = three_hunks()
  local comments = require("iz.session.comments")
  press("\\in")
  H.eq({ place(ws), api.nvim_get_current_win() == ws.wins.right }, { "a.txt:2", true })
  press("\\iS")
  H.eq({ place(ws), ws.view.by_path["a.txt"].staged }, { "a.txt:15", 1 })
  -- Skipped, not staged: it comes around again.
  press("\\in")
  H.eq(place(ws), "b.txt:4")
  press("\\iS")
  H.eq({ place(ws), ws.view.by_path["b.txt"].staged }, { "a.txt:15", 1 })

  -- Commented on: waits for the agent, so it is not offered again.
  comments.add(ws.session, { scope = "line", file = "a.txt", side = "new", line = 15,
    end_line = 15, body = "why?" })
  local seen, original = {}, vim.notify
  vim.notify = function(msg) ---@diagnostic disable-line: duplicate-set-field
    seen[#seen + 1] = msg
  end
  press("\\in")
  vim.notify = original
  H.eq(seen, { "iz: nothing waits for you · 1 comment with the agent" })
  H.eq(place(ws), "a.txt:15")
end

T["flow"]["stage-and-go keeps its place with the filter on, which hides staged files"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = "b\n", ["c.txt"] = "c\n" })
  for _, name in ipairs({ "a", "b", "c" }) do
    H.write(root, name .. ".txt", name:upper() .. "\n")
  end
  local ws = open(root)
  workspace.actions.toggle_filter()
  wait()
  press("\\in")
  press("\\in")
  H.eq(place(ws), "b.txt:1")
  press("\\iS")
  H.eq(place(ws), "c.txt:1")
end

T["flow"]["replies come first, then suggestions, then hunks"] = function()
  local ws = three_hunks()
  local comments = require("iz.session.comments")
  local function on(line, body)
    return comments.add(ws.session, { scope = "line", file = "a.txt", side = "new", line = line,
      end_line = line, body = body })
  end
  local second, first, twin = on(9, "second"), on(5, "first"), on(9, "same line")
  comments.add_suggestion(ws.session, { scope = "file", file = "b.txt", body = "look" })
  -- Already among the hunks when the agent answers.
  press("\\in")
  for _, c in ipairs({ second, first, twin }) do
    H.write(ws.root, ".iz/inbox/" .. c.id .. ".jsonl",
      vim.json.encode({ id = c.id, claim = "addressed", note = c.id }) .. "\n")
  end
  workspace.refresh()
  wait()

  press("\\in")
  H.eq(place(ws), "a.txt:5 · addressed · open")
  -- Resolved in the thread; the next key works from where that leaves you.
  press("r")
  H.eq(first.status, "resolved")
  press("\\in")
  H.eq(place(ws), "a.txt:9 · addressed · open")
  H.eq(vim.tbl_contains(api.nvim_buf_get_lines(0, 0, -1, false), "second"), true)
  -- And from inside the thread, on to the other comment of that line.
  press("\\in")
  H.eq(vim.tbl_contains(api.nvim_buf_get_lines(0, 0, -1, false), "same line"), true)
  press("\\in")
  H.eq(place(ws), "b.txt · open")
  press("\\in")
  H.eq(place(ws), "a.txt:2")
end

T["the filter hides fully staged files and diffs against the index"] = function()
  local root = H.repo({ ["a.txt"] = "a\n", ["b.txt"] = "b\n" })
  H.write(root, "a.txt", "a\nA\n")
  H.write(root, "b.txt", "b\nB\n")
  local ws = open(root)
  -- Staged after the session opened, so it is an approval rather than part of Base.
  H.git(root, { "add", "a.txt" })
  workspace.refresh()
  wait()
  H.eq(#files_lines(ws), 2)

  workspace.actions.toggle_filter()
  wait()
  H.eq(files_lines(ws), { "M b.txt  +1 -0  ● new" })
  local left_name = api.nvim_buf_get_name(api.nvim_win_get_buf(ws.wins.left))
  H.eq(left_name:find("/index/", 1, true) ~= nil, true)
end

T["edits made in the workspace show up as unstaged"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "a\nagent\n")
  local ws = open(root)
  H.git(root, { "add", "a.txt" })
  workspace.refresh()
  wait()
  H.eq(files_lines(ws), { "M a.txt  +1 -0  ✓ staged" })

  api.nvim_set_current_win(ws.wins.right)
  api.nvim_buf_set_lines(0, -1, -1, false, { "mine" })
  vim.cmd("silent write")
  -- The save triggers a debounced refresh.
  vim.wait(3000, function()
    return files_lines(ws)[1] == "M a.txt  +2 -0  ● new"
  end, 20)
  wait()
  H.eq(files_lines(ws), { "M a.txt  +2 -0  ● new" })
end

--- Types `body` into the open comment editor and saves it.
local function type_and_save(body)
  local buf = api.nvim_get_current_buf()
  H.eq(vim.bo[buf].filetype, "iz-comment")
  vim.cmd("stopinsert")
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(body, "\n"))
  vim.cmd("write")
end

local function panel_lines(ws)
  return api.nvim_buf_get_lines(ws.panel.buf, 0, -1, false)
end

T["comments"] = MiniTest.new_set()

T["comments"]["the workspace keys work in the panel without running its plain keys"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "A\n")
  local ws = open(root)
  require("iz.session.comments").add(ws.session, { scope = "session", body = "x" })
  workspace.refresh()
  wait()
  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  -- Real keys (the default leader is `\`): `<leader>if` must not fall through
  -- to the panel's `i` (ignore).
  api.nvim_feedkeys("\\if", "x", false)
  wait()
  H.eq(ws.filter, true)
  H.eq(ws.session.data.comments[1].status, "open")
end

T["comments"]["the panel key opens the panel, moves into it, then closes it"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "A\n")
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)

  workspace.actions.toggle_panel()
  H.eq(api.nvim_get_current_win(), ws.panel.win)

  api.nvim_set_current_win(ws.wins.right)
  workspace.actions.toggle_panel()
  H.eq(api.nvim_get_current_win(), ws.panel.win)

  workspace.actions.toggle_panel()
  H.eq(ws.panel.win, nil)
  H.eq(api.nvim_get_current_win(), ws.wins.right)
end

T["comments"]["a line comment opens the panel, shows inline and counts in the list"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  H.eq(ws.panel.win, nil)

  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("use a constant")

  local c = ws.session.data.comments[1]
  local got = { c.scope, c.file, c.side, c.line, c.anchor.snippet }
  H.eq(got, { "line", "a.txt", "new", 3, "three" })
  H.eq(api.nvim_win_is_valid(ws.panel.win), true)
  H.eq(panel_lines(ws), {
    "Waiting for the agent (1)",
    "  a.txt:3",
    "    you    use a constant",
  })
  H.eq(files_lines(ws), { "M a.txt  +1 -1  ● new  1 open" })

  local inline = require("iz.ui.inline")
  local right = api.nvim_win_get_buf(ws.wins.right)
  local marks = api.nvim_buf_get_extmarks(right, inline.ns, 0, -1, { details = true })
  H.eq(#marks, 1)
  H.eq(marks[1][2], 2)
  H.eq(marks[1][4].virt_lines[1][2][1], "you: ")
  H.eq(marks[1][4].virt_lines[1][3][1], "use a constant")
end

T["comments"]["a comment on an unchanged base line lands on the working tree line"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(6) })
  H.write(root, "a.txt", "new top\n" .. H.lines(6, { [2] = "two" }))
  local ws = open(root)

  api.nvim_set_current_win(ws.wins.left)
  api.nvim_win_set_cursor(ws.wins.left, { 5, 0 })
  workspace.actions.comment_line()
  type_and_save("unchanged line")
  local c = ws.session.data.comments[1]
  H.eq({ c.side, c.line, c.anchor.snippet }, { "new", 6, "line 5" })

  -- A changed line on the base side is a real old-side comment.
  api.nvim_set_current_win(ws.wins.left)
  api.nvim_win_set_cursor(ws.wins.left, { 2, 0 })
  workspace.actions.comment_line()
  type_and_save("why change this")
  c = ws.session.data.comments[2]
  H.eq({ c.side, c.line, c.anchor.snippet }, { "old", 2, "line 2" })
end

T["comments"]["panel actions resolve, reply and move"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  workspace.actions.comment_session()
  type_and_save("check the login page")
  local c = ws.session.data.comments[1]

  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  workspace.actions.panel_reply()
  type_and_save("and the signup page")
  H.eq(#c.thread, 2)

  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  workspace.actions.panel_resolve()
  H.eq(c.status, "resolved")
  H.eq(panel_lines(ws), { "Closed (1)", "  ✓ resolved  session  check the login page" })
  H.eq(require("iz.session").load(root, ws.session.id).data.comments[1].status, "resolved")
end

T["comments"]["the panel shows first and last messages; lost reads as line changed"] = function()
  local c = {
    id = "c_1", scope = "line", file = "a.txt", side = "new", line = 4, end_line = 4,
    status = "open", attachments = {},
    anchor = { snippet = "x", context_before = {}, state = "lost" },
    thread = {
      { author = "user", body = "first\nsecond line", ts = "" },
      { author = "agent", claim = "question", body = "which one?", ts = "" },
      { author = "user", body = "the first", ts = "" },
      { author = "agent", claim = "addressed", body = "done", ts = "" },
    },
  }
  local other = vim.deepcopy(c)
  other.line, other.end_line, other.thread = 9, 9, { c.thread[2] }
  local lines = require("iz.ui.panel").render({ data = { comments = { c, other } } })
  H.eq(lines, {
    "Waiting for you (2)",
    "  a.txt:4 · line changed · addressed",
    "    you    first ⏎ second line",
    "    … 2 more",
    "    agent  done",
    "",
    "  a.txt:9 · lost · question",
    "    agent  which one?",
  })
end

T["comments"]["an inline comment fits its window, label included"] = function()
  local c = {
    id = "c_1", scope = "line", file = "a.txt", side = "new", line = 1, end_line = 1,
    status = "open", attachments = {},
    anchor = { snippet = "x", context_before = {}, state = "lost" },
    thread = {
      { author = "user", body = "x", ts = "" },
      { author = "agent", claim = "addressed", body = string.rep("long ", 20), ts = "" },
    },
  }
  local chunks = require("iz.ui.inline").virt_lines(c, 40)[1]
  H.eq(chunks[2][1], "addressed · line changed: ")
  local text = table.concat(vim.tbl_map(function(ch)
    return ch[1]
  end, chunks))
  H.eq(vim.fn.strchars(text), 40)
  H.eq(vim.fn.strcharpart(text, 39), "…")
end

T["comments"]["an inline comment's filler goes where the other diff side lines up"] = function()
  local mirror = require("iz.ui.inline").mirror_line
  -- Base 1..40 against: 3 lines inserted after 5, line 20 now two lines,
  -- lines 30-31 deleted.
  local hunks = {
    { old_start = 5, old_count = 0, new_start = 6, new_count = 3 },
    { old_start = 20, old_count = 1, new_start = 23, new_count = 2 },
    { old_start = 30, old_count = 2, new_start = 33, new_count = 0 },
  }
  local cases = {
    { "new", 2, 2 }, -- before every hunk
    { "new", 7, 5 }, -- inside an insertion: under the line before it
    { "new", 15, 12 }, -- after the insertion
    { "new", 23, 20 }, -- paired line of a changed hunk
    { "new", 24, 20 }, -- past the shorter side: its last line
    { "new", 33, 29 }, -- right above the deletion
    { "new", 40, 38 }, -- after everything
    { "old", 30, 33 }, -- a deleted line: under the line before the gap
    { "old", 38, 40 },
  }
  for _, case in ipairs(cases) do
    H.eq({ case[1], case[2], mirror(hunks, case[1], case[2]) }, case)
  end
  -- Two lines grown to four: past the second, under the shorter side's last line.
  local grown = { { old_start = 10, old_count = 2, new_start = 10, new_count = 4 } }
  H.eq(mirror(grown, "new", 13), 11)
  -- An insertion at the very top: the filler goes above the first line.
  H.eq(mirror({ { old_start = 0, old_count = 0, new_start = 1, new_count = 2 } }, "new", 1), 0)
end

T["comments"]["an inline comment keeps the two diff sides in line"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(10) })
  H.write(root, "a.txt", H.lines(10, { [2] = "two\nextra" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 6, 0 })
  workspace.actions.comment_line()
  type_and_save("on six")

  local ns = require("iz.ui.inline").ns
  local function virt(win)
    local buf = api.nvim_win_get_buf(win)
    return vim.tbl_map(function(m)
      return { m[2], #m[4].virt_lines }
    end, api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true }))
  end
  -- Working tree line 6 is base line 5: one virtual line under each.
  H.eq(virt(ws.wins.right), { { 5, 1 } })
  H.eq(virt(ws.wins.left), { { 4, 1 } })
end

T["comments"]["opening the panel keeps the two diff sides the same width"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "A\n")
  local ws = open(root)
  workspace.actions.toggle_panel()
  local l, r = api.nvim_win_get_width(ws.wins.left), api.nvim_win_get_width(ws.wins.right)
  H.eq(math.abs(l - r) <= 1, true)
end

T["comments"]["<CR> in the panel opens the whole thread, where r resolves it"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  local long = string.rep("word ", 60) .. "END"
  local c = require("iz.session.comments").add(ws.session, {
    scope = "line", file = "a.txt", side = "new", line = 3, end_line = 3,
    anchor = { snippet = "three", context_before = {}, state = "found" }, body = long,
  })
  workspace.refresh()
  wait()
  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  workspace.actions.panel_jump()
  wait()

  local float = api.nvim_get_current_win()
  H.eq(api.nvim_win_get_config(float).relative, "editor")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  H.eq(text:find("END", 1, true) ~= nil, true)
  -- The diff behind it is on the Comment's code.
  H.eq(api.nvim_win_get_cursor(ws.wins.right)[1], 3)

  api.nvim_feedkeys("r", "x", false)
  H.eq(c.status, "resolved")
  H.eq(api.nvim_win_is_valid(float), false)
end

T["comments"]["going to the panel from a commented line lands on that comment"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(9) })
  H.write(root, "a.txt", H.lines(9, { [2] = "two", [8] = "eight" }))
  local ws = open(root)
  local comments = require("iz.session.comments")
  for line, text in pairs({ [2] = "two", [8] = "eight" }) do
    comments.add(ws.session, {
      scope = "line", file = "a.txt", side = "new", line = line, end_line = line,
      anchor = { snippet = text, context_before = {}, state = "found" }, body = "on " .. line,
    })
  end
  workspace.refresh()
  wait()
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 8, 0 })
  workspace.actions.toggle_panel()
  H.eq(api.nvim_get_current_win(), ws.panel.win)
  H.eq(api.nvim_get_current_line(), "  a.txt:8")
end

T["comments"]["the thread opens from the commented line in the diff"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("use a constant")

  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.open_thread()
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), { "you", "use a constant" })
  vim.cmd("close")
end

T["comments"]["asking marks the comment until the agent answers"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(9) })
  H.write(root, "a.txt", H.lines(9, { [4] = "four", [5] = "five" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 4, 0 })
  api.nvim_feedkeys("Vj\\ia", "x", false)
  type_and_save("why both?")
  local c = ws.session.data.comments[1]
  H.eq({ c.line, c.end_line, c.thread[1].ask }, { 4, 5, true })
  H.eq(panel_lines(ws)[2], "  a.txt:4-5 · asked")
  local inline = require("iz.ui.inline")
  H.eq(inline.virt_lines(c, 80)[1][2][1], "asked: ")

  H.write(root, ".iz/inbox/b_1.jsonl",
    vim.json.encode({ id = c.id, claim = "answered", note = "they differ" }) .. "\n")
  workspace.refresh()
  wait()
  H.eq(vim.list_slice(panel_lines(ws), 1, 2), {
    "Waiting for you (1)", "  a.txt:4-5 · answered",
  })
  -- No code changed, and nobody said it did.
  H.eq(require("iz.ui.thread").render(c, require("iz.session.changes").since(ws.session, c)), {
    "you · asked", "why both?", "", "agent · answered", "they differ",
  })
end

T["comments"]["the thread shows what the agent changed since the comment"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(9) })
  H.write(root, "a.txt", H.lines(9, { [4] = "four" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 4, 0 })
  workspace.actions.comment_line()
  type_and_save("handle nil")
  H.write(root, "a.txt", H.lines(9, { [4] = "four, checked" }))
  local id = ws.session.data.comments[1].id
  H.write(root, ".iz/inbox/b_1.jsonl",
    vim.json.encode({ id = id, claim = "addressed", note = "done" }) .. "\n")
  workspace.refresh()
  wait()
  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  workspace.actions.panel_jump()
  wait()
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), {
    "you", "handle nil", "", "agent · addressed", "done", "",
    "changed since your message", "```diff", "-four", "+four, checked", "```",
  })
end

T["comments"]["the thread shows who wrote each message without markdown marks"] = function()
  local thread = require("iz.ui.thread")
  local lines, marks = thread.render({
    id = "c_1", scope = "line", file = "a.txt", line = 3, status = "open", attachments = {},
    thread = {
      { author = "user", body = "why?", ts = "" },
      { author = "agent", claim = "question", body = "revert it?\nor keep it", ts = "" },
    },
  })
  H.eq(lines, { "you", "why?", "", "agent · question", "revert it?", "or keep it" })
  H.eq(marks, {
    { 1, "IzThreadUser", 0, 3 },
    { 4, "IzThreadAgent", 0, 5 },
    { 4, "IzClaim", 5, #"agent · question" },
  })
end

T["comments"]["the thread float is roomy and keeps markdown rendered under the cursor"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("short")
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.open_thread()
  local float = api.nvim_get_current_win()
  H.eq(api.nvim_win_get_height(float), math.floor(vim.o.lines * 0.6))
  H.eq(api.nvim_win_get_width(float) >= math.min(72, vim.o.columns - 6), true)
  H.eq(vim.wo[float].concealcursor, "nc")
  vim.cmd("close")
end

T["summary"] = MiniTest.new_set()

--- Real order: the agent ran /iz-summary before :Iz.
local function repo_with_summary()
  local root = H.repo({ ["a.txt"] = H.lines(5), ["b.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  H.write(root, "b.txt", H.lines(5, { [4] = "four" }))
  H.write(root, ".iz/summaries/20261113-120000.jsonl", vim.json.encode({
    file = "a.txt",
    summary = "Line three now names the constant the parser expects.",
  }) .. "\n")
  return root
end

--- The leaves of `layout` (from winlayout()), depth first.
local function leaves(layout)
  if layout[1] == "leaf" then
    return { layout[2] }
  end
  local out = {}
  for _, child in ipairs(layout[2]) do
    vim.list_extend(out, leaves(child))
  end
  return out
end

T["summary"]["a strip above both diff sides shows it, only for a file that has one"] = function()
  local root = repo_with_summary()
  local ws = open(root)
  H.eq(ws.path, "a.txt")
  local strip = assert(ws.summary.win)
  H.eq(api.nvim_buf_get_lines(api.nvim_win_get_buf(strip), 0, -1, false), {
    "Line three now names the constant the parser expects.",
  })
  H.eq(vim.wo[strip].statusline, " a.txt · agent says")
  -- One column: the strip on top, the two diff sides side by side under it.
  local col = vim.tbl_filter(function(node)
    return node[1] == "col"
  end, vim.fn.winlayout()[2])[1]
  H.eq(leaves(col), { strip, ws.wins.left, ws.wins.right })
  H.eq(col[2][2][1], "row")
  H.eq({ vim.wo[ws.wins.left].diff, vim.wo[ws.wins.right].diff }, { true, true })

  -- The panel stays full height beside it, and the narrower strip grows to fit.
  local strip_buf = api.nvim_win_get_buf(strip)
  vim.bo[strip_buf].modifiable = true
  api.nvim_buf_set_lines(strip_buf, 0, -1, false, { string.rep("word ", 30) })
  vim.bo[strip_buf].modifiable = false
  local before = api.nvim_win_get_height(strip)
  workspace.actions.toggle_panel()
  H.eq(api.nvim_win_get_height(strip) > before, true)
  local top = vim.tbl_map(function(node)
    return node[1] == "leaf" and node[2] or node[1]
  end, vim.fn.winlayout()[2])
  H.eq(top, { ws.wins.files, "col", ws.panel.win })
  workspace.actions.toggle_panel()

  api.nvim_set_current_win(ws.wins.files)
  api.nvim_win_set_cursor(ws.wins.files, { 2, 0 })
  workspace.actions.open_under_cursor()
  wait()
  H.eq(ws.path, "b.txt")
  H.eq(api.nvim_win_is_valid(strip), false)
  H.eq({ vim.wo[ws.wins.left].diff, vim.wo[ws.wins.right].diff }, { true, true })
  local l, r = api.nvim_win_get_width(ws.wins.left), api.nvim_win_get_width(ws.wins.right)
  H.eq(math.abs(l - r) <= 1, true)
end

T["summary"]["the strip says when the file changed after the summary"] = function()
  local root = repo_with_summary()
  local ws = open(root)
  H.write(root, "a.txt", H.lines(5, { [3] = "three", [5] = "five" }))
  workspace.refresh()
  wait()
  local label = vim.wo[ws.summary.win].statusline
  H.eq(label, " a.txt · agent says · outdated: the file changed since")
end

T["co-reviewer"] = MiniTest.new_set()

--- Real order: the co-reviewer ran before :Iz, maybe before `.iz/` existed.
local function repo_with_suggestions()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  H.write(root, ".iz/coreview/20261113-120000.jsonl", table.concat({
    vim.json.encode({ file = "a.txt", line = 3, body = "three is a magic number" }),
    vim.json.encode({ file = "a.txt", body = "no test covers this" }),
  }, "\n") .. "\n")
  return root
end

T["co-reviewer"]["suggestions written before :Iz show up in their own group"] = function()
  local root = repo_with_suggestions()
  local ws = open(root)
  H.eq(panel_lines(ws), {
    "Suggested by the co-reviewer (2)",
    "  a.txt",
    "    co-reviewer  no test covers this",
    "",
    "  a.txt:3",
    "    co-reviewer  three is a magic number",
  })
  -- `.iz/` stays out of git even though the co-reviewer created it.
  H.eq(H.git(root, { "status", "--porcelain" }), "M a.txt")
  H.eq(vim.uv.fs_stat(root .. "/.iz/coreview/20261113-120000.jsonl"), nil)
end

T["co-reviewer"]["s sends a suggestion as it is and I ignores the rest"] = function()
  local root = repo_with_suggestions()
  local ws = open(root)
  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 5, 0 })
  api.nvim_feedkeys("s", "x", false)
  local sent = ws.session.data.comments[1]
  H.eq(sent.thread[2], { author = "user", body = "", ts = sent.thread[2].ts })
  H.eq(panel_lines(ws)[1], "Suggested by the co-reviewer (1)")
  H.eq(vim.tbl_contains(panel_lines(ws), "    you    sent to the agent"), true)
  local text = H.read(root, ".iz/brief.md")
  H.eq(text:find(sent.id .. " L3: three is a magic number", 1, true) ~= nil, true)
  -- Inline, the diff still says what was sent.
  local chunks = vim.tbl_map(function(chunk)
    return chunk[1]
  end, require("iz.ui.inline").virt_lines(sent, 80)[1])
  H.eq(table.concat(chunks), "  ┃ sent: three is a magic number")

  api.nvim_feedkeys("I", "x", false)
  H.eq(ws.session.data.comments[2].status, "ignored")
  H.eq(sent.status, "open")
end

T["co-reviewer"]["the thread names the co-reviewer and sends with s"] = function()
  local root = repo_with_suggestions()
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.open_thread()
  local float = api.nvim_get_current_win()
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), { "co-reviewer", "three is a magic number" })
  H.eq(api.nvim_win_get_config(float).footer[1][1]:find("^ s send") ~= nil, true)
  api.nvim_feedkeys("s", "x", false)
  H.eq(api.nvim_win_is_valid(float), false)
  H.eq(require("iz.session.comments").awaiting_agent(ws.session.data.comments[1]), true)
end

T["comments"]["the thread float scales with a wide screen"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("short")
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 250, 80
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.open_thread()
  local float = api.nvim_get_current_win()
  local size = { api.nvim_win_get_width(float), api.nvim_win_get_height(float) }
  vim.cmd("close")
  vim.o.columns, vim.o.lines = columns, lines
  H.eq(size, { 150, 48 })
end

T["comments"]["anchors follow the code on refresh and get lost when it disappears"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("x")
  local c = ws.session.data.comments[1]

  H.write(root, "a.txt", "new\n" .. H.lines(5, { [3] = "three" }))
  workspace.refresh()
  wait()
  H.eq({ c.line, c.anchor.state }, { 4, "found" })

  H.write(root, "a.txt", H.lines(5))
  workspace.refresh()
  wait()
  H.eq({ c.anchor.state, c.status }, { "lost", "open" })
  H.eq(panel_lines(ws)[2], "  a.txt:4 · lost")
end

T["comments"]["writes the Brief and picks up agent replies from the inbox"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 3, 0 })
  workspace.actions.comment_line()
  type_and_save("use a constant")
  local c = ws.session.data.comments[1]

  local text = H.read(root, ".iz/brief.md")
  local id = text:match("^# iz brief (b_%x+)")
  H.eq(text:find(c.id .. " L3: use a constant", 1, true) ~= nil, true)

  local reply = vim.json.encode({ id = c.id, claim = "addressed", note = "extracted" })
  H.write(root, (".iz/inbox/%s.jsonl"):format(id), reply)
  H.eq(vim.wait(3000, function()
    return #c.thread == 2
  end, 20), true)
  wait()
  H.eq(H.read(root, ".iz/brief.md"), "No pending comments.\n")
  H.eq(panel_lines(ws)[1], "Waiting for you (1)")
end

T["a stop signal refreshes the open workspace and is consumed"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  -- `.iz/` does not exist yet: opening the workspace must start the listener.
  local ws = open(root)
  local right = api.nvim_win_get_buf(ws.wins.right)
  -- The stop listener starts asynchronously; let it come up before the hook fires.
  vim.wait(500, function()
    return false
  end)

  -- The agent edits the open file and adds another, then its Stop hook fires.
  H.write(root, "a.txt", "agent\n")
  H.write(root, "new.txt", "n\n")
  H.write(root, ".iz/stop", "1\n")
  H.eq(vim.wait(3000, function()
    return #ws.view.files == 2
  end, 20), true)
  wait()
  H.eq(vim.uv.fs_stat(root .. "/.iz/stop"), nil)
  H.eq(api.nvim_buf_get_lines(right, 0, -1, false), { "agent" })
  require("iz.signal").stop()
end

T["comments"]["the comment editor discards an empty body"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  local ws = open(root)
  workspace.actions.comment_session()
  type_and_save("   ")
  H.eq(#ws.session.data.comments, 0)
end

T["editor"] = MiniTest.new_set()

--- Floats other than the current window, with their buffer lines.
local function other_floats()
  local out = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if win ~= api.nvim_get_current_win() and api.nvim_win_get_config(win).relative ~= "" then
      out[#out + 1] = win
    end
  end
  return out
end

T["editor"]["shows the code being commented on above the input"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(9) })
  H.write(root, "a.txt", H.lines(9, { [4] = "four", [5] = "five" }))
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  api.nvim_win_set_cursor(ws.wins.right, { 4, 0 })
  vim.cmd("normal! Vj")
  workspace.actions.comment_line()
  local input = api.nvim_get_current_win()
  local ctx = other_floats()
  H.eq(#ctx, 1)
  local ctx_buf = api.nvim_win_get_buf(ctx[1])
  H.eq(api.nvim_buf_get_lines(ctx_buf, 0, -1, false), { "four", "five" })
  H.eq(api.nvim_win_get_config(ctx[1]).title[1][1], " comment · a.txt:4-5 ")
  H.eq(api.nvim_win_get_config(ctx[1]).focusable, false)
  -- Line numbers are drawn, not part of the text.
  local numbers = vim.tbl_map(function(m)
    return m[4].virt_text[1][1]
  end, api.nvim_buf_get_extmarks(ctx_buf, -1, 0, -1, { details = true }))
  H.eq(numbers, { "4  ", "5  " })
  -- Leaving the input any way, here `:close`, takes the context with it.
  api.nvim_set_current_win(input)
  vim.cmd("stopinsert")
  vim.cmd("close")
  H.eq(vim.wait(1000, function()
    return not api.nvim_win_is_valid(ctx[1])
  end, 10), true)
end

T["editor"]["a reply shows the thread it answers"] = function()
  local root = H.repo({ ["a.txt"] = H.lines(5) })
  H.write(root, "a.txt", H.lines(5, { [3] = "three" }))
  local ws = open(root)
  local comments = require("iz.session.comments")
  local c = comments.add(ws.session, {
    scope = "line", file = "a.txt", side = "new", line = 3, end_line = 3,
    anchor = { snippet = "three", context_before = {}, state = "found" }, body = "why?",
  })
  comments.agent_reply(ws.session, c, "question", "keep it?")
  workspace.refresh()
  wait()
  api.nvim_set_current_win(ws.panel.win)
  api.nvim_win_set_cursor(ws.panel.win, { 2, 0 })
  workspace.actions.panel_reply()
  local ctx = other_floats()[1]
  H.eq(api.nvim_buf_get_lines(api.nvim_win_get_buf(ctx), 0, -1, false), {
    "you", "why?", "", "agent · question", "keep it?",
  })
  H.eq(api.nvim_win_get_config(ctx).title[1][1], " reply · a.txt:3 ")
  vim.cmd("stopinsert")
  vim.cmd("close")
end

T["editor"]["a session comment has no context, only its title"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  open(root)
  workspace.actions.comment_session()
  H.eq(other_floats(), {})
  H.eq(api.nvim_win_get_config(0).title[1][1], " comment · session ")
  vim.cmd("stopinsert")
  vim.cmd("close")
end

T["editor"]["templates sit under the input and a number inserts one"] = function()
  require("iz.config").setup({ templates = { "Add a test", "Two\nlines", "", "Simplify" } })
  MiniTest.finally(function()
    require("iz.config").setup()
  end)
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  local ws = open(root)
  api.nvim_set_current_win(ws.wins.right)
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 120, 40
  workspace.actions.comment_line()
  local input = api.nvim_get_current_win()
  local listed
  for _, win in ipairs(other_floats()) do
    local text = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, -1, false)
    if text[1] == "1  Add a test" then
      listed = win
      H.eq(text, { "1  Add a test", "2  Two ⏎ lines", "3  Simplify" })
    end
  end
  -- Right below the input, on its shared border.
  local top = api.nvim_win_get_position(input)[1] + api.nvim_win_get_height(input) + 1
  H.eq(api.nvim_win_get_position(listed)[1], top)

  local function keys(k)
    vim.cmd("stopinsert")
    api.nvim_feedkeys(api.nvim_replace_termcodes(k, true, false, true), "x", false)
  end
  -- Real keys, in insert mode: fills the empty input, then adds at the cursor.
  keys("i<C-t>2")
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), { "Two", "lines" })
  keys("A: <C-t>3")
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), { "Two", "lines: Simplify" })
  -- A number without a template changes nothing.
  keys("<C-t>7")
  keys("<C-t>x")
  H.eq(api.nvim_buf_get_lines(0, 0, -1, false), { "Two", "lines: Simplify" })
  keys("<C-s>")
  H.eq(ws.session.data.comments[1].thread[1].body, "Two\nlines: Simplify")
  H.eq({ api.nvim_win_is_valid(input), api.nvim_win_is_valid(listed) }, { false, false })
  vim.o.columns, vim.o.lines = columns, lines
end

T["editor"]["every part fits a small screen"] = function()
  local many = {}
  for i = 1, 12 do
    many[i] = "template " .. i
  end
  require("iz.config").setup({ templates = many })
  MiniTest.finally(function()
    require("iz.config").setup()
  end)
  local root = H.repo({ ["a.txt"] = H.lines(30) })
  H.write(root, "a.txt", H.lines(30, { [2] = "two" }))
  local ws = open(root)
  local lines = vim.o.lines
  vim.o.lines = 18
  api.nvim_set_current_win(ws.wins.right)
  vim.cmd("normal! ggVG")
  workspace.actions.comment_line()
  local bottom = 0
  for _, win in ipairs(vim.list_extend(other_floats(), { api.nvim_get_current_win() })) do
    H.eq(api.nvim_win_get_height(win) >= 1, true)
    local row = api.nvim_win_get_position(win)[1]
    bottom = math.max(bottom, row + api.nvim_win_get_height(win))
  end
  vim.o.lines = lines
  H.eq(bottom < 18, true)
  vim.cmd("stopinsert")
  vim.cmd("close")
end

T["editor"]["takes its size from the screen"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  open(root)
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 250, 80
  workspace.actions.comment_session()
  local size = { api.nvim_win_get_width(0), api.nvim_win_get_height(0) }
  vim.cmd("stopinsert")
  vim.cmd("close")
  vim.o.columns, vim.o.lines = columns, lines
  H.eq(size, { 150, 24 })
end

T["editor"]["no completion, suggestions or language servers in the comment buffer"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  open(root)
  workspace.actions.comment_session()
  local buf = api.nvim_get_current_buf()
  H.eq(vim.bo[buf].filetype, "iz-comment")
  -- Highlighted as markdown without being a markdown buffer.
  H.eq(vim.treesitter.language.get_lang("iz-comment"), "markdown")
  H.eq({ vim.b[buf].completion, vim.b[buf].copilot_enabled }, { false, false })
  H.eq(vim.b[buf].copilot_suggestion_hidden, true)

  -- A server that attaches to every buffer is detached again.
  local fake = function()
    return {
      request = function(method, _, callback)
        if method == "initialize" then
          callback(nil, { capabilities = {} })
        end
        return true, 1
      end,
      notify = function()
        return true
      end,
      is_closing = function()
        return false
      end,
      terminate = function() end,
    }
  end
  local config = { name = "everywhere", cmd = fake, root_dir = root }
  local id = assert(vim.lsp.start(config, { bufnr = buf }))
  MiniTest.finally(function()
    local client = vim.lsp.get_client_by_id(id)
    if client then
      client:stop(true)
    end
  end)
  H.eq(vim.wait(2000, function()
    return #vim.lsp.get_clients({ bufnr = buf }) == 0
  end, 10), true)

  -- The placeholder shows only while the buffer is empty.
  local function placeholder()
    local ns = api.nvim_get_namespaces()["iz.editor"]
    return #api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0
  end
  H.eq(placeholder(), true)
  api.nvim_buf_set_lines(buf, 0, -1, false, { "text" })
  api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  H.eq(placeholder(), false)
  vim.cmd("stopinsert")
  vim.bo[buf].modified = false
  vim.cmd("close")
end

T["close removes the tab, scratch buffers and the lock"] = function()
  local root = H.repo({ ["a.txt"] = "a\n" })
  H.write(root, "a.txt", "b\n")
  local tabs = #api.nvim_list_tabpages()
  local ws = open(root)
  local files_buf = ws.files_buf
  H.eq(#api.nvim_list_tabpages(), tabs + 1)
  workspace.close()
  H.eq(#api.nvim_list_tabpages(), tabs)
  H.eq(api.nvim_buf_is_valid(files_buf), false)
  H.eq(vim.uv.fs_stat(storage.dir(root) .. "/lock"), nil)
end

return T
