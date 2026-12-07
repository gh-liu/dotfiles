-- :Pack - Interactively pick and inspect installed vim.pack plugins.
vim.api.nvim_create_user_command("Pack", function()
	vim.ui.select(vim.pack.get(nil, { info = false }), {
		format_item = function(plugin)
			return plugin.spec.name
		end,
	}, function(plugin)
		if plugin then
			vim.print(vim.pack.get({ plugin.spec.name })[1] or plugin)
		end
	end)
end, { nargs = 0 })
