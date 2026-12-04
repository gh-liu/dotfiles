-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/lsp-busy.lua
local api = vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/nvim/lua/liu/lsp/tools", "p")
vim.env.XDG_CONFIG_HOME = tmp
vim.opt.runtimepath:prepend(root)

local ok, err = xpcall(function()
	require("liu.lsp")
	local buf = api.nvim_get_current_buf()
	local function request(client_id, request_id, state)
		api.nvim_exec_autocmds("LspRequest", {
			buf = buf,
			data = { client_id = client_id, request_id = request_id, request = { type = state, bufnr = buf } },
		})
	end

	request(1, 1, "pending")
	request(1, 2, "pending")
	request(1, 1, "cancel")
	request(1, 1, "complete")
	assert(vim.bo[buf].busy == 1, "late reply to a canceled request cleared a pending request")
	request(1, 2, "complete")
	assert(vim.bo[buf].busy == 0, "last request did not clear busy")

	request(1, 3, "pending")
	request(2, 3, "pending")
	api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = 1 } })
	assert(vim.bo[buf].busy == 1, "detaching one client cleared the other client's request")
	request(2, 3, "complete")
	assert(vim.bo[buf].busy == 0, "detached client's request left the buffer busy")
end, debug.traceback)
vim.fn.delete(tmp, "rf")
assert(ok, err)
print("LSP request busy-state tests passed")
