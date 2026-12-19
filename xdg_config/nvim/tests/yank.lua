-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/yank.lua
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.cmd.source(root .. "/after/plugin/yank.lua")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "first", "second", "third" })
vim.cmd.normal({ args = { "1Gyy2Gyy3Gyy" }, bang = true })
assert(vim.fn.getreginfo().points_to == "0", "the unnamed register should still point to the latest yank")
assert(vim.fn.getreg('"') == "third\n")
assert(vim.fn.getreg("1") == "second\n" and vim.fn.getregtype("1") == "V")
assert(vim.fn.getreg("2") == "first\n" and vim.fn.getregtype("2") == "V")
vim.cmd.normal({ args = { "p" }, bang = true })
assert(vim.api.nvim_get_current_line() == "third")

-- keep_pos_yankpost preserves cursor on Normal-mode y<motion> without snapping across buffers.
local b1 = vim.api.nvim_create_buf(true, true)
vim.api.nvim_buf_set_lines(b1, 0, -1, false, { "a1", "a2", "a3", "a4", "a5" })
local b2 = vim.api.nvim_create_buf(true, true)
vim.api.nvim_buf_set_lines(b2, 0, -1, false, { "b1", "b2", "b3", "b4", "b5" })
vim.api.nvim_set_current_buf(b1)
vim.api.nvim_win_set_cursor(0, { 5, 1 })
vim.api.nvim_feedkeys("ygg", "tx", false)
assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), { 5, 1 }), "ygg did not keep cursor position")
vim.api.nvim_set_current_buf(b2)
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.cmd.normal({ args = { "yy" }, bang = true })
assert(vim.api.nvim_win_get_cursor(0)[1] == 1, "yank snapped cursor to previous buffer row")

-- Cancelling y with <Esc> must not snap a later Visual yank back to the cancelled line.
vim.api.nvim_win_set_cursor(0, { 5, 0 })
vim.api.nvim_feedkeys("y\27", "tx", false)
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.api.nvim_feedkeys("Vy", "tx", false)
assert(vim.api.nvim_win_get_cursor(0)[1] == 2, "cancelled y snapped cursor on subsequent Visual yank")

print("Yank history and unnamed register tests passed")
