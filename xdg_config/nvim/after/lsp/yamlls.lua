-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#yamlls
-- https://github.com/redhat-developer/yaml-language-server#language-server-settings
---@type vim.lsp.Config
return {
	---@type lspconfig.settings.yamlls
	settings = {
		yaml = {
			format = { enable = false },
			schemaStore = {
				enable = true,
				url = "https://www.schemastore.org/api/json/catalog.json",
			},
			validate = true,
			schemas = {
				["https://raw.githubusercontent.com/ast-grep/ast-grep/main/schemas/project.json"] = {
					"sgconfig.yml",
					"sgconfig.yaml",
				},
				["https://raw.githubusercontent.com/ast-grep/ast-grep/refs/heads/main/schemas/rule.json"] = {
					"sg-rules/*.{yml,yaml}",
				},
				["https://www.schemastore.org/github-workflow.json"] = ".github/workflows/*.{yml,yaml}",
				["https://www.schemastore.org/github-action.json"] = ".github/action.{yml,yaml}",
				["https://golangci-lint.run/jsonschema/golangci.jsonschema.json"] = ".golangci.{yaml,yml}",
			},
		},
	},
}
