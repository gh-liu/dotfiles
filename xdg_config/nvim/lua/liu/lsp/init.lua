local api, lsp = vim.api, vim.lsp
local M = lsp.protocol.Methods ---@type vim.lsp.protocol.Methods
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
	lsp.log.set_level(opts.fargs[1])
	vim.notify("Set: " .. opts.fargs[1], vim.log.levels.INFO)
end, {
	desc = "Set Lsp Log Level",
	nargs = 1,
	complete = function()
		return vim.tbl_keys(vim.log.levels)
	end,
})
-- }}}

-- Navigation & handlers {{{
local function jump_to_item(item, target_win)
	local win = (target_win and api.nvim_win_is_valid(target_win)) and target_win or api.nvim_get_current_win()
	if win ~= api.nvim_get_current_win() then
		api.nvim_set_current_win(win)
	end
	local from = { api.nvim_get_current_buf(), vim.fn.line("."), vim.fn.col("."), 0 }
	local ok, tagname = pcall(vim.fn.expand, "<cword>")
	vim.cmd("normal! m'")
	local bufnr = item.bufnr
	if (not bufnr or bufnr <= 0 or not api.nvim_buf_is_valid(bufnr)) and item.filename and item.filename ~= "" then
		bufnr = vim.fn.bufadd(item.filename)
	end
	if not bufnr or bufnr <= 0 or not api.nvim_buf_is_valid(bufnr) then
		return
	end
	vim.bo[bufnr].buflisted = true
	if bufnr ~= api.nvim_get_current_buf() then
		api.nvim_win_set_buf(win, bufnr)
	end
	local line_count = api.nvim_buf_line_count(api.nvim_get_current_buf())
	local lnum = math.max(1, math.min(item.lnum or 1, line_count))
	local col = math.max(0, (item.col or 1) - 1)
	api.nvim_win_set_cursor(win, { lnum, col })
	vim.cmd("normal! zv")
	if ok and tagname ~= "" then
		vim.fn.settagstack(win, { items = { { tagname = tagname, from = from } } }, "t")
	end
end

local function make_on_list(use_qf, origin_win)
	return function(items)
		if not items or not items.items or #items.items == 0 then
			return
		end
		if #items.items == 1 then
			jump_to_item(items.items[1], origin_win)
			return
		end
		if use_qf then
			vim.fn.setqflist({}, " ", items)
			vim.cmd("botright copen")
		else
			local win = (origin_win and api.nvim_win_is_valid(origin_win)) and origin_win or api.nvim_get_current_win()
			vim.fn.setloclist(win, {}, " ", items)
			if win == api.nvim_get_current_win() then
				vim.cmd("botright lopen")
			elseif api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage() then
				api.nvim_win_call(win, function()
					vim.cmd("botright lopen")
				end)
			end
		end
	end
end

local function list_opts(opts, use_qf)
	opts = opts or {}
	if opts.on_list or opts.loclist ~= nil then
		return opts
	end
	local qf = use_qf
	if qf == nil then
		qf = vim.v.count > 0
	end
	return vim.tbl_extend("keep", opts, { on_list = make_on_list(qf, api.nvim_get_current_win()) })
end

local old_references, old_implementation, old_type_definition =
	lsp.buf.references, lsp.buf.implementation, lsp.buf.type_definition
---@diagnostic disable-next-line: duplicate-set-field
lsp.buf.references = function(ctx, opts)
	return old_references(ctx, list_opts(opts))
end
---@diagnostic disable-next-line: duplicate-set-field
lsp.buf.implementation = function(opts)
	return old_implementation(list_opts(opts))
end
---@diagnostic disable-next-line: duplicate-set-field
lsp.buf.type_definition = function(opts)
	return old_type_definition(list_opts(opts))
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
		for _, mod in ipairs({ "documentHighlight", "lightbulb", "rename" }) do
			local ok, m = pcall(require, "liu.lsp.tools." .. mod)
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
		local buf_filter, client_filter = { bufnr = bufnr }, { client_id = client.id }

		-- Built-in LSP features
		if client:supports_method(M.textDocument_codeLens, bufnr) then
			lsp.codelens.enable(true, buf_filter)
		end
		if client:supports_method(M.textDocument_inlayHint, bufnr) then
			lsp.inlay_hint.enable(true, buf_filter)
		end
		if client:supports_method(M.textDocument_foldingRange, bufnr) then
			for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
				if not vim.wo[win].diff and vim.wo[win][0].foldmethod == "manual" then
					vim.wo[win][0].foldexpr = "v:lua.vim.lsp.foldexpr()"
					vim.wo[win][0].foldmethod = "expr"
					vim.wo[win][0].foldtext = "v:lua.vim.lsp.foldtext()"
				end
			end
		end
		if lsp.document_color and client:supports_method(M.textDocument_documentColor, bufnr) then
			lsp.document_color.enable(true, buf_filter, not doc_color_configured and { style = "virtual" } or nil)
			doc_color_configured = true
		end
		if lsp.on_type_formatting and client:supports_method(M.textDocument_onTypeFormatting, bufnr) then
			lsp.on_type_formatting.enable(true, client_filter)
		end
		if lsp.linked_editing_range and client:supports_method(M.textDocument_linkedEditingRange, bufnr) then
			lsp.linked_editing_range.enable(true, client_filter)
		end
		if lsp.inline_completion and client:supports_method(M.textDocument_inlineCompletion, bufnr) then
			if not lsp.inline_completion.is_enabled(client_filter) then
				lsp.inline_completion.enable(true, client_filter)
			end
			vim.keymap.set("i", "<C-X><C-C>", lsp.inline_completion.select, { buf = bufnr })
		end

		if client:supports_method(M.textDocument_rangeFormatting, bufnr) or client:supports_method(M.textDocument_formatting, bufnr) then
			if vim.bo[bufnr].formatexpr == "" then
				vim.bo[bufnr].formatexpr = "v:lua.require'conform'.formatexpr()"
			end
		end
		-- Keymaps (using Neovim built-in grn/grr/gri/grt/grx/K defaults for the rest)
		local function nmap(lhs, fn, desc)
			vim.keymap.set("n", lhs, fn, { buf = bufnr, desc = "LSP: " .. desc })
		end
		nmap("gD", function()
			lsp.buf.declaration(list_opts())
		end, "[G]oto [D]eclaration (count: quickfix)")
		nmap("gd", function()
			lsp.buf.definition(list_opts())
		end, "[G]oto [D]efinition (count: quickfix)")
		nmap("grf", lsp.buf.format, "Format buffer")
		nmap("grs", function()
			if vim.v.count > 0 then
				lsp.buf.workspace_symbol(nil, list_opts(nil, true))
			else
				lsp.buf.document_symbol(list_opts(nil, false))
			end
		end, "Document symbols (count: workspace quickfix)")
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
		local osc = value.kind == "begin" and "1;0"
			or value.kind == "end" and "0"
			or value.kind == "report" and ("1;%d"):format(value.percentage or 0)
		if osc then
			api.nvim_ui_send("\027]9;4;" .. osc .. "\027\\")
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
		local req = data and data.request
		if not req or not api.nvim_buf_is_valid(req.bufnr) then
			return
		end
		local clients = pending_requests[req.bufnr] or {}
		local requests = clients[data.client_id] or {}
		if req.type == "pending" then
			requests[data.request_id] = true
		elseif req.type == "cancel" or req.type == "complete" then
			requests[data.request_id] = nil
		end
		clients[data.client_id] = next(requests) and requests or nil
		update_busy(req.bufnr, clients)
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
	"tombi",
	"buf_ls",
	"vimls",
	"bashls",
	"docker_language_server",
	"terraformls",
	"sourcekit",
})

-- vim: foldmethod=marker
