-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#jsonls
-- https://github.com/microsoft/vscode/tree/main/extensions/json-language-features/server#settings
local fallback = "vscode-json-languageserver"
local standard = "vscode-json-language-server"

local function start_jsonls(dispatchers, config)
	local local_cmd = (config or {}).root_dir and vim.fs.joinpath(config.root_dir, "node_modules/.bin", standard)
	local cmd = local_cmd and vim.fn.executable(local_cmd) == 1 and local_cmd
		or (vim.fn.executable(standard) == 1 and standard or fallback)
	return vim.lsp.rpc.start({ cmd, "--stdio" }, dispatchers)
end

---@type vim.lsp.Config
return {
	-- Keep upstream's launcher unless the standalone installation needs support.
	cmd = vim.fn.executable(fallback) == 1 and start_jsonls or nil,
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
