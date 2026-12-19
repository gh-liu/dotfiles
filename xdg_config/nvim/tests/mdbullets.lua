-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/mdbullets.lua
local api = vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:append(root .. "/after")
vim.cmd("filetype plugin on")

local function open_list(lines)
	vim.cmd.enew({ bang = true })
	api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.bo.filetype = "markdown"
	if #lines >= 2 then
		api.nvim_win_set_cursor(0, { 2, 3 })
	else
		api.nvim_win_set_cursor(0, { 1, 0 })
	end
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

-- Non-line-1 ordered list first-item deletion should renumber from 1.
open_list({ "# Title", "", "1. a", "2. b", "3. c" })
api.nvim_win_set_cursor(0, { 3, 0 })
vim.bo.undolevels = vim.bo.undolevels
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "# Title", "", "1. b", "2. c" })

-- A line deletion before an ordered list must not renumber it.
open_list({ "Title", "", "temporary text", "7. body", "8. next" })
api.nvim_win_set_cursor(0, { 3, 0 })
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "Title", "", "7. body", "8. next" })

-- A list-looking item with a different delimiter does not belong to the list below.
open_list({ "Title", "", "1) other", "7. body", "8. next" })
api.nvim_win_set_cursor(0, { 3, 0 })
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "Title", "", "7. body", "8. next" })

-- Use the changed range even if the cursor is no longer on the deletion.
open_list({ "Title", "", "1. a", "2. b", "3. c" })
api.nvim_buf_set_lines(0, 2, 3, false, {})
api.nvim_win_set_cursor(0, { 1, 0 })
text_changed()
assert_lines({ "Title", "", "1. b", "2. c" })

-- A black-hole deletion still renumbers siblings, but not nested children or parents.
open_list({ "1. parent", "   1. a", "   2. b", "   3. c", "      1. child", "   4. d", "2. next parent" })
api.nvim_win_set_cursor(0, { 3, 0 })
vim.bo.undolevels = vim.bo.undolevels
vim.cmd.normal({ args = { '"_dd' }, bang = true })
text_changed()
assert_lines({ "1. parent", "   1. a", "   2. c", "      1. child", "   3. d", "2. next parent" })
vim.cmd.undo()
text_changed()
assert_lines({ "1. parent", "   1. a", "   2. b", "   3. c", "      1. child", "   4. d", "2. next parent" })
vim.cmd.redo()
text_changed()
assert_lines({ "1. parent", "   1. a", "   2. c", "      1. child", "   3. d", "2. next parent" })

open_list({ "~~~", "1. example", "2. example", "~~~", "7. body", "8. next" })
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "~~~", "2. example", "~~~", "7. body", "8. next" })

-- Fast Insert <CR> continuation without waiting for debounce.
open_list({ "- first" })
api.nvim_win_set_cursor(0, { 1, 7 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("a<CR>second<Esc>", true, false, true), "tx", false)
assert_lines({ "- first", "- second" })

-- Second <CR> on empty bullet cancels bullet immediately even with fast <Esc>.
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("A<CR><CR><Esc>", true, false, true), "tx", false)
assert_lines({ "- first", "- second", "" })

-- Rapid jjo on unordered list should open bullet cleanly.
open_list({ "# Heading", "- a", "- b" })
api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("jjoitem<Esc>", true, false, true), "tx", false)
assert_lines({ "# Heading", "- a", "- b", "- item" })

-- O on first line must not read row -1 or insert a bullet.
open_list({ "- first" })
api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("Otop<Esc>", true, false, true), "tx", false)
assert_lines({ "top", "- first" })

-- Changing filetype off markdown disables mdbullets.
open_list({ "- first" })
vim.bo.filetype = "text"
api.nvim_win_set_cursor(0, { 1, 7 })
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("a<CR>plain<Esc>", true, false, true), "tx", false)
assert_lines({ "- first", "plain" })

-- Reload before any edit so the old on_lines callback is still attached.
open_list({ "1. first", "2. second", "3. third" })
vim.bo.filetype = "text"
vim.bo.filetype = "markdown"
assert(#api.nvim_get_autocmds({ group = "liu/mdbullets", event = "TextChanged", buffer = 0 }) == 1)
vim.bo.undolevels = vim.bo.undolevels
vim.cmd.normal({ args = { "dd" }, bang = true })
text_changed()
assert_lines({ "1. first", "2. third" })
vim.cmd.undo()
text_changed()
assert_lines({ "1. first", "2. second", "3. third" })

print("Markdown list edit and deletion tests passed")
