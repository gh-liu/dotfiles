-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/lsp-jump.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = fn.tempname()
fn.mkdir(tmp .. "/nvim/lua/liu/lsp/tools", "p")
vim.env.XDG_CONFIG_HOME = tmp
vim.opt.runtimepath:prepend(root)

local get_clients = vim.lsp.get_clients
local ok, err = xpcall(function()
	local opts
	vim.lsp.buf.implementation = function(options)
		opts = options
	end
	require("liu.lsp")
	vim.lsp.buf.implementation()
	vim.lsp.get_clients = function()
		return { { offset_encoding = "utf-8" }, { offset_encoding = "utf-16" } }
	end

	local source = tmp .. "/source.txt"
	local target = tmp .. "/target.txt"
	fn.writefile({ "source", "" }, source)
	fn.writefile({ "😀abtarget" }, target)
	vim.cmd.edit(source)
	local locations = {
		{
			uri = vim.uri_from_fname(target),
			range = { start = { line = 0, character = 4 }, ["end"] = { line = 0, character = 10 } },
		},
	}
	local items = vim.lsp.util.locations_to_items(locations, "utf-16")
	assert(items[1].col == 7)
	local function jump()
		opts.on_list({
			items = items,
			context = { bufnr = api.nvim_get_current_buf(), method = "textDocument/implementation" },
		})
		assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 6 }), "LSP jump must use the normalized byte column")
	end

	jump()
	vim.cmd.pop()
	assert(fn.expand("%:p") == source, "tag stack must return to the source")
	api.nvim_win_set_cursor(0, { 2, 0 })
	jump()
end, debug.traceback)
vim.lsp.get_clients = get_clients
fn.delete(tmp, "rf")
assert(ok, err)
print("LSP single-result jump tests passed")
