vim.api.nvim_create_autocmd("VimEnter", {
	group = vim.api.nvim_create_augroup("liu/diagnostics", { clear = true }),
	once = true,
	callback = function()
		local config = require("liu.user_config")
		local diag_icons = config.icons.diagnostics
		local sev_hl = {
			ERROR = "DiagnosticError",
			WARN = "DiagnosticWarn",
			INFO = "DiagnosticInfo",
			HINT = "DiagnosticHint",
		}
		-- https://neovim.io/doc/user/diagnostic.html
		vim.diagnostic.config({
			severity_sort = true,
			float = {
				source = true,
				border = vim.o.winborder,
				prefix = function(diag)
					local level = vim.diagnostic.severity[diag.severity]
					return string.format(" %s ", diag_icons[level]), sev_hl[level]
				end,
			},
			signs = false,
			virtual_text = {
				prefix = "",
				spacing = 2,
				format = function(diag)
					local special_sources = {
						["Lua Diagnostics."] = "lua",
						["Lua Syntax Check."] = "lua",
					}

					local message = diag_icons[vim.diagnostic.severity[diag.severity]]
					if diag.source then
						message = string.format("%s %s", message, special_sources[diag.source] or diag.source)
					end
					if diag.code then
						message = string.format("%s [%s]", message, diag.code)
					end

					return message .. " "
				end,
			},
		})
	end,
})
