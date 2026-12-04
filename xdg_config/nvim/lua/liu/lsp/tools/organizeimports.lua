local M = {}

local function run_command(client, bufnr, command)
	if client.commands[command.command] or vim.lsp.commands[command.command] then
		client:exec_cmd(command, { bufnr = bufnr })
		return
	end

	local provider = client.server_capabilities.executeCommandProvider
	if type(provider) ~= "table" or not vim.list_contains(provider.commands or {}, command.command) then
		return
	end

	local response, err = client:request_sync("workspace/executeCommand", {
		command = command.command,
		arguments = command.arguments,
	}, 1000, bufnr)
	if not response or response.err then
		local message = response and response.err.message or err
		vim.notify(
			("%s: %s failed: %s"):format(client.name, command.command, message or "unknown error"),
			vim.log.levels.WARN
		)
	end
end

---@param client vim.lsp.Client
---@param bufnr integer
---@param only string[]
---@param opts? { title_pattern?: string }
local apply_code_actions = function(client, bufnr, only, opts)
	if not client or client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end

	local last_line = math.max(0, vim.api.nvim_buf_line_count(bufnr) - 1)
	local last_text = vim.api.nvim_buf_get_lines(bufnr, last_line, last_line + 1, false)[1] or ""
	local params = {
		textDocument = vim.lsp.util.make_text_document_params(bufnr),
		range = {
			start = { line = 0, character = 0 },
			["end"] = { line = last_line, character = vim.str_utfindex(last_text, client.offset_encoding) },
		},
		context = {
			only = only,
			diagnostics = vim.lsp.diagnostic.from(
				vim.diagnostic.get(bufnr, { namespace = vim.lsp.diagnostic.get_namespace(client.id) })
			),
		},
	}

	local response = client:request_sync("textDocument/codeAction", params, 1000, bufnr)
	local actions = response and response.result
	if not actions then
		return
	end

	for _, action in ipairs(actions) do
		if opts and opts.title_pattern then
			local title = action.title or ""
			if not title:match(opts.title_pattern) then
				goto continue
			end
		end

		if type(action.command) == "string" then
			run_command(client, bufnr, action)
			goto continue
		end
		if action.disabled then
			goto continue
		end
		if not action.edit and client:supports_method("codeAction/resolve", bufnr) then
			local resolved = client:request_sync("codeAction/resolve", action, 1000, bufnr)
			if resolved and resolved.result then
				action = resolved.result
			end
		end

		if action.edit then
			vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
		end
		if action.command then
			run_command(client, bufnr, action.command)
		end

		::continue::
	end
end

local servers = {
	ruff = function(client, bufnr)
		apply_code_actions(client, bufnr, { "source.organizeImports", "source.organizeImports.ruff" })
	end,
	ty = function(client, bufnr)
		-- `ty` provides "Add import" as quick fixes.
		apply_code_actions(client, bufnr, { "quickfix" }, { title_pattern = "^import" })
	end,
	gopls = function(client, bufnr)
		apply_code_actions(client, bufnr, { "source.organizeImports" })
	end,
}

local function group_name(client_id, bufnr)
	return string.format("liu/lsp_organizeimports_%d_%d", client_id, bufnr)
end

---@param client vim.lsp.Client
---@param bufnr integer
M.on_attach = function(client, bufnr)
	local organizeimports = servers[client.name]
	if not organizeimports then
		return
	end

	local group = vim.api.nvim_create_augroup(group_name(client.id, bufnr), { clear = true })
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = group,
		desc = string.format("%s organizeimports [%d]", client.name, bufnr),
		buf = bufnr,
		callback = function()
			organizeimports(client, bufnr)
		end,
	})
	vim.api.nvim_create_autocmd("LspDetach", {
		group = group,
		buf = bufnr,
		callback = function(ev)
			if ev.data and ev.data.client_id == client.id then
				pcall(vim.api.nvim_del_augroup_by_name, group_name(client.id, bufnr))
			end
		end,
	})
end

return M
