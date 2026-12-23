-- The worktree list: every worktree of the repository with where its review
-- stands; picking one moves the review there.
local async = require("iz.async")
local config = require("iz.config")
local hl = require("iz.ui.highlights")
local util = require("iz.util")
local worktrees = require("iz.git.worktrees")

local api = vim.api
local M = {}

---@param s iz.WorktreeStatus
---@return {[1]: string, [2]: string}[] parts text and highlight group
local function state(s)
  if s.error then
    return { { s.error, "IzPartial" } }
  end
  local parts = {}
  if s.replies > 0 then
    parts[#parts + 1] = { util.plural(s.replies, "reply", "replies"), "IzClaim" }
  end
  if s.suggestions > 0 then
    parts[#parts + 1] = { util.plural(s.suggestions, "suggestion"), "IzSuggestion" }
  end
  if not s.session then
    parts[#parts + 1] = { "no session", "IzMuted" }
  elseif s.unstaged > 0 then
    parts[#parts + 1] = { util.plural(s.unstaged, "hunk") .. " left", "IzUnstaged" }
  elseif s.files > 0 then
    parts[#parts + 1] = { "✓ all staged", "IzStaged" }
  end
  if s.finished then
    parts[#parts + 1] = { "agent finished", "IzClaim" }
  end
  if s.elsewhere then
    parts[#parts + 1] = { "open in another Neovim", "IzPartial" }
  end
  return parts
end

---@param list iz.WorktreeStatus[]
---@param current? string root of the worktree being reviewed
---@return string[] lines, table[] marks `{ line, group, first_col, last_col }`, 1-based line
function M.render(list, current)
  local rows, width = {}, { 0, 0, 0 }
  for i, s in ipairs(list) do
    local files = s.files > 0 and util.plural(s.files, "file") or "no changes"
    -- Without a Session only files are counted, not lines.
    local counts = s.session and s.files > 0 and ("+%d -%d"):format(s.added, s.removed) or ""
    rows[i] = { s.name, files, counts }
    for c, text in ipairs(rows[i]) do
      width[c] = math.max(width[c], vim.fn.strdisplaywidth(text))
    end
  end
  local lines, marks = {}, {}
  for i, s in ipairs(list) do
    local here = s.root == current
    local line = here and " ● " or "   "
    if here then
      marks[#marks + 1] = { i, "IzStagedMark", 0, #line }
    end
    for c, text in ipairs(rows[i]) do
      local first = #line
      line = line .. text
      marks[#marks + 1] = { i, c == 1 and "IzDirectory" or "IzMuted", first, #line }
      line = line .. (" "):rep(width[c] - vim.fn.strdisplaywidth(text) + 2)
    end
    for p, part in ipairs(state(s)) do
      line = line .. (p > 1 and " · " or "")
      local first = #line
      line = line .. part[1]
      marks[#marks + 1] = { i, part[2], first, #line }
    end
    lines[i] = line .. " "
  end
  return lines, marks
end

--- Async. Shows the list; `on_select` gets the picked worktree.
---@param root string any worktree of the repository
---@param current? string root of the worktree being reviewed
---@param on_select fun(root: string, name: string)
---@return integer win
function M.open(root, current, on_select)
  hl.setup()
  local list = worktrees.overview(root)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "iz-worktrees"

  local win
  local function draw()
    local lines, marks = M.render(list, current)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, hl.ns, 0, -1)
    for _, m in ipairs(marks) do
      api.nvim_buf_set_extmark(buf, hl.ns, m[1] - 1, m[3], { end_col = m[4], hl_group = m[2] })
    end
    local width = 60
    for _, l in ipairs(lines) do
      width = math.max(width, vim.fn.strdisplaywidth(l))
    end
    width = math.max(1, math.min(width, vim.o.columns - 6))
    local height = math.max(1, math.min(#lines, vim.o.lines - 6))
    local k = config.options.keymaps.worktrees
    local hints = {}
    for _, h in ipairs({ { k.open, "open" }, { k.refresh, "refresh" }, { k.close, "close" } }) do
      if h[1] and h[1] ~= "" then
        hints[#hints + 1] = h[1] .. " " .. h[2]
      end
    end
    local float = {
      relative = "editor",
      row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
      col = math.floor((vim.o.columns - width) / 2),
      width = width,
      height = height,
      border = "rounded",
      style = "minimal",
      title = " worktrees ",
      title_pos = "center",
      footer = " " .. table.concat(hints, " · ") .. " ",
      footer_pos = "right",
    }
    if win then
      api.nvim_win_set_config(win, float)
    else
      win = api.nvim_open_win(buf, true, float)
      vim.wo[win].wrap = false
      vim.wo[win].cursorline = true
      vim.wo[win].winhighlight = table.concat({
        "NormalFloat:IzFloat",
        "FloatBorder:IzFloatBorder",
        "FloatTitle:IzFloatTitle",
        "FloatFooter:IzFloatFooter",
      }, ",")
    end
  end
  draw()

  local function close()
    if api.nvim_win_is_valid(win) then
      api.nvim_win_close(win, true)
    end
  end
  local function map(lhs, fn)
    if lhs and lhs ~= "" then
      vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  local k = config.options.keymaps.worktrees
  map(k.open, function()
    local picked = list[vim.fn.line(".")]
    close()
    if picked then
      on_select(picked.root, picked.name)
    end
  end)
  map(k.refresh, function()
    async.run(function()
      local fresh = worktrees.overview(root)
      if api.nvim_win_is_valid(win) then
        list = fresh
        draw()
      end
    end)
  end)
  map(k.close, close)
  map("<Esc>", close)
  return win
end

return M
