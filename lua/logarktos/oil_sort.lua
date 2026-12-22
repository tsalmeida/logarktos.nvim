-- logarktos/oil_sort.lua ── per-buffer Oil listing order
--
-- The session default is always recently modified (newest first).
-- :LogarktosChangeOrder / space+co cycles *this* Oil buffer through:
--   recently modified → alphabetical (natural) → by type → by size
--   → recently modified
-- Other Oil buffers, and any Oil buffer opened later, stay on
-- recently-modified unless they are cycled themselves.
--
-- By type is one order: directories together, then files grouped by
-- extension (case-insensitive, A–Z), then names with no extension.
-- Inside each group the name key still uses natural order
-- (001, 002, 050, 120). It is not a second command.
--
-- By size is largest first. The value is the byte size Oil's own size
-- column sorts on (stat.size). Equal sizes fall through to the name key.
--
-- Oil only has one view_options.sort for the whole session, so oil.set_sort()
-- would retarget every listing. We never call it. A sort-only column
-- (`change_order`) is the mtime key for every buffer except those with
-- `vim.b.change_order == "name"` (the column is a tie, so the name key
-- decides), `"type"` (the column is a type group), or `"size"` (the column
-- is the byte size). The column's direction stays "desc" for every buffer,
-- because a neighbour listing may still be on mtime. Type keys are encoded
-- so that desc order is directories, then extensions A–Z, then extensionless
-- names. Size wants the same direction (largest first). A guarded hook on
-- oil.cache.list_url — the last public call before Oil table.sorts a
-- listing — points that column at the buffer being rendered. If canola
-- removes list_url, setup() notices and every listing stays recently-modified.

local M = {}

local COLUMN = "change_order"
local BVAR = "change_order"
local PIN = { "logarktos_pin", "asc" }

local MODES = {
	recent = { label = "recently modified" },
	name = { label = "alphabetical (natural)" },
	type = { label = "by type" },
	size = { label = "by size" },
}

-- Press order. recent is the unset buffer variable, so it stays the default.
local CYCLE = { "recent", "name", "type", "size" }

local pending_buf
local hooked_list_url = false

local FIELD_NAME = 2
local FIELD_TYPE = 3
local FIELD_META = 4
do
	local ok, constants = pcall(require, "oil.constants")
	if ok and constants then
		FIELD_NAME = constants.FIELD_NAME or FIELD_NAME
		FIELD_TYPE = constants.FIELD_TYPE or FIELD_TYPE
		FIELD_META = constants.FIELD_META or FIELD_META
	end
end

local function addslash(url)
	local ok, util = pcall(require, "oil.util")
	if ok and type(util.addslash) == "function" then
		return util.addslash(url)
	end
	if type(url) == "string" and url ~= "" and url:sub(-1) ~= "/" then
		return url .. "/"
	end
	return url
end

local function mode_of(bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) then
		return "recent"
	end
	local mode = vim.b[bufnr][BVAR]
	if mode == "name" or mode == "type" or mode == "size" then
		return mode
	end
	return "recent"
end

local function next_mode(mode)
	for i, name in ipairs(CYCLE) do
		if name == mode then
			return CYCLE[(i % #CYCLE) + 1]
		end
	end
	return "name"
end

local function bufnr_for_url(url)
	if type(url) ~= "string" or url == "" then
		return nil
	end
	local slashed = addslash(url)
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "oil" then
			if addslash(vim.api.nvim_buf_get_name(buf)) == slashed then
				return buf
			end
		end
	end
	return nil
end

local function mtime_value(entry)
	local meta = entry and entry[FIELD_META]
	local stat = meta and meta.stat
	if not stat or stat.mtime == nil then
		return 0
	end
	local m = stat.mtime
	if type(m) == "table" then
		return (m.sec or 0) + (m.nsec or 0) / 1e9
	end
	return m
end

-- Same byte size Oil's size column sorts on. Missing stat sorts as 0,
-- which under the shared desc direction lands at the bottom.
local function size_value(entry)
	local meta = entry and entry[FIELD_META]
	local stat = meta and meta.stat
	local size = stat and stat.size
	if type(size) == "number" then
		return size
	end
	if type(size) == "string" then
		return tonumber(size) or 0
	end
	return 0
end

-- Same directory test as Oil's own type column, including a link to a directory.
local function is_directory(entry)
	local kind = entry and entry[FIELD_TYPE]
	if kind == "directory" then
		return true
	end
	if kind == "link" then
		local meta = entry[FIELD_META]
		return (meta and meta.link_stat and meta.link_stat.type == "directory") == true
	end
	return false
end

-- Last suffix, lowercased. ".gitignore" is the group "gitignore".
-- A name with no dot, or a trailing dot, has no extension.
local function extension_of(name)
	if type(name) ~= "string" or name == "" then
		return ""
	end
	local ext = name:match("%.([^%.]+)$")
	if not ext then
		return ""
	end
	return ext:lower()
end

-- The change_order column is always compared descending (mtime wants that).
-- Invert each byte so a descending string compare yields A–Z.
local function invert_bytes(text)
	local out = {}
	for i = 1, #text do
		out[i] = string.char(255 - text:byte(i))
	end
	return table.concat(out)
end

-- Descending order of these keys: directories, then extensions A–Z,
-- then names with no extension. Equal keys fall through to the name column.
local function type_sort_key(entry)
	if is_directory(entry) then
		return "2"
	end
	local ext = extension_of(entry and entry[FIELD_NAME])
	if ext == "" then
		return "0"
	end
	return "1" .. invert_bytes(ext)
end

local function register_column()
	local ok, columns = pcall(require, "oil.columns")
	if not ok or type(columns.register) ~= "function" then
		return false
	end
	columns.register(COLUMN, {
		render = function()
			error("Do not use the " .. COLUMN .. " column. It is for sorting only")
		end,
		parse = function()
			error("Do not use the " .. COLUMN .. " column. It is for sorting only")
		end,
		-- Captures the mode of *this* listing, from pending_buf set by
		-- list_url just above table.sort in oil.view.render_buffer.
		create_sort_value_factory = function()
			local mode = pending_buf and mode_of(pending_buf) or "recent"
			if mode == "name" then
				return function()
					-- Tie every row so the following `name` key (natural order) wins.
					return 0
				end
			end
			if mode == "type" then
				return type_sort_key
			end
			if mode == "size" then
				return size_value
			end
			return mtime_value
		end,
	})
	return true
end

-- Keep pin first, use our column instead of a global mtime key, then name.
local function ensure_sort_spec()
	local ok, cfg = pcall(require, "oil.config")
	if not ok or type(cfg) ~= "table" or type(cfg.view_options) ~= "table" then
		return
	end
	local sort = cfg.view_options.sort
	if type(sort) ~= "table" then
		sort = {}
	end
	for _, spec in ipairs(sort) do
		if type(spec) == "table" and spec[1] == COLUMN then
			return
		end
	end
	local out = {}
	local replaced = false
	for _, spec in ipairs(sort) do
		if type(spec) == "table" and spec[1] == "mtime" and not replaced then
			out[#out + 1] = { COLUMN, "desc" }
			replaced = true
		else
			out[#out + 1] = spec
		end
	end
	if not replaced then
		local idx = 1
		if out[1] and type(out[1]) == "table" and out[1][1] == "logarktos_pin" then
			idx = 2
		end
		table.insert(out, idx, { COLUMN, "desc" })
	end
	if not (out[1] and type(out[1]) == "table" and out[1][1] == "logarktos_pin") then
		table.insert(out, 1, PIN)
	end
	cfg.view_options.sort = out
end

local function hook_list_url()
	local ok, cache = pcall(require, "oil.cache")
	if not ok or type(cache.list_url) ~= "function" then
		return false
	end
	local orig = cache.list_url
	cache.list_url = function(url)
		pending_buf = bufnr_for_url(url)
		return orig(url)
	end
	hooked_list_url = true
	return true
end

-- adapter.list only fs_stats entries when a *files-adapter* column in
-- get_used_columns() has require_stat. Our sort column lives in oil.columns,
-- so without this the adapter would skip stats and every listing would fall
-- through to name order.
local function hook_require_stat()
	local ok, files = pcall(require, "oil.adapters.files")
	if not ok or type(files.get_column) ~= "function" then
		return
	end
	local orig = files.get_column
	files.get_column = function(name)
		if name == COLUMN then
			return { require_stat = true }
		end
		return orig(name)
	end
end

function M.buf_mode(bufnr)
	bufnr = bufnr or 0
	if bufnr == 0 then
		bufnr = vim.api.nvim_get_current_buf()
	end
	return mode_of(bufnr)
end

function M.current_mode()
	return M.buf_mode(0)
end

local function remember_cursor(win, buf)
	local ok_oil, oil = pcall(require, "oil")
	local ok_view, view = pcall(require, "oil.view")
	if not ok_oil or not ok_view then
		return
	end
	if type(oil.get_cursor_entry) ~= "function" or type(view.set_last_cursor) ~= "function" then
		return
	end
	if not vim.api.nvim_win_is_valid(win) then
		return
	end
	local ok, entry = pcall(vim.api.nvim_win_call, win, oil.get_cursor_entry)
	local name = ok and entry and entry.name
	if type(name) == "string" and name ~= "" then
		view.set_last_cursor(vim.api.nvim_buf_get_name(buf), name)
	end
end

local function rerender(buf)
	local ok, view = pcall(require, "oil.view")
	if not ok or type(view.render_buffer_async) ~= "function" then
		return false, "Oil is not available"
	end
	local ran, err = pcall(view.render_buffer_async, buf, { refetch = false })
	if not ran then
		return false, tostring(err)
	end
	return true
end

function M.apply(mode, bufnr)
	if mode ~= "name" and mode ~= "recent" and mode ~= "type" and mode ~= "size" then
		return false, "unknown order " .. tostring(mode)
	end
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].filetype ~= "oil" then
		return false, "run this from an Oil buffer"
	end
	if vim.bo[bufnr].modified then
		return false, "unsaved edits — :w or u first"
	end
	if not hooked_list_url then
		return false, "per-buffer order is unavailable (Oil internals changed)"
	end
	if mode == "recent" then
		vim.b[bufnr][BVAR] = nil
	else
		vim.b[bufnr][BVAR] = mode
	end
	local ok, err = rerender(bufnr)
	if not ok then
		return false, err
	end
	return true, MODES[mode].label
end

function M.toggle()
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_win_get_buf(win)
	if vim.bo[buf].filetype ~= "oil" then
		vim.notify("ChangeOrder: run this from an Oil buffer", vim.log.levels.WARN)
		return
	end
	local next_name = next_mode(M.buf_mode(buf))
	remember_cursor(win, buf)
	local ok, msg = M.apply(next_name, buf)
	if vim.api.nvim_win_is_valid(win) then
		pcall(vim.api.nvim_set_current_win, win)
	end
	if ok then
		vim.notify("Order: " .. msg, vim.log.levels.INFO)
	else
		vim.notify("ChangeOrder: " .. msg, vim.log.levels.WARN)
	end
end

function M.setup()
	if M._enabled then
		return
	end
	M._enabled = true

	if not register_column() then
		vim.schedule(function()
			vim.notify("[logarktos] oil.columns.register missing; ChangeOrder disabled", vim.log.levels.WARN)
		end)
		return
	end
	ensure_sort_spec()
	hook_require_stat()
	if not hook_list_url() then
		vim.schedule(function()
			vim.notify(
				"[logarktos] oil.cache.list_url missing; ChangeOrder cannot stay per-buffer",
				vim.log.levels.WARN
			)
		end)
	end
end

return M
