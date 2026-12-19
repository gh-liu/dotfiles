-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#jsonls
-- https://github.com/microsoft/vscode/tree/main/extensions/json-language-features/server#settings
---@type vim.lsp.Config
return {
	---@type lspconfig.settings.jsonls
	settings = {
		json = {
			format = { enable = false },
			schemaDownload = { enable = true },
			validate = { enable = true },
			schemas = {
				{
					fileMatch = { ".emmyrc.json" },
					url = "https://raw.githubusercontent.com/EmmyLuaLs/emmylua-analyzer-rust/refs/heads/main/crates/emmylua_code_analysis/resources/schema.json",
				},
				{
					fileMatch = { ".vscode/launch.json" },
					url = "https://raw.githubusercontent.com/mfussenegger/dapconfig-schema/master/dapconfig-schema.json",
				},
				{
					fileMatch = { ".projections.json" },
					url = "https://raw.githubusercontent.com/gh-liu/dotfiles/refs/heads/master/schema/projectionist.json",
				},
				{
					fileMatch = { "snippets/*.json" },
					url = "https://raw.githubusercontent.com/Yash-Singh1/vscode-snippets-json-schema/main/schema.json",
				},
				{
					fileMatch = { ".golangci.json" },
					url = "https://golangci-lint.run/jsonschema/golangci.jsonschema.json",
				},
			},
		},
	},
	filetypes = { "json", "jsonc" },
}
