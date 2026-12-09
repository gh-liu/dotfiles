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

local function open_diagnostics(all)
	local count = #vim.diagnostic.get(all and nil or 0)
	if all then
		vim.diagnostic.setqflist({ open = true })
	else
		vim.diagnostic.setloclist({ open = true })
	end
	if count == 0 then
		vim.notify("No diagnostics", vim.log.levels.INFO)
	end
end

vim.keymap.set("n", "\\d", function()
	open_diagnostics(false)
end, { desc = "Diagnostics (current buffer loclist)" })
vim.keymap.set("n", "\\D", function()
	open_diagnostics(true)
end, { desc = "Diagnostics (workspace quickfix)" })
