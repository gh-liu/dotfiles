-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/qf-open.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:append(root .. "/after")
vim.cmd("filetype plugin on")

local path = fn.tempname()
local path2 = path .. "-second"
local function run_mapping(lhs)
	fn.feedkeys(api.nvim_replace_termcodes(lhs, true, false, true), "xt")
	local done = false
	vim.schedule(function()
		done = true
	end)
	assert(vim.wait(1000, function()
		return done
	end))
end

local function preview_win()
	for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
		if vim.wo[win].previewwindow then
			return win
		end
	end
end

local ok, err = xpcall(function()
	fn.writefile({ "aaa", "bbb", "ccc" }, path)
	vim.cmd.edit(path)
	local file_win = api.nvim_get_current_win()
	local entry = { filename = path, lnum = 3, col = 2, text = "jump", user_data = { keep = "ok" } }
	local message = { text = "message without a file", valid = 1 }

	local same_file = { filename = path, lnum = 1, col = 1 }
	fn.setqflist({}, " ", { title = "qf-open-test", context = { tag = "ctx" }, items = { message, entry, same_file } })
	vim.cmd.copen()
	local qf = api.nvim_get_current_win()
	run_mapping("O")
	assert(api.nvim_win_is_valid(qf), "O must preserve the list when the entry cannot be opened")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "Failed O must not change quickfix idx")

	vim.cmd.tabnew()
	local other_tab = api.nvim_get_current_tabpage()
	vim.cmd.pedit(vim.fn.fnameescape(path))
	local other_preview = assert(preview_win())
	api.nvim_set_current_win(qf)

	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("p")
	local preview = assert(preview_win(), "p must open a preview window")
	assert(vim.deep_equal(api.nvim_win_get_cursor(preview), { 3, 1 }), "p must position the preview cursor")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 1, 0 }), "p must leave the source cursor alone")
	assert(api.nvim_get_current_win() == qf, "p must keep focus in the list")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "p preview must not overwrite quickfix idx")
	api.nvim_win_set_cursor(qf, { 1, 0 })
	run_mapping("p")
	assert(api.nvim_win_is_valid(preview), "p must leave the preview alone on a message-only entry")
	api.nvim_win_set_cursor(qf, { 3, 0 })
	run_mapping("p")
	preview = assert(preview_win(), "p must keep the preview open at a different line in the same buffer")
	assert(api.nvim_win_get_cursor(preview)[1] == 1, "p must preview the newly selected line in the same buffer")
	run_mapping("p")
	assert(not api.nvim_win_is_valid(preview), "p must close the preview at the same buffer and line")
	assert(api.nvim_win_is_valid(other_preview), "p must not close another tab's preview")
	assert(api.nvim_get_current_win() == qf, "Closing the preview must keep focus in the list")
	assert(fn.maparg("P", "n") == "", "P must not be mapped")
	vim.cmd.tabclose(api.nvim_tabpage_get_number(other_tab))

	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("O")
	assert(not api.nvim_win_is_valid(qf), "O must close the list after a successful jump")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 3, 1 }))
	local qf_after = fn.getqflist({ idx = 0, nr = "$", title = 1, context = 1, items = 1 })
	assert(qf_after.idx == 2, "O must sync quickfix idx to opened entry, got " .. tostring(qf_after.idx))
	assert(qf_after.nr == 1, "O must not push a new quickfix list onto the stack")
	assert(qf_after.title == "qf-open-test", "O must preserve quickfix title")
	assert(vim.deep_equal(qf_after.context, { tag = "ctx" }), "O must preserve quickfix context")
	assert(vim.deep_equal(qf_after.items[2].user_data, { keep = "ok" }), "O must preserve item user_data")

	-- o and the window mappings also sync quickfix idx.
	fn.writefile({ "one", "two" }, path2)
	fn.setqflist({}, " ", {
		title = "multi-entry",
		items = {
			{ filename = path, lnum = 1, text = "first" },
			{ filename = path2, lnum = 2, text = "second" },
		},
	})
	vim.cmd.copen()
	qf = api.nvim_get_current_win()
	api.nvim_win_set_cursor(qf, { 1, 0 })
	run_mapping("p")
	assert(preview_win(), "p must preview the first buffer")
	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("p")
	preview = assert(preview_win(), "p must keep the preview open when switching buffers")
	assert(api.nvim_win_get_buf(preview) == fn.getqflist()[2].bufnr, "p must preview the newly selected buffer")
	assert(api.nvim_win_get_cursor(preview)[1] == 2, "p must go to the newly selected line")
	run_mapping("p")
	assert(not api.nvim_win_is_valid(preview), "p must close the preview after switching buffers")
	run_mapping("o")
	assert(fn.getqflist({ idx = 0 }).idx == 2, "o must sync quickfix idx")
	api.nvim_win_set_cursor(qf, { 1, 0 })
	local width = api.nvim_win_get_width(file_win)
	local wins = api.nvim_tabpage_list_wins(0)
	run_mapping("<C-w><C-s>")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "<C-w><C-s> must sync quickfix idx")
	assert(api.nvim_get_current_win() == qf, "<C-w><C-s> must keep focus in the list")
	local split
	for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
		if not vim.tbl_contains(wins, win) then
			split = win
			break
		end
	end
	assert(split and api.nvim_win_get_width(split) == width, "horizontal split must add a full-width window")
	api.nvim_win_close(split, false)

	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("<C-w><C-v>")
	assert(fn.getqflist({ idx = 0 }).idx == 2, "<C-w><C-v> must sync quickfix idx")
	assert(api.nvim_get_current_win() == qf, "<C-w><C-v> must keep focus in the list")
	assert(api.nvim_win_get_width(file_win) < width, "vertical split must narrow the original window")

	api.nvim_win_set_cursor(qf, { 1, 0 })
	local list_tab = api.nvim_get_current_tabpage()
	run_mapping("<C-w><C-t>")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "<C-w><C-t> must sync quickfix idx")
	assert(api.nvim_get_current_tabpage() ~= list_tab, "<C-w><C-t> must focus a new tab")
	assert(api.nvim_get_current_buf() == fn.getqflist()[1].bufnr, "<C-w><C-t> must open the selected file")
	vim.cmd.tabclose()
	vim.cmd.cclose()
	vim.cmd.only()
	file_win = api.nvim_get_current_win()

	fn.setloclist(file_win, { message, entry })
	vim.cmd.lopen()
	local loc = api.nvim_get_current_win()
	run_mapping("O")
	assert(api.nvim_win_is_valid(loc), "O must preserve the location list for a message-only entry")
	assert(fn.getloclist(file_win, { idx = 0 }).idx == 1, "Failed loclist O must not change idx")
	api.nvim_win_set_cursor(loc, { 2, 0 })
	run_mapping("O")
	assert(not api.nvim_win_is_valid(loc), "O must close the location list after a successful jump")
	assert(fn.getloclist(file_win, { idx = 0 }).idx == 2, "O must sync location list idx")

	local tab_path = path .. "-tab"
	local visual = { filename = tab_path, lnum = 2, col = 3, vcol = 1 }
	fn.writefile({ "header", "a\tbc" }, tab_path)
	fn.setqflist({ visual })
	vim.cmd.cc()
	local native_cursor = api.nvim_win_get_cursor(file_win)
	assert(vim.deep_equal(native_cursor, { 2, 1 }), "native quickfix column should land on the tab")

	-- The preview opens a different buffer from the source window.
	vim.cmd.edit(path)
	vim.bo.tabstop = 2
	vim.cmd.copen()
	run_mapping("p")
	preview = assert(preview_win(), "p must open a preview window")
	assert(vim.deep_equal(api.nvim_win_get_cursor(preview), native_cursor), "p must honor display columns")
	run_mapping("p")
	run_mapping("o")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), native_cursor), "o must honor display columns")

	local keys = { "o", "O", "p", "<C-w><C-s>", "<C-w><C-v>", "<C-w><C-t>" }
	vim.bo.filetype = "text"
	for _, key in ipairs(keys) do
		assert(fn.maparg(key, "n") == "", "Leaving qf must remove " .. key)
	end
	vim.g.qf_mapping_open = false
	vim.g.qf_mapping_ack_style = 1
	vim.bo.filetype = "qf"
	for _, key in ipairs(keys) do
		assert(fn.maparg(key, "n") == "", "Disabled qf-open must leave " .. key .. " unmapped")
	end

	vim.g.qf_mapping_open = nil
	vim.g.qf_mapping_ack_style = 0
	vim.bo.filetype = "qf"
	assert(fn.maparg("p", "n") == "", "The legacy setting must still disable mappings when the new setting is unset")

	vim.g.qf_mapping_open = true
	vim.bo.filetype = "qf"
	for _, key in ipairs(keys) do
		assert(fn.maparg(key, "n", false, true).buffer == 1, "The new setting must restore buffer-local " .. key)
	end
end, debug.traceback)
fn.delete(path)
fn.delete(path2)
fn.delete(path .. "-tab")
assert(ok, err)
print("Quickfix and location list mapping tests passed")
