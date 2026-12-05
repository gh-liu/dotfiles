-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/gopls-interactive.lua
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:prepend(root)
local cfg = vim.lsp.config.gopls
assert(vim.tbl_get(cfg, "capabilities", "experimental", "interactiveResolve") ~= nil)
local run = cfg.commands["gopls.modify_tags"]
local bufnr = vim.api.nvim_get_current_buf()
local resolve_count, executed = 0, nil
local client = {
	server_capabilities = { experimental = { interactiveResolveProvider = { kinds = { "command" } } } },
	is_stopped = function()
		return false
	end,
	request = function(_, method, params, callback, buf)
		assert(buf == bufnr)
		if method == "workspace/executeCommand" then
			executed = params
			return
		end
		assert(method == "command/resolve")
		resolve_count = resolve_count + 1
		local result = { command = params.command, arguments = params.arguments }
		if resolve_count == 1 then
			result.formFields = { { id = "toggle", type = { kind = "bool" }, required = true } }
		elseif resolve_count == 2 then
			assert(params.formAnswers[1].value == false)
			result.formFields = { { id = "tag", type = { kind = "string" }, required = true } }
		else
			assert(#params.formAnswers == 2)
		end
		callback(nil, result)
	end,
}
local get_client = vim.lsp.get_client_by_id
vim.lsp.get_client_by_id = function()
	return client
end
vim.ui.select = function(_, _, callback)
	callback(false)
end
vim.ui.input = function(_, callback)
	callback("json")
end
local command = { command = "gopls.modify_tags", arguments = { { toggle = "original" } } }
local ok, err = xpcall(function()
	run(command, { bufnr = bufnr, client_id = 1 })
	assert(resolve_count == 3)
	assert(vim.deep_equal(executed.arguments, command.arguments))
	assert(executed.arguments[1].toggle == "original")
	assert(vim.deep_equal(executed.formAnswers, { { id = "toggle", value = false }, { id = "tag", value = "json" } }))
	client.server_capabilities = {}
	executed = nil
	run(command, { bufnr = bufnr, client_id = 1 })
	assert(resolve_count == 3 and vim.deep_equal(executed, command))
end, debug.traceback)
vim.lsp.get_client_by_id = get_client
assert(ok, err)
print("gopls interactive resolution and legacy execution tests passed")
