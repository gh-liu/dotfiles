-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#emmylua_ls
---@type vim.lsp.Config
return {
	workspace_required = true,
	-- https://github.com/EmmyLuaLs/emmylua-analyzer-rust/blob/main/docs/config/emmyrc_json_EN.md#-complete-configuration-example
	---@type lspconfig.settings.emmylua_ls
	settings = {
		emmylua = {
			codeLens = { enable = false },
		},
	},
}
