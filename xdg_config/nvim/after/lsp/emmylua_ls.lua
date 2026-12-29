-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#emmylua_ls
---@type vim.lsp.Config
return {
	-- https://github.com/EmmyLuaLs/emmylua-analyzer-rust/blob/main/docs/config/emmyrc_json_EN.md#-complete-configuration-example
	---@type lspconfig.settings.emmylua_ls
	settings = {
		emmylua = {
			codeLens = { enable = false },
			workspace = {
				library = {
					"$VIMRUNTIME/lua",
					"$XDG_CONFIG_HOME/rex",
					"$XDG_CONFIG_HOME/nvim/lua",
					"$XDG_DATA_HOME/nvim/site/pack/core/opt/nvim-lspconfig/lua",
				},
			},
		},
	},
}
