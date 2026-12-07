-- Ack-style quickfix/loclist navigation mappings (disable via vim.g.qf_mapping_ack_style = 0):
--   o / O                open entry (keep list open / close list)
--   g<C-s> / g<C-v>      open entry in horizontal / vertical split
--   g<C-t> / gK          open entry in new tab / preview window
local api = vim.api

local function place_cursor(win, item, lnum)
	-- The entry may predate edits that shortened the file.
	if lnum > api.nvim_buf_line_count(api.nvim_win_get_buf(win)) then
		return
	end
	local col = item.col
	if item.vcol == 1 then
		col = vim.fn.virtcol2col(win, lnum, col)
	end
	api.nvim_win_set_cursor(win, { lnum, math.max(0, col - 1) })
end

local function go_to(item, mod)
	if type(item) ~= "table" or not item.bufnr or item.bufnr <= 0 then
		return false
	end
	local fname = vim.fn.bufname(item.bufnr)
	if fname == "" then
		return false
	end
	local lnum = (item.lnum and item.lnum > 0) and item.lnum or 1
	vim.cmd(("%s +%d %s"):format(mod, lnum, vim.fn.fnameescape(fname)))
	if item.col and item.col > 0 then
		if mod == "pedit" then
			for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
				if vim.wo[w].previewwindow and api.nvim_win_get_buf(w) == item.bufnr then
					place_cursor(w, item, lnum)
					break
				end
			end
		else
			place_cursor(api.nvim_get_current_win(), item, lnum)
		end
	end
	return true
end

local function resolve_target_win(qf_win)
	if not api.nvim_win_is_valid(qf_win) then
		return nil
	end
	local tab = api.nvim_win_get_tabpage(qf_win)
	local tabnr = api.nvim_tabpage_get_number(tab)
	local prevnr = vim.fn.tabpagewinnr(tabnr, "#")
	local prev = prevnr > 0 and vim.fn.win_getid(prevnr, tabnr) or 0
	if prev > 0 and prev ~= qf_win and api.nvim_win_is_valid(prev) and vim.fn.win_gettype(prev) == "" then
		return prev
	end
	for _, w in ipairs(api.nvim_tabpage_list_wins(tab)) do
		if w ~= qf_win and vim.fn.win_gettype(w) == "" then
			return w
		end
	end
end

local function current_item(qf_win)
	local is_loclist = (vim.fn.getwininfo(qf_win)[1] or {}).loclist == 1
	local items = is_loclist and vim.fn.getloclist(qf_win) or vim.fn.getqflist()
	return items[vim.fn.line(".")]
end

local function open_in_target(mod, close_qf)
	local qf_win = api.nvim_get_current_win()
	local item = current_item(qf_win)
	if not item then
		return
	end
	vim.schedule(function()
		local win = resolve_target_win(qf_win)
		local jumped = win and api.nvim_win_call(win, function()
			return go_to(item, mod)
		end)
		if close_qf and jumped and api.nvim_win_is_valid(qf_win) then
			api.nvim_win_close(qf_win, false)
		end
	end)
end

api.nvim_create_autocmd("FileType", {
	group = api.nvim_create_augroup("liu/qf_ack", { clear = true }),
	pattern = "qf",
	callback = function(ev)
		if vim.g.qf_mapping_ack_style == 0 then
			return
		end
		local function bmap(lhs, rhs, desc)
			vim.keymap.set("n", lhs, rhs, { buffer = ev.buf, desc = desc })
		end
		bmap("g<c-s>", function()
			open_in_target("split")
		end, "open entry in a new horizontal window")
		bmap("g<c-v>", function()
			open_in_target("vsplit")
		end, "open entry in a new vertical window")
		bmap("g<c-t>", function()
			local item = current_item(api.nvim_get_current_win())
			if item then
				go_to(item, "tabedit")
			end
		end, "open entry in a new tab")
		bmap("gK", function()
			open_in_target("pedit")
		end, "open entry in a preview window")
		bmap("o", function()
			open_in_target("drop")
		end, "open entry and come back")
		bmap("O", function()
			open_in_target("drop", true)
		end, "open entry and close the location/quickfix window")
	end,
})
