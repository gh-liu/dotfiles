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

local title_hl = vim.fn.hlexists("StatusLineTitle") == 1 and "StatusLineTitle" or "Title"
vim.wo[0][0].signcolumn = "no"
vim.wo[0][0].statusline =
	"%#" .. title_hl .. '#%{v:lua.QF_STACK_LABEL()}%* %{exists("w:quickfix_title") ? w:quickfix_title : ""} %= %l/%L'

local info = vim.fn.getwininfo(vim.fn.win_getid())[1] or {}
local is_loclist = info.loclist == 1

if info.quickfix == 1 and not is_loclist then
	vim.cmd("wincmd J")
	if vim.fn.exists("&winpinned") == 1 then
		vim.opt_local.winpinned = true
	end
end

local older = is_loclist and vim.cmd.lolder or vim.cmd.colder
local newer = is_loclist and vim.cmd.lnewer or vim.cmd.cnewer
local filter_cmd = is_loclist and "Lfilter" or "Cfilter"

local function bmap(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { buffer = 0, desc = desc })
end

bmap("cf", ":<C-U>" .. filter_cmd .. "<Space>", "Keep matching list entries")
bmap("cF", ":<C-U>" .. filter_cmd .. "!<Space>", "Exclude matching list entries")

local function step_history(fn, edge)
	if not pcall(fn, { count = vim.v.count1 }) then
		api.nvim_echo({ { ("At the %s of the stack"):format(edge), "DiagnosticWarn" } }, false, {})
	end
end
bmap("[f", function()
	step_history(older, "bottom")
end, "Go to previous list in history")
bmap("]f", function()
	step_history(newer, "top")
end, "Go to next list in history")
