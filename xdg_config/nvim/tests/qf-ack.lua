-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/qf-ack.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.cmd.source(root .. "/after/plugin/qf_ack.lua")

local path = fn.tempname()
local function run_mapping(lhs)
	fn.feedkeys(lhs, "xt")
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
	local entry = { filename = path, lnum = 3, col = 2, text = "jump" }
	local message = { text = "message without a file", valid = 1 }

	fn.setqflist({ message, entry })
	vim.cmd.copen()
	local qf = api.nvim_get_current_win()
	run_mapping("O")
	assert(api.nvim_win_is_valid(qf), "O must preserve the list when the entry cannot be opened")

	api.nvim_win_set_cursor(qf, { 2, 0 })
	run_mapping("gK")
	local preview = assert(preview_win(), "gK must open a preview window")
	assert(vim.deep_equal(api.nvim_win_get_cursor(preview), { 3, 1 }), "gK must position the preview cursor")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 1, 0 }), "gK must leave the source cursor alone")
	assert(api.nvim_get_current_win() == qf, "gK must keep focus in the list")
	vim.cmd.pclose()

	run_mapping("O")
	assert(not api.nvim_win_is_valid(qf), "O must close the list after a successful jump")
	assert(vim.deep_equal(api.nvim_win_get_cursor(file_win), { 3, 1 }))

	fn.setloclist(file_win, { message, entry })
	vim.cmd.lopen()
	local loc = api.nvim_get_current_win()
	run_mapping("O")
	assert(api.nvim_win_is_valid(loc), "O must preserve the location list for a message-only entry")
	api.nvim_win_set_cursor(loc, { 2, 0 })
	run_mapping("O")
	assert(not api.nvim_win_is_valid(loc), "O must close the location list after a successful jump")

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
end, debug.traceback)
fn.delete(path)
fn.delete(path .. "-tab")
assert(ok, err)
print("Quickfix and location list mapping tests passed")
