-- https://raw.githubusercontent.com/golang/tools/refs/heads/master/gopls/doc/design/integrating-interactive-refactoring.md
local function prompt_field(field, answer, callback)
	local default = answer ~= nil and answer or field.default
	local prompt = field.description or field.id
	if field.error and field.error ~= "" then
		prompt = prompt .. " (" .. field.error .. ")"
	end

	local kind = vim.tbl_get(field, "type", "kind")
	if kind == "enum" or kind == "bool" then
		local items = kind == "bool" and { true, false } or (field.type.entries or {})
		local opts = { prompt = prompt }
		if kind == "enum" then
			opts.format_item = function(item)
				return item.description or item.value
			end
		end
		vim.ui.select(items, opts, function(choice)
			if choice == nil then
				return callback(nil, true)
			end
			callback(kind == "enum" and choice.value or choice, false)
		end)
	elseif kind == "number" or kind == "string" then
		vim.ui.input({
			prompt = prompt .. ": ",
			scope = "cursor",
			default = default ~= nil and tostring(default) or nil,
		}, function(input)
			if input == nil then
				return callback(nil, true)
			end
			if kind == "number" then
				if input == "" then
					return callback(nil, false)
				end
				local num = tonumber(input)
				if num == nil then
					vim.notify("gopls interactive resolve: invalid number " .. vim.inspect(input), vim.log.levels.WARN)
					return callback(nil, true)
				end
				return callback(num, false)
			end
			callback(input, false)
		end)
	else
		vim.notify("gopls interactive resolve: unsupported input type " .. vim.inspect(kind), vim.log.levels.WARN)
		callback(nil, true)
	end
end

local function prompt_fields(fields, existing_answers, callback)
	local answers_by_id, ordered_ids = {}, {}
	for _, ans in ipairs(existing_answers or {}) do
		if answers_by_id[ans.id] == nil then
			ordered_ids[#ordered_ids + 1] = ans.id
		end
		answers_by_id[ans.id] = ans.value
	end

	local index = 1
	local function next_field()
		local field = fields[index]
		if not field then
			local merged = {}
			for _, id in ipairs(ordered_ids) do
				if answers_by_id[id] ~= nil then
					merged[#merged + 1] = { id = id, value = answers_by_id[id] }
				end
			end
			return callback(merged)
		end
		prompt_field(field, answers_by_id[field.id], function(value, cancelled)
			if cancelled or (value == nil and field.required) then
				return callback(nil)
			end
			if value ~= nil then
				if answers_by_id[field.id] == nil then
					ordered_ids[#ordered_ids + 1] = field.id
				end
				answers_by_id[field.id] = value
			end
			index = index + 1
			next_field()
		end)
	end
	next_field()
end

local function execute_command(client, bufnr, command)
	client:request(vim.lsp.protocol.Methods.workspace_executeCommand, command, function(err)
		if err then
			vim.notify(err.message or vim.inspect(err), vim.log.levels.ERROR)
		end
	end, bufnr)
end

local function resolve_command(client, bufnr, command)
	if client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end
	client:request("command/resolve", command, function(err, resolved)
		if err then
			vim.notify(err.message or vim.inspect(err), vim.log.levels.ERROR)
			return
		end
		if not resolved or client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
			return
		end
		resolved.formAnswers = resolved.formAnswers or command.formAnswers
		local fields = resolved.formFields or {}
		if #fields == 0 then
			return execute_command(client, bufnr, resolved)
		end
		prompt_fields(fields, resolved.formAnswers, function(answers)
			if not answers or client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
				return
			end
			resolved.formFields = nil
			resolved.formAnswers = answers
			resolve_command(client, bufnr, resolved)
		end)
	end, bufnr)
end

local function interactive_command(command, ctx)
	local client = ctx and vim.lsp.get_client_by_id(ctx.client_id)
	if not client or client:is_stopped() or not ctx.bufnr or not vim.api.nvim_buf_is_valid(ctx.bufnr) then
		return
	end
	local kinds = vim.tbl_get(client.server_capabilities, "experimental", "interactiveResolveProvider", "kinds") or {}
	if vim.list_contains(kinds, "command") then
		resolve_command(client, ctx.bufnr, command)
	else
		execute_command(client, ctx.bufnr, { command = command.command, arguments = command.arguments })
	end
end

local function register_gopls()
	vim.lsp.config("gopls", {
		capabilities = {
			experimental = {
				interactiveResolve = { inputTypes = { "string", "enum", "bool", "number" } },
			},
		},
		commands = {
			["gopls.implement_interface"] = interactive_command,
			["gopls.modify_tags"] = interactive_command,
		},
	})
end

-- Avoid pulling in vim.lsp during startup when init.lua's deferred LSP boot is active.
local has_lsp_boot = pcall(vim.api.nvim_get_autocmds, { group = "liu/lsp_boot" })
if has_lsp_boot and not package.loaded["vim.lsp"] then
	vim.api.nvim_create_autocmd("User", {
		group = vim.api.nvim_create_augroup("liu/ex_gopls", { clear = true }),
		pattern = "LiuLspLoaded",
		once = true,
		callback = register_gopls,
	})
else
	register_gopls()
end
