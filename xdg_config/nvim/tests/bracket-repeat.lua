-- From the repository root: nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/bracket-repeat.lua
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "--clean", "-i", "NONE", "-n" }, {
	rpc = true,
})
local function lua(code, ...)
	return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end

local ok, err = pcall(function()
	lua([[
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
		vim.fn.setreg("a", "A!\027")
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

	input("@]", {})
	input("]D", { "1]D" })
	input("j", {})
	input("3@[", { "3[D" })
	input("@]", { "1]D" })
	input("2@{", { "2[D" })
	input("@}", { "1]D" })
	for _, suffix in ipairs({ "foo", "<Tab>", "<C-Q>", "<Space>" }) do
		input("[" .. suffix, { "1[" .. suffix })
		input("@]", { "1]" .. suffix })
	end
	lua([[vim.keymap.del("n", "[<Space>")]])
	input("@[", {})
	input("@a", {})
	input("@@", {})
	assert(lua("return vim.api.nvim_get_current_line()") == "]<Space>!!")
end)
vim.fn.jobstop(child)
assert(ok, err)
