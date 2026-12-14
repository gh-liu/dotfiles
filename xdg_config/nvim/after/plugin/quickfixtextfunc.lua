-- quickfixtextfunc.lua - Lazy entrypoint for unified quickfix/loclist formatting and highlighting.
-- Implementation lives in lua/liu/qf/ (core) and lua/liu/qf/fugitive.lua (loaded only for Git/Fugitive lists).
if vim.g.loaded_quickfixtextfunc ~= nil then
	return
end
vim.g.loaded_quickfixtextfunc = true

local api = vim.api
local qf_group = api.nvim_create_augroup("liu/quickfixtextfunc", { clear = true })

vim.o.quickfixtextfunc = function(info)
	return require("liu.qf").textfunc(info)
end

api.nvim_create_autocmd("FileType", {
	group = qf_group,
	pattern = "qf",
	once = true,
	callback = function()
		require("liu.qf").ensure_provider()
	end,
})
api.nvim_create_autocmd("BufWipeout", {
	group = qf_group,
	callback = function(ev)
		if package.loaded["liu.qf"] then
			package.loaded["liu.qf"].clear_buf(ev.buf)
		end
	end,
})
for _, w in ipairs(api.nvim_list_wins()) do
	if vim.bo[api.nvim_win_get_buf(w)].buftype == "quickfix" then
		require("liu.qf").ensure_provider()
		break
	end
end
