-- Ack-style quickfix/loclist navigation mappings (disable via vim.g.qf_mapping_ack_style = 0 or false):
--   o / O                open entry (keep list open / close list)
--   g<C-s> / g<C-v>      open entry in horizontal / vertical split
--   g<C-t> / gK          open entry in new tab / preview window
if vim.g.loaded_qf_ack ~= nil then
	return
end
vim.g.loaded_qf_ack = true

local api = vim.api

local function place_cursor(win, item, lnum)
	if lnum > api.nvim_buf_line_count(api.nvim_win_get_buf(win)) then
		return
	end
	local col = item.vcol == 1 and vim.fn.virtcol2col(win, lnum, item.col) or item.col
	api.nvim_win_set_cursor(win, { lnum, math.max(0, col - 1) })
end

local function go_to(item, mod)
	local fname = type(item) == "table" and item.bufnr and item.bufnr > 0 and vim.fn.bufname(item.bufnr) or ""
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

-- Section: Find the destination window and selected entry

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

local function current_entry(qf_win)
	local is_loclist = (vim.fn.getwininfo(qf_win)[1] or {}).loclist == 1
	local idx = api.nvim_win_get_cursor(qf_win)[1]
	local list = is_loclist and vim.fn.getloclist(qf_win, { id = 0, idx = idx, items = 1 })
		or vim.fn.getqflist({ id = 0, idx = idx, items = 1 })
	local item = list.items and list.items[1]
	if not item then
		return nil
	end
	return { is_loclist = is_loclist, id = list.id, idx = idx, item = item }
end

local function sync_idx(qf_win, entry)
	local what = { id = entry.id, idx = entry.idx }
	if entry.is_loclist then
		if api.nvim_win_is_valid(qf_win) then
			vim.fn.setloclist(qf_win, {}, "a", what)
		end
	else
		vim.fn.setqflist({}, "a", what)
	end
end

-- Section: Open the entry and synchronize the list position

local function open_in_target(mod, close_qf)
	local qf_win = api.nvim_get_current_win()
	local entry = current_entry(qf_win)
	if not entry then
		return
	end
	vim.schedule(function()
		local win = resolve_target_win(qf_win)
		local jumped = win and api.nvim_win_call(win, function()
			return go_to(entry.item, mod)
		end)
		if not jumped then
			return
		end
		if mod ~= "pedit" then
			sync_idx(qf_win, entry)
		end
		if close_qf and api.nvim_win_is_valid(qf_win) then
			api.nvim_win_close(qf_win, false)
		end
	end)
end

local target_maps = {
	{ "g<c-s>", "split", false, "open entry in a new horizontal window" },
	{ "g<c-v>", "vsplit", false, "open entry in a new vertical window" },
	{ "gK", "pedit", false, "open entry in a preview window" },
	{ "o", "drop", false, "open entry and come back" },
	{ "O", "drop", true, "open entry and close the location/quickfix window" },
}

-- Section: List buffer mappings

api.nvim_create_autocmd("FileType", {
	group = api.nvim_create_augroup("liu/qf_ack", { clear = true }),
	pattern = "qf",
	callback = function(ev)
		if vim.g.qf_mapping_ack_style == 0 or vim.g.qf_mapping_ack_style == false then
			return
		end
		local undo = {}
		for _, m in ipairs(target_maps) do
			vim.keymap.set("n", m[1], function()
				open_in_target(m[2], m[3])
			end, { buf = ev.buf, desc = m[4] })
			undo[#undo + 1] = "execute 'silent! nunmap <buffer> " .. m[1] .. "'"
		end
		vim.keymap.set("n", "g<c-t>", function()
			local qf_win = api.nvim_get_current_win()
			local entry = current_entry(qf_win)
			if entry and go_to(entry.item, "tabedit") then
				sync_idx(qf_win, entry)
			end
		end, { buf = ev.buf, desc = "open entry in a new tab" })
		undo[#undo + 1] = "execute 'silent! nunmap <buffer> g<c-t>'"
		local undo_cmd = table.concat(undo, " | ")
		vim.b[ev.buf].undo_ftplugin = vim.b[ev.buf].undo_ftplugin
				and (vim.b[ev.buf].undo_ftplugin .. " | " .. undo_cmd)
			or undo_cmd
	end,
})
