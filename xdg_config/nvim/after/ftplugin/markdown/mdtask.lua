local api = vim.api
local buf = api.nvim_get_current_buf()
if vim.b[buf].liu_mdtask then
	return
end
vim.b[buf].liu_mdtask = true

local function toggle(first, last)
	local parser = vim.treesitter.get_parser(buf, "markdown", { error = false })
	if not parser then
		vim.notify("Markdown task toggling requires the Markdown parser", vim.log.levels.WARN)
		return
	end
	local query = package.loaded["liu._mdtask_query"]
	if not query then
		query = vim.treesitter.query.parse(
		"markdown",
		[[
		(task_list_marker_unchecked) @unchecked
		(task_list_marker_checked) @checked
	]]
	)
		package.loaded["liu._mdtask_query"] = query
	end
	local root = parser:parse()[1]:root()
	local markers, has_unchecked = {}, false
	for id, node in query:iter_captures(root, buf, first, last + 1) do
		local row, col = node:start()
		markers[#markers + 1] = { row, col + 1 }
		has_unchecked = has_unchecked or query.captures[id] == "unchecked"
	end
	local state = has_unchecked and "x" or " "
	for _, marker in ipairs(markers) do
		local row, col = unpack(marker)
		api.nvim_buf_set_text(buf, row, col, row, col + 1, { state })
	end
end

vim.keymap.set("n", "yot", function()
	local row = vim.fn.line(".") - 1
	toggle(row, row)
end, { buf = buf, desc = "Toggle Markdown task" })

vim.keymap.set("x", "yot", function()
	local cursor, anchor = vim.fn.line("."), vim.fn.line("v")
	toggle(math.min(cursor, anchor) - 1, math.max(cursor, anchor) - 1)
end, { buf = buf, desc = "Toggle selected Markdown tasks" })

vim.b.undo_ftplugin = (vim.b.undo_ftplugin and vim.b.undo_ftplugin .. " | " or "")
	.. 'silent! execute "nunmap <buffer> yot" | silent! execute "xunmap <buffer> yot" | unlet! b:liu_mdtask'
