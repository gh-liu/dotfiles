-- Markdown auto-bullet extension: intelligent list continuation for unordered, task,
-- and ordered lists (Insert newline, Tab/S-Tab rotation, o/O, and deletion renumbering).
-- Implementation lives in lua/liu/mdbullets.lua and loads lazily on Markdown buffers.
if vim.g.loaded_mdbullets ~= nil then
	return
end
vim.g.loaded_mdbullets = true

local api = vim.api
local augroup = api.nvim_create_augroup("liu/mdbullets", { clear = true })

api.nvim_create_autocmd("FileType", {
	group = augroup,
	callback = function(opts)
		if opts.match == "markdown" then
			require("liu.mdbullets").setup_buf(opts.buf, augroup)
		elseif package.loaded["liu.mdbullets"] then
			package.loaded["liu.mdbullets"].teardown_buf(opts.buf)
		end
	end,
})
