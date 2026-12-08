vim.api.nvim_create_autocmd("VimEnter", {
	group = vim.api.nvim_create_augroup("liu/diagnostics", { clear = true }),
	once = true,
	callback = function()
		local sev = vim.diagnostic.severity
		local icons = { [sev.ERROR] = "", [sev.WARN] = "", [sev.INFO] = "", [sev.HINT] = "" }
		local hls = {
			[sev.ERROR] = "DiagnosticError",
			[sev.WARN] = "DiagnosticWarn",
			[sev.INFO] = "DiagnosticInfo",
			[sev.HINT] = "DiagnosticHint",
		}
		vim.diagnostic.config({
			severity_sort = true,
			signs = false,
			float = {
				source = true,
				border = vim.o.winborder,
				prefix = function(d)
					return (" %s "):format(icons[d.severity]), hls[d.severity]
				end,
			},
			virtual_text = {
				prefix = "",
				spacing = 2,
				format = function(d)
					return ("%s%s%s "):format(
						icons[d.severity],
						d.source and (" " .. d.source) or "",
						d.code and (" [" .. d.code .. "]") or ""
					)
				end,
			},
		})
	end,
})
