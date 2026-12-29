-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#gopls

-- Interactive command resolution (gopls interactive refactoring protocol) {{{
local function notify_err(err)
	if err then
		vim.schedule(function()
			vim.notify(err.message or vim.inspect(err), vim.log.levels.ERROR)
		end)
	end
end

local function execute_command(client, bufnr, command)
	client:request(vim.lsp.protocol.Methods.workspace_executeCommand, command, notify_err, bufnr)
end

local function prompt_field(field, answer, callback)
	local default = answer ~= nil and answer or field.default
	local prompt = (field.description or field.id)
		.. (field.error and field.error ~= "" and (" (" .. field.error .. ")") or "")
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
			if kind ~= "number" or input == "" then
				return callback(kind == "number" and nil or input, false)
			end
			local num = tonumber(input)
			if not num then
				vim.notify("gopls interactive resolve: invalid number " .. vim.inspect(input), vim.log.levels.WARN)
				return callback(nil, true)
			end
			callback(num, false)
		end)
	else
		vim.notify("gopls interactive resolve: unsupported input type " .. vim.inspect(kind), vim.log.levels.WARN)
		callback(nil, true)
	end
end

local function prompt_fields(fields, existing_answers, callback)
	local answers_by_id, ordered_ids = {}, {}
	local function set_answer(id, value)
		if answers_by_id[id] == nil then
			ordered_ids[#ordered_ids + 1] = id
		end
		answers_by_id[id] = value
	end
	for _, ans in ipairs(existing_answers or {}) do
		set_answer(ans.id, ans.value)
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
				set_answer(field.id, value)
			end
			index = index + 1
			next_field()
		end)
	end
	next_field()
end

local function resolve_command(client, bufnr, command)
	if client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end
	client:request("command/resolve", command, function(err, resolved)
		if err then
			return notify_err(err)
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
			if answers and not client:is_stopped() and vim.api.nvim_buf_is_valid(bufnr) then
				resolved.formFields, resolved.formAnswers = nil, answers
				resolve_command(client, bufnr, resolved)
			end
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
-- }}}

-- Interactive Go interface implementation picker (`grI`) {{{
local function is_struct_cursor()
	local n = vim.treesitter.get_node()
	local p = n and n:parent()
	local gp = p and p:parent()
	return n
		and p
		and gp
		and n:type() == "type_identifier"
		and p:type() == "type_spec"
		and gp:type() == "type_declaration"
end

local function pick_interface(client, bufnr)
	if not is_struct_cursor() then
		return vim.print("No type identifier found under cursor")
	end
	local picker = _G._my_picker
	if not picker or type(picker.open) ~= "function" then
		return vim.notify("Go impl picker requires _G._my_picker", vim.log.levels.ERROR)
	end
	local params = vim.lsp.util.make_range_params(0, client.offset_encoding)
	local function preview_interface(buf, item, ctx)
		if type(item) ~= "string" then
			return
		end
		local request_id
		local cancelled = false
		local ok, id = client:request("workspace/symbol", { query = item }, function(err, symbols)
			request_id = nil
			if cancelled or err or type(symbols) ~= "table" then
				if err then
					ctx.preview_message("workspace/symbol: " .. tostring(err))
				end
				return
			end
			if #symbols == 0 then
				ctx.preview_message("No source location for " .. item)
				return
			end
			for _, symbol in ipairs(symbols) do
				local location = symbol.location or symbol
				local uri = location and location.uri
				local range = location and location.range
				if uri and range then
					local start = range.start
					local finish = range["end"] or range.end_
					local path = vim.uri_to_fname(uri)
					local ok_read, lines = pcall(
						vim.fn.readfile,
						path,
						"",
						math.max(start.line, finish and finish.line or start.line) + 1
					)
					if not ok_read or type(lines) ~= "table" then
						lines = {}
					end
					local start_line = lines[start.line + 1] or ""
					local finish_line = finish and (lines[finish.line + 1] or "") or nil
					local use_utf16 = client.offset_encoding == "utf-16"
					local start_col = use_utf16 and vim.str_byteindex(start_line, start.character, true)
						or start.character
					local finish_col = finish and (use_utf16 and vim.str_byteindex(finish_line, finish.character, true)
						or finish.character) or nil
					ctx.preview_location({
						path = path,
						lnum = start.line + 1,
						col = start_col + 1,
						pos_end = finish and { finish.line + 1, finish_col } or nil,
					})
					return
				end
			end
		end, bufnr)
		if ok then
			request_id = id
		end
		return function()
			cancelled = true
			if request_id and not client:is_stopped() then
				client:cancel_request(request_id)
			end
		end
	end
	picker.open({
		history = "go_impl",
		source = {
			name = "Go Impl",
			format_item = tostring,
			preview = preview_interface,
			search = function(filter, done)
				if client:is_stopped() or not vim.api.nvim_buf_is_valid(bufnr) then
					done({})
					return nil
				end
				local cancelled = false
				local req_id = nil
				local ok, id = client:request("interactive/listEnum", {
					source = "workspaceSymbol",
					query = filter.query,
					config = { Kinds = { vim.lsp.protocol.SymbolKind.Interface } },
				}, function(err, result)
					req_id = nil
					if cancelled then
						return
					end
					if err then
						notify_err(err)
						return done({})
					end
					local items = vim.tbl_map(function(entry)
						return entry.value
					end, result or {})
					done(items)
				end, bufnr)
				if not ok then
					done({})
					return nil
				end
				req_id = id
				return function()
					cancelled = true
					if req_id and not client:is_stopped() then
						client:cancel_request(req_id)
					end
					req_id = nil
				end
			end,
		},
		on_confirm = function(item)
			if item then
				interactive_command({
					command = "gopls.implement_interface",
					arguments = { { Location = { uri = params.textDocument.uri, range = params.range } } },
					formAnswers = { { id = "interface", value = item } },
				}, { client_id = client.id, bufnr = bufnr })
			end
		end,
	})
end
-- }}}

---@type vim.lsp.Config
return {
	---@type lspconfig.settings.gopls
	settings = {
		gopls = {
			buildFlags = { "-tags", "debug" },
			gofumpt = true,
			codelenses = { test = false },
			semanticTokens = true,
			usePlaceholders = true,
			analyses = { nilness = true, shadow = true, unusedparams = true, unusedwrites = true },
			staticcheck = true,
			hints = {
				assignVariableTypes = true,
				compositeLiteralFields = true,
				compositeLiteralTypes = false,
				constantValues = true,
				functionTypeParameters = true,
				parameterNames = true,
				rangeVariableTypes = true,
			},
			analysisProgressReporting = false,
		},
	},
	capabilities = {
		experimental = { interactiveResolve = { inputTypes = { "string", "enum", "bool", "number" } } },
	},
	commands = {
		["gopls.implement_interface"] = interactive_command,
		["gopls.modify_tags"] = interactive_command,
	},
	on_attach = function(client, bufnr)
		vim.keymap.set("n", "grI", function()
			pick_interface(client, bufnr)
		end, { buf = bufnr, desc = "Go impl" })
	end,
}

-- vim: set foldmethod=marker:
