-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/dap-args.lua
vim.cmd.packadd("nvim-dap")
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local utils = dofile(root .. "/lua/liu/dap/utils.lua")
local abort = require("dap").ABORT

local function parse(input)
	local result
	vim.ui.input = function(_, callback)
		callback(input)
	end
	local run = coroutine.create(function(argv)
		result = argv
	end)
	local ok, err = coroutine.resume(utils.args_fn(), run)
	assert(ok, err)
	return result
end

local argv = parse([[--output "two words" --empty "" --name='test run' escaped\ space "say \"hello\"" '$HOME']])
assert(
	vim.deep_equal(
		argv,
		{ "--output", "two words", "--empty", "", "--name=test run", "escaped space", 'say "hello"', "$HOME" }
	),
	vim.inspect(argv)
)
assert(vim.deep_equal(parse(" \t "), {}))
assert(parse(nil) == abort)
vim.notify = function(message)
	assert(message:match("^Invalid debug arguments"))
end
assert(parse([["unterminated]]) == abort)
assert(parse([[trailing\]]) == abort)
print("DAP argument parsing tests passed")
