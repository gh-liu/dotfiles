local api, lsp = vim.api, vim.lsp

local function run_command(client, bufnr, command)
	if client.commands[command.command] or lsp.commands[command.command] then
		return client:exec_cmd(command, { bufnr = bufnr })
	end
	local provider = client.server_capabilities.executeCommandProvider
	if type(provider) ~= "table" or not vim.list_contains(provider.commands or {}, command.command) then
		return
	end
	local res, err = client:request_sync("workspace/executeCommand", {
		command = command.command,
		arguments = command.arguments,
	}, 1000, bufnr)
	if not res or res.err then
		local msg = res and res.err.message or err or "unknown error"
		vim.notify(("%s: %s failed: %s"):format(client.name, command.command, msg), vim.log.levels.WARN)
	end
end

local function apply_code_actions(client, bufnr, only, title_pattern)
	if not client or client:is_stopped() or not api.nvim_buf_is_valid(bufnr) then
		return
	end
	local last = math.max(0, api.nvim_buf_line_count(bufnr) - 1)
	local last_text = api.nvim_buf_get_lines(bufnr, last, last + 1, false)[1] or ""
	local res = client:request_sync("textDocument/codeAction", {
		textDocument = lsp.util.make_text_document_params(bufnr),
		range = {
			start = { line = 0, character = 0 },
			["end"] = { line = last, character = vim.str_utfindex(last_text, client.offset_encoding) },
		},
		context = {
			only = only,
			diagnostics = lsp.diagnostic.from(
				vim.diagnostic.get(bufnr, { namespace = lsp.diagnostic.get_namespace(client.id) })
			),
		},
	}, 1000, bufnr)
	for _, action in ipairs(res and res.result or {}) do
		if title_pattern and not (action.title or ""):match(title_pattern) then
			goto continue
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
			action = (resolved and resolved.result) or action
		end
		if action.edit then
			lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
		end
		if action.command then
			run_command(client, bufnr, action.command)
		end
		::continue::
	end
end

local servers = {
	ruff = { { "source.organizeImports", "source.organizeImports.ruff" } },
	-- `ty` provides "Add import" as quick fixes.
	ty = { { "quickfix" }, "^import" },
	gopls = { { "source.organizeImports" } },
}

return {
	on_attach = function(client, bufnr)
		local spec = servers[client.name]
		if not spec then
			return
		end
		local name = ("liu/lsp_organizeimports_%d_%d"):format(client.id, bufnr)
		local group = api.nvim_create_augroup(name, { clear = true })
		api.nvim_create_autocmd("BufWritePre", {
			group = group,
			buf = bufnr,
			callback = function()
				apply_code_actions(client, bufnr, spec[1], spec[2])
			end,
		})
		api.nvim_create_autocmd("LspDetach", {
			group = group,
			buf = bufnr,
			callback = function(ev)
				if ev.data and ev.data.client_id == client.id then
					pcall(api.nvim_del_augroup_by_name, name)
				end
			end,
		})
	end,
}
