-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/gomodifytags.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
assert(fn.executable("gomodifytags") == 1 and fn.executable("gofmt") == 1)
assert(vim.treesitter.language.add("go"))
vim.cmd.source(root .. "/after/plugin/gomodifytags.lua")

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
	vim.bo.filetype = "go"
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

	local function expect_embedded_tag(cmd, tag)
		vim.cmd(cmd)
		assert(
			vim.wait(3000, function()
				local line = api.nvim_buf_get_lines(0, 6, 7, false)[1]
				return line:find(tag .. "`", 1, true) ~= nil
			end),
			"embedded field did not receive " .. tag
		)
	end
	expect_embedded_tag(
		"Gomodifytags! -struct First -add-tags=json -template=cfg_{field} -add-options=json=omitempty",
		[[json:"cfg_embedded,omitempty"]]
	)
	expect_embedded_tag("Gomodifytags -struct First -remove-options=json=omitempty", [[json:"cfg_embedded"]])

	-- Default -skip-unexported=true fallback: -remove-tags, -clear-tags, acronyms, multi-arg generics.
	vim.cmd("Gomodifytags -struct First -remove-tags=json")
	assert(
		vim.wait(3000, function()
			local line = api.nvim_buf_get_lines(0, 6, 7, false)[1]
			return not line:find("json:", 1, true) and line:find("gorm:", 1, true) ~= nil
		end),
		"embedded -remove-tags failed under default -skip-unexported"
	)
	vim.cmd("Gomodifytags -struct First -clear-tags")
	assert(
		vim.wait(3000, function()
			local line = api.nvim_buf_get_lines(0, 6, 7, false)[1]
			return not line:find("`", 1, true)
		end),
		"embedded -clear-tags failed under default -skip-unexported"
	)

	fn.writefile({
		"package sample",
		"",
		"type HTTPServer struct{}",
		"type UserID struct{}",
		"type Base[K comparable, V any] struct{}",
		"",
		"type Svc struct {",
		"    HTTPServer",
		"    UserID",
		"    Base[string, int]",
		"    Plain int",
		"}",
	}, path)
	vim.cmd.edit({ args = { path }, bang = true })
	vim.bo.filetype = "go"
	vim.cmd("Gomodifytags -struct Svc -add-tags=json")
	assert(
		vim.wait(3000, function()
			local t = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
			return t:find([[json:"http_server"]], 1, true) ~= nil
				and t:find([[json:"user_id"]], 1, true) ~= nil
				and t:find([[json:"base"]], 1, true) ~= nil
		end),
		"acronym or multi-arg generic embedded transform failed:\n"
			.. table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
	)

	-- Completion prefix filtering.
	local tr = fn.getcompletion("Gomodifytags -transform=c", "cmdline")
	assert(vim.deep_equal(tr, { "-transform=camelcase" }), "transform completion unfiltered: " .. vim.inspect(tr))
	local fl = fn.getcompletion("Gomodifytags -clear", "cmdline")
	assert(vim.deep_equal(fl, { "-clear-tags", "-clear-options" }), "flag completion unfiltered: " .. vim.inspect(fl))
end, debug.traceback)
fn.delete(path)
assert(ok, err)
print("Go struct tag quoting and scope tests passed")
