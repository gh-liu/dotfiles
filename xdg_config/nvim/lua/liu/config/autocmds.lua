local api = vim.api
local autocmd = api.nvim_create_autocmd
local function augroup(name)
	return api.nvim_create_augroup("liu/" .. name, { clear = true })
end

local core_group = augroup("core")
autocmd("VimResized", { group = core_group, command = "wincmd =" })
autocmd("VimLeavePre", { group = core_group, command = "%argdel", desc = "Clear argument list before saving sessions" })

local focus_group = augroup("focus")
local function autosave(cmd)
	local prev_confirm, prev_disable = vim.go.confirm, vim.g.disable_autoformat
	-- Disable conform's format_on_save without `noautocmd`, so BufWritePost still runs.
	vim.go.confirm, vim.g.disable_autoformat = false, true
	pcall(vim.cmd, cmd)
	vim.g.disable_autoformat, vim.go.confirm = prev_disable, prev_confirm
end
autocmd("FocusLost", {
	group = focus_group,
	desc = "Auto-save modified buffers without triggering autoformat",
	callback = function()
		autosave("silent! lockmarks wall")
	end,
})
autocmd("BufHidden", {
	group = focus_group,
	desc = "Auto-update readable buffers without triggering autoformat",
	callback = function()
		if vim.bo.buftype == "" and vim.fn.filereadable(vim.fn.expand("%:p")) == 1 then
			autosave("silent lockmarks update")
		end
	end,
})

autocmd({ "CursorHold", "InsertEnter" }, {
	group = augroup("nohlsearch"),
	desc = "Clear search highlighting without injecting keys into CmdAtom",
	callback = vim.schedule_wrap(function()
		vim.v.hlsearch = 0
	end),
})

autocmd({ "TextYankPost", "TextPutPost" }, {
	group = augroup("hl_op"),
	desc = "Highlight on operator",
	callback = function(ev)
		local event = vim.v.event
		if event.regtype == "" or event.regname == "_" then
			return
		end
		-- mini.operators "replace" uses temp register "x" -> @diff.delta
		local higroup = ev.event == "TextPutPost" and (event.regname == "x" and "@diff.delta" or "@diff.plus") or nil
		vim.hl.hl_op({ higroup = higroup, timeout = vim.o.timeoutlen, priority = vim.hl.priorities.user + 111 })
	end,
})

local last_location_exclude_ft = { gitcommit = true, gitrebase = true }
autocmd("BufReadPost", {
	group = augroup("last_location"),
	desc = "Go to the last location when opening a buffer",
	callback = function(args)
		if
			args.buf ~= api.nvim_get_current_buf()
			or vim.bo[args.buf].buftype ~= ""
			or vim.b[args.buf].disable_restore_cursor
			or last_location_exclude_ft[vim.bo[args.buf].filetype]
			or api.nvim_win_get_cursor(0)[1] > 1
		then
			return
		end
		local mark_line = api.nvim_buf_get_mark(args.buf, [["]])[1]
		if mark_line >= 1 and mark_line <= api.nvim_buf_line_count(args.buf) then
			vim.cmd([[normal! g`"zvzz]])
		end
	end,
})

autocmd("BufWritePre", {
	group = augroup("auto_create_dir"),
	callback = function(event)
		if event.match:match("^%w%w+://") then
			return
		end
		vim.fn.mkdir(vim.fn.fnamemodify(vim.uv.fs_realpath(event.match) or event.match, ":p:h"), "p")
	end,
})

autocmd("BufHidden", {
	group = augroup("delete_noname_buffers"),
	desc = "Delete [No Name] buffers",
	callback = function(data)
		local buf = data.buf
		if data.file ~= "" or vim.bo[buf].buftype ~= "" or vim.bo[buf].modified then
			return
		end
		vim.schedule(function()
			if
				api.nvim_buf_is_valid(buf)
				and vim.fn.bufwinnr(buf) == -1
				and api.nvim_buf_get_name(buf) == ""
				and vim.bo[buf].buftype == ""
				and not vim.bo[buf].modified
			then
				pcall(api.nvim_buf_delete, buf, {})
			end
		end)
	end,
})

autocmd("CursorHold", {
	group = augroup("snippet_stop"),
	desc = "Stop snippet when inactive",
	callback = function()
		if vim.snippet.active() then
			vim.snippet.stop()
		end
	end,
})
