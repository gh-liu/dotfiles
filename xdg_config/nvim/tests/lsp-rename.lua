-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/lsp-rename.lua
local api = vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/nvim/lua/liu/lsp/tools", "p")
vim.env.XDG_CONFIG_HOME = tmp
vim.opt.runtimepath:prepend(root)

local handler_before = vim.lsp.handlers["textDocument/rename"]
local highlight_before = vim.lsp.handlers["textDocument/documentHighlight"]
local core_rename = vim.lsp.buf.rename

local ok, err = xpcall(function()
	require("liu.lsp")
	assert(vim.lsp.buf.rename == core_rename, "rename module loaded before LspAttach")
	assert(vim.lsp.handlers["textDocument/rename"] == handler_before, "rename handler was replaced")
	assert(
		vim.lsp.handlers["textDocument/documentHighlight"] == highlight_before,
		"document highlight handler was replaced"
	)

	local buf = api.nvim_get_current_buf()
	local old_get_client = vim.lsp.get_client_by_id
	vim.lsp.get_client_by_id = function(id)
		if id ~= 1 then
			return old_get_client(id)
		end
		return {
			id = 1,
			name = "stub",
			handlers = {},
			supports_method = function()
				return false
			end,
		}
	end
	api.nvim_exec_autocmds("LspAttach", { buf = buf, data = { client_id = 1 } })
	vim.lsp.get_client_by_id = old_get_client
	assert(vim.lsp.buf.rename ~= core_rename, "LspAttach did not install rename")
	api.nvim_buf_set_lines(buf, 0, -1, false, { "oldName" })
	local notes = {}
	local applied = {}
	local old_notify = vim.notify
	local old_apply = vim.lsp.util.apply_workspace_edit
	vim.notify = function(msg, level)
		notes[#notes + 1] = { msg = msg, level = level }
	end
	vim.lsp.util.apply_workspace_edit = function(edit, encoding)
		applied[#applied + 1] = { edit = edit, encoding = encoding }
	end

	local function client(spec)
		local requests = {}
		local obj = {
			id = spec.id,
			name = spec.name,
			offset_encoding = "utf-8",
			handlers = spec.handlers or {},
			supports_method = function(_, method)
				return spec.methods[method] == true
			end,
			request = function(_, method, params, handler, bufnr)
				requests[#requests + 1] = {
					method = method,
					params = params,
					handler = handler,
					bufnr = bufnr,
				}
				return true, #requests
			end,
		}
		return obj, requests
	end

	local rename_client, requests = client({
		id = 1,
		name = "rename-test",
		methods = {
			["textDocument/rename"] = true,
			["textDocument/prepareRename"] = true,
		},
	})
	vim.lsp.get_clients = function()
		return { rename_client }
	end

	vim.lsp.buf.rename("NewName")
	assert(requests[1].method == "textDocument/prepareRename", vim.inspect(requests))
	assert(requests[1].bufnr == buf)
	requests[1].handler(nil, {
		range = {
			start = { line = 0, character = 0 },
			["end"] = { line = 0, character = 7 },
		},
		placeholder = "oldName",
	})
	assert(requests[2].method == "textDocument/rename")
	assert(requests[2].params.newName == "NewName")
	local edit = {
		documentChanges = {
			{ edits = { {}, {} } },
			{ kind = "rename" },
		},
	}
	requests[2].handler(nil, edit, { client_id = rename_client.id, bufnr = buf })
	assert(#applied == 1 and applied[1].edit == edit and applied[1].encoding == "utf-8")
	assert(notes[#notes].msg == "[LSP] Renamed 2 instances in 2 files.", vim.inspect(notes))

	notes, applied = {}, {}
	requests[1].handler({ message = "nope" }, nil)
	assert(#applied == 0)
	assert(notes[#notes].msg == "Error on prepareRename: nope", vim.inspect(notes))

	local plain, plain_requests = client({
		id = 2,
		name = "plain",
		methods = { ["textDocument/rename"] = true },
	})
	vim.lsp.get_clients = function()
		return { plain }
	end
	vim.lsp.buf.rename("Direct")
	assert(#plain_requests == 1 and plain_requests[1].method == "textDocument/rename")
	plain_requests[1].handler(nil, nil, { client_id = plain.id, bufnr = buf })
	assert(#applied == 0)
	assert(notes[#notes].msg == "Language server couldn't provide rename result", vim.inspect(notes))

	local custom_called = false
	local custom, custom_requests = client({
		id = 3,
		name = "custom",
		methods = { ["textDocument/rename"] = true },
		handlers = {
			["textDocument/rename"] = function()
				custom_called = true
			end,
		},
	})
	vim.lsp.get_clients = function()
		return { custom }
	end
	notes, applied = {}, {}
	vim.lsp.buf.rename("Custom")
	custom_requests[1].handler(nil, edit, { client_id = custom.id, bufnr = buf })
	assert(custom_called, "client rename handler was not called")
	assert(#applied == 0, "client rename handler was applied twice")
	assert(#notes == 0, "client rename handler also emitted the default summary")

	vim.lsp.get_clients = function()
		return {}
	end
	vim.lsp.buf.rename("Missing")
	assert(notes[#notes].msg == "[LSP] Rename, no matching language servers with rename capability.")

	vim.notify = old_notify
	vim.lsp.util.apply_workspace_edit = old_apply
end, debug.traceback)
vim.fn.delete(tmp, "rf")
assert(ok, err)
print("LSP rename tests passed")
