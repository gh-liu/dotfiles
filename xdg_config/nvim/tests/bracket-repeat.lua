-- From the repository root: nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/bracket-repeat.lua
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "--clean", "-i", "NONE", "-n" }, {
	rpc = true,
})
local function lua(code, ...)
	return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end

local ok, err = pcall(function()
	lua([[
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a_b_c_b_d_b" })
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		dofile("xdg_config/nvim/after/plugin/bracket_repeat.lua")
		calls = {}
		for _, suffix in ipairs({ "d", "D", "foo", "<Tab>", "<C-Q>", "<Space>" }) do
			for _, direction in ipairs({ "[", "]" }) do
				local lhs = direction .. suffix
				vim.keymap.set("n", lhs, function()
					table.insert(calls, vim.v.count1 .. lhs)
					if suffix == "<Space>" then
						vim.api.nvim_set_current_line(lhs)
					end
				end)
			end
		end
		vim.cmd([=[
			nnoremap <silent> [x :<C-U>lua table.insert(calls, vim.v.count1 .. "[x")<CR>
			nnoremap <silent> ]x :<C-U>lua table.insert(calls, vim.v.count1 .. "]x")<CR>
		]=])
		vim.api.nvim_create_autocmd("CmdAtom", { callback = function() done = true end })
	]])
	local function input(keys, expected)
		lua("done = false")
		vim.rpcrequest(child, "nvim_input", keys)
		local done = vim.wait(1000, function()
			return lua("return done")
		end)
		assert(done, "No CmdAtom for " .. keys)
		local calls = lua("local result = calls; calls = {}; return result")
		assert(vim.deep_equal(calls, expected), keys .. ": " .. vim.inspect(calls))
	end

	-- Builtin f/; /, works before any bracket mapping.
	input("fb", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 2, "fb must move to first b")
	input(";", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 6, "; must repeat f forward")
	input(",", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 2, ", must repeat f backward")

	-- Bracket mapping takes over ; (]) and , ([).
	input("]D", { "1]D" })
	input("j", {})
	input("3,", { "3[D" })
	input(";", { "1]D" })
	input("[x", { "1[x" })
	input(";", { "1]x" })
	input("2,", { "2[x" })

	-- f/F/t/T hands ; / , back to char search.
	input("fb", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 6, "fb after bracket must move to next b")
	input(";", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 10, "; after fb must repeat f, not bracket")
	input(",", {})
	assert(lua("return vim.api.nvim_win_get_cursor(0)[2]") == 6, ", after fb must repeat f backward")

	for _, suffix in ipairs({ "foo", "<Tab>", "<C-Q>", "<Space>" }) do
		input("[" .. suffix, { "1[" .. suffix })
		input(";", { "1]" .. suffix })
	end
	lua([[vim.keymap.del("n", "[<Space>")]])
	input(",", {})
	assert(lua("return vim.api.nvim_get_current_line()") == "]<Space>")
end)
vim.fn.jobstop(child)
assert(ok, err)
