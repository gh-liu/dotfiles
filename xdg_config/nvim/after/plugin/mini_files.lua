-- Lazy entrypoint for mini.files workflow extensions and per-cwd bookmarks (lua/liu/mini_files.lua).
if vim.g.loaded_mini_files ~= nil then
	return
end
vim.g.loaded_mini_files = true

local api = vim.api
local aug_files = api.nvim_create_augroup("liu/mini_files", { clear = true })

if package.loaded["mini.files"] ~= nil then
	require("liu.mini_files").attach_highlight()
end

api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = {
		"MiniFilesBufferCreate",
		"MiniFilesWindowUpdate",
		"MiniFilesActionDelete",
		"MiniFilesExplorerOpen",
		"MiniFilesExplorerClose",
	},
	callback = function(ev)
		require("liu.mini_files").on_user_event(ev)
	end,
})

api.nvim_create_autocmd("TabClosedPre", {
	group = aug_files,
	callback = function(ev)
		if package.loaded["liu.mini_files"] then
			package.loaded["liu.mini_files"].on_tab_closed(ev)
		end
	end,
})

vim.keymap.set("n", "<leader>E", function()
	require("liu.mini_files").toggle_cwd()
end, { desc = "Toggle mini.files at cwd" })

vim.keymap.set("n", "<leader>e", function()
	require("liu.mini_files").toggle_current()
end, { desc = "Toggle mini.files at current file or ancestor" })

api.nvim_create_user_command("DirOpen", function(opts)
	require("liu.mini_files").open(opts.args)
end, { complete = "dir", nargs = 1, desc = "Open directory in mini.files" })
