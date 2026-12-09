-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/lsp-feedback.lua
local api = vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:prepend(root)
local buf = api.nvim_get_current_buf()
local other = api.nvim_create_buf(false, false)
api.nvim_buf_set_lines(buf, 0, -1, false, { "first second third" })

local client = {
	id = 1,
	name = "feedback-test",
	offset_encoding = "utf-16",
	attached_buffers = { [buf] = true, [other] = true },
	handlers = {},
	_provider_foreach = function(_, method, callback)
		if method == "textDocument/diagnostic" then
			callback({ identifier = "feedback-test" })
		end
	end,
	supports_method = function()
		return true
	end,
}
local requests = {}
local old_get_clients = vim.lsp.get_clients
local old_get_client = vim.lsp.get_client_by_id
local old_request = vim.lsp.buf_request
vim.lsp.get_clients = function(filter)
	return filter and (filter.bufnr == buf or filter.bufnr == other) and { client } or {}
end
vim.lsp.get_client_by_id = function(id)
	return id == client.id and client or nil
end
vim.lsp.buf_request = function(bufnr, method, params, handler)
	bufnr = bufnr == 0 and api.nvim_get_current_buf() or bufnr
	requests[#requests + 1] = { buf = bufnr, method = method, params = params(client, bufnr), reply = handler }
end

local function motion(col)
	api.nvim_win_set_cursor(0, { 1, col })
	api.nvim_exec_autocmds("CmdAtom", { buf = buf, data = { type = "motion" } })
end

local function wait_for_request(method)
	assert(
		vim.wait(1500, function()
			return #requests > 0
		end),
		"No request for " .. method
	)
	local request = table.remove(requests, 1)
	assert(request.buf == buf and request.method == method)
	return request
end

local function count_marks(namespace)
	return #api.nvim_buf_get_extmarks(buf, api.nvim_get_namespaces()[namespace], 0, -1, {})
end

local ok, err = xpcall(function()
	local highlights = require("liu.lsp.tools.documentHighlight")
	highlights.on_attach(client, buf)
	motion(0)
	api.nvim_set_current_buf(other)
	assert(not vim.wait(350, function()
		return #requests > 0
	end), "Document highlight escaped its original buffer")

	api.nvim_set_current_buf(buf)
	motion(0)
	local highlight = wait_for_request("textDocument/documentHighlight")
	assert(highlight.params.position.character == 0)
	local references = {
		{ range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 5 } } },
		{ range = { start = { line = 0, character = 13 }, ["end"] = { line = 0, character = 18 } } },
	}
	local context = { bufnr = buf, client_id = client.id }
	highlight.reply(nil, references, context)
	assert(count_marks("nvim.lsp.references") == 2)
	-- A second producer can publish into Neovim's shared references namespace.
	vim.lsp.util.buf_highlight_references(buf, references, client.offset_encoding)
	api.nvim_feedkeys("[w", "mx", false)
	assert(api.nvim_win_get_cursor(0)[2] == 13, "[w did not wrap to the previous distinct reference")
	api.nvim_feedkeys("]w", "mx", false)
	assert(api.nvim_win_get_cursor(0)[2] == 0, "]w did not wrap to the next distinct reference")
	api.nvim_feedkeys("2]w", "mx", false)
	assert(api.nvim_win_get_cursor(0)[2] == 0, "2]w counted duplicate references as separate stops")
	motion(6)
	highlight.reply(nil, references, context)
	assert(count_marks("nvim.lsp.references") == 0, "Late document highlight repainted an old cursor position")
	api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = client.id } })
	api.nvim_win_set_cursor(0, { 1, 0 })

	local lightbulb = require("liu.lsp.tools.lightbulb")
	lightbulb.on_attach(client, buf)
	local push = vim.lsp.diagnostic.get_namespace(client.id)
	local pull = vim.lsp.diagnostic.get_namespace(client.id, true, "feedback-test")
	local unrelated = api.nvim_create_namespace("unrelated diagnostics")
	vim.diagnostic.set(push, buf, { { lnum = 0, col = 0, end_col = 5, message = "push" } })
	vim.diagnostic.set(pull, buf, { { lnum = 0, col = 0, end_col = 5, message = "pull" } })
	vim.diagnostic.set(unrelated, buf, { { lnum = 0, col = 0, end_col = 5, message = "unrelated" } })
	api.nvim_exec_autocmds("CursorHold", { buf = buf })
	local action = wait_for_request("textDocument/codeAction")
	assert(action.params.range.start.character == 0)
	local messages = vim.tbl_map(function(diag)
		return diag.message
	end, action.params.context.diagnostics)
	assert(vim.deep_equal(messages, { "push", "pull" }), vim.inspect(messages))
	motion(6)
	action.reply(nil, { { title = "Action for previous word" } })
	assert(count_marks("liu/lsp_lightbulb") == 0, "Late action painted a lightbulb at a different column")
	local current = wait_for_request("textDocument/codeAction")
	assert(current.params.range.start.character == 6)
	current.reply(nil, { { title = "Action for current word" } })
	assert(count_marks("liu/lsp_lightbulb") == 1)
	api.nvim_exec_autocmds("InsertEnter", { buf = buf })
	current.reply(nil, { { title = "Action returned after entering Insert mode" } })
	assert(count_marks("liu/lsp_lightbulb") == 0, "Late action brought back the lightbulb in Insert mode")
end, debug.traceback)
vim.lsp.get_clients = old_get_clients
vim.lsp.get_client_by_id = old_get_client
vim.lsp.buf_request = old_request
assert(ok, err)
print("LSP feedback request and late response tests passed")
