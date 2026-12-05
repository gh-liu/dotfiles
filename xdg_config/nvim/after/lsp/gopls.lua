-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#gopls
local gopls = require("liu.lsp.servers.gopls")

return {
	-- https://github.com/golang/tools/blob/master/gopls/doc/settings.md
	settings = {
		gopls = {
			buildFlags = { "-tags", "debug" },
			gofumpt = true,
			-- https://github.com/golang/tools/blob/master/gopls/doc/settings.md#code-lenses
			codelenses = {
				test = false,
			},
			semanticTokens = true,
			usePlaceholders = true,
			-- https://github.com/golang/tools/blob/master/gopls/doc/analyzers.md
			analyses = {
				nilness = true,
				shadow = true,
				unusedparams = true,
				unusedwrites = true,
			},
			-- https://staticcheck.dev/docs/checks
			staticcheck = true,
			-- https://github.com/golang/tools/blob/master/gopls/doc/inlayHints.md
			hints = {
				assignVariableTypes = true,
				compositeLiteralFields = true,
				compositeLiteralTypes = false,
				constantValues = true,
				functionTypeParameters = true,
				parameterNames = true,
				rangeVariableTypes = true,
			},
			analysisProgressReporting = false,
		},
	},
	capabilities = {
		experimental = {
			interactiveResolve = { inputTypes = { "string", "enum", "bool", "number" } },
		},
	},
	commands = {
		["gopls.implement_interface"] = gopls.interactive_command,
		["gopls.modify_tags"] = gopls.interactive_command,
	},
	on_attach = gopls.on_attach,
}
