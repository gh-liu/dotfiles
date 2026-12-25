-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/lsp-jump.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = fn.tempname()
fn.mkdir(tmp .. "/nvim/lua/liu/lsp/tools", "p")
vim.env.XDG_CONFIG_HOME = tmp
vim.opt.runtimepath:prepend(root)

local get_clients = vim.lsp.get_clients
local ok, err = xpcall(function()
	local captured = {}
	vim.lsp.buf.implementation = function(options)
		captured.implementation = options
	end
	vim.lsp.buf.references = function(_, options)
		captured.references = options
	end
	vim.lsp.buf.type_definition = function(options)
		captured.type_definition = options
	end
	require("liu.lsp")
	vim.lsp.get_clients = function()
		return { { offset_encoding = "utf-8" }, { offset_encoding = "utf-16" } }
	end

	local source = tmp .. "/source.txt"
	local target = tmp .. "/target.txt"
	fn.writefile({ "source", "" }, source)
	fn.writefile({ "😀abtarget", "second" }, target)
	vim.cmd.edit(source)

	-- Seed an existing quickfix review list to verify side-lookups do not clobber it.
	fn.setqflist({}, " ", {
		title = "Review",
		items = { { filename = source, lnum = 1, text = "review item" } },
	})
	local review_qf = fn.getqflist({ id = 0, idx = 0, title = 0 })
	local src_win = api.nvim_get_current_win()

	-- 1. Single-result jump preserves multibyte byte column, tag stack, and leaves quickfix/loclist untouched.
	vim.lsp.buf.implementation()
	local locations = {
		{
			uri = vim.uri_from_fname(target),
			range = { start = { line = 0, character = 4 }, ["end"] = { line = 0, character = 10 } },
		},
	}
	local items = vim.lsp.util.locations_to_items(locations, "utf-16")
	assert(items[1].col == 7)
	local function jump()
		captured.implementation.on_list({
			items = items,
			context = { bufnr = api.nvim_get_current_buf(), method = "textDocument/implementation" },
		})
		assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 6 }), "LSP jump must use the normalized byte column")
		assert(vim.deep_equal(fn.getqflist({ id = 0, idx = 0, title = 0 }), review_qf), "Single jump must not clobber quickfix")
		assert(#fn.getloclist(src_win) == 0, "Single jump must not populate loclist")
	end

	jump()
	vim.cmd.pop()
	assert(fn.expand("%:p") == source, "tag stack must return to the source")
	api.nvim_win_set_cursor(0, { 2, 0 })
	jump()
	vim.cmd("execute \"normal! \\<C-o>\"")
	assert(fn.expand("%:p") == source, "jumplist must return to the source")

	-- 1b. Single-result jump into a closed fold opens the fold (zv).
	local folded = tmp .. "/folded.txt"
	fn.writefile({ "top", "  inner1", "  inner2", "  inner3" }, folded)
	vim.cmd.edit(folded)
	vim.bo.shiftwidth = 2
	vim.wo.foldmethod = "indent"
	vim.wo.foldenable = true
	vim.wo.foldlevel = 0
	assert(fn.foldclosed(3) ~= -1, "line 3 must start folded")
	vim.lsp.buf.implementation()
	captured.implementation.on_list({
		items = { { filename = folded, lnum = 3, col = 3 } },
		context = { bufnr = api.nvim_get_current_buf(), method = "textDocument/implementation" },
	})
	assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 2 }), "jump must land on target line inside fold")
	assert(fn.foldclosed(3) == -1, "single-result LSP jump must open closed folds with zv")
	vim.cmd.edit(source)

	-- 2. Multi-result without count goes to loclist (preserving quickfix) for references and type_definition.
	local multi = vim.lsp.util.locations_to_items({
		{ uri = vim.uri_from_fname(target), range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 1 } } },
		{ uri = vim.uri_from_fname(target), range = { start = { line = 1, character = 0 }, ["end"] = { line = 1, character = 1 } } },
	}, "utf-16")

	vim.lsp.buf.references()
	captured.references.on_list({ title = "References", items = multi })
	assert(vim.bo.buftype == "quickfix" and (fn.getwininfo(api.nvim_get_current_win())[1] or {}).loclist == 1, "Default references must open loclist")
	assert(#fn.getloclist(src_win) == 2, "Default references must populate loclist")
	assert(vim.deep_equal(fn.getqflist({ id = 0, idx = 0, title = 0 }), review_qf), "Default references must not clobber quickfix")
	vim.cmd.lclose()

	vim.lsp.buf.type_definition()
	captured.type_definition.on_list({ title = "Type Definitions", items = multi })
	assert(vim.bo.buftype == "quickfix" and (fn.getwininfo(api.nvim_get_current_win())[1] or {}).loclist == 1, "Default type_definition must open loclist")
	assert(vim.deep_equal(fn.getqflist({ id = 0, idx = 0, title = 0 }), review_qf), "Default type_definition must not clobber quickfix")
	vim.cmd.lclose()

	-- 3. Multi-result with count (1grr) routes to quickfix; single-result with count still jumps directly without writing qf.
	api.nvim_win_set_cursor(0, { 1, 0 })
	captured.references = nil
	vim.cmd("normal 1grr")
	assert(captured.references, "1grr must invoke wrapped vim.lsp.buf.references")
	captured.references.on_list({ title = "Single Ref", items = items })
	assert(vim.deep_equal(fn.getqflist({ id = 0, idx = 0, title = 0 }), review_qf), "Single result with count must still jump without clobbering quickfix")
	vim.cmd.pop()

	captured.references = nil
	vim.cmd("normal 1grr")
	assert(captured.references, "1grr must invoke wrapped vim.lsp.buf.references")
	captured.references.on_list({ title = "Count Refs", items = multi })
	assert(vim.bo.buftype == "quickfix" and (fn.getwininfo(api.nvim_get_current_win())[1] or {}).loclist == 0, "1grr with multiple results must open quickfix")
	assert(fn.getqflist({ title = 0 }).title == "Count Refs", "1grr must populate quickfix")
	vim.cmd.cclose()
end, debug.traceback)
vim.lsp.get_clients = get_clients
fn.delete(tmp, "rf")
assert(ok, err)
print("LSP single-result jump tests passed")
