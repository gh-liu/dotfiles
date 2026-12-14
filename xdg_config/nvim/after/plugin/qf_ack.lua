-- Ack-style quickfix/loclist navigation mappings (disable via vim.g.qf_mapping_ack_style = 0 or false):
--   o / O                open entry (keep list open / close list)
--   g<C-s> / g<C-v>      open entry in horizontal / vertical split
--   g<C-t> / gK          open entry in new tab / preview window
if vim.g.loaded_qf_ack ~= nil then
	return
end
vim.g.loaded_qf_ack = true

local api = vim.api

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
	if not item or not item.bufnr or item.bufnr <= 0 or vim.fn.bufname(item.bufnr) == "" then
		return nil
	end
	return { is_loclist = is_loclist, id = list.id, idx = idx, item = item }
end

local function jump_native(win, qf_win, entry, split_cmd)
	local ok = pcall(api.nvim_win_call, win, function()
		if split_cmd then
			vim.cmd(split_cmd)
		end
		vim.cmd(("silent %d%s"):format(entry.idx, entry.is_loclist and "ll" or "cc"))
	end)
	if ok and entry.is_loclist and split_cmd and api.nvim_win_is_valid(qf_win) then
		vim.fn.setloclist(qf_win, {}, "a", { id = entry.id, idx = entry.idx })
	end
	return ok
end

local function open_preview(win, item)
	local fname = vim.fn.bufname(item.bufnr)
	local lnum = (item.lnum and item.lnum > 0) and item.lnum or 1
	api.nvim_win_call(win, function()
		vim.cmd(("pedit +%d %s"):format(lnum, vim.fn.fnameescape(fname)))
	end)
	if item.col and item.col > 0 then
		for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
			if vim.wo[w].previewwindow and api.nvim_win_get_buf(w) == item.bufnr then
				if lnum <= api.nvim_buf_line_count(item.bufnr) then
					local col = item.vcol == 1 and vim.fn.virtcol2col(w, lnum, item.col) or item.col
					api.nvim_win_set_cursor(w, { lnum, math.max(0, col - 1) })
				end
				break
			end
		end
	end
end

local function open_entry(split_cmd, close_qf)
	local qf_win = api.nvim_get_current_win()
	local entry = current_entry(qf_win)
	if not entry then
		return
	end
	vim.schedule(function()
		local win = resolve_target_win(qf_win)
		if not win then
			return
		end
		if split_cmd == "pedit" then
			return open_preview(win, entry.item)
		end
		if not jump_native(win, qf_win, entry, split_cmd) then
			return
		end
		if close_qf and api.nvim_win_is_valid(qf_win) then
			api.nvim_win_close(qf_win, false)
		end
	end)
end

local function open_in_tab()
	local qf_win = api.nvim_get_current_win()
	local entry = current_entry(qf_win)
	if not entry then
		return
	end
	if entry.is_loclist then
		local win = resolve_target_win(qf_win)
		if not win then
			return
		end
		vim.cmd.tabnew()
		local new_win = api.nvim_get_current_win()
		vim.fn.setloclist(new_win, {}, " ", vim.fn.getloclist(qf_win, { title = 1, items = 1 }))
		if pcall(vim.cmd, ("silent %dll"):format(entry.idx)) and api.nvim_win_is_valid(qf_win) then
			vim.fn.setloclist(qf_win, {}, "a", { id = entry.id, idx = entry.idx })
		end
	else
		vim.cmd.tabnew()
		pcall(vim.cmd, ("silent %dcc"):format(entry.idx))
	end
end

local target_maps = {
	{ "g<c-s>", "split", false, "open entry in a new horizontal window" },
	{ "g<c-v>", "vsplit", false, "open entry in a new vertical window" },
	{ "gK", "pedit", false, "open entry in a preview window" },
	{ "o", nil, false, "open entry and come back" },
	{ "O", nil, true, "open entry and close the location/quickfix window" },
}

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
				open_entry(m[2], m[3])
			end, { buf = ev.buf, desc = m[4] })
			undo[#undo + 1] = "execute 'silent! nunmap <buffer> " .. m[1] .. "'"
		end
		vim.keymap.set("n", "g<c-t>", open_in_tab, { buf = ev.buf, desc = "open entry in a new tab" })
		undo[#undo + 1] = "execute 'silent! nunmap <buffer> g<c-t>'"
		local undo_cmd = table.concat(undo, " | ")
		vim.b[ev.buf].undo_ftplugin = vim.b[ev.buf].undo_ftplugin
				and (vim.b[ev.buf].undo_ftplugin .. " | " .. undo_cmd)
			or undo_cmd
	end,
})
