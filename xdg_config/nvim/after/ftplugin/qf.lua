-- Stack position label for the statusline: "[Quickfix 2/5]" / "[Location 1/3]".
-- getqflist({'nr': '$'}) returns the number of lists in the stack (the last list
-- number), getqflist({'nr': 0}) the position of the current list; lists are
-- capped by 'chistory'. Same for location lists with getloclist().
---@param winid? integer  window whose stack is queried, defaults to the current one
---@return string
local function qf_stack_label(winid)
	winid = winid or vim.api.nvim_get_current_win()
	local loclist = (vim.fn.getwininfo(winid)[1] or {}).loclist == 1
	local count, current
	if loclist then
		count = vim.fn.getloclist(winid, { nr = "$" }).nr
		current = vim.fn.getloclist(winid, { nr = 0, id = 0 }).nr
	else
		count = vim.fn.getqflist({ nr = "$" }).nr
		current = vim.fn.getqflist({ nr = 0, id = 0 }).nr
	end
	if count == 0 then
		return ""
	end
	return string.format("[%s %d/%d]", loclist and "Location" or "Quickfix", current, count)
end

-- referenced from the statusline below, evaluated on every redraw
_G.QF_STACK_LABEL = qf_stack_label

vim.cmd([[
setlocal signcolumn=no
let &l:statusline = '%#Title#%{v:lua.QF_STACK_LABEL()}%* %{exists("w:quickfix_title") ? w:quickfix_title : ""} %= %l/%L'
]])

local info = vim.fn.getwininfo(vim.fn.win_getid())[1] or {}
vim.b.qf_is_loclist = info.loclist or 0
vim.b.qf_is_quickfix = info.quickfix or 0

if info.quickfix == 1 and info.loclist ~= 1 then
	vim.cmd("wincmd J")
	if vim.fn.exists("&winpinned") == 1 then
		vim.opt_local.winpinned = true
	end
end

local older = vim.cmd.colder
local newer = vim.cmd.cnewer
local filter_cmd = "Cfilter"
-- NOTE: a location list window reports both loclist=1 and quickfix=1 in
-- getwininfo(), so test loclist explicitly instead of "not quickfix".
if vim.b.qf_is_loclist == 1 then
	older = vim.cmd.lolder
	newer = vim.cmd.lnewer
	filter_cmd = "Lfilter"
end
vim.keymap.set("n", "cf", ":<C-U>" .. filter_cmd .. "<Space>", { buffer = 0, desc = "Keep matching list entries" })
vim.keymap.set("n", "cF", ":<C-U>" .. filter_cmd .. "!<Space>", { buffer = 0, desc = "Exclude matching list entries" })
vim.keymap.set("n", "[f", function()
	pcall(older, { count = vim.v.count1 })
end, { buffer = 0 })
vim.keymap.set("n", "]f", function()
	pcall(newer, { count = vim.v.count1 })
end, { buffer = 0 })
local function echo_stack_warn(direction)
	local msg = "At the %s of the stack"
	vim.api.nvim_echo({ { msg:format(direction), "DiagnosticWarn" } }, false, {})
end
vim.keymap.set("n", "<", function()
	local ok, _ = pcall(older, { count = vim.v.count1 })
	if not ok then
		return echo_stack_warn("bottom")
	end
end, { desc = "Go to previous quickfix in history", nowait = true, buffer = 0 })
vim.keymap.set("n", ">", function()
	local ok, _ = pcall(newer, { count = vim.v.count1 })
	if not ok then
		return echo_stack_warn("top")
	end
end, { desc = "Go to next quickfix in history", nowait = true, buffer = 0 })

-- ack maps {{{1
local qf_mapping_ack_style = vim.g.qf_mapping_ack_style
if qf_mapping_ack_style == nil then
	qf_mapping_ack_style = 1
end

local ACKMAP = {}
--[[
g<c-s> - open entry in a new horizontal window
g<c-v> - open entry in a new vertical window
g<c-t> - open entry in a new tab
o      - open entry and come back
O      - open entry and close the location/quickfix window
gK     - open entry in a preview window
]]

---@class QFItem
---@field bufnr integer
---@field col integer
---@field end_col integer
---@field lnum integer
---@field end_lnum integer
---@field module string
---@field nr integer
---@field pattern string
---@field text string
---@field type string
---@field valid integer
---@field vcol integer

function ACKMAP.setup()
	local function go_to(item, mod)
		if type(item) ~= "table" or not item.bufnr or item.bufnr <= 0 then
			return false
		end
		local fname = vim.fn.bufname(item.bufnr)
		if fname == "" then
			return false
		end
		local lnum = (item.lnum and item.lnum > 0) and item.lnum or 1
		vim.cmd(string.format("%s +%d %s", mod, lnum, vim.fn.fnameescape(fname)))
		if item.col and item.col > 0 then
			if mod == "pedit" then
				for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
					if vim.wo[candidate].previewwindow and vim.api.nvim_win_get_buf(candidate) == item.bufnr then
						pcall(vim.api.nvim_win_set_cursor, candidate, { lnum, item.col - 1 })
						break
					end
				end
			else
				pcall(vim.api.nvim_win_set_cursor, 0, { lnum, item.col - 1 })
			end
		end
		return true
	end

	local function resolve_target_win(qf_win)
		if not vim.api.nvim_win_is_valid(qf_win) then
			return nil
		end
		local tab = vim.api.nvim_win_get_tabpage(qf_win)
		local tabnr = vim.api.nvim_tabpage_get_number(tab)
		local prevnr = vim.fn.tabpagewinnr(tabnr, "#")
		local prev = prevnr > 0 and vim.fn.win_getid(prevnr, tabnr) or 0
		if prev > 0 and prev ~= qf_win and vim.api.nvim_win_is_valid(prev) and vim.fn.win_gettype(prev) == "" then
			return prev
		end
		for _, w in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
			if w ~= qf_win and vim.fn.win_gettype(w) == "" then
				return w
			end
		end
		return nil
	end

	local function call_in_target_win(qf_win, fun)
		local win = resolve_target_win(qf_win)
		if not win then
			return false
		end
		return vim.api.nvim_win_call(win, fun)
	end

	local map = function(lhs, rhs, desc)
		vim.keymap.set("n", lhs, rhs, { desc = desc, buf = 0 })
	end

	---@return QFItem?
	local function current_item()
		local items = vim.b.qf_is_loclist == 1 and vim.fn.getloclist(0) or vim.fn.getqflist()
		return items[vim.fn.line(".")]
	end

	map("g<c-s>", function()
		local item = current_item()
		local qf_win = vim.api.nvim_get_current_win()
		if not item then
			return
		end
		vim.schedule(function()
			call_in_target_win(qf_win, function()
				go_to(item, "split")
			end)
		end)
	end, "open entry in a new horizontal window")
	map("g<c-v>", function()
		local item = current_item()
		local qf_win = vim.api.nvim_get_current_win()
		if not item then
			return
		end
		vim.schedule(function()
			call_in_target_win(qf_win, function()
				go_to(item, "vsplit")
			end)
		end)
	end, "open entry in a new vertical window")
	map("g<c-t>", function()
		local item = current_item()
		if not item then
			return
		end
		go_to(item, "tabedit")
	end, "open entry in a new tab")
	map("gK", function()
		local item = current_item()
		local qf_win = vim.api.nvim_get_current_win()
		if not item then
			return
		end
		vim.schedule(function()
			call_in_target_win(qf_win, function()
				go_to(item, "pedit")
			end)
		end)
	end, "open entry in a preview window")
	map("o", function()
		local item = current_item()
		local qf_win = vim.api.nvim_get_current_win()
		if not item then
			return
		end
		vim.schedule(function()
			call_in_target_win(qf_win, function()
				go_to(item, "drop")
			end)
		end)
	end, "open entry and come back")
	map("O", function()
		local item = current_item()
		local qf_win = vim.api.nvim_get_current_win()
		if not item then
			return
		end
		vim.schedule(function()
			local jumped = call_in_target_win(qf_win, function()
				return go_to(item, "drop")
			end)
			if jumped and vim.api.nvim_win_is_valid(qf_win) then
				vim.api.nvim_win_close(qf_win, false)
			end
		end)
	end, "open entry and close the location/quickfix window")
end

if qf_mapping_ack_style and qf_mapping_ack_style ~= 0 then
	ACKMAP.setup()
end
-- }}}
