local api = vim.api
local lsp = vim.lsp
local lsp_methods = vim.lsp.protocol.Methods ---@type vim.lsp.protocol.Methods
local doc_color_configured = false

-- commands {{{
vim.api.nvim_create_user_command("LspClientCapabilities", function(opts)
	local client = vim.lsp.get_clients({ name = opts.fargs[1] })[1]
	if not client then
		return
	end
	vim.print(client.capabilities)
end, {
	nargs = 1,
	complete = function()
		return vim.iter(vim.lsp.get_clients({ bufnr = 0 }))
			:map(function(client)
				return client.name
			end)
			:totable()
	end,
})

vim.api.nvim_create_user_command("LspSetLogLevel", function(opts)
	local level = unpack(opts.fargs)
	vim.lsp.log.set_level(level)
	vim.notify("Set: " .. level, vim.log.levels.INFO)
end, {
	desc = "Set Lsp Log Level",
	nargs = 1,
	complete = function()
		return vim.iter(vim.log.levels)
			:map(function(k, v)
				return k
			end)
			:totable()
	end,
})
--}}}

-- feats {{{1
api.nvim_create_autocmd("LspAttach", {
	group = api.nvim_create_augroup("liu/lsp_feat", { clear = true }),
	callback = function(args)
		local client = lsp.get_client_by_id(args.data.client_id)
		if not client then
			return
		end

		local bufnr = args.buf

		if client:supports_method(lsp_methods.textDocument_codeLens) then
			local filter = { bufnr = bufnr }
			lsp.codelens.enable(true, filter)
		end

		if client:supports_method(lsp_methods.textDocument_inlayHint) then
			local filter = { bufnr = bufnr }
			lsp.inlay_hint.enable(true, filter)
		end

		if client:supports_method(lsp_methods.textDocument_foldingRange) then
			for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
				if not vim.wo[win].diff and vim.wo[win][0].foldmethod == "manual" then
					vim.wo[win][0].foldexpr = "v:lua.vim.lsp.foldexpr()"
					vim.wo[win][0].foldmethod = "expr"
					vim.wo[win][0].foldtext = "v:lua.vim.lsp.foldtext()"
				end
			end
		end

		if lsp.document_color and client:supports_method(lsp_methods.textDocument_documentColor) then
			if not doc_color_configured then
				lsp.document_color.enable(true, { bufnr = bufnr }, { style = "virtual" })
				doc_color_configured = true
			else
				lsp.document_color.enable(true, { bufnr = bufnr })
			end
		end

		if lsp.on_type_formatting and client:supports_method(lsp_methods.textDocument_onTypeFormatting) then
			lsp.on_type_formatting.enable(true, { client_id = client.id })
		end

		if lsp.linked_editing_range and client:supports_method(lsp_methods.textDocument_linkedEditingRange) then
			lsp.linked_editing_range.enable(true, { client_id = client.id })
		end

		if lsp.inline_completion and client:supports_method(lsp_methods.textDocument_inlineCompletion) then
			local filter = { client_id = client.id }
			if not lsp.inline_completion.is_enabled(filter) then
				lsp.inline_completion.enable(true, filter)
			end
			vim.keymap.set("i", "<C-X><C-C>", function()
				vim.lsp.inline_completion.select()
			end, { buf = bufnr })
		end
	end,
})
--}}}

-- on list {{{1
local function on_list(items)
	vim.fn.setqflist({}, " ", items)
	if #items.items == 1 then
		local win = api.nvim_get_current_win()
		local from = { api.nvim_get_current_buf(), vim.fn.line("."), vim.fn.col("."), 0 }
		local ok, tagname = pcall(vim.fn.expand, "<cword>")
		vim.cmd.cfirst()
		if ok and tagname ~= "" then
			vim.fn.settagstack(win, { items = { { tagname = tagname, from = from } } }, "t")
		end
	elseif #items.items > 1 then
		vim.cmd("botright copen")
	end
end
-- }}}

-- keymaps {{{1
api.nvim_create_autocmd("LspAttach", {
	group = api.nvim_create_augroup("liu/lsp_keymaps", { clear = true }),
	callback = function(args)
		local client = lsp.get_client_by_id(args.data.client_id)
		if not client then
			return
		end

		local bufnr = args.buf

		-- vim.bo[bufnr].omnifunc = "v:lua.lsp.omnifunc"
		-- vim.bo[bufnr].tagfunc = "v:lua.lsp.tagfunc"
		-- vim.bo[bufnr].formatexpr = "v:lua.lsp.formatexpr(#{timeout_ms:250})"

		local nmap = function(lhs, func, desc)
			if desc then
				desc = "LSP: " .. desc
			end
			vim.keymap.set("n", lhs, func, { buffer = bufnr, desc = desc })
		end

		nmap("gD", function()
			lsp.buf.declaration({ on_list = on_list })
		end, "[G]oto [D]eclaration")
		nmap("gd", function()
			lsp.buf.definition({ on_list = on_list })
		end, "[G]oto [D]efinition")

		-- NOTE: default mapping for references: grt
		-- nmap("gy", function()
		-- 	lsp.buf.type_definition({ on_list = on_list })
		-- end, "[G]oto T[y]pe Definition")

		-- NOTE: default mapping for references: gri
		-- nmap("gi", function()
		-- 	lsp.buf.implementation({ on_list = on_list })
		-- end, "[G]oto [I]mplementation")

		-- NOTE: default mapping for references: grr
		-- nmap("gr", function()
		-- 	lsp.buf.references(nil, { on_list = on_list })
		-- end, "[G]oto [R]eferences")

		-- nmap("K", lsp.buf.hover, "Hover Documentation")
		nmap("grf", lsp.buf.format, "Formats Documentation")

		-- NOTE: default mapping for rename: grn
		-- if client:supports_method(ms.textDocument_rename) then
		-- 	nmap("crn", lsp.buf.rename, "[R]e[n]ame")
		-- end

		-- NOTE: default mapping for rename: grx
		-- nmap("grl", lsp.codelens.run, "Code [L]en")

		-- vim.keymap.set("i", "<C-]>", lsp.buf.signature_help, { buffer = bufnr, desc = "Signature Documentation" })

		vim.keymap.set("n", "yoI", function()
			local filter = { bufnr = bufnr }
			local is_enabled = vim.lsp.inlay_hint.is_enabled(filter)
			vim.lsp.inlay_hint.enable(not is_enabled, filter)
		end, { buf = bufnr, desc = "LSP: Toggle inlay hints" })
	end,
})
-- }}}

-- handlers {{{1
local function with(f, config)
	return function(c)
		return f(vim.tbl_deep_extend("force", config, c or {}))
	end
end

local old_references = vim.lsp.buf.references
---@diagnostic disable-next-line: duplicate-set-field
vim.lsp.buf.references = function(ctx, opts)
	old_references(ctx, vim.tbl_deep_extend("force", { on_list = on_list }, opts or {}))
end

vim.lsp.buf.implementation = with(vim.lsp.buf.implementation, { on_list = on_list })

local handlers = lsp.handlers

-- rename with notify
local old_rename = handlers[lsp_methods.textDocument_rename]
handlers[lsp_methods.textDocument_rename] = function(...)
	local function rename_notify(err, result, _, _)
		if err or not result then
			return
		end

		local changed_instances = 0
		local changed_files = 0

		local list = result.documentChanges or result.changes
		if not list then
			return
		end
		local with_edits = result.documentChanges ~= nil
		for _, change in pairs(list) do
			if with_edits then
				if type(change) == "table" and type(change.edits) == "table" then
					changed_instances = changed_instances + #change.edits
					changed_files = changed_files + 1
				elseif type(change) == "table" and change.kind then
					changed_files = changed_files + 1
				end
			elseif type(change) == "table" then
				changed_instances = changed_instances + #change
				changed_files = changed_files + 1
			end
		end

		local message = string.format(
			"[LSP] Renamed %s instance%s in %s file%s.",
			changed_instances,
			changed_instances == 1 and "" or "s",
			changed_files,
			changed_files == 1 and "" or "s"
		)
		vim.notify(message, vim.log.levels.INFO)
	end

	old_rename(...)
	rename_notify(...)
end
-- }}}

-- tools setup/on_attach {{{1
local on_attachs = {}
local tool_dir = "liu/lsp/tools/"
local require_prefix = tool_dir:gsub("/", ".")
for _, file in ipairs(vim.fn.readdir(vim.fn.stdpath("config") .. "/lua/" .. tool_dir, [[v:val =~ '\.lua$']])) do
	local m = require(require_prefix .. file:gsub("%.lua$", ""))
	if m then
		if m.setup then
			m.setup()
		end
		if m.on_attach then
			table.insert(on_attachs, m.on_attach)
		end
	end
end

api.nvim_create_autocmd("LspAttach", {
	group = api.nvim_create_augroup("liu/lsp_tools", { clear = true }),
	callback = function(args)
		local client = lsp.get_client_by_id(args.data.client_id)
		if not client then
			return
		end

		for _, on_attach in ipairs(on_attachs) do
			on_attach(client, args.buf)
		end
	end,
})
-- }}}

vim.lsp.start = (function()
	local old_lsp_start = vim.lsp.start
	return function(...)
		local opt = select(2, ...)
		local bufnr = (opt and opt.bufnr) or api.nvim_get_current_buf()
		if
			not api.nvim_buf_is_valid(bufnr)
			or vim.b[bufnr].fugitive_type
			or vim.startswith(api.nvim_buf_get_name(bufnr), "fugitive://")
		then
			return
		end
		return old_lsp_start(...)
	end
end)()

local lsp_events_group = api.nvim_create_augroup("liu/lsp_events", { clear = true })

vim.api.nvim_create_autocmd("LspProgress", {
	group = lsp_events_group,
	callback = function(ev)
		local value = ev.data and ev.data.params and ev.data.params.value
		if type(value) ~= "table" then
			return
		end
		if value.kind == "begin" then
			vim.api.nvim_ui_send("\027]9;4;1;0\027\\")
		elseif value.kind == "end" then
			vim.api.nvim_ui_send("\027]9;4;0\027\\")
		elseif value.kind == "report" then
			vim.api.nvim_ui_send(string.format("\027]9;4;1;%d\027\\", value.percentage or 0))
		end
	end,
})

vim.api.nvim_create_autocmd("LspProgress", {
	group = lsp_events_group,
	callback = function(ev)
		local params = ev.data and ev.data.params
		local value = params and params.value
		if type(value) ~= "table" then
			return
		end
		local progress_id = "lsp." .. tostring(ev.data.client_id) .. "." .. tostring(params.token)
		vim.api.nvim_echo({ { value.message or "done" } }, false, {
			id = progress_id,
			source = "vim.lsp",
			kind = "progress",
			title = value.title,
			status = value.kind ~= "end" and "running" or "success",
			percent = value.percentage,
		})
	end,
})

local pending_requests = {}
local function update_busy(bufnr, clients)
	local busy = next(clients) ~= nil
	pending_requests[bufnr] = busy and clients or nil
	vim.bo[bufnr].busy = busy and 1 or 0
end

vim.api.nvim_create_autocmd("LspRequest", {
	group = lsp_events_group,
	callback = function(args)
		local data = args.data
		local request = data and data.request
		if not request or not api.nvim_buf_is_valid(request.bufnr) then
			return
		end
		local bufnr = request.bufnr
		local clients = pending_requests[bufnr] or {}
		local requests = clients[data.client_id] or {}
		if request.type == "pending" then
			requests[data.request_id] = true
		elseif request.type == "cancel" or request.type == "complete" then
			requests[data.request_id] = nil
		end
		clients[data.client_id] = next(requests) and requests or nil
		update_busy(bufnr, clients)
	end,
})
vim.api.nvim_create_autocmd("LspDetach", {
	group = lsp_events_group,
	callback = function(args)
		local clients = pending_requests[args.buf]
		if clients then
			clients[args.data.client_id] = nil
			update_busy(args.buf, clients)
		end
	end,
})
vim.api.nvim_create_autocmd("BufWipeout", {
	group = lsp_events_group,
	callback = function(args)
		pending_requests[args.buf] = nil
	end,
})

-- LSP server enable {{{1
vim.lsp.enable({ "gopls" })

vim.lsp.enable({ "ruff", "ty" })

vim.lsp.enable({ "rust_analyzer" })

vim.lsp.enable("zls")

-- vim.lsp.enable({ "ts_ls" })
vim.lsp.enable({ "tsc" }) -- for TypeScript >= 7
-- vim.lsp.enable({ "oxlint", "oxfmt" })

vim.lsp.enable({ "emmylua_ls" })

-- vim.lsp.enable("clangd")

vim.lsp.enable("vimdoc_ls")

vim.lsp.enable({ "jsonls", "yamlls", "taplo" })
vim.lsp.enable("buf_ls")

vim.lsp.enable("vimls")
vim.lsp.enable("bashls")
vim.lsp.enable("docker_language_server")

vim.lsp.enable("terraformls")

vim.lsp.enable("sourcekit")

-- vim.lsp.enable("nushell")

-- vim.lsp.enable({ "copilot" })

-- vim.lsp.enable("obsidian_ls")
-- }}}

-- vim: foldmethod=marker
