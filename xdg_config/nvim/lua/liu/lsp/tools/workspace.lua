local M = {}

local function workspace_folder(client, path)
	for _, folder in ipairs(client.workspace_folders or {}) do
		if vim.fs.normalize(folder.name) == path then
			return folder.name
		end
	end
end

M.setup = function()
	vim.api.nvim_create_user_command("LspWorkspace", function(opts)
		local subcmd = opts.fargs[1] or "list"

		if subcmd == "add" or subcmd == "delete" then
			local path = opts.fargs[2]
			if not path or path == "" then
				vim.notify("LspWorkspace " .. subcmd .. " requires a path", vim.log.levels.WARN)
				return
			end
			local clients = vim.lsp.get_clients({ bufnr = 0, method = "workspace/didChangeWorkspaceFolders" })
			if #clients == 0 then
				vim.notify("No LSP client supports workspace folders", vim.log.levels.WARN)
				return
			end
			local full_path = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
			if subcmd == "add" and vim.fn.isdirectory(full_path) == 0 then
				vim.notify("Workspace folder is not a directory: " .. full_path, vim.log.levels.WARN)
				return
			end
			local changed = false
			for _, client in ipairs(clients) do
				local current = workspace_folder(client, full_path)
				if subcmd == "add" and not current then
					client:_add_workspace_folder(full_path)
					changed = true
				elseif subcmd == "delete" and current then
					client:_remove_workspace_folder(current)
					changed = true
				end
			end
			if changed then
				local action = subcmd == "add" and "Added" or "Removed"
				vim.notify(action .. " workspace folder: " .. full_path, vim.log.levels.INFO)
			else
				local reason = subcmd == "add" and "Workspace folder already exists: " or "Workspace folder not found: "
				vim.notify(reason .. full_path, vim.log.levels.WARN)
			end
			return
		end

		local folders = vim.lsp.buf.list_workspace_folders()
		if vim.tbl_isempty(folders) then
			vim.notify("No workspace folders", vim.log.levels.INFO)
			return
		end
		vim.notify(table.concat(folders, "\n"), vim.log.levels.INFO, { title = "LspWorkspace" })
	end, {
		desc = "Manage LSP workspace folders",
		nargs = "*",
		complete = function(arglead, cmdline)
			local args = vim.split(cmdline, "%s+", { trimempty = true })
			local subcmds = { "add", "list", "delete" }
			local trailing_space = cmdline:sub(-1) == " "

			if #args == 1 or (#args == 2 and not trailing_space) then
				return vim.iter(subcmds)
					:filter(function(cmd)
						return vim.startswith(cmd, arglead)
					end)
					:totable()
			end

			local subcmd = args[2]
			if subcmd == "add" then
				return vim.fn.getcompletion(arglead, "dir")
			end

			if subcmd == "delete" then
				return vim.iter(vim.lsp.buf.list_workspace_folders())
					:filter(function(folder)
						return vim.startswith(folder, arglead)
					end)
					:totable()
			end

			return {}
		end,
	})
end

return M
