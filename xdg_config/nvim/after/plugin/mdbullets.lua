-- Markdown auto-bullet extension: intelligent list continuation for unordered, task,
-- and ordered lists (Insert newline, Tab/S-Tab rotation, o/O, and deletion renumbering).
if vim.g.loaded_mdbullets ~= nil then
	return
end
vim.g.loaded_mdbullets = true

local api = vim.api
local augroup = api.nvim_create_augroup("liu/mdbullets", { clear = true })
local NEXT_BULLET = { ["-"] = "*", ["*"] = "+", ["+"] = "-" }
local MAX_RENUMBER_LINES = 200
local buf_states = {}

-- Section: Recognize list items and fenced code

local function get_line(buf, row)
	return api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
end

local function is_empty(line)
	return line:match("^%s*$") ~= nil
end
local function is_blocked(line)
	return line:match("^%s*```") ~= nil or line:match("^%s*>") ~= nil
end
local function parse_unordered(line)
	return line:match("^(%s*)([-*+])%s+")
end
local function parse_ordered(line)
	return line:match("^(%s*)(%d+)([%.%)])%s+")
end

local function is_empty_list_item(line)
	return line:match("^%s*[-*+]%s*$") ~= nil
		or line:match("^%s*[-*+]%s+%[[ xX]%]%s*$") ~= nil
		or line:match("^%s*%d+[%.%)]%s*$") ~= nil
end

local function in_fenced_code(buf, row)
	if row < 0 then
		return false
	end
	local fenced, fence_char, fence_len = false, nil, 0
	for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, row + 1, false)) do
		local marker, rest = line:match("^%s*(```+)(.*)$")
		if not marker then
			marker, rest = line:match("^%s*(~~~+)(.*)$")
		end
		if marker then
			local ch, len = marker:sub(1, 1), #marker
			if not fenced then
				if ch ~= "`" or not rest:find("`", 1, true) then
					fenced, fence_char, fence_len = true, ch, len
				end
			elseif ch == fence_char and len >= fence_len and rest:match("^%s*$") then
				fenced, fence_char, fence_len = false, nil, 0
			end
		end
	end
	return fenced
end

-- Section: Choose bullets and continue lists

local function prune_stack(stack, indent_len)
	while #stack > 0 and stack[#stack].indent > indent_len do
		table.remove(stack)
	end
end

local function set_stack_level(stack, indent_len, bullet)
	prune_stack(stack, indent_len)
	if #stack == 0 or stack[#stack].indent < indent_len then
		stack[#stack + 1] = { indent = indent_len, bullet = bullet }
	else
		stack[#stack].bullet = bullet
	end
end

local function compute_unordered_bullet(stack, prev_len, cur_len, prev_bullet)
	set_stack_level(stack, prev_len, prev_bullet)
	local use
	if cur_len > prev_len then
		use = NEXT_BULLET[prev_bullet] or "-"
	else
		prune_stack(stack, cur_len)
		use = (#stack > 0 and stack[#stack].indent == cur_len) and stack[#stack].bullet or prev_bullet
	end
	set_stack_level(stack, cur_len, use)
	return use
end

local function renumber_ordered(buf, start_row, indent, delim, start_num)
	local row, num, scanned = start_row, start_num, 0
	while scanned < MAX_RENUMBER_LINES do
		local line = get_line(buf, row)
		if is_empty(line) then
			break
		end
		if #line:match("^(%s*)") <= #indent then
			local ind, _, line_delim = parse_ordered(line)
			if ind ~= indent or line_delim ~= delim then
				break
			end
			local new_line = indent .. num .. delim .. " " .. line:gsub("^%s*%d+[%.%)]%s+", "")
			if new_line ~= line then
				api.nvim_buf_set_lines(buf, row, row + 1, false, { new_line })
			end
			num = num + 1
		end
		row, scanned = row + 1, scanned + 1
	end
end

local function continuation(state, ref)
	local o_indent, o_num, o_delim = parse_ordered(ref)
	if o_num then
		local next_num = tonumber(o_num) + 1
		return o_indent .. next_num .. o_delim .. " ", { indent = o_indent, delim = o_delim, next_num = next_num }
	end
	local t_indent, t_bullet = ref:match("^(%s*)([-*+])%s+%[[ xX]%]%s+")
	local u_indent, u_bullet = t_indent, t_bullet
	if not u_bullet then
		u_indent, u_bullet = parse_unordered(ref)
	end
	if u_bullet then
		state.indent_stack = state.indent_stack or {}
		local use = compute_unordered_bullet(state.indent_stack, #u_indent, #u_indent, u_bullet)
		return u_indent .. use .. (t_bullet and " [ ] " or " ")
	end
end

local function can_continue(buf, ref, ref_row)
	return ref_row >= 0
		and (ref:match("^%s*[-*+]%s+") ~= nil or ref:match("^%s*%d+[%.%)]%s+") ~= nil)
		and not is_blocked(ref)
		and not in_fenced_code(buf, ref_row)
end

local function insert_item(buf, state, insert_row, next_line, ordered)
	api.nvim_buf_set_lines(buf, insert_row, insert_row, false, { next_line })
	api.nvim_win_set_cursor(0, { insert_row + 1, #next_line })
	if ordered then
		renumber_ordered(buf, insert_row + 1, ordered.indent, ordered.delim, ordered.next_num + 1)
	end
	state.last_generated_row = insert_row
	state.last_generated_indent = #(next_line:match("^(%s*)") or "")
end

-- Section: Rotate bullets on indent changes

local function handle_indent_rotation(buf, state, row)
	if state.last_generated_row ~= row or row <= 0 then
		return
	end
	local line = get_line(buf, row)
	if not is_empty_list_item(line) then
		return
	end
	local cur_indent, cur_bullet = parse_unordered(line)
	if not cur_bullet or #cur_indent == state.last_generated_indent then
		return
	end
	local prev = get_line(buf, row - 1)
	local prev_indent, prev_bullet = parse_unordered(prev)
	if not prev_bullet or is_blocked(prev) or in_fenced_code(buf, row) then
		return
	end
	state.indent_stack = state.indent_stack or {}
	local bullet = compute_unordered_bullet(state.indent_stack, #prev_indent, #cur_indent, prev_bullet)
	state.last_generated_indent = #cur_indent
	if bullet ~= cur_bullet then
		local col = api.nvim_win_get_cursor(0)[2]
		local updated = cur_indent .. bullet .. line:sub(#cur_indent + 2)
		api.nvim_buf_set_lines(buf, row, row + 1, false, { updated })
		api.nvim_win_set_cursor(0, { row + 1, math.min(col, #updated) })
	end
end

local function guarded(buf, fn, ...)
	local state = buf_states[buf]
	if not state or state.guard or not api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "markdown" then
		return
	end
	state.guard = true
	local ok, err = pcall(fn, buf, state, ...)
	state.guard = false
	if not ok then
		vim.notify("mdbullets: " .. tostring(err), vim.log.levels.DEBUG)
	end
end

-- Section: Track deletions and renumber lists

local function renumber_ordered_after_deletion(buf, deletion)
	local row = deletion.row
	local cur_indent, cur_num, cur_delim = parse_ordered(get_line(buf, row))
	if cur_indent ~= deletion.indent or cur_delim ~= deletion.delim or in_fenced_code(buf, row) then
		return
	end
	local prev = row > 0 and get_line(buf, row - 1) or ""
	local prev_indent, prev_num, prev_delim = parse_ordered(prev)
	local expected = (prev_num and prev_indent == cur_indent and prev_delim == cur_delim) and (tonumber(prev_num) + 1)
		or (is_empty(prev) and 1 or nil)
	if expected and tonumber(cur_num) > expected and pcall(vim.cmd, "undojoin") then
		renumber_ordered(buf, row, cur_indent, cur_delim, expected)
	end
end

local function deleted_list_marker(lines, first, last)
	local indent, _, delim = parse_ordered(lines[first + 1])
	if not indent then
		return
	end
	for i = first + 2, last do
		local line = lines[i]
		local sib_indent, _, sib_delim = parse_ordered(line)
		if
			(sib_indent ~= indent or sib_delim ~= delim)
			and (#line:match("^%s*") <= #indent or is_empty(line) or is_blocked(line) or line:match("^%s*~~~"))
		then
			return
		end
	end
	return indent, delim
end

local function track_deletions(buf, state)
	if state.lines then
		return
	end
	local function reset()
		state.lines = api.nvim_buf_get_lines(buf, 0, -1, false)
		state.deletion = nil
	end
	reset()
	api.nvim_buf_attach(buf, false, {
		on_lines = function(_, _, tick, first, old_last, new_last)
			local lines = state.lines
			state.deletion = nil
			if new_last == first and old_last > first and old_last - first <= MAX_RENUMBER_LINES then
				local indent, delim = deleted_list_marker(lines, first, old_last)
				if indent then
					state.deletion = { tick = tick, row = first, indent = indent, delim = delim }
				end
			end
			local old_count = #lines
			if old_last ~= new_last then
				table.move(lines, old_last + 1, old_count, new_last + 1)
			end
			for i, line in ipairs(api.nvim_buf_get_lines(buf, first, new_last, false)) do
				lines[first + i] = line
			end
			for i = old_count + new_last - old_last + 1, old_count do
				lines[i] = nil
			end
		end,
		on_reload = reset,
		on_detach = function()
			state.lines, state.deletion = nil, nil
		end,
	})
end

local cr_key = api.nvim_replace_termcodes("<CR>", true, false, true)

-- Section: Attach Markdown editing mappings

local function setup_buf(buf)
	if buf_states[buf] then
		return track_deletions(buf, buf_states[buf])
	end
	local state = {}
	buf_states[buf] = state
	track_deletions(buf, state)

	local function open_line(below)
		local key = below and "o" or "O"
		if vim.bo[buf].filetype ~= "markdown" or vim.v.count > 1 then
			return api.nvim_feedkeys(vim.v.count > 1 and (vim.v.count .. key) or key, "ni", false)
		end
		local row = api.nvim_win_get_cursor(0)[1] - 1
		local ref_row = below and row or row - 1
		local ref = ref_row >= 0 and get_line(buf, ref_row) or ""
		if not can_continue(buf, ref, ref_row) or is_empty_list_item(ref) then
			return api.nvim_feedkeys(key, "ni", false)
		end
		guarded(buf, function(b, st)
			local next_line, ordered = continuation(st, ref)
			if not next_line then
				return api.nvim_feedkeys(key, "ni", false)
			end
			insert_item(b, st, below and row + 1 or row, next_line, ordered)
			vim.cmd("startinsert!")
		end)
	end
	vim.keymap.set("n", "o", function()
		open_line(true)
	end, { buf = buf, desc = "Open line below (mdbullets)" })
	vim.keymap.set("n", "O", function()
		open_line(false)
	end, { buf = buf, desc = "Open line above (mdbullets)" })

	vim.keymap.set("i", "<CR>", function()
		if vim.bo[buf].filetype ~= "markdown" or vim.fn.pumvisible() ~= 0 then
			return api.nvim_feedkeys(cr_key, "ni", false)
		end
		local pos = api.nvim_win_get_cursor(0)
		local row, col = pos[1] - 1, pos[2]
		local line = get_line(buf, row)
		if col < #line or not can_continue(buf, line, row) then
			return api.nvim_feedkeys(cr_key, "ni", false)
		end
		guarded(buf, function(b, st)
			if is_empty_list_item(line) then
				local indent = line:match("^(%s*)") or ""
				api.nvim_buf_set_lines(b, row, row + 1, false, { indent })
				api.nvim_win_set_cursor(0, { row + 1, #indent })
				st.last_generated_row, st.last_generated_indent, st.indent_stack = nil, nil, nil
				return
			end
			local next_line, ordered = continuation(st, line)
			if not next_line then
				return api.nvim_feedkeys(cr_key, "ni", false)
			end
			insert_item(b, st, row + 1, next_line, ordered)
		end)
	end, { buf = buf, desc = "Continue or exit markdown list (mdbullets)" })

	api.nvim_create_autocmd("TextChangedI", {
		group = augroup,
		buf = buf,
		callback = function()
			if api.nvim_get_current_buf() == buf then
				guarded(buf, handle_indent_rotation, api.nvim_win_get_cursor(0)[1] - 1)
			end
		end,
	})
	api.nvim_create_autocmd("TextChanged", {
		group = augroup,
		buf = buf,
		callback = function()
			local deletion = state.deletion
			state.deletion = nil
			if
				not deletion
				or deletion.tick ~= api.nvim_buf_get_changedtick(buf)
				or api.nvim_get_current_buf() ~= buf
			then
				return
			end
			local undo = vim.fn.undotree()
			if undo.seq_cur >= undo.seq_last then
				guarded(buf, function()
					renumber_ordered_after_deletion(buf, deletion)
				end)
			end
		end,
	})
	api.nvim_create_autocmd({ "BufEnter", "InsertLeave" }, {
		group = augroup,
		buf = buf,
		callback = function()
			state.deletion = nil
			track_deletions(buf, state)
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = augroup,
		buf = buf,
		callback = function()
			buf_states[buf] = nil
		end,
	})
	local undo = table.concat({
		"execute 'silent! nunmap <buffer> o'",
		"execute 'silent! nunmap <buffer> O'",
		"execute 'silent! iunmap <buffer> <CR>'",
		"autocmd! liu/mdbullets * <buffer>",
	}, " | ")
	vim.b[buf].undo_ftplugin = vim.b[buf].undo_ftplugin and (vim.b[buf].undo_ftplugin .. " | " .. undo) or undo
end

api.nvim_create_autocmd("FileType", {
	group = augroup,
	callback = function(opts)
		if opts.match == "markdown" then
			setup_buf(opts.buf)
		elseif buf_states[opts.buf] then
			buf_states[opts.buf] = nil
		end
	end,
})
