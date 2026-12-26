# logarktos.nvim

A Neovim **workspace plugin** for task-oriented tab layouts, persistent scratch
buffers, timestamped notes, and chronological file organization.

The idea: your tabs stop being "just tabs" and become *workspaces*. An editor
sits in the centre with disposable scratch buffers around it — and thanks to
**bufferfiles**, those scratch buffers autosave themselves, so you never lose a
note and never have to decide where to put it. Timestamped Markdown capture and
a couple of conservative "organize this folder" commands round it out.

> Nothing is forced on you. Installing the plugin changes **no** keymaps and
> **no** startup screen until you opt in.

## Requirements

- Neovim 0.10+
- [oil.nvim](https://github.com/stevearc/oil.nvim) — optional but recommended;
  most directory-aware features integrate with it and fall back gracefully.
- [mini.icons](https://github.com/echasnovski/mini.icons) — optional, for icons
  in the bookmark/recent panels.

## Install (lazy.nvim)

```lua
{
  "tsalmeida/logarktos.nvim",
  dependencies = { "stevearc/oil.nvim" }, -- optional
  opts = {
    -- everything is off by default; opt in to what you want
  },
}
```

`opts` is passed to `require("logarktos").setup()`. If you prefer, call it
yourself:

```lua
require("logarktos").setup({
  keymaps = true,                       -- install the default keymaps
  startup = { layout = "triplicate" },  -- open a layout on startup
})
```

## Concepts

### Bufferfiles — disposable notes that never get lost

Start typing in any empty buffer. The moment it has text, logarktos gives it a
name under a private *bufferfiles* root and autosaves it. `:w` on an unnamed
buffer, or on a scratch/`nofile` editor buffer (including one detached after
its file vanished on disk), also saves as a bufferfile — there is no editor
buffer you cannot write. The root keeps the most-recent `keep` files (default
20); older ones move to `archive/`, and files you rename move to `named/`. A
freshly-created bufferfile is reloaded after its first autosave, so Neovim
treats it as a Markdown file right away. Open the root with
`:LogarktosBufferFiles`.

```lua
bufferfiles = {
  enabled = true,
  dir = nil,        -- default: stdpath("state")/logarktos/bufferfiles
  keep = 20,
  prefix = "buffer-",
}
```

Prefer setting `dir` in `logarktos-config.lua` (see below) rather than env vars.

### Layouts — tabs as workspaces

| Command | What it builds |
| --- | --- |
| `:LogarktosTriplicate [dir]` | Oil ┃ bookmarks ┃ recent files — the signature opening workspace |
| `:LogarktosLarge` / `:LogarktosNewLarge` | wide editor flanked by narrow scratch buffers |
| `:LogarktosFocus` | editor centred with empty side buffers |
| `:LogarktosWork` / `:WorkMode` | three panes from the folder's `work` section (`terminal` / `oil` / `empty`) |
| `:LogarktosHereWork` / `:HereWorkMode` | same WorkMode layout in the current tab |
| `:LogarktosTextWork` / `:TextWork` | dual views of one file (start/end cursors) plus Oil of its folder |
| `:LogarktosTriple` / `:LogarktosDual` | synchronized views of the same buffer |
| `:LogarktosDualWide` | Dual with three narrow scratch buffers (left edge, centre, right edge) for wide screens |
| `:LogarktosFocusToggle` | toggle inactive-window dimming |
| `:LogarktosFixLayout` | even out the current tab's columns (rebalances a messed-up layout) |
| `:LogarktosLargeLayout` | apply Large Mode column widths in the current tab (wide centre; no new tab) |
| `:LogarktosSendToAI` | send selection/buffer to OpenAI (needs `ai.enabled` + API key) |

### `logarktos-config.lua` and `logarktos.lua`

1. **User file** — `stdpath("config")/logarktos-config.lua`  
   Machine settings: `start_dir` (Triplicate / “open start folder”),
   `workmode_ai_app` (the command `command = "default"` stands for),
   `ignore_dirs` (recent-files panel), `bufferfiles`, `ai` (model, max input
   chars, default instruction), and `bookmarks`. **Never put API keys here**
   — set `OPENAI_API_KEY` in the environment or a gitignored `.env`. When the
   key is missing, AI commands tell you where to put it.

   If this file is missing, startup creates it. User keys still stored in the
   config folder's `logarktos.lua` (the old combined file) are copied over,
   then removed from that folder file. A machine with no such keys gets
   defaults — personal bookmarks, `start_dir`, and the bufferfiles folder are
   not invented. An existing config file keeps every value already set; missing
   user keys are filled in. A file that does not load is left unchanged, and
   the config file is not created from it.

2. **Folder files** — `logarktos.lua` in any folder you open a layout from,
   including the Neovim config folder.  
   Holds `tabname`, `organize`, `work`, and `textwork`. **`:WorkMode` /
   `:HereWorkMode` / `:TextWork`** ensure the matching section exists: if the
   file or section is missing, it is written from the **plain** first-run
   defaults (terminal left with no auto-start command; Oil on the layout
   folder for centre and right; TextWork’s right Oil focus empty = the
   dual-pane file). No special folders (`frontend/sdl/`, `documents/prompts/`,
   etc.) are guessed — add those paths yourself when you want them. Later runs
   read the file. Older `aimode` / stacked-terminal `work` sections are
   migrated into the three-pane `work` shape on first load.

```lua
-- What the plugin seeds on first use (plain defaults; command / focus ready to fill):
return {
  work = {
    left   = { mode = "terminal", path = ".", command = "" },
    center = { mode = "oil",      path = ".", command = "", focus = "" },
    right  = { mode = "oil",      path = ".", command = "", focus = "" },
  },
  textwork = {
    right = { focus = "" },           -- empty = land Oil on the dual-pane file
  },
}
```

Each WorkMode pane has:

- **`mode`**: `"terminal"`, `"oil"`, or `"empty"`.
- **`path`**: folder for that pane. Relative to the layout folder, or absolute.
  `"."`, `"root"`, empty, or omitted all mean the layout folder.
- **`command`**: typed into the pane’s interactive shell when `mode` is
  `"terminal"` (e.g. `"grok --yolo"`). Empty = plain shell. Ignored otherwise.
  `"default"` types whatever `workmode_ai_app` in `logarktos-config.lua` says,
  so one line changes the AI app of every folder that uses it. It is read each
  time a layout opens; Neovim does not need a restart.
- **`focus`**: Oil-entry basename to land on (oil panes only).

**Oil `focus`:** on any Oil pane (`work.center` / `work.right` / `work.left`
when that pane is oil, TextWork’s right column, or Triple/Dual/Large path
overrides), set `focus` to the **basename** of a file or folder in that listing
so the cursor lands on it when the layout opens. Example:

```lua
right = {
  path = "frontend/sdl",
  focus = "BuildAndRun.bat",
},
```

Empty or omitted `focus` leaves Oil's default cursor (usually `../`) — except
**TextWork**, where empty means the dual-pane file’s basename.
`:Logarktos` / first WorkMode or TextWork run seeds missing `focus = ""` keys
without overwriting values you already set.

Non-empty `command` values are typed into an interactive shell (the shell remains
the terminal job). Exiting the program (`/exit` in an AI CLI, etc.) returns
you to that shell; the pane stays open and the layout does not collapse.

On Windows, layout terminals and the `here_terminal` / `split_terminal` keymaps
start **PowerShell with `-ExecutionPolicy Bypass`** via list-form `termopen`
(`util.interactive_shell_argv()`). They do **not** use Neovim's global
`'shell'` option, so configs can keep `'shell'` as `cmd.exe` for `:!` while
interactive panes stay PowerShell-native.

Native tools inside those panes that spawn Windows PowerShell 5.1 (Codex
`codex update`, rustup, …) would otherwise inherit PowerShell 7's
`PSModulePath`, and cmdlets such as `Get-FileHash` vanish. The pane starts
with `-NoExit -Command` that drops `PSModulePath` after 7 has loaded (inbox
cmdlets stay available from `$PSHOME`) so grandchild 5.1 rebuilds Desktop
defaults. Retrying the original command after the error is unsafe —
installers may have already downloaded a payload.

WorkMode tabs pin a tab-local cwd (`:tcd`) to the layout folder, and
each terminal pane pins a window-local cwd (`:lcd`) to that pane's folder.
Splitting a pane (`Ctrl-W s`) therefore keeps the same directory, and
`here_terminal` (space+ht) starts the new shell there — not in whatever
directory Neovim itself was launched from. The same helper reads the current
terminal's `term://{cwd}//…` name (or `b:logarktos_term_cwd`) when no `lcd`
has been set yet.

Legacy `logarktos.env` (`left:…` lines) is still read and converted when no
`logarktos.lua` exists yet.

### Smart tab names

Every layout names its tab from the buffer it centres on. Names carry a
*meaningfulness tier*
(`layout < note < folder < heading < manual < tabname`) so the best clue wins
and sticks, while arrangement-only labels stay disposable. Inferred names are
capped (default 12 chars); `:LogarktosTabRename` sets a manual name. An
optional tabline renderer (`tabs.tabline = true`) shows the names with a ● for
meaningful ones.

**Fixed name from `logarktos.lua`:** the `tabname` field (always first in the
template) names tabs opened on that folder. Set `tabname = "NVIM-Config"` (any
non-empty string) to pin that exact title whenever a layout opens there. It
overrides folder names, Markdown headings, and AI CLI prefixes. Leave it empty
or omit it to keep the automatic rules. Written files use one short comment
line per known field.

**WorkMode terminals:** when an AI CLI is running in a watched terminal
(`codex`, `grok`, `claude`, `agy`, …) — either auto-started from
`logarktos.lua` or launched by hand — the tab title becomes `codex-<title>`
(app name + the existing folder/title name). Skipped when `tabname` is set.

### Timestamped notes

`:LogarktosNewMarkdown` creates a `YYYYMMDD - HHMMSS[ - Title].md` note in the
current Oil directory (or cwd), optionally seeded from a `template.md` found
there (a `# Title` placeholder is replaced with your title). If the folder
also has other `template_<suffix>.md` (or `template-<suffix>.md`) files, you
are asked which one first — type a unique prefix (`a` → `template_adjustments.md`);
bare Enter still uses `template.md`. A folder that only has `template.md`
keeps the old one-step title prompt. Any `*YYYYMMDD*` marker in the template is
replaced with today's date in that format (configurable via
`markdown.date_marker`). When a template is used the note opens straight away;
if the template contains the focus marker `*template_focus*` (configurable via
`markdown.focus_marker`) it is stripped and the cursor lands there in insert
mode with the line centred. Without a template the behaviour is unchanged — in
Oil you simply land on the new file.

A template line that holds only the include marker and a quoted path —
`*include_attachment* "L:/Vault/Documents/Others/Logarktos-briefing.md"` — is
replaced by that file's contents when the note is created, so text that many
templates share lives in one file instead of a copy in each. The path may be
absolute, relative to the template's folder, or use `%VAR%`, `$VAR` or `~`, and
an included file may include others. Includes are expanded before the other
markers, so included text can carry `*YYYYMMDD*` or the focus marker. A line
whose file cannot be read stays in the note as written and a warning names it.
The marker is `markdown.include_marker` (an empty string turns includes off);
the marker only counts at the start of a line, so a sentence that mentions it
is left alone. `:LogarktosSuggestFilename` treats included text as template
boilerplate too.

`:LogarktosMarkdownArchive` tucks the current file, unchanged, into an
`archive/` subfolder, then drops you into a refreshed Oil view of the original
folder so the file disappears from the listing. From an Oil buffer it can also
archive the current entry or a visual/ranged selection of Markdown files into
that Oil directory's `archive/` folder.
`:LogarktosMarkdownDrafts` is the same operation with a different destination:
it files the current file — or the Oil entry / visual selection — into a
`drafts/` subfolder, created if missing.

`:LogarktosJoinMarkdown` (`<leader>jm` when default keymaps are on) runs from
an Oil buffer. It concatenates the current entry, or a visual selection, into
one new note in that same folder. Only `.md`, `.txt`, `.csv`, and `.tsv` are
read; other selected entries are skipped silently. The name follows the note
timestamp above: `YYYYMMDD - HHMMSS - Joined - n files.md` (or `1 file`).
File bytes are copied in modified-time order, newest first, with nothing
inserted between them. The Oil window you started in stays put.

### logarktos.lua

- **Auto-backfill on read:** whenever an existing per-folder `logarktos.lua` is
  loaded (layouts, tab naming, organize, …), any standard keys introduced after
  that file was written are added automatically — same fill rules as
  `:Logarktos` (`tabname`, `organize`, `work`, `textwork`, and nested
  defaults). Existing values are never overwritten. A short notice lists what
  was added. Legacy `logarktos.env` / leftover `aimode` is converted and filled
  on first read.
- `:Logarktos` — refresh the current folder's `logarktos.lua` (Oil dir, then
  buffer dir, then cwd). Keeps every key already defined; adds any standard
  categories/keys that are still missing (`tabname`, `organize`, `work`,
  and nested defaults such as `organize.fixed`). Creates the file when
  absent. Each known field is written with one short comment line above it.
  (Usually unnecessary now that loads backfill missing keys, but still useful
  to create a full template in a folder that has no file yet.)
- **Oil pin:** `logarktos.lua` and `logarktos-config.lua` list first
  (immediately after `../`), via a sort-only column registered at setup.
- **Oil order:** `<leader>co` (`:LogarktosChangeOrder`, and `:ChangeOrder` when
  `short_commands` is on) cycles **this** Oil buffer only: recently modified
  (newest first) → alphabetical (natural) → by type → by size (largest
  first) → back. Other Oil listings stay recently-modified until cycled
  themselves. The pin still wins every order. By type groups directories,
  then extensions A–Z, then names with no extension; names inside a group
  stay natural. By size uses the byte size Oil's size column sorts on
  (`stat.size`); equal sizes fall through to the name column. The cycle
  refuses while that Oil buffer has unsaved edits.

### Organize

- `:LogarktosOrganize` — sort a directory's loose files and folders into dated
  buckets, with a log of everything moved. Skips `documents/`, `logarktos.lua`,
  `logarktos-config.lua`, and the Auto Ordered* buckets by default. Settings
  live in that folder's `logarktos.lua` under `organize` (written on first run
  if missing):

  ```lua
  organize = {
    -- basenames skipped; add more as needed
    ignore = { "documents", "logarktos.lua", "logarktos-config.lua" },
    -- emptied into folders_bucket/<name> (no date prefix); originals stay empty
    fixed = { "fonts" },
    -- "timestamps" (default) or "extensions" (no timestamp subfolder for files)
    files = "timestamps",
  },
  ```

- `:LogarktosTimestamp` — prefix folders with their created date (Oil).
- `:LogarktosExtract` — extract every archive in an Oil directory into dated
  folders (needs 7-Zip or `tar`).
- `:LogarktosOrganizeImages` — sort images into square/portrait/landscape (needs
  `ffprobe` or ImageMagick `identify`).
- `:LogarktosSeparateDuplicates` — move duplicate files to `./Duplicates`.
- `:LogarktosRecent10` / `:LogarktosRecentFiles` — recently-modified file panels.

### Bookmarks & recent files

`:LogarktosBookmarks` opens an Oil-like list (folders first, then files, newest
first). `<CR>` opens in Neovim, `<C-v>`/`<C-x>` split, `gx` opens with the
operating system's default app, `dd` deletes, and `q` closes. Add a bookmark
with `:LogarktosBookmarkAdd` (default keymap `<leader>bf`): in Oil it follows
the entry under the cursor (file or folder; put the cursor on `../` for the
listing directory), otherwise the current buffer's file. `:LogarktosBookmarkAddDir`
still bookmarks the Oil listing directory or the parent of the open file if you
want that explicitly (no default keymap).

### Working-directory mode

`:LogarktosLocal` / `:LogarktosRoot` pin the window-local cwd to the current
folder or the project root and record the mode in `vim.w.pwd_mode`, so your
pickers and terminals can scope themselves.

## Default keymaps

Set `keymaps = true` to install the leader-based defaults, or pass a table to
override individual ones (set any to `false` to disable just that mapping):

```lua
require("logarktos").setup({
  keymaps = {
    triplicate = "<leader>tt",
    here_work  = "<leader>hw",
    large      = "<leader>lm",
    new_markdown = "<leader>nm",
    organize   = "<leader>or",
    -- … see lua/logarktos/config.lua for every action
  },
})
```

The arrow keys resize the current window by default (`resize_left/right/up/down`).

## Short command aliases

Public commands are namespaced `:Logarktos*` to avoid clashes. To also get the
short forms (`:Triplicate`, `:Organize`, `:NewMarkdown`, …):

```lua
require("logarktos").setup({ short_commands = true })
```

## Optional AI filename suggester

Off by default and the only module that touches the network. Enable it and
provide an API key:

```lua
require("logarktos").setup({
  ai = { enabled = true, api_key_env = "OPENAI_API_KEY" },
  keymaps = { suggest_filename = "<leader>sf" },
})
```

`:LogarktosSuggestFilename` proposes a CamelCase name from the buffer's content,
preserving a `:LogarktosNewMarkdown` timestamp prefix when present. On a scratch
bufferfile sitting in the bufferfiles root, that name is saved into `named/`
and the buffer follows the file. `named/` is kept — retention does not archive
it. A file anywhere else, including one already in `named/`, is renamed in place.

For notes seeded from a `template.md` (the same `markdown.template` used by
`:LogarktosNewMarkdown`), the shared template lines are stripped before the text
is sent, so the suggestion reflects what *you* wrote rather than the boilerplate.
The template is found in the note's own folder, or — for archived notes — in the
parent of an `archive/` folder. Only the first `ai.max_input_chars` characters
(default 1000) of the trimmed text are ever sent.

## License

MIT
