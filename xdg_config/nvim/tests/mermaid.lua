-- Run from the Neovim config directory:
-- nvim --headless -u NONE -i NONE -l tests/mermaid.lua
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.runtimepath:prepend(root)
local api = vim.api
local namespace = api.nvim_create_namespace("liu/mermaid")
vim.cmd.source(root .. "/after/plugin/mermaid.lua")

local function marks(buf)
	vim.cmd("redraw!")
	return api.nvim_buf_get_extmarks(buf or 0, namespace, 0, -1, { details = true })
end

local function replace(lines)
	api.nvim_buf_set_lines(0, 0, -1, false, lines)
end

local function code(mark)
	local encoded = assert(mark[4].url:match("^https://mermaid%.ink/svg/base64:(.+)$"))
	encoded = encoded:gsub("-", "+"):gsub("_", "/")
	encoded = encoded .. string.rep("=", (4 - #encoded % 4) % 4)
	return vim.json.decode(vim.base64.decode(encoded)).code
end

vim.bo.filetype = "markdown"
replace({ "```mermaid", "graph TD", "  A[你好] --> B", "```" })
local mark = assert(marks()[1])
assert(#marks() == 1 and mark[2] == 0 and mark[3] == 3 and mark[4].end_col == 10)
assert(code(mark) == "graph TD\n  A[你好] --> B", "Diagram source was changed")
api.nvim_win_set_cursor(0, { 1, 3 })
assert(vim.ui._get_urls()[1] == mark[4].url, "Built-in gx cannot find the URL")
assert(marks()[1][1] == mark[1], "An unchanged redraw recreated the extmark")
vim.cmd.vsplit()
local split = api.nvim_get_current_win()
assert(marks()[1][1] == mark[1], "A second window recreated the buffer's extmarks")
api.nvim_win_close(split, true)

-- Editing the diagram must replace, rather than accumulate, links.
api.nvim_buf_set_lines(0, 2, 3, false, { "  A --> C" })
assert(#marks() == 1 and code(marks()[1]) == "graph TD\n  A --> C")

-- Respect the surrounding fence: an example inside a longer fence is inert.
replace({ "````markdown", "```mermaid", "graph TD; A-->B", "```", "````" })
assert(#marks() == 0, "Rendered a nested example")

-- Both fence styles work; shorter or mismatched fences cannot close a block.
replace({ "  ~~~~ mermaid", "  graph TD", "    A-->B", "  ~~~", "  ```", "  ~~~~~" })
mark = assert(marks()[1])
assert(mark[3] == 7 and code(mark) == "graph TD\n  A-->B\n~~~\n```")

replace({ "```mermaid", "graph TD", "```oops", "```" })
assert(code(marks()[1]) == "graph TD\n```oops", "A closing fence cannot have an info string")
replace({ "```mermaid", "graph TD" })
assert(#marks() == 0, "Unclosed blocks must not get links")
replace({ "```mermaid", "```", "```lua", "print('hi')", "```" })
assert(#marks() == 0, "Empty or non-Mermaid blocks must not get links")
replace({ "```mermaidish", "graph TD", "```" })
assert(#marks() == 0, "The language must match exactly")

replace({ "```mermaid", "graph TD; A-->B", "```", "~~~mermaid", "graph LR; C-->D", "~~~" })
assert(#marks() == 2)
local first = api.nvim_get_current_buf()
vim.cmd.enew()
vim.bo.filetype = "markdown"
replace({ "```mermaid", "graph TD; E-->F", "```" })
assert(#marks() == 1 and #marks(first) == 2, "Buffer namespaces interfered")
vim.bo.filetype = "text"
assert(#marks() == 0, "Changing filetype must remove links")
api.nvim_set_current_buf(first)
replace({ "No diagrams" })
assert(#marks() == 0, "Deleting a diagram left stale links")

-- A hidden buffer is refreshed when it becomes visible, without change events.
api.nvim_buf_set_lines(first, 0, -1, false, { "```mermaid", "graph TD; A-->B", "```" })
marks()
vim.cmd.enew()
api.nvim_buf_set_lines(first, 1, 2, false, { "graph TD; A-->Z" })
api.nvim_set_current_buf(first)
assert(code(marks()[1]) == "graph TD; A-->Z", "A hidden buffer kept a stale URL")

-- Floating preview via selkie + vim.ui.img
local function fake_png(w, h)
	local function u32(n)
		return string.char(
			math.floor(n / 16777216) % 256,
			math.floor(n / 65536) % 256,
			math.floor(n / 256) % 256,
			n % 256
		)
	end
	return "\137PNG\r\n\026\n\0\0\0\13IHDR" .. u32(w) .. u32(h) .. "\8\6\0\0\0"
end

local orig_img = vim.ui.img
local orig_system = vim.system
local orig_executable = vim.fn.executable
local orig_notify = vim.notify

local img_calls = { set = {}, del = {} }
local next_img_id = 100
vim.ui.img = {
	set = function(data, opts)
		next_img_id = next_img_id + 1
		img_calls.set[#img_calls.set + 1] = { id = next_img_id, data = data, opts = opts }
		return next_img_id
	end,
	del = function(id)
		img_calls.del[#img_calls.del + 1] = id
		return true
	end,
}

local notifications = {}
vim.notify = function(msg, level)
	notifications[#notifications + 1] = { msg = msg, level = level }
end

vim.fn.executable = function(bin)
	if bin == "selkie" then
		return 1
	end
	return orig_executable(bin)
end

local system_calls = {}
local next_system_result = { code = 0, stdout = fake_png(800, 400), stderr = "" }
vim.system = function(cmd, opts, on_exit)
	system_calls[#system_calls + 1] = { cmd = cmd, opts = opts }
	on_exit(next_system_result)
end

replace({ "intro", "  ```mermaid", "  flowchart LR", "    A --> B", "  ```", "outro" })
api.nvim_win_set_cursor(0, { 1, 0 })
vim.cmd.MermaidPreview()
assert(#system_calls == 0 and #img_calls.set == 0, "Preview must not run outside a Mermaid block")
assert(notifications[#notifications].level == vim.log.levels.WARN)

-- Trigger inside block: strips fence indent, renders PNG, opens float, places image.
api.nvim_win_set_cursor(0, { 3, 0 })
vim.cmd.MermaidPreview()
vim.wait(200, function()
	return #img_calls.set == 1
end)
assert(#system_calls == 1, "Expected one selkie invocation")
assert(system_calls[1].opts.stdin == "flowchart LR\n  A --> B", "Fence indentation was not stripped")
assert(system_calls[1].opts.text == false, "selkie output must be binary (text = false)")
assert(#img_calls.set == 1, "vim.ui.img.set was not called")
local placed = img_calls.set[1]
assert(placed.opts.width > 0 and placed.opts.height > 0 and placed.opts.row >= 1 and placed.opts.col >= 1)
assert(vim.bo.filetype == "mermaid-preview", "Preview float did not become active")

-- Closing the preview float must delete the terminal image.
local preview_win = api.nvim_get_current_win()
api.nvim_win_close(preview_win, true)
assert(#img_calls.del == 1 and img_calls.del[1] == placed.id, "Closing preview did not delete image")

-- Previewing the same block again must hit the in-memory cache without re-running selkie.
api.nvim_win_set_cursor(0, { 2, 0 })
vim.cmd.MermaidPreview()
assert(#system_calls == 1, "Repeated preview should hit cache")
assert(#img_calls.set == 2, "Cached preview did not place image")
api.nvim_win_close(api.nvim_get_current_win(), true)
assert(#img_calls.del == 2 and img_calls.del[2] == img_calls.set[2].id)

-- Non-zero exit from selkie reports an error without opening a preview.
next_system_result = { code = 1, stdout = "", stderr = "parse error" }
replace({ "```mermaid", "broken -->", "```" })
api.nvim_win_set_cursor(0, { 1, 0 })
vim.cmd.MermaidPreview()
vim.wait(200, function()
	return notifications[#notifications] and notifications[#notifications].level == vim.log.levels.ERROR
end)
assert(#img_calls.set == 2, "Failed render must not place an image")
assert(notifications[#notifications].msg:find("parse error", 1, true), "Error message must include stderr")

vim.ui.img = orig_img
vim.system = orig_system
vim.fn.executable = orig_executable
vim.notify = orig_notify

print("Mermaid URL extmark and preview tests passed")
