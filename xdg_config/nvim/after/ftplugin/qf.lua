local api, fn = vim.api, vim.fn

local STAGE_LABELS = { ["0"] = "INDEX", ["1"] = "BASE", ["2"] = "TARGET", ["3"] = "MERGE" }

local function format_diff_side(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	if vim.startswith(name, "fugitive://") then
		local dir, sha = name:match("^fugitive://(.+)//(%x+)/.+$")
		if sha and (#sha == 40 or #sha == 64) then
			local ref = ""
			if fn.exists("*FugitiveRepoRefs") == 1 then
				local unescaped = dir:find("%%", 1, true)
						and dir:gsub("%%(%x%x)", function(h)
							return string.char(tonumber(h, 16))
						end)
					or dir
				local ok, refs = pcall(fn.FugitiveRepoRefs, unescaped)
				local entry = ok and type(refs) == "table" and refs[sha] or nil
				if type(entry) == "table" and type(entry.name) == "string" then
					ref = entry.name
				elseif type(entry) == "string" then
					ref = entry
				end
			end
			return ref ~= "" and (ref:gsub("%%", "%%%%")) or sha:sub(1, 7)
		end
		local stage = name:match("^fugitive://.*//([0-3])/.+$")
		return stage and STAGE_LABELS[stage] or nil
	end
	if not name:find("://", 1, true) then
		return "WORKTREE"
	end
end

local function qf_right_label(get, winid, dim_hl)
	local lnum = api.nvim_win_get_cursor(winid)[1]
	local total = api.nvim_buf_line_count(api.nvim_win_get_buf(winid))
	local progress = lnum .. "/" .. total
	local qf = get({ idx = lnum, items = 1, context = 1, size = 0 })
	local item = qf.items and qf.items[1]
	if not item or item.valid ~= 1 or (item.bufnr or 0) <= 0 then
		return progress
	end
	local peer = type(item.user_data) == "table" and type(item.user_data.fugitive_peer) == "string" and item.user_data.fugitive_peer
		or nil
	if not peer or peer == "" then
		local ctx_items = type(qf.context) == "table" and type(qf.context.items) == "table" and qf.context.items or nil
		local ctx = ctx_items and #ctx_items == qf.size and ctx_items[lnum] or nil
		local diff = type(ctx) == "table" and type(ctx.diff) == "table" and #ctx.diff == 1 and ctx.diff[1] or nil
		peer = type(diff) == "table" and type(diff.filename) == "string" and diff.filename or nil
	end
	if not peer or peer == "" then
		return progress
	end
	local left = format_diff_side(peer)
	local right = format_diff_side(fn.bufname(item.bufnr))
	if not left or not right then
		return progress
	end
	local narrow = vim.o.columns < 80
	local pipe = narrow and ("%#" .. dim_hl .. "#│%*") or (" %#" .. dim_hl .. "#│%* ")
	local arrow = narrow and ("%#" .. dim_hl .. "#→%*") or (" %#" .. dim_hl .. "#→%* ")
	return "[" .. progress .. pipe .. left .. arrow .. right .. "]"
end

-- Stack position (left) and progress + optional difftool range (right) for the qf statusline.
local function qf_stack_label(part)
	local winid = api.nvim_get_current_win()
	local loclist = (fn.getwininfo(winid)[1] or {}).loclist == 1
	local get = loclist and function(what)
		return fn.getloclist(winid, what)
	end or fn.getqflist
	if part == "right" then
		local dim_hl = fn.hlexists("StatusLineDim") == 1 and "StatusLineDim" or "NonText"
		return qf_right_label(get, winid, dim_hl)
	end
	local count = get({ nr = "$" }).nr
	if count == 0 then
		return ""
	end
	local title_hl = fn.hlexists("StatusLineTitle") == 1 and "StatusLineTitle" or "Title"
	local stack = ("[%s %d/%d]"):format(loclist and "Location" or "Quickfix", get({ nr = 0, id = 0 }).nr, count)
	return "%#" .. title_hl .. "#" .. stack .. "%*"
end

_G.QF_STACK_LABEL = qf_stack_label

vim.wo[0][0].signcolumn = "no"
vim.wo[0][0].statusline =
	'%{%v:lua.QF_STACK_LABEL()%} %{exists("w:quickfix_title") ? w:quickfix_title : ""} %= %{%v:lua.QF_STACK_LABEL("right")%}'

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
