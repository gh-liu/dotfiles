-- mini.files configuration, workflow extensions, and per-cwd persistent bookmarks.
-- Bookmarks:
-- - Persistent uppercase bookmarks (A-Z, excluding preset C) + dynamic (~, C, w, r).
-- - Scoped by cwd when opening (<leader>E / <leader>e), without inferring Git root.
-- - Stored at stdpath("state")/mini-files-bookmarks/<sha256(cwd)>.json; restored on open
--   (skipping missing dirs) and saved atomically on close.
-- - Multi-tab close merges per-session deltas (last-close-wins on same key, no cross-process lock).
--   Unsaved if Neovim exits before closing explorer; corrupt JSON warns and disables save for the session.
-- - Regression tests: tests/mini-files.lua, tests/mini-files-bookmarks.lua
if vim.g.loaded_mini_files ~= nil then
	return
end
vim.g.loaded_mini_files = true

local api = vim.api

local argv_set
local highlight_attached = false
local bookmark_sessions = {}
local bookmark_projects = {}

local function real_bufname(bufnr)
	local bufname = api.nvim_buf_get_name(bufnr)
	local namespace = bufname:match("^(%a%a+):")
	if not namespace then
		return bufname
	end
	local real_fn = namespace:sub(1, 1):upper() .. namespace:sub(2) .. "Real"
	if vim.fn.exists("*" .. real_fn) == 0 then
		return bufname
	end
	local ok, real = pcall(vim.fn[real_fn], bufname)
	return (ok and type(real) == "string" and #real > 0) and real or bufname
end

-- Section: Highlight command-line files

local function highlight_entry(fs_entry)
	local mf = require("mini.files")
	if fs_entry.fs_type == "file" then
		if not argv_set then
			argv_set = {}
			for _, arg in ipairs(vim.fn.argv()) do
				local abs = vim.fs.abspath(arg)
				argv_set[abs] = true
				local real = vim.uv.fs_realpath(abs)
				if real then
					argv_set[real] = true
				end
			end
		end
		if argv_set[fs_entry.path] then
			return "Todo"
		end
	end
	return mf.default_highlight(fs_entry)
end

local function attach_highlight()
	if highlight_attached then
		return
	end
	local ok, mf = pcall(require, "mini.files")
	if not ok or type(mf.config) ~= "table" or type(mf.config.content) ~= "table" then
		return
	end
	mf.config.content.highlight = highlight_entry
	highlight_attached = true
end

local function ensure_setup()
	local mf = require("mini.files")
	if _G.MiniFiles == nil then
		mf.setup({
			content = { highlight = highlight_entry },
			mappings = {
				go_in = "<c-l>",
				go_out = "",
				go_in_plus = "",
				go_out_plus = "<c-h>",
				mark_set = "m",
				mark_goto = "`",
			},
			options = { use_as_default_explorer = false },
		})
		highlight_attached = true
	else
		attach_highlight()
	end
	return mf
end

-- Section: Read and write bookmark files

local function bookmark_dir()
	return vim.fn.stdpath("state") .. "/mini-files-bookmarks"
end

local function persistent_bookmarks(bookmarks)
	local result = {}
	for id, bookmark in pairs(bookmarks) do
		if
			type(id) == "string"
			and id:match("^[A-Z]$")
			and id ~= "C"
			and type(bookmark) == "table"
			and type(bookmark.path) == "string"
		then
			result[id] = { path = bookmark.path, desc = type(bookmark.desc) == "string" and bookmark.desc or nil }
		end
	end
	return result
end

local function read_bookmarks(file)
	if vim.uv.fs_stat(file) == nil then
		return {}
	end
	local ok, bookmarks = pcall(function()
		return vim.json.decode(table.concat(vim.fn.readfile(file), "\n"))
	end)
	if not ok or type(bookmarks) ~= "table" then
		vim.notify("Could not read mini.files bookmarks: " .. file, vim.log.levels.WARN)
		return nil
	end
	return persistent_bookmarks(bookmarks)
end

local function write_bookmarks(file, bookmarks)
	local temporary = file .. "." .. vim.fn.getpid() .. ".tmp"
	local ok, err = pcall(function()
		vim.fn.mkdir(bookmark_dir(), "p")
		assert(vim.fn.writefile({ vim.json.encode(bookmarks) }, temporary) == 0)
		assert(vim.uv.fs_rename(temporary, file))
	end)
	if not ok then
		vim.fn.delete(temporary)
		vim.notify("Could not save mini.files bookmarks: " .. tostring(err), vim.log.levels.ERROR)
	end
end

-- Section: Explorer lifecycle handlers

local function on_buffer_create(args)
	attach_highlight()
	local mf = require("mini.files")
	local buf = args.data.buf_id
	vim.b[buf].completion = false

	vim.keymap.set("n", "gx", function()
		local entry = mf.get_fs_entry()
		if entry and entry.path then
			vim.ui.open(entry.path)
		end
	end, { buf = buf, desc = "OS open" })

	vim.keymap.set("n", "`-", function()
		local entry = mf.get_fs_entry()
		local dir = entry and entry.path and vim.fs.dirname(entry.path)
		if not dir then
			local st = mf.get_explorer_state()
			dir = st and st.branch and st.branch[st.depth_focus]
		end
		if not dir then
			return
		end
		if mf.close() == false then
			return
		end
		vim.cmd("bo new | lcd " .. vim.fn.fnameescape(dir) .. " | terminal")
	end, { buf = buf, desc = "Open terminal in current dir" })

	vim.keymap.set("n", "<CR>", function()
		mf.go_in({ close_on_file = true })
	end, { buf = buf, desc = "Go in (close on file)" })

	vim.keymap.set("n", "<leader><CR>", mf.synchronize, { buf = buf, desc = "Synchronize changes" })
end

local function on_window_update(args)
	local win = args.data.win_id
	local buf = args.data.buf_id
	if vim.wo[win][0].signcolumn ~= "no" then
		vim.wo[win][0].signcolumn = "no"
	end
	-- mini.files resizes a reused float before switching its buffer, so
	-- jumpoptions+=view can restore a stale topline that hides top entries.
	local max_top = math.max(1, api.nvim_buf_line_count(buf) - api.nvim_win_get_height(win) + 1)
	api.nvim_win_call(win, function()
		if vim.fn.winsaveview().topline > max_top then
			vim.fn.winrestview({ topline = max_top })
		end
	end)
end

local function on_action_delete(args)
	local target = args.data.from
	for _, buf in ipairs(api.nvim_list_bufs()) do
		if api.nvim_buf_is_valid(buf) and api.nvim_buf_get_name(buf) == target then
			if vim.fn.exists(":BufDelete") == 2 then
				api.nvim_buf_call(buf, function()
					vim.cmd("BufDelete")
				end)
			end
			break
		end
	end
end

local function on_explorer_open()
	local mf = require("mini.files")
	-- Match <leader>E: cwd is the project root, regardless of explorer anchor.
	local tab = api.nvim_get_current_tabpage()
	local file = bookmark_dir() .. "/" .. vim.fn.sha256(vim.fn.getcwd()) .. ".json"
	local anchor = mf.get_explorer_state().anchor
	local previous = bookmark_projects[anchor]
	local session = bookmark_sessions[tab]
	if previous ~= nil and previous ~= file and not (session and session.reset) then
		-- Explorer history is keyed by anchor, not cwd. Discard another project's marks.
		bookmark_sessions[tab] = { reset = true }
		local ok = pcall(mf.open, anchor, false)
		if not ok and bookmark_sessions[tab] and bookmark_sessions[tab].reset then
			bookmark_sessions[tab] = nil
		end
		return
	end
	local bookmarks = read_bookmarks(file)
	if bookmarks ~= nil then
		for id, bookmark in pairs(bookmarks) do
			if vim.fn.isdirectory(bookmark.path) == 1 then
				mf.set_bookmark(id, bookmark.path, { desc = bookmark.desc })
			end
		end
	end
	bookmark_sessions[tab] = {
		file = file,
		baseline = bookmarks ~= nil and persistent_bookmarks(mf.get_explorer_state().bookmarks) or nil,
	}
	mf.set_bookmark("~", "~", { desc = "Home directory" })
	mf.set_bookmark("C", vim.fn.stdpath("config"), { desc = "nvim Config directory" })
	mf.set_bookmark("w", vim.fn.getcwd, { desc = "Working directory" })
	mf.set_bookmark("r", function()
		local st = mf.get_explorer_state()
		local cur = st and st.branch and st.branch[st.depth_focus] or (st and st.anchor) or vim.fn.getcwd()
		return vim.fs.root(cur, { ".git" }) or vim.fn.getcwd()
	end, { desc = "Root directory" })
end

local function save_current_explorer(ev)
	local tab = api.nvim_get_current_tabpage()
	local session = bookmark_sessions[tab]
	if session == nil or session.reset then
		if ev.event == "TabClosedPre" then
			bookmark_sessions[tab] = nil
		end
		return
	end
	bookmark_sessions[tab] = nil
	local state = require("mini.files").get_explorer_state()
	if state == nil then
		return
	end
	if ev.event == "User" then
		-- mini.files records this explorer as anchor history after the close event.
		bookmark_projects[state.anchor] = session.file
	end
	if session.baseline == nil then
		return
	end
	local bookmarks = read_bookmarks(session.file)
	if bookmarks == nil then
		return
	end
	-- Merge only local edits; unchanged snapshots must not undo another explorer's edits.
	local changed = false
	for id, bookmark in pairs(persistent_bookmarks(state.bookmarks)) do
		if not vim.deep_equal(bookmark, session.baseline[id]) then
			bookmarks[id] = bookmark
			changed = true
		end
	end
	if changed then
		write_bookmarks(session.file, bookmarks)
	end
end

local user_handlers = {
	MiniFilesBufferCreate = on_buffer_create,
	MiniFilesWindowUpdate = on_window_update,
	MiniFilesActionDelete = on_action_delete,
	MiniFilesExplorerOpen = on_explorer_open,
	MiniFilesExplorerClose = function(ev)
		argv_set = nil
		save_current_explorer(ev)
	end,
}

local function on_user_event(ev)
	local handler = user_handlers[ev.match]
	if handler then
		handler(ev)
	end
end

-- Section: Entrypoint actions

local function toggle_cwd()
	local mf = ensure_setup()
	if mf.close() == nil then
		mf.open(vim.fn.getcwd())
	end
end

local function toggle_current()
	local mf = ensure_setup()
	if mf.close() ~= nil then
		return
	end
	local bufname = real_bufname(0)
	local is_dir = vim.fn.isdirectory(bufname) == 1
	local dirs = {}
	if is_dir then
		dirs[1] = bufname
	elseif bufname == "" or (vim.fn.filereadable(bufname) == 0 and vim.fn.isdirectory(vim.fs.dirname(bufname)) == 0) then
		bufname = vim.fs.normalize(vim.fn.getcwd())
		dirs[1] = bufname
	end
	for dir in vim.fs.parents(bufname) do
		dirs[#dirs + 1] = dir
	end
	local count = vim.v.count1
	local open_file = count == 1 and vim.fn.filereadable(bufname) == 1
	mf.open(open_file and bufname or dirs[math.min(count, #dirs)])
end

local function open(path)
	ensure_setup().open(path)
end

local aug_files = api.nvim_create_augroup("liu/mini_files", { clear = true })

if package.loaded["mini.files"] ~= nil then
	attach_highlight()
end

api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = {
		"MiniFilesBufferCreate",
		"MiniFilesWindowUpdate",
		"MiniFilesActionDelete",
		"MiniFilesExplorerOpen",
		"MiniFilesExplorerClose",
	},
	callback = on_user_event,
})

api.nvim_create_autocmd("TabClosedPre", {
	group = aug_files,
	callback = save_current_explorer,
})

vim.keymap.set("n", "<leader>E", toggle_cwd, { desc = "Toggle mini.files at cwd" })

vim.keymap.set("n", "<leader>e", toggle_current, { desc = "Toggle mini.files at current file or ancestor" })

api.nvim_create_user_command("DirOpen", function(opts)
	open(opts.args)
end, { complete = "dir", nargs = 1, desc = "Open directory in mini.files" })
