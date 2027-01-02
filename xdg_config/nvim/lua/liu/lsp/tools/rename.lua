-- Rename that applies the WorkspaceEdit itself.
-- vim.lsp.handlers['textDocument/rename'] is a client-to-server response handler marked for removal in 0.13.
local api, lsp = vim.api, vim.lsp
local Methods = lsp.protocol.Methods
local ns = api.nvim_create_namespace("liu.lsp.rename_range")

local function notify_renamed(result)
	local list = result and (result.documentChanges or result.changes)
	if not list then
		return
	end
	local instances, files, is_doc = 0, 0, result.documentChanges ~= nil
	for _, change in pairs(list) do
		if type(change) == "table" then
			local edits = is_doc and change.edits or change
			if type(edits) == "table" then
				instances, files = instances + #edits, files + 1
			elseif is_doc and change.kind then
				files = files + 1
			end
		end
	end
	vim.notify(
		("[LSP] Renamed %d instance%s in %d file%s."):format(
			instances,
			instances == 1 and "" or "s",
			files,
			files == 1 and "" or "s"
		),
		vim.log.levels.INFO
	)
end

local function apply_rename(client, err, result)
	if not result then
		vim.notify("Language server couldn't provide rename result", vim.log.levels.INFO)
		return
	end
	lsp.util.apply_workspace_edit(result, client.offset_encoding)
	if not err then
		notify_renamed(result)
	end
end

local function rename(new_name, opts)
	vim.validate("new_name", new_name, "string", true)
	vim.validate("opts", opts, "table", true)
	opts = opts or {}
	local bufnr = opts.bufnr
	if not bufnr or bufnr == 0 then
		bufnr = api.nvim_get_current_buf()
	end
	local clients = lsp.get_clients({
		bufnr = bufnr,
		name = opts.name,
		method = Methods.textDocument_rename,
	})
	if opts.filter then
		clients = vim.tbl_filter(opts.filter, clients)
	end
	if #clients == 0 then
		vim.notify("[LSP] Rename, no matching language servers with rename capability.")
		return
	end

	local win = api.nvim_get_current_win()
	local cword = vim.fn.expand("<cword>")

	local function get_text_at_range(range, position_encoding)
		local vim_range = vim.range.lsp(bufnr, range, position_encoding)
		return api.nvim_buf_get_text(
			bufnr,
			vim_range.start_row,
			vim_range.start_col,
			vim_range.end_row,
			vim_range.end_col,
			{}
		)[1]
	end

	local function try_use_client(idx, client)
		if not idx or not client then
			return
		end

		local function request_rename(name)
			local params = lsp.util.make_position_params(win, client.offset_encoding) ---@type lsp.RenameParams
			params.newName = name
			client:request(Methods.textDocument_rename, params, function(err, result, ctx, config)
				local custom = client.handlers and client.handlers[Methods.textDocument_rename]
				if custom then
					custom(err, result, ctx, config)
				else
					apply_rename(client, err, result)
				end
				try_use_client(next(clients, idx))
			end, bufnr)
		end

		if client:supports_method(Methods.textDocument_prepareRename, bufnr) then
			local params = lsp.util.make_position_params(win, client.offset_encoding)
			client:request(Methods.textDocument_prepareRename, params, function(err, result)
				if err or result == nil then
					if next(clients, idx) then
						try_use_client(next(clients, idx))
					else
						local msg = err and ("Error on prepareRename: " .. (err.message or "")) or "Nothing to rename"
						vim.notify(msg, vim.log.levels.INFO)
					end
					return
				end
				if new_name then
					request_rename(new_name)
					return
				end

				local range ---@type vim.Range?
				if result.start then
					range = vim.range.lsp(bufnr, result, client.offset_encoding)
				elseif result.range then
					range = vim.range.lsp(bufnr, result.range, client.offset_encoding)
				end
				if range then
					vim.hl.range(
						bufnr,
						ns,
						"LspReferenceTarget",
						{ range.start_row, range.start_col },
						{ range.end_row, range.end_col },
						{ priority = vim.hl.priorities.user }
					)
				end

				local prompt_opts = { prompt = "New Name: ", scope = "cursor" }
				if result.placeholder then
					prompt_opts.default = result.placeholder
				elseif result.start then
					prompt_opts.default = get_text_at_range(result, client.offset_encoding)
				else
					prompt_opts.default = cword
				end
				vim.ui.input(prompt_opts, function(input)
					if input and #input ~= 0 then
						request_rename(input)
					end
					api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
				end)
			end, bufnr)
		else
			if new_name then
				request_rename(new_name)
				return
			end
			vim.ui.input({ prompt = "New Name: ", default = cword, scope = "cursor" }, function(input)
				if not input or #input == 0 then
					return
				end
				request_rename(input)
			end)
		end
	end

	try_use_client(next(clients))
end

local installed = false

return {
	on_attach = function()
		if installed then
			return
		end
		installed = true
		---@diagnostic disable-next-line: duplicate-set-field
		lsp.buf.rename = rename
	end,
}
