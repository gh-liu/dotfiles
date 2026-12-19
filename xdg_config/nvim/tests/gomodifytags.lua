-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/gomodifytags.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:prepend(root)
vim.opt.runtimepath:append(root .. "/after")
assert(fn.executable("gomodifytags") == 1 and fn.executable("gofmt") == 1)
vim.cmd("filetype plugin on")
assert(fn.exists(":Gomodifytags") == 0, "Gomodifytags must be absent before entering a Go buffer")

local path = fn.tempname() .. ".go"
local ok, err = xpcall(function()
	fn.writefile({
		"package sample",
		"",
		"type Embedded struct{}",
		"type BrokenTag struct{}",
		"",
		"type First struct {",
		[[    Embedded `validate:"value=\"quoted\"" gorm:"not null"`]],
		[[    BrokenTag `json:"unterminated`]],
		"    Value int",
		"}",
		"",
		"func check() {",
		"    return",
		"}",
		"",
		"type Second struct {",
		"    Other int",
		"}",
	}, path)
	vim.cmd.edit(path)
	assert(vim.bo.filetype == "go", "Opening a Go file must load the Go ftplugin")
	local buf = api.nvim_get_current_buf()
	local command = assert(api.nvim_buf_get_commands(buf, {}).Gomodifytags)
	assert(command.bang and command.range, "The buffer-local command must accept bang and range")
	vim.cmd("Gomodifytags -all -skip-unexported=false -add-tags=json")
	assert(
		vim.wait(3000, function()
			return vim.bo.modified
		end),
		"gomodifytags did not update the buffer"
	)
	local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
	assert(text:match([[Embedded%s+`validate:"value=\"quoted\"" gorm:"not null" json:"embedded"`]]), text)
	assert(text:find([[BrokenTag `json:"unterminated`]], 1, true), text)
	assert(not text:find([[json:"return"]], 1, true), text)
	assert(text:find([[json:"other"]], 1, true), text)
	local formatted = vim.system({ "gofmt" }, { stdin = text }):wait()
	assert(formatted.code == 0, formatted.stderr)

	-- Completion prefix filtering.
	local tr = fn.getcompletion("Gomodifytags -transform=c", "cmdline")
	assert(vim.deep_equal(tr, { "-transform=camelcase" }), "transform completion unfiltered: " .. vim.inspect(tr))
	local fl = fn.getcompletion("Gomodifytags -clear", "cmdline")
	assert(vim.deep_equal(fl, { "-clear-tags", "-clear-options" }), "flag completion unfiltered: " .. vim.inspect(fl))

	vim.cmd.new()
	assert(fn.exists(":Gomodifytags") == 0, "The Go command must not leak into another buffer")
	vim.cmd.close()
	vim.bo.filetype = "text"
	assert(fn.exists(":Gomodifytags") == 0, "Leaving Go must remove the command")
	vim.bo.filetype = "go"
	assert(api.nvim_buf_get_commands(buf, {}).Gomodifytags, "Returning to Go must restore the command")
end, debug.traceback)
fn.delete(path)
assert(ok, err)
print("Go struct tag quoting and scope tests passed")
