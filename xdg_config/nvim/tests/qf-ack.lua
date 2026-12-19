-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/qf-ack.lua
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

	fn.setqflist({}, " ", { title = "qf-ack-test", context = { tag = "ctx" }, items = { message, entry } })
	vim.cmd.copen()
	local qf = api.nvim_get_current_win()
	run_mapping("O")
	assert(api.nvim_win_is_valid(qf), "O must preserve the list when the entry cannot be opened")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "Failed O must not change quickfix idx")

	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("gK")
	local preview = assert(preview_win(), "gK must open a preview window")
	assert(vim.deep_equal(api.nvim_win_get_cursor(preview), { 3, 1 }), "gK must position the preview cursor")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 1, 0 }), "gK must leave the source cursor alone")
	assert(api.nvim_get_current_win() == qf, "gK must keep focus in the list")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "gK preview must not overwrite quickfix idx")
	vim.cmd.pclose()

	run_mapping("O")
	assert(not api.nvim_win_is_valid(qf), "O must close the list after a successful jump")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 3, 1 }))
	local qf_after = fn.getqflist({ idx = 0, nr = "$", title = 1, context = 1, items = 1 })
	assert(qf_after.idx == 2, "O must sync quickfix idx to opened entry, got " .. tostring(qf_after.idx))
	assert(qf_after.nr == 1, "O must not push a new quickfix list onto the stack")
	assert(qf_after.title == "qf-ack-test", "O must preserve quickfix title")
	assert(vim.deep_equal(qf_after.context, { tag = "ctx" }), "O must preserve quickfix context")
	assert(vim.deep_equal(qf_after.items[2].user_data, { keep = "ok" }), "O must preserve item user_data")

	-- o, g<C-s>, g<C-v>, and g<C-t> also sync quickfix idx.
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
	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("o")
	assert(fn.getqflist({ idx = 0 }).idx == 2, "o must sync quickfix idx")
	api.nvim_win_set_cursor(qf, { 1, 0 })
	run_mapping("g<c-s>")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "g<C-s> must sync quickfix idx")
	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("g<c-v>")
	assert(fn.getqflist({ idx = 0 }).idx == 2, "g<C-v> must sync quickfix idx")
	api.nvim_win_set_cursor(qf, { 1, 0 })
	run_mapping("g<c-t>")
	assert(fn.getqflist({ idx = 0 }).idx == 1, "g<C-t> must sync quickfix idx")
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
	run_mapping("gK")
	preview = assert(preview_win(), "gK must open a preview window")
	assert(vim.deep_equal(api.nvim_win_get_cursor(preview), native_cursor), "gK must honor display columns")
	vim.cmd.pclose()
	run_mapping("o")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), native_cursor), "o must honor display columns")

	vim.bo.filetype = "text"
	assert(fn.maparg("gK", "n") == "", "Leaving qf must remove its preview mapping")
	vim.g.qf_mapping_ack_style = false
	vim.bo.filetype = "qf"
	assert(fn.maparg("gK", "n") == "", "Disabled qf-ack must leave the preview key unmapped")
	vim.g.qf_mapping_ack_style = nil
	vim.bo.filetype = "qf"
	assert(fn.maparg("gK", "n", false, true).buffer == 1, "Reloading qf must restore its buffer-local mapping")
end, debug.traceback)
fn.delete(path)
fn.delete(path2)
fn.delete(path .. "-tab")
assert(ok, err)
print("Quickfix and location list mapping tests passed")
