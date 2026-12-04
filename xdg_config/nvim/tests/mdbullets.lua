-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/mdbullets.lua
local api = vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.cmd.source(root .. "/after/plugin/mdbullets.lua")

local function open_list(lines)
	vim.cmd.enew({ bang = true })
	api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.bo.filetype = "markdown"
	api.nvim_win_set_cursor(0, { 2, 3 })
end

local function text_changed()
	api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
end

local function assert_lines(expected)
	local lines = api.nvim_buf_get_lines(0, 0, -1, false)
	assert(vim.deep_equal(lines, expected), vim.inspect(lines))
end

open_list({ "1. first", "4. fourth", "5. fifth" })
vim.cmd.normal({ args = { "rF" }, bang = true })
text_changed()
assert_lines({ "1. first", "4. Fourth", "5. fifth" })

open_list({ "1. first", "2. second", "3. third", "4. fourth" })
-- Start a distinct undo block for the deletion.
vim.bo.undolevels = vim.bo.undolevels
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "1. first", "2. third", "3. fourth" })
vim.cmd.undo()
text_changed()
assert_lines({ "1. first", "2. second", "3. third", "4. fourth" })
print("Markdown list edit and deletion tests passed")
