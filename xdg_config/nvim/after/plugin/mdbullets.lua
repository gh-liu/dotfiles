-- Markdown auto-bullet extension: intelligent list continuation for unordered, task,
-- and ordered lists (Insert newline, Tab/S-Tab rotation, o/O, and deletion renumbering).

local api = vim.api
local augroup = api.nvim_create_augroup("liu/mdbullets", { clear = true })

local BULLETS = { "-", "*", "+" }
local MAX_RENUMBER_LINES = 200
local DEBOUNCE_MS = 80

-- Per-buffer Lua state (avoids high-frequency vim.b bridge writes).
local buf_states = {}
local cmdatom_registered = false

local function get_line(buf, row)
	return api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
end

local function set_line_and_cursor(buf, row, text)
	api.nvim_buf_set_lines(buf, row, row + 1, false, { text })
	api.nvim_win_set_cursor(0, { row + 1, #text })
end

local function is_empty(line)
	return line:match("^%s*$") ~= nil
end

local function is_blocked(line)
	return line:match("^%s*```") ~= nil or line:match("^%s*>") ~= nil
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

local function is_list_item(line)
	return line:match("^%s*[-*+]%s+") ~= nil or line:match("^%s*%d+[%.%)]%s+") ~= nil
end

local function is_empty_list_item(line)
	return line:match("^%s*[-*+]%s*$") ~= nil
		or line:match("^%s*[-*+]%s+%[[ xX]%]%s*$") ~= nil
		or line:match("^%s*%d+[%.%)]%s*$") ~= nil
end

local function parse_unordered(line)
	return line:match("^(%s*)([-*+])%s+")
end

local function parse_ordered(line)
	return line:match("^(%s*)(%d+)([%.%)])%s+")
end

-- Indent stack tracks bullet rotation per indent level.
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

local function next_bullet(b)
	for i, v in ipairs(BULLETS) do
		if v == b then
			return BULLETS[(i % #BULLETS) + 1]
		end
	end
	return "-"
end

local function compute_unordered_bullet(stack, prev_len, cur_len, prev_bullet)
	set_stack_level(stack, prev_len, prev_bullet)
	local use
	if cur_len > prev_len then
		use = next_bullet(prev_bullet)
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
		if not line or is_empty(line) then
			break
		end
		local line_indent = line:match("^(%s*)")
		if #line_indent <= #indent then
			local ind, _, line_delim = parse_ordered(line)
			if not ind or ind ~= indent or line_delim ~= delim then
				break
			end
			local rest = line:gsub("^%s*%d+[%.%),]%s+", "")
			local new_line = indent .. num .. delim .. " " .. rest
			if new_line ~= line then
				api.nvim_buf_set_lines(buf, row, row + 1, false, { new_line })
			end
			num = num + 1
		end
		row, scanned = row + 1, scanned + 1
	end
end

local function run_bullets(buf, state)
	if api.nvim_get_current_buf() ~= buf then
		return
	end
	local row = api.nvim_win_get_cursor(0)[1] - 1
	local line = get_line(buf, row)
	if in_fenced_code(buf, row) then
		return
	end

	local last_row = state.last_row
	state.last_row = row
	local newline = last_row ~= nil and row > last_row

	-- Non-newline edit: adjust bullet marker after Tab / Shift-Tab indent change.
	if not newline then
		if state.last_generated_row == row and row > 0 then
			local prev = get_line(buf, row - 1)
			if not (is_blocked(line) or is_blocked(prev)) then
				local cur_indent, cur_bullet = line:match("^(%s*)([-*+])%s*")
				local prev_indent, prev_bullet = parse_unordered(prev)
				if cur_bullet and prev_bullet then
					state.indent_stack = state.indent_stack or {}
					local bullet = compute_unordered_bullet(state.indent_stack, #prev_indent, #cur_indent, prev_bullet)
					if bullet ~= cur_bullet then
						set_line_and_cursor(buf, row, cur_indent .. bullet .. line:sub(#cur_indent + 2))
					end
				end
			end
		end
		return
	end

	if not is_empty(line) or row <= 0 then
		return
	end
	local prev = get_line(buf, row - 1)
	if is_blocked(line) or is_blocked(prev) then
		return
	end

	-- Second newline on an empty list item: cancel the generated marker and exit list.
	if is_empty_list_item(prev) then
		local indent = prev:match("^(%s*)") or ""
		api.nvim_buf_set_lines(buf, row - 1, row + 1, false, { indent })
		api.nvim_win_set_cursor(0, { row, #indent })
		state.last_generated_row = nil
		state.indent_stack = nil
		state.last_row = row - 1
		return
	end

	-- Ordered list continuation.
	local o_indent, o_num, o_delim = parse_ordered(prev)
	if o_num then
		local next_num = tonumber(o_num) + 1
		set_line_and_cursor(buf, row, o_indent .. next_num .. o_delim .. " ")
		renumber_ordered(buf, row + 1, o_indent, o_delim, next_num + 1)
		state.last_generated_row = row
		return
	end

	-- Task list or unordered list continuation.
	local t_indent, t_bullet = prev:match("^(%s*)([-*+])%s+%[[ xX]%]%s+")
	local u_indent, u_bullet = t_indent, t_bullet
	if not u_bullet then
		u_indent, u_bullet = parse_unordered(prev)
	end
	if u_bullet then
		local cur_indent = line:match("^(%s*)") or ""
		state.indent_stack = state.indent_stack or {}
		local use = compute_unordered_bullet(state.indent_stack, #u_indent, #cur_indent, u_bullet)
		set_line_and_cursor(buf, row, cur_indent .. use .. (t_bullet and " [ ] " or " "))
		state.last_generated_row = row
	end
end

local function md_bullets(buf)
	local state = buf_states[buf]
	if not state or state.guard or not api.nvim_buf_is_valid(buf) then
		return
	end
	state.guard = true
	local ok, err = pcall(run_bullets, buf, state)
	state.guard = false
	if not ok then
		vim.notify("mdbullets: " .. tostring(err), vim.log.levels.DEBUG)
	end
end

local function handle_insert_enter(buf, row, state)
	local line_count = api.nvim_buf_line_count(buf)
	local is_open_line = state.last_normal_row ~= nil
		and state.last_normal_tick ~= nil
		and state.last_normal_line_count ~= nil
		and vim.b[buf].changedtick ~= state.last_normal_tick
		and line_count == state.last_normal_line_count + 1
		and (row == state.last_normal_row or row == state.last_normal_row + 1)
	if not is_open_line or row < 0 or not is_empty(get_line(buf, row)) then
		return
	end

	local prev = get_line(buf, row - 1)
	if not is_list_item(prev) or in_fenced_code(buf, row) then
		return
	end
	pcall(vim.cmd, "undojoin")
	state.last_row = row - 1
	md_bullets(buf)
	vim.schedule(function()
		if api.nvim_get_current_buf() == buf and api.nvim_win_get_cursor(0)[1] - 1 == row then
			api.nvim_win_set_cursor(0, { row + 1, #get_line(buf, row) })
		end
	end)
end

local function renumber_ordered_after_deletion(buf, row)
	if row < 0 or in_fenced_code(buf, row) then
		return
	end
	local cur_indent, cur_num, cur_delim = parse_ordered(get_line(buf, row))
	if not cur_num then
		return
	end
	local prev = row > 0 and get_line(buf, row - 1) or ""
	local prev_indent, prev_num, prev_delim = parse_ordered(prev)
	if prev_num and prev_indent == cur_indent and prev_delim == cur_delim then
		local expected = tonumber(prev_num) + 1
		if tonumber(cur_num) > expected then
			pcall(vim.cmd, "undojoin")
			renumber_ordered(buf, row, cur_indent, cur_delim, expected)
		end
	elseif row == 0 and tonumber(cur_num) > 1 then
		pcall(vim.cmd, "undojoin")
		renumber_ordered(buf, row, cur_indent, cur_delim, 1)
	end
end

local function cancel_debounce(state)
	local timer = state and state.timer
	if timer then
		if not timer:is_closing() then
			timer:stop()
			timer:close()
		end
		state.timer = nil
	end
end

local function remember_normal_state(buf, state)
	if api.nvim_buf_is_valid(buf) then
		state.last_normal_row = api.nvim_win_get_cursor(0)[1] - 1
		state.last_normal_tick = vim.b[buf].changedtick
		state.last_normal_line_count = api.nvim_buf_line_count(buf)
	end
end

local function ensure_cmdatom()
	if cmdatom_registered then
		return
	end
	cmdatom_registered = true
	api.nvim_create_autocmd("CmdAtom", {
		group = augroup,
		callback = function(ev)
			local state = buf_states[ev.buf]
			if not state or (ev.data and ev.data.type == "insert") then
				return
			end
			if api.nvim_get_current_buf() == ev.buf then
				remember_normal_state(ev.buf, state)
			end
		end,
	})
end

local function setup_buf(buf)
	if buf_states[buf] then
		return
	end
	ensure_cmdatom()
	local state = { line_count = api.nvim_buf_line_count(buf) }
	buf_states[buf] = state

	api.nvim_create_autocmd("InsertEnter", {
		group = augroup,
		buffer = buf,
		callback = function()
			if api.nvim_get_current_buf() == buf then
				local row = api.nvim_win_get_cursor(0)[1] - 1
				state.last_row = row
				handle_insert_enter(buf, row, state)
			end
		end,
	})
	api.nvim_create_autocmd("TextChangedI", {
		group = augroup,
		buf = buf,
		callback = function()
			cancel_debounce(state)
			state.timer = vim.defer_fn(function()
				state.timer = nil
				if api.nvim_buf_is_valid(buf) and api.nvim_get_mode().mode:sub(1, 1) == "i" then
					md_bullets(buf)
				end
			end, DEBOUNCE_MS)
		end,
	})
	api.nvim_create_autocmd("TextChanged", {
		group = augroup,
		buf = buf,
		callback = function()
			local prev_count = state.line_count
			state.line_count = api.nvim_buf_line_count(buf)
			if api.nvim_get_current_buf() ~= buf or state.line_count >= prev_count then
				return
			end
			local undo = vim.fn.undotree()
			if undo.seq_cur < undo.seq_last then
				return
			end
			renumber_ordered_after_deletion(buf, api.nvim_win_get_cursor(0)[1] - 1)
		end,
	})
	api.nvim_create_autocmd({ "BufEnter", "InsertLeave" }, {
		group = augroup,
		buf = buf,
		callback = function(opts)
			state.line_count = api.nvim_buf_line_count(buf)
			if opts.event == "InsertLeave" then
				cancel_debounce(state)
			end
			if api.nvim_get_current_buf() == buf then
				remember_normal_state(buf, state)
			end
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = augroup,
		buf = buf,
		callback = function()
			cancel_debounce(state)
			buf_states[buf] = nil
		end,
	})

	if api.nvim_get_current_buf() == buf then
		remember_normal_state(buf, state)
	end
end

api.nvim_create_autocmd("FileType", {
	group = augroup,
	pattern = "markdown",
	callback = function(opts)
		setup_buf(opts.buf)
	end,
})
