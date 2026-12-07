-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/lib-readonly.lua
local fn, api = vim.fn, vim.api
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local tmp = fn.tempname()
local function edit(relative)
	local path = tmp .. "/" .. relative
	fn.mkdir(vim.fs.dirname(path), "p")
	fn.writefile({ "example" }, path)
	vim.cmd.edit(path)
	return api.nvim_get_current_buf()
end

local function assert_readonly(buf, expected)
	local opts = vim.bo[buf]
	assert(opts.readonly == expected and opts.modifiable ~= expected, api.nvim_buf_get_name(buf))
end

local executable, system = fn.executable, vim.system
local ok, err = xpcall(function()
	local complete
	fn.executable = function(cmd)
		return cmd == "go" and 1 or executable(cmd)
	end
	vim.system = function(cmd, _, callback)
		assert(vim.deep_equal(cmd, { "go", "env", "GOROOT" }))
		complete = callback
	end
	vim.cmd.source(root .. "/after/plugin/lib_readonly.lua")

	local trigger = edit("go/src/first.go")
	vim.cmd.setfiletype("go")
	assert(complete, "Go FileType did not request GOROOT")
	local already_loaded = edit("go/src/second.go")
	local wrong_extension = edit("go/src/notes.txt")
	assert_readonly(trigger, false)
	assert_readonly(already_loaded, false)

	complete({ code = 0, stdout = fn.resolve(tmp) .. "/go\n" })
	local done = false
	vim.schedule(function()
		done = true
	end)
	assert(vim.wait(1000, function()
		return done
	end))
	assert_readonly(trigger, true)
	assert_readonly(already_loaded, true)
	assert_readonly(wrong_extension, false)

	vim.bo[already_loaded].readonly = false
	vim.bo[already_loaded].modifiable = true
	assert_readonly(edit("go/src/late.go"), true)
	assert_readonly(already_loaded, false) -- BufRead must not rescan other buffers.

	local lib = edit("project/.venv/lib/module.py")
	edit("project/main.py")
	vim.cmd.setfiletype("python")
	assert_readonly(lib, true)
	assert_readonly(already_loaded, false) -- This new rule must not reapply the Go rule.
	vim.bo[lib].readonly = false
	vim.bo[lib].modifiable = true
	edit("project/other.py")
	vim.cmd.setfiletype("python")
	assert_readonly(lib, false) -- Registering the same rule must not rescan either.
end, debug.traceback)
fn.executable, vim.system = executable, system
fn.delete(tmp, "rf")
assert(ok, err)
print("Readonly rule registration tests passed")
