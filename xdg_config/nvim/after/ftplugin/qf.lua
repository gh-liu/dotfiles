local api = vim.api

-- Stack position label for the statusline: "[Quickfix 2/5]" / "[Location 1/3]".
local function qf_stack_label(winid)
	winid = winid or api.nvim_get_current_win()
	local loclist = (vim.fn.getwininfo(winid)[1] or {}).loclist == 1
	local get = loclist and function(what)
		return vim.fn.getloclist(winid, what)
	end or vim.fn.getqflist
	local count = get({ nr = "$" }).nr
	if count == 0 then
		return ""
	end
	return ("[%s %d/%d]"):format(loclist and "Location" or "Quickfix", get({ nr = 0, id = 0 }).nr, count)
end

_G.QF_STACK_LABEL = qf_stack_label

vim.wo[0][0].signcolumn = "no"
vim.wo[0][0].statusline =
	'%#Title#%{v:lua.QF_STACK_LABEL()}%* %{exists("w:quickfix_title") ? w:quickfix_title : ""} %= %l/%L'

local info = vim.fn.getwininfo(vim.fn.win_getid())[1] or {}
local is_loclist = info.loclist == 1
vim.b.qf_is_loclist = info.loclist or 0
vim.b.qf_is_quickfix = info.quickfix or 0

if info.quickfix == 1 and not is_loclist then
	vim.cmd("wincmd J")
	if vim.fn.exists("&winpinned") == 1 then
		vim.opt_local.winpinned = true
	end
end

local older = is_loclist and vim.cmd.lolder or vim.cmd.colder
local newer = is_loclist and vim.cmd.lnewer or vim.cmd.cnewer
local filter_cmd = is_loclist and "Lfilter" or "Cfilter"

local function bmap(lhs, rhs, desc, extra)
	vim.keymap.set("n", lhs, rhs, vim.tbl_extend("force", { buffer = 0, desc = desc }, extra or {}))
end

bmap("cf", ":<C-U>" .. filter_cmd .. "<Space>", "Keep matching list entries")
bmap("cF", ":<C-U>" .. filter_cmd .. "!<Space>", "Exclude matching list entries")
bmap("[f", function()
	pcall(older, { count = vim.v.count1 })
end)
bmap("]f", function()
	pcall(newer, { count = vim.v.count1 })
end)

local function step_history(fn, edge)
	if not pcall(fn, { count = vim.v.count1 }) then
		api.nvim_echo({ { ("At the %s of the stack"):format(edge), "DiagnosticWarn" } }, false, {})
	end
end
bmap("<", function()
	step_history(older, "bottom")
end, "Go to previous quickfix in history", { nowait = true })
bmap(">", function()
	step_history(newer, "top")
end, "Go to next quickfix in history", { nowait = true })

-- Ack-style navigation mappings {{{
if vim.g.qf_mapping_ack_style ~= 0 then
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
						pcall(api.nvim_win_set_cursor, w, { lnum, item.col - 1 })
						break
					end
				end
			else
				pcall(api.nvim_win_set_cursor, 0, { lnum, item.col - 1 })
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

	local function current_item()
		local items = vim.b.qf_is_loclist == 1 and vim.fn.getloclist(0) or vim.fn.getqflist()
		return items[vim.fn.line(".")]
	end

	local function open_in_target(mod, close_qf)
		local item = current_item()
		if not item then
			return
		end
		local qf_win = api.nvim_get_current_win()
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

	bmap("g<c-s>", function()
		open_in_target("split")
	end, "open entry in a new horizontal window")
	bmap("g<c-v>", function()
		open_in_target("vsplit")
	end, "open entry in a new vertical window")
	bmap("g<c-t>", function()
		local item = current_item()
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
end
-- }}}
