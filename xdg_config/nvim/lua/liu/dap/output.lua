local api = vim.api

local M = {}

local SCROLLBACK = 100000
local aug = api.nvim_create_augroup("liu/dap/output", { clear = true })

---@type integer?
local buf
---@type integer?
local chan
---@type integer?
local active_root_id
local session_alive = false
---@type table<integer, boolean>
local follow_wins = {}
local flush_scheduled = false

---@param session dap.Session?
---@return dap.Session?
local function root_session(session)
	local cur = session
	while cur and cur.parent do
		cur = cur.parent
	end
	return cur
end

---@param b integer
---@return integer
local function tail_line(b)
	local total = api.nvim_buf_line_count(b)
	local start = math.max(0, total - math.max(vim.o.lines, 100))
	local lines = api.nvim_buf_get_lines(b, start, total, false)
	for i = #lines, 1, -1 do
		if lines[i] ~= "" then
			return start + i
		end
	end
	return math.max(1, start)
end

---@param win integer
---@param b integer
local function configure_win(win, b)
	vim.wo[win][0].signcolumn = "no"
	vim.wo[win][0].foldcolumn = "0"
	vim.wo[win][0].number = false
	vim.wo[win][0].relativenumber = false
	pcall(api.nvim_win_set_cursor, win, { tail_line(b), 0 })
end

---@param b integer
local function mark_tail_wins(b)
	local tail = tail_line(b)
	for _, win in ipairs(vim.fn.win_findbuf(b)) do
		if api.nvim_win_is_valid(win) and api.nvim_win_get_cursor(win)[1] >= tail then
			follow_wins[win] = true
		end
	end
end

---@param b integer
local function flush_follow_wins(b)
	if flush_scheduled or not next(follow_wins) then
		return
	end
	flush_scheduled = true
	vim.schedule(function()
		flush_scheduled = false
		if buf ~= b or not api.nvim_buf_is_valid(b) then
			follow_wins = {}
			return
		end
		local tail = tail_line(b)
		local wins = follow_wins
		follow_wins = {}
		for win in pairs(wins) do
			if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == b then
				pcall(api.nvim_win_set_cursor, win, { tail, 0 })
			end
		end
	end)
end

---@param keep_open? boolean
---@return integer, integer?
local function create_buf(keep_open)
	local old_buf = (buf and api.nvim_buf_is_valid(buf)) and buf or nil
	local old_wins = old_buf and vim.fn.win_findbuf(old_buf) or {}
	local old_chan = chan

	local b = api.nvim_create_buf(false, true)
	vim.bo[b].bufhidden = "hide"
	local c = api.nvim_open_term(b, {})
	vim.bo[b].scrollback = SCROLLBACK
	vim.bo[b].filetype = "dap-output"

	if not keep_open then
		pcall(vim.fn.chanclose, c)
		c = nil
	end

	buf, chan, follow_wins, flush_scheduled = b, c, {}, false
	for _, win in ipairs(old_wins) do
		if api.nvim_win_is_valid(win) then
			api.nvim_win_set_buf(win, b)
			configure_win(win, b)
		end
	end
	if old_chan and old_chan > 0 then
		pcall(vim.fn.chanclose, old_chan)
	end
	if old_buf and api.nvim_buf_is_valid(old_buf) then
		pcall(api.nvim_buf_delete, old_buf, { force = true })
	end
	if not pcall(api.nvim_buf_set_name, b, "[dap-output]") then
		api.nvim_buf_set_name(b, ("[dap-output-%d]"):format(b))
	end

	api.nvim_buf_attach(b, false, {
		on_lines = function()
			if buf ~= b then
				return true
			end
			flush_follow_wins(b)
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = aug,
		buf = b,
		once = true,
		callback = function()
			if c and c > 0 then
				pcall(vim.fn.chanclose, c)
			end
			if buf == b then
				buf, chan, follow_wins, flush_scheduled = nil, nil, {}, false
			end
		end,
	})
	return b, c
end

---@return integer, integer
local function ensure_chan()
	if buf and api.nvim_buf_is_valid(buf) and chan and chan > 0 then
		return buf, chan
	end
	local b, c = create_buf(true)
	return b, assert(c)
end

---@param root dap.Session?
local function bind_session_close(root)
	if not (root and type(root.on_close) == "table") then
		return
	end
	local rid = root.id
	session_alive = true
	root.on_close["liu.dap.output"] = function()
		vim.schedule(function()
			if active_root_id == rid then
				session_alive = false
				if chan and chan > 0 then
					local c = chan
					chan = nil
					pcall(vim.fn.chanclose, c)
				end
			end
		end)
	end
end

---@param b integer
---@return integer[]
local function tab_wins(b)
	local wins = {}
	for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
		if api.nvim_win_get_buf(win) == b then
			wins[#wins + 1] = win
		end
	end
	return wins
end

---@return integer?
function M.buf()
	return (buf and api.nvim_buf_is_valid(buf)) and buf or nil
end

---@param wincmd? string
---@return integer
function M.open(wincmd)
	local b = M.buf()
	if not b then
		b = create_buf(session_alive)
	end
	local existing = tab_wins(b)
	if #existing > 0 then
		return existing[1]
	end

	local prev_win = api.nvim_get_current_win()
	vim.cmd(wincmd or "belowright split")
	local win = api.nvim_get_current_win()
	api.nvim_win_set_buf(win, b)
	configure_win(win, b)
	if api.nvim_win_is_valid(prev_win) then
		api.nvim_set_current_win(prev_win)
	end
	return win
end

---@return boolean
function M.close()
	local b = M.buf()
	if not b then
		return false
	end
	local closed = false
	for _, win in ipairs(tab_wins(b)) do
		if api.nvim_win_is_valid(win) and #api.nvim_tabpage_list_wins(0) > 1 then
			api.nvim_win_close(win, false)
			closed = true
		end
	end
	return closed
end

---@param wincmd? string
---@return integer?
function M.toggle(wincmd)
	if M.close() then
		return nil
	end
	return M.open(wincmd)
end

function M.clear()
	local b = M.buf()
	if not b then
		return
	end
	if chan and chan > 0 then
		mark_tail_wins(b)
		pcall(api.nvim_chan_send, chan, "\27c\27[3J")
		return
	end
	create_buf(session_alive)
end

---@param session dap.Session?
function M.reset(session)
	local root = root_session(session)
	local rid = root and root.id or nil
	if rid and rid == active_root_id then
		return
	end
	active_root_id = rid
	bind_session_close(root)
	M.clear()
end

---@param text string
function M.append(text)
	if type(text) ~= "string" or text == "" then
		return
	end
	local b, c = ensure_chan()
	mark_tail_wins(b)
	local normalized = text:gsub("\r?\n", "\r\n")
	api.nvim_chan_send(c, normalized)
end

---@param session dap.Session?
---@param body dap.OutputEvent?
function M.on_output(session, body)
	if type(body) ~= "table" or type(body.output) ~= "string" then
		return
	end
	if body.category == "telemetry" then
		return
	end
	if body.category == "stdout" or body.category == "stderr" then
		local root = root_session(session)
		local rid = root and root.id or nil
		if rid and active_root_id ~= rid then
			if active_root_id ~= nil then
				M.clear()
			end
			active_root_id = rid
		end
		bind_session_close(root)
		M.append(body.output)
		return
	end
	require("dap.repl").append(body.output, "$", { newline = false })
end

---@param dap table
function M.setup(dap)
	dap.defaults.fallback.on_output = M.on_output
	dap.listeners.before.initialize["liu.dap.output"] = function(session)
		if not session.parent then
			M.reset(session)
		end
	end
end

return M
