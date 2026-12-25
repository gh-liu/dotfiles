-- From the repository root: nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/func-jump.lua
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-i", "NONE", "-n" }, {
	rpc = true,
})
local function lua(code, ...)
	return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end
local function input(keys)
	lua("done = false")
	vim.rpcrequest(child, "nvim_input", keys)
	local ok = vim.wait(1500, function()
		return lua("return done")
	end)
	assert(ok, "No CmdAtom for " .. keys)
end
local function cursor()
	return lua("return vim.api.nvim_win_get_cursor(0)")
end

local ok, err = pcall(function()
	lua([[
		vim.api.nvim_create_autocmd("CmdAtom", { callback = function() done = true end })
	]])

	-- 1. Go: lands on function & method names, supports count, [M/]M, jumplist (<C-o>), and ;/, repeat.
	lua([[
		vim.cmd("enew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, {
			"package main",
			"",
			"func Foo(a int) {",
			"\treturn",
			"}",
			"",
			"func (s *Srv) Bar() {",
			"\treturn",
			"}",
			"",
			"var anon = func() {",
			"\treturn",
			"}",
		})
		vim.bo.filetype = "go"
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	input("]m")
	assert(vim.deep_equal(cursor(), { 3, 5 }), "Go ]m must land on Foo: " .. vim.inspect(cursor()))
	input(";")
	assert(vim.deep_equal(cursor(), { 7, 14 }), "; must repeat ]m to Bar: " .. vim.inspect(cursor()))
	input(";")
	assert(vim.deep_equal(cursor(), { 11, 11 }), "; must fall back to func start for anon: " .. vim.inspect(cursor()))
	input(",")
	assert(vim.deep_equal(cursor(), { 7, 14 }), ", must repeat [m back to Bar: " .. vim.inspect(cursor()))
	input("\15") -- <C-o>
	assert(vim.deep_equal(cursor(), { 11, 11 }), "<C-o> must restore previous jump pos: " .. vim.inspect(cursor()))

	-- From col 0 of a function header, ]m goes to the next function, not the same function's name.
	lua("vim.api.nvim_win_set_cursor(0, { 3, 0 })")
	input("]m")
	assert(vim.deep_equal(cursor(), { 7, 14 }), "Go ]m from col 0 of Foo must jump to Bar: " .. vim.inspect(cursor()))

	-- From inside Foo body, [m snaps to Foo name, second [m stays at Foo (no earlier func).
	lua("vim.api.nvim_win_set_cursor(0, { 4, 1 })")
	input("[m")
	assert(vim.deep_equal(cursor(), { 3, 5 }), "Go [m inside Foo must land on Foo: " .. vim.inspect(cursor()))

	-- [M / ]M jump to function ends.
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("]M")
	assert(vim.deep_equal(cursor(), { 5, 0 }), "Go ]M must land on Foo closing brace: " .. vim.inspect(cursor()))
	input("]M")
	assert(vim.deep_equal(cursor(), { 9, 0 }), "Go second ]M must land on Bar closing brace: " .. vim.inspect(cursor()))

	-- Visual / Operator mode uses full function start (col 0), not function name.
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("d]m")
	local first_line = lua("return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]")
	assert(first_line == "func Foo(a int) {", "d]m must preserve full `func Foo` header, got: " .. first_line)

	-- 2. Python: overrides runtime ftplugin [m/]m, unwraps @decorator without duplicate stop, opens closed fold (zv).
	lua([[
		vim.cmd("enew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, {
			"def top():",
			"    pass",
			"",
			"class C:",
			"    @dec",
			"    def method(self):",
			"        x = 1",
			"        return x",
		})
		vim.bo.filetype = "python"
		vim.wo.foldmethod = "indent"
		vim.wo.foldenable = true
		vim.wo.foldlevel = 0
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	assert(lua("return vim.fn.maparg(']m', 'n', false, true).buffer") == 0, "python buffer-local ]m must be cleared")
	input("]m")
	assert(vim.deep_equal(cursor(), { 6, 8 }), "Python ]m must land on method name (skipping @dec dup): " .. vim.inspect(cursor()))
	assert(lua("return vim.fn.foldclosed(6)") == -1, "Python ]m must open closed fold with zv")

	-- 3. Lua: M.bar / M:baz land on bar / baz.
	lua([[
		vim.cmd("enew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, {
			"local function foo() end",
			"function M.bar() end",
			"function M:baz() end",
		})
		vim.bo.filetype = "lua"
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	input("]m")
	assert(vim.deep_equal(cursor(), { 2, 11 }), "Lua ]m must land on bar in M.bar: " .. vim.inspect(cursor()))
	input("]m")
	assert(vim.deep_equal(cursor(), { 3, 11 }), "Lua ]m must land on baz in M:baz: " .. vim.inspect(cursor()))

	-- 4. TypeScript: export async function + const arrow function.
	lua([[
		vim.cmd("enew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, {
			"function first() {}",
			"export async function second() {}",
			"const third = () => {}",
		})
		vim.bo.filetype = "typescript"
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	input("]m")
	assert(vim.deep_equal(cursor(), { 2, 22 }), "TS ]m must land on second (no export dup): " .. vim.inspect(cursor()))
	input("]m")
	assert(vim.deep_equal(cursor(), { 3, 6 }), "TS ]m must land on third for const arrow fn: " .. vim.inspect(cursor()))
end)

vim.fn.jobstop(child)
assert(ok, err)
print("All func-jump tests passed")
