-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#lua_ls
---@type vim.lsp.Config
return {
	-- https://github.com/LuaLS/lua-language-server/wiki/Settings
	---@type lspconfig.settings.lua_ls
	settings = {
		Lua = {
			hint = {
				enable = true,
				arrayIndex = "Disable",
			},
			format = { enable = false }, -- instead of using stylua
			telemetry = { enable = false },
			workspace = {
				library = { "$VIMRUNTIME/lua" },
			},
			completion = {
				-- https://github.com/LuaLS/lua-language-server/wiki/Settings#completioncallsnippet
				callSnippet = "Replace",
			},
		},
	},
}
