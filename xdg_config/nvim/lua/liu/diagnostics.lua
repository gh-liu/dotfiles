vim.api.nvim_create_autocmd("VimEnter", {
	group = vim.api.nvim_create_augroup("liu/diagnostics", { clear = true }),
	once = true,
	callback = function()
		local diag_icons = {
			ERROR = "",
			WARN = "",
			INFO = "",
			HINT = "",
		}
		local sev_hl = {
			ERROR = "DiagnosticError",
			WARN = "DiagnosticWarn",
			INFO = "DiagnosticInfo",
			HINT = "DiagnosticHint",
		}
		local special_sources = {
			["Lua Diagnostics."] = "lua",
			["Lua Syntax Check."] = "lua",
		}

		vim.diagnostic.config({
			severity_sort = true,
			float = {
				source = true,
				border = vim.o.winborder,
				prefix = function(diag)
					local level = vim.diagnostic.severity[diag.severity]
					return (" %s "):format(diag_icons[level]), sev_hl[level]
				end,
			},
			signs = false,
			virtual_text = {
				prefix = "",
				spacing = 2,
				format = function(diag)
					local msg = diag_icons[vim.diagnostic.severity[diag.severity]]
					if diag.source then
						msg = ("%s %s"):format(msg, special_sources[diag.source] or diag.source)
					end
					if diag.code then
						msg = ("%s [%s]"):format(msg, diag.code)
					end
					return msg .. " "
				end,
			},
		})
	end,
})
