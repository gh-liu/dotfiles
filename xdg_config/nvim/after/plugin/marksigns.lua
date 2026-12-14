-- Displays letter marks ('a-'z, 'A-'Z) as gutter signs and provides dm{mark} to delete marks.
if vim.g.loaded_marksigns ~= nil then
	return
end
vim.g.loaded_marksigns = true

local api = vim.api
local aug_marksigns = api.nvim_create_augroup("liu/marksigns", { clear = true })
local ns_marksigns = api.nvim_create_namespace("liu/marksigns")

local marked_bufs = {} ---@type table<integer, boolean>
local global_mark_buf = {} ---@type table<string, integer>

local function set_hl()
	api.nvim_set_hl(0, "MarkSign", { link = "SpecialChar", default = true })
end
set_hl()
api.nvim_create_autocmd("ColorScheme", {
	group = aug_marksigns,
	callback = set_hl,
})

-- Section: Delete letter marks

vim.keymap.set("n", "dm", function()
	local ok, ch = pcall(vim.fn.getcharstr)
	if ok and ch:match("^[A-Za-z0-9]$") then
		vim.cmd("delmarks " .. ch)
	end
end, { desc = "Del mark" })

-- Section: Render and update mark signs

--- @param bufnr integer
--- @param name string single char like "a" or "A"
local function render_mark(bufnr, name)
	if not api.nvim_buf_is_loaded(bufnr) or vim.bo[bufnr].buftype == "terminal" then
		return
	end
	local id = string.byte(name)
	local is_upper = name:match("%u") ~= nil
	local row
	if is_upper then
		local m = api.nvim_get_mark(name, {})
		local bufname = api.nvim_buf_get_name(bufnr)
		if m[3] == bufnr or (bufname ~= "" and m[4] ~= "" and vim.fn.fnamemodify(m[4], ":p") == bufname) then
			row = m[1]
		end
	else
		row = api.nvim_buf_get_mark(bufnr, name)[1]
	end
	if row and row > 0 and row <= api.nvim_buf_line_count(bufnr) then
		local ok = pcall(api.nvim_buf_set_extmark, bufnr, ns_marksigns, row - 1, 0, {
			id = id,
			sign_text = "'" .. name,
			sign_hl_group = "MarkSign",
			priority = vim.hl.priorities.user + id,
		})
		if ok then
			marked_bufs[bufnr] = true
			if is_upper then
				global_mark_buf[name] = bufnr
			end
		end
	else
		api.nvim_buf_del_extmark(bufnr, ns_marksigns, id)
		if is_upper and global_mark_buf[name] == bufnr then
			global_mark_buf[name] = nil
		end
	end
end

api.nvim_create_autocmd("BufRead", {
	group = aug_marksigns,
	desc = "Draw mark signs on buffer read",
	callback = function(e)
		if vim.bo[e.buf].buftype ~= "" then
			return
		end
		api.nvim_buf_clear_namespace(e.buf, ns_marksigns, 0, -1)
		marked_bufs[e.buf] = nil
		local bufname = api.nvim_buf_get_name(e.buf)
		if bufname ~= "" then
			for _, m in ipairs(vim.fn.getmarklist()) do
				local name = m.mark:sub(2)
				if name:match("^%u$") and m.file ~= "" and vim.fn.fnamemodify(m.file, ":p") == bufname then
					render_mark(e.buf, name)
				end
			end
		end
		for _, m in ipairs(vim.fn.getmarklist(e.buf)) do
			local name = m.mark:sub(2)
			if name:match("^%l$") then
				render_mark(e.buf, name)
			end
		end
	end,
})

api.nvim_create_autocmd("MarkSet", {
	group = aug_marksigns,
	pattern = "[A-Za-z]",
	desc = "Draw mark sign when mark is set",
	callback = function(e)
		if e.match:match("%u") then
			local prev = global_mark_buf[e.match]
			if prev and prev ~= e.buf and api.nvim_buf_is_valid(prev) then
				render_mark(prev, e.match)
			end
			render_mark(e.buf, e.match)
		else
			render_mark(e.buf, e.match)
		end
	end,
})

api.nvim_create_autocmd("TextChanged", {
	group = aug_marksigns,
	desc = "Prune or reconcile mark signs after line edits/deletions",
	callback = function(e)
		if not marked_bufs[e.buf] then
			return
		end
		local marks = api.nvim_buf_get_extmarks(e.buf, ns_marksigns, 0, -1, {})
		for _, mark in ipairs(marks) do
			render_mark(e.buf, string.char(mark[1]))
		end
		if #api.nvim_buf_get_extmarks(e.buf, ns_marksigns, 0, -1, {}) == 0 then
			marked_bufs[e.buf] = nil
		end
	end,
})

api.nvim_create_autocmd("BufWipeout", {
	group = aug_marksigns,
	callback = function(e)
		marked_bufs[e.buf] = nil
		for name, buf in pairs(global_mark_buf) do
			if buf == e.buf then
				global_mark_buf[name] = nil
			end
		end
	end,
})
