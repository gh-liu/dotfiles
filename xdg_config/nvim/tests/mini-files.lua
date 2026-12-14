-- Run from the repository root: nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/mini-files.lua
local temporary = vim.fn.tempname()
vim.fn.mkdir(temporary .. "/a/b/c/d", "p")
temporary = assert(vim.uv.fs_realpath(temporary))

-- Populate directory `b` with 6 entries (c is 3rd) so shrinking to `a` (1 entry) forces topline > 1.
for _, dir in ipairs({ "b/aa", "b/ab", "b/c/x", "b/c/d" }) do
	vim.fn.mkdir(temporary .. "/a/" .. dir, "p")
end
for _, file in ipairs({ "b/f1.lua", "b/f2.lua", "b/f3.lua", "b/c/init.lua", "b/c/d/leaf.lua" }) do
	vim.fn.writefile({ "-- " .. file }, temporary .. "/a/" .. file)
end

local plugin = vim.fn.globpath(vim.fn.stdpath("data") .. "/site/pack", "*/opt/mini.nvim", false, true)[1]
assert(plugin, "Install mini.nvim before running this test")
vim.opt.runtimepath:prepend(vim.fn.fnamemodify("xdg_config/nvim", ":p"))
vim.opt.runtimepath:append(plugin)
vim.opt.jumpoptions:append("view")

local MiniFiles = require("mini.files")
MiniFiles.setup({
	mappings = {
		go_in = "<c-l>",
		go_out = "",
		go_in_plus = "",
		go_out_plus = "<c-h>",
	},
	options = { use_as_default_explorer = false },
})
vim.g.mapleader = " "
dofile("xdg_config/nvim/after/plugin/mini_files.lua")

local function run()
	-- 1. argv file must be highlighted as Todo on the very first open (before MiniFilesExplorerOpen).
	local target_file = temporary .. "/a/b/f1.lua"
	vim.cmd("argadd " .. vim.fn.fnameescape(target_file))
	MiniFiles.open(target_file)

	local st = MiniFiles.get_explorer_state()
	local win = st.windows[1].win_id
	local buf = vim.api.nvim_win_get_buf(win)
	local ns = vim.api.nvim_get_namespaces().MiniFilesHighlight
	local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
	local found_todo = false
	for _, m in ipairs(marks) do
		if m[4].hl_group == "Todo" then
			found_todo = true
			break
		end
	end
	assert(found_todo, "Expected argv file to be highlighted with Todo on initial open")
	assert(MiniFiles.close())

	-- Refresh argv cache after close.
	vim.cmd("%argdel")
	MiniFiles.open(target_file)
	st = MiniFiles.get_explorer_state()
	buf = vim.api.nvim_win_get_buf(st.windows[1].win_id)
	marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
	for _, m in ipairs(marks) do
		assert(m[4].hl_group ~= "Todo", "Stale Todo highlight remained after clearing arglist")
	end
	assert(MiniFiles.close())

	-- 2. Reused float shrinking (b: 6 lines -> a: 1 line) under jumpoptions+=view must not corrupt topline
	--    and signcolumn must remain "no" after buffer swaps.
	MiniFiles.open(temporary .. "/a/b/c/init.lua")
	MiniFiles.go_out() -- focus b (6 lines, lnum=3 on c)
	MiniFiles.go_out() -- focus a (1 line) -> win[1] shrinks from 6 to 1 while holding b
	MiniFiles.go_in() -- focus b
	MiniFiles.go_in() -- focus c -> win[1] restores b (6 lines)
	st = MiniFiles.get_explorer_state()
	for i, w in ipairs(st.windows) do
		local w_id = w.win_id
		local view = vim.api.nvim_win_call(w_id, vim.fn.winsaveview)
		assert(view.topline == 1, string.format("win[%d] expected topline=1, got %d", i, view.topline))
		assert(
			vim.wo[w_id][0].signcolumn == "no",
			string.format("win[%d] expected signcolumn=no, got %s", i, vim.wo[w_id][0].signcolumn)
		)
	end
	assert(MiniFiles.close())

	-- 3. <C-h> (go_out_plus) trims right child immediately so moving cursor causes no branch/layout jump.
	MiniFiles.open(temporary .. "/a/b/c/d/leaf.lua")
	MiniFiles.go_out() -- ensure parent `c` is in branch
	MiniFiles.go_in() -- back into `d`
	local ch = vim.api.nvim_replace_termcodes("<C-h>", true, false, true)
	vim.api.nvim_feedkeys(ch, "mx", false)
	st = MiniFiles.get_explorer_state()
	assert(
		st.depth_focus == #st.branch,
		string.format("<C-h> should trim right columns (depth=%d, branch=%d)", st.depth_focus, #st.branch)
	)
	local before_cols = vim.tbl_map(function(w)
		return vim.api.nvim_win_get_config(w.win_id).col
	end, st.windows)
	vim.cmd("normal! j")
	vim.cmd("doautocmd CursorMoved")
	vim.wait(50)
	st = MiniFiles.get_explorer_state()
	local after_cols = vim.tbl_map(function(w)
		return vim.api.nvim_win_get_config(w.win_id).col
	end, st.windows)
	assert(vim.deep_equal(before_cols, after_cols), "Cursor movement after <C-h> shifted window columns")
	assert(MiniFiles.close())

	-- 4. MiniFilesActionDelete must match buffer names literally (no glob fallback like [id] -> i).
	vim.fn.mkdir(temporary .. "/posts/i", "p")
	vim.fn.mkdir(temporary .. "/posts/[id]", "p")
	local open_file = temporary .. "/posts/i/page.tsx"
	local deleted_file = temporary .. "/posts/[id]/page.tsx"
	vim.fn.writefile({ "keep" }, open_file)
	vim.fn.writefile({ "gone" }, deleted_file)
	vim.cmd.edit(open_file)
	local kept_buf = vim.api.nvim_get_current_buf()
	vim.api.nvim_exec_autocmds("User", {
		pattern = "MiniFilesActionDelete",
		data = { from = deleted_file },
	})
	assert(vim.api.nvim_buf_is_valid(kept_buf), "MiniFilesActionDelete deleted unrelated glob-matching buffer")

	-- Cancelling close must not open a new explorer or start a terminal.
	local function feed(keys)
		vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
	end
	for _, keys in ipairs({ " e", " E" }) do
		assert(MiniFiles.get_explorer_state() == nil)
		feed(keys)
		assert(MiniFiles.get_explorer_state(), keys .. " should open an absent explorer")
		feed(keys)
		assert(MiniFiles.get_explorer_state() == nil, keys .. " should close an open explorer")
	end

	MiniFiles.open(temporary .. "/posts/i")
	-- Deliver both the initial redraw and the user edit notification in headless mode.
	vim.cmd("doautocmd TextChanged")
	vim.api.nvim_buf_set_lines(0, -1, -1, false, { "new-file" })
	vim.cmd("doautocmd TextChanged")
	local explorer_win = vim.api.nvim_get_current_win()
	local window_count = #vim.api.nvim_list_wins()
	local confirm = vim.fn.confirm
	local prompts = 0
	vim.fn.confirm = function()
		prompts = prompts + 1
		return 2 -- No, keep pending changes.
	end
	local cancelled, cancel_err = pcall(function()
		assert(MiniFiles.close() == false, "Expected pending edits to trigger close confirmation")
		prompts = 0
		for i, keys in ipairs({ " e", " E", "`-" }) do
			feed(keys)
			assert(prompts == i, ("%s prompted %d times in total, expected %d"):format(keys, prompts, i))
			assert(vim.api.nvim_get_current_win() == explorer_win, keys .. " should keep focus in the explorer")
			assert(#vim.api.nvim_list_wins() == window_count, keys .. " should not open another window")
		end
	end)
	vim.fn.confirm = confirm
	assert(cancelled, cancel_err)
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(temporary, "rf")
if not ok then
	io.stderr:write(err .. "\n")
	os.exit(1)
end
