-- A Comment's whole thread in a float: where long messages are read and
-- answered. The panel and the inline comments only summarise.
local comments = require("iz.session.comments")
local config = require("iz.config")
local format = require("iz.ui.format")
local hl = require("iz.ui.highlights")
local util = require("iz.util")

local api = vim.api
local M = {}

local AUTHOR_HL = {
  user = "IzThreadUser",
  agent = "IzThreadAgent",
  coreviewer = "IzThreadCoreviewer",
}

-- A change longer than this is better read in the diff behind the thread.
M.MAX_CHANGE = 40

--- What the code did since the user's last message. An `addressed` that left
--- the lines alone is worth a line too; otherwise no change is no news.
---@param c iz.Comment
---@param change iz.CodeChange
---@param lines string[] appended to
---@param marks table[] appended to
local function render_change(c, change, lines, marks)
  local function add(text, group)
    lines[#lines + 1] = text
    if group then
      marks[#marks + 1] = { #lines, group, 0, #text }
    end
  end
  local elsewhere = change.elsewhere > 0
      and (" · %s elsewhere in this file"):format(util.plural(change.elsewhere, "change"))
    or ""
  if #change.lines == 0 then
    if comments.awaiting_user(c) and comments.claim(c) == "addressed" then
      local what = c.line and "these lines" or "this file"
      add("")
      add(("%s didn't change since your message%s"):format(what, elsewhere), "IzPartial")
    end
    return
  end
  add("")
  add("changed since your message" .. elsewhere, "IzMuted")
  -- A fence longer than any in the code, so the code can't close it.
  local fence = "```"
  for _, l in ipairs(change.lines) do
    for run in l:gmatch("`+") do
      if #run >= #fence then
        fence = ("`"):rep(#run + 1)
      end
    end
  end
  add(fence .. "diff")
  for i, l in ipairs(change.lines) do
    if i > M.MAX_CHANGE then
      break
    end
    local sign = l:sub(1, 1)
    add(l, sign == "+" and "IzKindAdded" or sign == "-" and "IzKindRemoved" or nil)
  end
  add(fence)
  if #change.lines > M.MAX_CHANGE then
    add(("… %d more lines in the diff"):format(#change.lines - M.MAX_CHANGE), "IzMuted")
  end
end

---@param c iz.Comment
---@param change? iz.CodeChange what happened to its code since the user's last message
---@return string[] lines, table[] marks `{ line, group, first_col, last_col }`, 1-based line
function M.render(c, change)
  local lines, marks = {}, {}
  -- The change below shows the old code already, next to the new one.
  local shown = change ~= nil and #change.lines > 0
  if c.anchor and c.anchor.state == "lost" and not shown then
    lines[#lines + 1] = "Originally on:"
    marks[#marks + 1] = { #lines, "IzMuted", 0, #lines[#lines] }
    lines[#lines + 1] = "```"
    vim.list_extend(lines, vim.split(c.anchor.snippet, "\n"))
    lines[#lines + 1] = "```"
  end
  for _, m in ipairs(c.thread) do
    if #lines > 0 then
      lines[#lines + 1] = ""
    end
    -- Plain text with a highlight, not markdown bold: conceal would show the
    -- `**` again whenever the cursor is on the line.
    local who = format.who(m)
    local head = who
    local tag = m.claim or (m.ask and "asked" or nil)
    if tag then
      head = head .. " · " .. tag
    end
    lines[#lines + 1] = head
    marks[#marks + 1] = { #lines, AUTHOR_HL[m.author] or "IzThreadUser", 0, #who }
    if #head > #who then
      marks[#marks + 1] = { #lines, "IzClaim", #who, #head }
    end
    local body = format.body(m)
    vim.list_extend(lines, vim.split(body, "\n"))
    if body ~= m.body then
      marks[#marks + 1] = { #lines, "IzMuted", 0, #body }
    end
  end
  if change then
    render_change(c, change, lines, marks)
  end
  return lines, marks
end

---@class iz.ThreadActions
---@field reply fun(c: iz.Comment)
---@field resolve fun(c: iz.Comment)
---@field ignore fun(c: iz.Comment)
---@field reopen fun(c: iz.Comment)
---@field send fun(c: iz.Comment)
---@field next fun(c: iz.Comment)

---@param c iz.Comment
---@param actions iz.ThreadActions
---@param change? iz.CodeChange
---@return integer win
function M.open(c, actions, change)
  local lines, marks = M.render(c, change)
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, hl.ns, m[1] - 1, m[3], { end_col = m[4], hl_group = m[2] })
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "markdown"

  -- A share of the screen, so it reads the same on a laptop and a wide
  -- monitor; never narrower than a line of prose unless the screen is.
  local size = config.options.thread
  local max_width = math.max(1, vim.o.columns - 6)
  local width = math.min(max_width, math.max(72, math.floor(vim.o.columns * size.width)))
  local text_width = width - 2 -- the sign column pads the text
  local rows = 0
  for _, l in ipairs(lines) do
    rows = rows + math.max(1, math.ceil(vim.fn.strdisplaywidth(l) / text_width))
  end
  local max_height = math.max(1, vim.o.lines - 8)
  local height = math.min(max_height, math.max(rows + 1, math.floor(vim.o.lines * size.height)))

  local k = config.options.keymaps.panel
  local next_key = config.options.keymaps.diff.next_waiting
  local hints = {}
  local send = comments.suggested(c) and k.send or nil
  for _, h in ipairs({
    { send, "send" },
    { k.reply, "reply" },
    { k.resolve, "resolve" },
    { k.ignore, "ignore" },
    { k.reopen, "reopen" },
    { next_key, "next" },
    { "q", "close" },
  }) do
    if h[1] and h[1] ~= "" then
      hints[#hints + 1] = h[1] .. " " .. h[2]
    end
  end

  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    border = "rounded",
    style = "minimal",
    title = " " .. format.headline(c) .. " · " .. c.status .. " ",
    title_pos = "center",
    footer = " " .. table.concat(hints, " · ") .. " ",
    footer_pos = "right",
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].breakindent = true
  vim.wo[win].conceallevel = 2
  vim.wo[win].winhighlight = table.concat({
    "NormalFloat:IzFloat",
    "FloatBorder:IzFloatBorder",
    "FloatTitle:IzFloatTitle",
    "FloatFooter:IzFloatFooter",
  }, ",")
  -- Read-only text: keep markdown rendered on the cursor line too.
  vim.wo[win].concealcursor = "nc"
  vim.wo[win].signcolumn = "yes:1"
  vim.wo[win].cursorline = false

  local function close()
    if api.nvim_win_is_valid(win) then
      api.nvim_win_close(win, true)
    end
  end
  local o = { buffer = buf, nowait = true, silent = true }
  local function map(lhs, fn)
    if lhs and lhs ~= "" then
      vim.keymap.set("n", lhs, function()
        close()
        fn(c)
      end, o)
    end
  end
  map(send, actions.send)
  map(k.reply, actions.reply)
  map(k.resolve, actions.resolve)
  map(k.ignore, actions.ignore)
  map(k.reopen, actions.reopen)
  map(next_key, actions.next)
  vim.keymap.set("n", "q", close, o)
  vim.keymap.set("n", "<Esc>", close, o)
  return win
end

return M
