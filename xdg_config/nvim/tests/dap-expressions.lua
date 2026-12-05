-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/dap-expressions.lua
vim.cmd.packadd("nvim-dap")
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/nvim/lua/liu/dap/adapters", "p")
vim.env.XDG_CONFIG_HOME = tmp
local ok, err = xpcall(function()
	local widgets = require("dap.ui.widgets")
	local hover, preview
	widgets.hover = function(expr)
		hover = expr
	end
	widgets.preview = function(expr)
		preview = expr
	end
	dofile(root .. "/lua/liu/dap/init.lua")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alpha + beta", "gamma + delta" })
	vim.fn.feedkeys("gg0vjl" .. vim.keycode("<Esc>"), "xt")
	vim.cmd("1,2DapHover")
	assert(hover == "alpha + beta\ngamma + delta", hover)
	vim.cmd.DapPreview("explicit_expr")
	assert(preview == "explicit_expr")
	vim.keymap.set("x", "H", "<Plug>(DapHover)")
	vim.fn.feedkeys("gg0v4lH", "xt")
	assert(hover == "alpha", hover)
	vim.keymap.set("x", "P", "<Plug>(DapPreview)")
	vim.fn.feedkeys("2G0v4lP", "xt")
	assert(preview == "gamma", preview)
end, debug.traceback)
vim.fn.delete(tmp, "rf")
assert(ok, err)
print("DAP Ex range and Visual selection tests passed")
