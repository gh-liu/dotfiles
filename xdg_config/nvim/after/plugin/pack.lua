vim.api.nvim_create_user_command("Pack", function()
	vim.ui.select(vim.pack.get(), {
		format_item = function(plugin)
			return plugin.spec.name
		end,
	}, function(plugin)
		if plugin then
			vim.print(plugin)
		end
	end)
end, { nargs = 0 })
