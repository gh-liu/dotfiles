-- Per-cwd persistent uppercase bookmarks (A-Z, excluding preset C) and dynamic bookmarks (~, C, w, r) for mini.files.
-- - Scoped by the cwd when opening (<leader>E / <leader>e), without inferring Git root.
-- - Stored at stdpath("state")/mini-files-bookmarks/<sha256(cwd)>.json; restored on open
--   (skipping missing dirs) and saved atomically on close.
-- - Multi-tab close merges per-session deltas (last-close-wins on same key, no cross-process lock).
--   Unsaved if Neovim exits before closing explorer; corrupt JSON warns and disables save for the session.
-- - Regression test: tests/mini-files-bookmarks.lua
if vim.g.loaded_mini_files_bookmarks ~= nil then
	return
end
vim.g.loaded_mini_files_bookmarks = true

local augroup = vim.api.nvim_create_augroup("liu/mini_files_bookmarks", { clear = true })

local bookmark_sessions = {}
local bookmark_projects = {}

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

-- Section: Restore bookmarks when opening the explorer

vim.api.nvim_create_autocmd("User", {
	group = augroup,
	pattern = "MiniFilesExplorerOpen",
	callback = function()
		local MiniFiles = require("mini.files")
		-- Match <leader>E: cwd is the project root, regardless of explorer anchor.
		local tab = vim.api.nvim_get_current_tabpage()
		local file = bookmark_dir() .. "/" .. vim.fn.sha256(vim.fn.getcwd()) .. ".json"
		local anchor = MiniFiles.get_explorer_state().anchor
		local previous = bookmark_projects[anchor]
		local session = bookmark_sessions[tab]
		if previous ~= nil and previous ~= file and not (session and session.reset) then
			-- Explorer history is keyed by anchor, not cwd. Discard another project's marks.
			bookmark_sessions[tab] = { reset = true }
			local ok = pcall(MiniFiles.open, anchor, false)
			if not ok and bookmark_sessions[tab] and bookmark_sessions[tab].reset then
				bookmark_sessions[tab] = nil
			end
			return
		end
		local bookmarks = read_bookmarks(file)
		if bookmarks ~= nil then
			for id, bookmark in pairs(bookmarks) do
				if vim.fn.isdirectory(bookmark.path) == 1 then
					MiniFiles.set_bookmark(id, bookmark.path, { desc = bookmark.desc })
				end
			end
		end
		bookmark_sessions[tab] = {
			file = file,
			baseline = bookmarks ~= nil and persistent_bookmarks(MiniFiles.get_explorer_state().bookmarks) or nil,
		}
		MiniFiles.set_bookmark("~", "~", { desc = "Home directory" })
		MiniFiles.set_bookmark("C", vim.fn.stdpath("config"), { desc = "nvim Config directory" })
		MiniFiles.set_bookmark("w", vim.fn.getcwd, { desc = "Working directory" })
		MiniFiles.set_bookmark("r", function()
			local st = MiniFiles.get_explorer_state()
			local cur = st and st.branch and st.branch[st.depth_focus] or (st and st.anchor) or vim.fn.getcwd()
			return vim.fs.root(cur, { ".git" }) or vim.fn.getcwd()
		end, { desc = "Root directory" })
	end,
})

-- Section: Save bookmark changes

local function save_current_explorer(ev)
	local tab = vim.api.nvim_get_current_tabpage()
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

vim.api.nvim_create_autocmd("User", {
	group = augroup,
	pattern = "MiniFilesExplorerClose",
	callback = save_current_explorer,
})

vim.api.nvim_create_autocmd("TabClosedPre", {
	group = augroup,
	callback = save_current_explorer,
})
