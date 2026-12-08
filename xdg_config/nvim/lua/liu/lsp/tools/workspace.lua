local function find_folder(client, path)
	for _, folder in ipairs(client.workspace_folders or {}) do
		if vim.fs.normalize(folder.name) == path then
			return folder.name
		end
	end
end

local function filter_prefix(items, lead)
	return vim.tbl_filter(function(item)
		return vim.startswith(item, lead)
	end, items)
end

return {
	setup = function()
		vim.api.nvim_create_user_command("LspWorkspace", function(opts)
			local subcmd, path = opts.fargs[1] or "list", opts.fargs[2]
			if subcmd ~= "add" and subcmd ~= "delete" then
				local folders = vim.lsp.buf.list_workspace_folders()
				return vim.notify(
					#folders > 0 and table.concat(folders, "\n") or "No workspace folders",
					vim.log.levels.INFO,
					#folders > 0 and { title = "LspWorkspace" } or nil
				)
			end
			if not path or path == "" then
				return vim.notify("LspWorkspace " .. subcmd .. " requires a path", vim.log.levels.WARN)
			end
			local clients = vim.lsp.get_clients({ bufnr = 0, method = "workspace/didChangeWorkspaceFolders" })
			if #clients == 0 then
				return vim.notify("No LSP client supports workspace folders", vim.log.levels.WARN)
			end
			local full = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
			if subcmd == "add" and vim.fn.isdirectory(full) == 0 then
				return vim.notify("Workspace folder is not a directory: " .. full, vim.log.levels.WARN)
			end
			local changed = false
			for _, client in ipairs(clients) do
				local current = find_folder(client, full)
				if (subcmd == "add" and not current) or (subcmd == "delete" and current) then
					changed = true
					break
				end
			end
			if changed then
				if subcmd == "add" then
					vim.lsp.buf.add_workspace_folder(full)
				else
					vim.lsp.buf.remove_workspace_folder(full)
				end
			end
			local level = changed and vim.log.levels.INFO or vim.log.levels.WARN
			local msg = changed and ((subcmd == "add" and "Added" or "Removed") .. " workspace folder: " .. full)
				or ((subcmd == "add" and "Workspace folder already exists: " or "Workspace folder not found: ") .. full)
			vim.notify(msg, level)
		end, {
			desc = "Manage LSP workspace folders",
			nargs = "*",
			complete = function(lead, cmdline)
				local args = vim.split(cmdline, "%s+", { trimempty = true })
				if #args == 1 or (#args == 2 and cmdline:sub(-1) ~= " ") then
					return filter_prefix({ "add", "list", "delete" }, lead)
				end
				if args[2] == "add" then
					return vim.fn.getcompletion(lead, "dir")
				elseif args[2] == "delete" then
					return filter_prefix(vim.lsp.buf.list_workspace_folders(), lead)
				end
				return {}
			end,
		})
	end,
}
