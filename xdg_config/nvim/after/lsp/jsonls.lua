-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#jsonls
-- https://github.com/microsoft/vscode/tree/main/extensions/json-language-features/server
local fallback = "vscode-json-languageserver"
local standard = "vscode-json-language-server"

local function start_jsonls(dispatchers, config)
	local local_cmd = (config or {}).root_dir and vim.fs.joinpath(config.root_dir, "node_modules/.bin", standard)
	local cmd = local_cmd and vim.fn.executable(local_cmd) == 1 and local_cmd
		or (vim.fn.executable(standard) == 1 and standard or fallback)
	return vim.lsp.rpc.start({ cmd, "--stdio" }, dispatchers)
end

return {
	-- Keep upstream's launcher unless the standalone installation needs support.
	cmd = vim.fn.executable(fallback) == 1 and start_jsonls or nil,
	-- https://code.visualstudio.com/docs/getstarted/settings search `// JSON`
	-- https://github.com/microsoft/vscode/tree/main/extensions/json-language-features/server#settings
	---@type lspconfig.settings.jsonls
	settings = {
		json = {
			format = { enable = false },
			schemaDownload = { enable = true },
			schemas = require("liu.lsp.servers.jsonls").schemas,
			validate = { enable = true },
		},
	},
	filetypes = { "json", "jsonc" },
}
