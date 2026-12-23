-- Listens for `.iz/stop`, written by the Claude Code Stop hook, so iz can react
-- when the agent finishes even while the workspace is closed. Every worktree of
-- the repository is watched: agents run in parallel, the user reviews one.
local async = require("iz.async")
local git = require("iz.git")
local storage = require("iz.storage")
local worktrees = require("iz.git.worktrees")

local M = {}

---@class iz.SignalWatch
---@field handle uv.uv_fs_event_t
---@field name string
---@field seen? string Content of the last signal reported from a worktree not under review.

---@type table<string, iz.SignalWatch> by worktree root
local active = {}
-- The worktree at the cwd: without a workspace, its signals are ours to consume.
---@type string?
local home

M.FILE = "stop"

---@param root string
local function handle_stop(root)
  local path = storage.dir(root) .. "/" .. M.FILE
  if not vim.uv.fs_stat(path) then
    return
  end
  local workspace = require("iz.ui.workspace")
  local ws = workspace.get()
  if ws and ws.root == root then
    if not ws.readonly then
      os.remove(path)
      workspace.on_stop()
    end
    return
  end
  -- Another live Neovim owns the session; the signal is for it.
  local owner = require("iz.storage.lock").owner(root)
  if owner and owner.pid ~= vim.uv.os_getpid() then
    return
  end
  if root == home and not ws then
    os.remove(path)
    vim.notify("iz: agent finished · run :Iz to review", vim.log.levels.INFO)
    return
  end
  -- Not under review here: report it but leave the file, so the worktree list
  -- and whichever Neovim opens that worktree still see it. One signal can
  -- raise several events, the first before anything is written.
  local watch, content = active[root], storage.read_file(path)
  if watch and content and content ~= "" and watch.seen ~= content then
    watch.seen = content
    vim.notify(
      ("iz: agent finished in %s · :Iz worktrees to review it"):format(watch.name),
      vim.log.levels.INFO
    )
  end
end

---@param root string
local function unwatch(root)
  local watch = active[root]
  if watch then
    watch.handle:stop()
    watch.handle:close()
    active[root] = nil
  end
end

--- Looks again shortly after the set of watches changed. On macOS libuv
--- restarts one event stream for every watch in the process, the workspace's
--- included, and what is written meanwhile raises no event.
local function look_again()
  vim.defer_fn(function()
    for root in pairs(active) do
      handle_stop(root)
    end
    require("iz.ui.workspace").schedule_refresh()
  end, 200)
end

function M.stop()
  for root in pairs(active) do
    unwatch(root)
  end
  home = nil
end

--- Watches `.iz/` of every worktree that has one, for the repository at the
--- cwd and the one under review. Safe to call again: it only adds what is
--- new and drops what is gone.
function M.start()
  async.run(function()
    local cwd_root = git.toplevel(vim.fn.getcwd())
    local ws = require("iz.ui.workspace").get()
    local found = {}
    for _, root in ipairs({ cwd_root or false, ws and ws.root or false }) do
      if root and not found[root] then
        for _, w in ipairs(worktrees.list(root)) do
          if vim.uv.fs_stat(storage.dir(w.root)) then
            found[w.root] = w.name
          end
        end
      end
    end
    -- No await below: two overlapping calls must not watch a root twice.
    home = cwd_root
    local changed = false
    for root in pairs(active) do
      if not found[root] then
        changed = true
        unwatch(root)
      end
    end
    for root, name in pairs(found) do
      if active[root] then
        active[root].name = name
      else
        changed = true
        local handle = assert(vim.uv.new_fs_event())
        -- A signal that was already there is old news outside the home worktree;
        -- the worktree list shows it.
        local seen = storage.read_file(storage.dir(root) .. "/" .. M.FILE)
        active[root] = { handle = handle, name = name, seen = seen }
        handle:start(storage.dir(root), {}, function(_, filename)
          if filename == M.FILE then
            vim.schedule(function()
              handle_stop(root)
            end)
          end
        end)
        -- A signal written while Neovim was closed.
        handle_stop(root)
      end
    end
    -- A worktree just opened may have been watched all along, its signal left.
    if ws and active[ws.root] then
      handle_stop(ws.root)
    end
    if changed then
      look_again()
    end
  end)
end

return M
