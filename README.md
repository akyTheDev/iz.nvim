<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
  <img src="assets/logo-light.svg" width="96" height="96" alt="iz.nvim logo">
</picture>

# iz.nvim

**English** | [Türkçe](README.tr.md)

Review the code your AI agent wrote without leaving Neovim, send it line-precise comments, and check its answers until the work is done.

[![iz.nvim demo: stage a file, comment on a line, check the agent's reply, resolve it and close the Session](demo/iz-demo.gif)](demo/iz-demo.mp4)

*One review loop in about a minute. Click to download the full-resolution video.*

```
:Iz  →  review, stage, comment  →  /iz in Claude Code  →  agent fixes and replies  →  :Iz  →  … → :IzDone
```

- **Staging is approval.** Stage a Hunk when you're happy with it. The next pass shows only what you haven't approved, including agent changes on top of approved code.
- **Comments go back with exact lines.** The agent gets a compact Brief (`.iz/brief.md`) with `file:line` for every comment it has to act on, not a vague paragraph.
- **The agent claims, you decide.** The agent replies `addressed`, `declined`, `question` or `answered`; only you resolve a comment.
- **One Session per task.** Each Session diffs against a snapshot taken when it opened, so the previous task's uncommitted work stays out of the way.

No MCP server and no background process: Neovim and the agent talk only through files in `.iz/`.

## Requirements

- Neovim 0.10+ (0.12 recommended for character-level diff highlights)
- git
- Optional: `pngpaste` (macOS), `wl-paste` or `xclip` (Linux) for pasting screenshots into comments

## Install

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "akythedev/iz.nvim",
  version = "*", -- latest release; drop it to follow main
  cmd = { "Iz", "IzDone", "IzExport", "IzInstallClaude" },
  opts = {},
}
```

Then, once:

```vim
:IzInstallClaude
```

This writes the `/iz`, `/iz-coreview` and `/iz-summary` skills to `~/.claude/skills/` and adds a Stop hook to `~/.claude/settings.json`, so iz knows when the agent finishes a turn. The hook does nothing in projects without `.iz/`. A backup is written next to `settings.json`, and `:IzInstallClaude!` removes both again. Check the setup with `:checkhealth iz`.

## The loop

1. Give the agent a task.
2. `:Iz` opens the workspace: files on the left, the Base on the middle-left, the working tree on the middle-right, and comments on the right once there are any.
3. Stage what you approve and comment on what you don't.
4. Run `/iz` in Claude Code. It reads the Brief, fixes the code and writes its replies to `.iz/inbox/`.
5. iz picks up the replies and changes. With the filter (`<leader>if` / `f`) you see only what you haven't approved yet.
6. Resolve comments whose fix you've checked, or reply to send them back.
7. `:IzDone` when the task is finished, then start the next one with `:Iz`.

Open a thread (`<CR>` in the panel, `<leader>ik` in the diff) to check a fix without hunting for it: under the messages, iz shows what changed on the commented lines since your last message.

```
you
Handle the error here

agent · addressed
Returns early when the file can't be read

changed since your message
-local data = read(path)
+local data, err = read(path)
+if not data then return nil, err end
```

If the agent says `addressed` but those lines are the same, the thread says so. Changes in other files don't show here; the agent's note should mention them.

Not sure why the code is the way it is? `<leader>ia` asks: the comment goes to the agent marked "answer only", and it explains in the thread, claim `answered`, without touching the code. A plain reply after that turns the question into work. Asking needs the current `/iz` skill, so run `:IzInstallClaude` again after updating from 2.x.

Using another agent? `:IzExport` copies the Brief, inbox instructions included, to the clipboard. Any agent that can write a file can answer.

## Co-reviewer

For bigger tasks, let a second agent take the first look. Run `/iz-coreview` in Claude Code after the agent finishes: a co-reviewer starts in a fresh context, reads the uncommitted changes and writes its findings to `.iz/coreview/`. It doesn't edit code and doesn't talk to the agent.

Name your own review skill or a focus after the command, and the co-reviewer follows it instead of its default (bugs, missing cases and risks, no style):

```
/iz-coreview code-review
/iz-coreview check error handling in the new endpoints
```

Open `:Iz` and the findings are in the panel under "Suggested by the co-reviewer", and inline in the diff. Nothing reaches the agent until you decide:

- `s` sends a suggestion as it is (the thread records "sent to the agent").
- `a` sends it with a note of your own.
- `i` ignores it; `I` ignores every suggestion you haven't sent.

Add your own comments too, then run `/iz` as usual: the agent gets everything you sent in one Brief, and each thread shows the co-reviewer, you and the agent together.

## Summaries

The diff shows what changed; only the agent knows why. After a larger task, run `/iz-summary` in the same Claude Code conversation: the agent writes one to three sentences for each file with at least 20 changed lines (`/iz-summary 50` raises the bar) to `.iz/summaries/`.

In `:Iz`, a file with a summary gets a strip above both sides of its diff, marked "agent says". It's the agent's claim, not a verdict: read the code anyway. When the file changes after the summary was written, the strip says "outdated". Files without a summary get no strip. Set `summary_height = 0` to never show it.

## Worktrees

Running agents in parallel, each in its own [git worktree](https://git-scm.com/docs/git-worktree)? Review them all from one Neovim. `w` in the file list, `<leader>iw` in the diff, or `:Iz worktrees` lists every worktree of the repository, what waits for you first:

```
   feat/login  6 files  +120 -14  2 replies · 4 hunks left
   fix/anchor  2 files  +18 -3    2 hunks left · agent finished
 ● main        3 files  +42 -8    ✓ all staged
   feat/send   9 files            no session
```

`<CR>` moves the review there: files, diff and comments are that worktree's, and the tab's directory follows, so pickers and grep search the right code. Each worktree keeps its own Session, so nothing is lost by going back and forth. Picking one with no session starts one.

When an agent finishes in a worktree you aren't looking at, iz says which. This works for worktrees you have opened in iz at least once.

## Keys

| Where | Key | Action |
| --- | --- | --- |
| File list | `<CR>` | open the file in the diff and jump to its first hunk |
| | `s` / `u` / `x` | stage / unstage / discard the file |
| | `U` | undo the last discard |
| | `c` | comment on the file |
| | `f` | toggle "unstaged only" |
| | `p` | go to the comment panel (from inside it: close it) |
| | `w` | review another worktree |
| | `R` / `q` | refresh / close |
| Everywhere | `?` (diff: `<leader>i?`) | list the keys of this window |
| Diff | `<leader>in` | next thing waiting for you |
| | `<leader>iS` | stage the hunk and go to the next thing waiting |
| | `]h` / `[h` | next / previous hunk (continues into the next file) |
| | `<leader>is` / `iu` / `ix` | stage / unstage / discard hunk (visual: every hunk in range) |
| | `<leader>iU` | undo the last discard |
| | `<leader>ic` | comment on the line (visual: on the range) |
| | `<leader>iC` | comment on the hunk |
| | `<leader>ia` | ask about the line (visual: the range); the agent answers without changing code |
| | `<leader>ik` | read the comment thread on this line |
| | `<leader>il` | back to the file list |
| | `<leader>if` / `ip` / `iq` | filter / go to panel / close |
| | `<leader>iw` | review another worktree |
| Panel | `<CR>` | open the thread (whole conversation) and show its code |
| | `a` | reply |
| | `r` / `i` / `o` | resolve / ignore / reopen |
| | `s` | send a co-reviewer suggestion to the agent as it is |
| | `I` | ignore every unsent co-reviewer suggestion |
| | `m` | move a comment to the cursor line in the diff |
| Thread | `a` / `r` / `i` / `o` | reply / resolve / ignore / reopen |
| | `s` | send (co-reviewer suggestions) |
| | `q` / `<Esc>` | close |
| Worktrees | `<CR>` / `R` / `q` | review it / refresh / close |
| Comment editor | `<C-s>` or `:w` | save |
| | `q` | cancel |
| | `<C-t>` + number | insert one of your `templates` |
| | `<C-v>` (insert) | paste a screenshot (falls back to normal `<C-v>`) |

The file list's title keeps score: hunks staged out of all, and open comments. Moving the cursor through the list shows each file in the diff while you stay in the list; `<CR>` moves into it. Turn this off with `preview_on_move = false`.

Diff-window keys use `<leader>i` because the right side is your real file and stays editable. Your own edits show up as Unstaged like the agent's. `<leader>in`, `if`, `ip`, `il`, `iw` and `iq` also work in the file list and the panel.

Two keys are enough for most of a review. `<leader>in` takes you to the next thing that waits for you: the agent's replies first, then co-reviewer suggestions, then hunks you haven't approved. `<leader>iS` stages the hunk and moves on. Hunks you commented on are skipped until the agent answers; anything you pass over comes around again. `<leader>in` works inside a thread too.

Reading code while reviewing: `gd`, `:edit` or a file picker from a diff window opens the file in a reading tab, right after the review, with the cursor on the target. The diff stays as it was; `gT` or `:Iz` takes you back. Later jumps reuse the same reading tab.

## Commands

| Command | |
| --- | --- |
| `:Iz` | open the workspace, starting a Session if none is active |
| `:Iz comment` | comment on the whole Session (screenshots welcome) |
| `:Iz worktrees` | list the repository's worktrees and review another one |
| `:Iz history` | browse past Sessions and their threads |
| `:IzDone` | close the Session; open comments are ignored after you confirm |
| `:IzExport` | copy the Brief for any agent |
| `:IzInstallClaude[!]` | install (or remove) the Claude Code skills and hook |

## Configuration

Defaults, all optional:

```lua
require("iz").setup({
  files_width = 42,
  panel_width = 56,
  summary_height = 5, -- rows of the agent's summary above the diff; 0 hides it
  preview_on_move = true, -- the diff follows the cursor in the file list
  thread = { width = 0.6, height = 0.6 }, -- thread float, as a share of the screen
  editor = { width = 0.6, height = 0.3 }, -- comment editor: width, and height of the input
  templates = {}, -- comments you write often, e.g. { "Add a test for this", "Simplify this" }
  keymaps = {
    paste_image = "<C-v>",
    template = "<C-t>", -- then the template's number
    files = { open = "<CR>", stage = "s", unstage = "u", discard = "x", undo_discard = "U",
              toggle_filter = "f", comment = "c", toggle_panel = "p", refresh = "R",
              worktrees = "w", close = "q", help = "?" },
    diff = { stage = "<leader>is", unstage = "<leader>iu", discard = "<leader>ix",
             undo_discard = "<leader>iU", toggle_filter = "<leader>if", comment = "<leader>ic",
             comment_hunk = "<leader>iC", ask = "<leader>ia", open_thread = "<leader>ik",
             next_waiting = "<leader>in", stage_next = "<leader>iS",
             toggle_panel = "<leader>ip", focus_files = "<leader>il",
             next_hunk = "]h", prev_hunk = "[h", worktrees = "<leader>iw",
             close = "<leader>iq", help = "<leader>i?" },
    panel = { jump = "<CR>", reply = "a", resolve = "r", ignore = "i", reopen = "o",
              send = "s", ignore_suggestions = "I", move = "m", close = "q", help = "?" },
    worktrees = { open = "<CR>", refresh = "R", close = "q" },
  },
})
```

The comment editor shows what you're commenting on (the code, or the thread you reply to) above the input. Its buffer has its own filetype, `iz-comment`, highlighted as markdown, so completion plugins and language servers stay out of it; this affects only that buffer.

Give `templates` the comments you keep writing: the editor lists the first nine under the input, and `<C-t>` followed by a number inserts one, ready to edit or save.

Set a key to `""` to disable it. Highlight groups (`IzStaged`, `IzNewSinceApproval`, `IzComment`, `IzClaim`, `IzFloat`, `IzFloatBorder`, …) are defined with `default = true`, so your colorscheme can override them.

## Files

`.iz/` lives at the repository root and is added to `.git/info/exclude`; your `.gitignore` is never touched.

```
.iz/
├── brief.md        what the agent reads (written by Neovim)
├── inbox/          agent replies, one file per Brief (written by the agent)
├── coreview/       co-reviewer suggestions (written by the co-reviewer)
├── summaries/      per-file summaries (written by the agent)
├── current         id of the active Session
└── sessions/<id>/  session.json, discarded hunks (trash/), screenshots (assets/),
                    commented files as they were (snapshots/)
```

## Development

```sh
make test
```

The domain language is in [CONTEXT.md](CONTEXT.md) and the conventions for contributors and agents in [AGENTS.md](AGENTS.md).

## Logo

The z is Neovim's N turned on its side, redrawn from scratch and recolored. The [Neovim](https://neovim.io) logo is by Jason Long, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). iz.nvim is not affiliated with the Neovim project.
