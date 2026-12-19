-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#tsc
---@type vim.lsp.Config
return {
	settings = {
		["js/ts"] = {
			referencesCodeLens = {
				enabled = true,
				showOnAllFunctions = false,
			},
		},
	},
}
