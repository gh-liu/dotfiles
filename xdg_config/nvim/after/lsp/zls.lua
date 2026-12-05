-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#zls
---@type vim.lsp.Config
return {
	-- https://github.com/zigtools/zls#configuration-options
	---@type lspconfig.settings.zls
	settings = {
		zls = {
			enable_inlay_hints = true,
			inlay_hints_show_variable_type_hints = true,
			inlay_hints_show_parameter_name = true,
			inlay_hints_show_builtin = true,
			inlay_hints_exclude_single_argument = false,
			inlay_hints_hide_redundant_param_names = true,
			inlay_hints_hide_redundant_param_names_last_token = true,
			warn_style = true,
		},
	},
}
