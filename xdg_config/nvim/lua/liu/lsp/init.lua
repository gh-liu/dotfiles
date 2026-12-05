local api = vim.api
local lsp = vim.lsp
local lsp_methods = lsp.protocol.Methods ---@type vim.lsp.protocol.Methods
local doc_color_configured = false

-- Commands {{{
api.nvim_create_user_command("LspClientCapabilities", function(opts)
	local client = lsp.get_clients({ name = opts.fargs[1] })[1]
	if client then
		vim.print(client.capabilities)
	end
end, {
	nargs = 1,
	complete = function()
		return vim.tbl_map(function(c)
			return c.name
		end, lsp.get_clients({ bufnr = 0 }))
	end,
})

api.nvim_create_user_command("LspSetLogLevel", function(opts)
	local level = opts.fargs[1]
	lsp.log.set_level(level)
	vim.notify("Set: " .. level, vim.log.levels.INFO)
end, {
	desc = "Set Lsp Log Level",
	nargs = 1,
	complete = function()
		return vim.tbl_keys(vim.log.levels)
	end,
})
-- }}}

-- Navigation & handlers {{{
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

local old_references = lsp.buf.references
---@diagnostic disable-next-line: duplicate-set-field
lsp.buf.references = function(ctx, opts)
	old_references(ctx, vim.tbl_deep_extend("force", { on_list = on_list }, opts or {}))
end

local old_implementation = lsp.buf.implementation
---@diagnostic disable-next-line: duplicate-set-field
lsp.buf.implementation = function(opts)
	return old_implementation(vim.tbl_deep_extend("force", { on_list = on_list }, opts or {}))
end

local old_rename = lsp.handlers[lsp_methods.textDocument_rename]
lsp.handlers[lsp_methods.textDocument_rename] = function(err, result, ctx, config)
	old_rename(err, result, ctx, config)
	if err or not result then
		return
	end
	local list = result.documentChanges or result.changes
	if not list then
		return
	end
	local instances, files = 0, 0
	local with_edits = result.documentChanges ~= nil
	for _, change in pairs(list) do
		if type(change) == "table" then
			if with_edits and type(change.edits) == "table" then
				instances = instances + #change.edits
				files = files + 1
			elseif with_edits and change.kind then
				files = files + 1
			elseif not with_edits then
				instances = instances + #change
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

-- Skip starting LSP inside fugitive virtual buffers.
local old_lsp_start = lsp.start
---@diagnostic disable-next-line: duplicate-set-field
lsp.start = function(...)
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
-- }}}

-- Lazy-loaded LSP tools
require("liu.lsp.tools.workspace").setup()
local tool_attaches
local function get_tool_attaches()
	if not tool_attaches then
		tool_attaches = {}
		for _, mod in ipairs({
			"liu.lsp.tools.documentHighlight",
			"liu.lsp.tools.lightbulb",
			"liu.lsp.tools.organizeimports",
		}) do
			local ok, m = pcall(require, mod)
			if ok and m and m.on_attach then
				tool_attaches[#tool_attaches + 1] = m.on_attach
			end
		end
	end
	return tool_attaches
end

-- Attach, progress & busy state {{{
local lsp_group = api.nvim_create_augroup("liu/lsp", { clear = true })

api.nvim_create_autocmd("LspAttach", {
	group = lsp_group,
	callback = function(args)
		local client = lsp.get_client_by_id(args.data.client_id)
		if not client then
			return
		end
		local bufnr = args.buf
		local buf_filter = { bufnr = bufnr }
		local client_filter = { client_id = client.id }

		-- Built-in LSP features
		if client:supports_method(lsp_methods.textDocument_codeLens) then
			lsp.codelens.enable(true, buf_filter)
		end
		if client:supports_method(lsp_methods.textDocument_inlayHint) then
			lsp.inlay_hint.enable(true, buf_filter)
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
			lsp.document_color.enable(true, buf_filter, not doc_color_configured and { style = "virtual" } or nil)
			doc_color_configured = true
		end
		if lsp.on_type_formatting and client:supports_method(lsp_methods.textDocument_onTypeFormatting) then
			lsp.on_type_formatting.enable(true, client_filter)
		end
		if lsp.linked_editing_range and client:supports_method(lsp_methods.textDocument_linkedEditingRange) then
			lsp.linked_editing_range.enable(true, client_filter)
		end
		if lsp.inline_completion and client:supports_method(lsp_methods.textDocument_inlineCompletion) then
			if not lsp.inline_completion.is_enabled(client_filter) then
				lsp.inline_completion.enable(true, client_filter)
			end
			vim.keymap.set("i", "<C-X><C-C>", lsp.inline_completion.select, { buf = bufnr })
		end

		-- Keymaps (using Neovim built-in grn/grr/gri/grt/grx/K defaults for the rest)
		local function nmap(lhs, func, desc)
			vim.keymap.set("n", lhs, func, { buffer = bufnr, desc = "LSP: " .. desc })
		end
		nmap("gD", function()
			lsp.buf.declaration({ on_list = on_list })
		end, "[G]oto [D]eclaration")
		nmap("gd", function()
			lsp.buf.definition({ on_list = on_list })
		end, "[G]oto [D]efinition")
		nmap("grf", lsp.buf.format, "Format buffer")
		nmap("yoI", function()
			lsp.inlay_hint.enable(not lsp.inlay_hint.is_enabled(buf_filter), buf_filter)
		end, "Toggle inlay hints")

		for _, on_attach in ipairs(get_tool_attaches()) do
			on_attach(client, bufnr)
		end
	end,
})

api.nvim_create_autocmd("LspProgress", {
	group = lsp_group,
	callback = function(ev)
		local params = ev.data and ev.data.params
		local value = params and params.value
		if type(value) ~= "table" then
			return
		end
		if value.kind == "begin" then
			api.nvim_ui_send("\027]9;4;1;0\027\\")
		elseif value.kind == "end" then
			api.nvim_ui_send("\027]9;4;0\027\\")
		elseif value.kind == "report" then
			api.nvim_ui_send(("\027]9;4;1;%d\027\\"):format(value.percentage or 0))
		end
		api.nvim_echo({ { value.message or "done" } }, false, {
			id = ("lsp.%s.%s"):format(tostring(ev.data.client_id), tostring(params.token)),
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

api.nvim_create_autocmd("LspRequest", {
	group = lsp_group,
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

api.nvim_create_autocmd("LspDetach", {
	group = lsp_group,
	callback = function(args)
		local clients = pending_requests[args.buf]
		if clients then
			clients[args.data.client_id] = nil
			update_busy(args.buf, clients)
		end
	end,
})

api.nvim_create_autocmd("BufWipeout", {
	group = lsp_group,
	callback = function(args)
		pending_requests[args.buf] = nil
	end,
})
-- }}}

-- Enable LSP servers {{{
lsp.enable({
	"gopls",
	"ruff",
	"ty",
	"rust_analyzer",
	"zls",
	"tsc", -- TypeScript >= 7
	"emmylua_ls",
	"vimdoc_ls",
	"jsonls",
	"yamlls",
	"taplo",
	"buf_ls",
	"vimls",
	"bashls",
	"docker_language_server",
	"terraformls",
	"sourcekit",
})
-- }}}

api.nvim_exec_autocmds("User", { pattern = "LiuLspLoaded", modeline = false })

-- vim: foldmethod=marker
