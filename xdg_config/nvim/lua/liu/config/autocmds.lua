local api = vim.api
local autocmd = api.nvim_create_autocmd

local function liu_augroup(name)
	return api.nvim_create_augroup("liu/" .. name, { clear = true })
end

local core_group = liu_augroup("core")
autocmd("VimResized", {
	group = core_group,
	command = "wincmd =",
})
autocmd("VimLeavePre", {
	desc = "Clear argument list before saving sessions",
	group = core_group,
	command = "%argdel",
})

local focus_group = liu_augroup("focus")
local function autosave(cmd)
	local prev_confirm = vim.go.confirm
	local prev_disable = vim.g.disable_autoformat
	vim.go.confirm = false
	-- Temporarily disable conform's format_on_save without using `noautocmd`,
	-- so BufWritePost (lint / LSP didSave) still runs normally.
	vim.g.disable_autoformat = true
	pcall(vim.cmd, cmd)
	vim.g.disable_autoformat = prev_disable
	vim.go.confirm = prev_confirm
end

autocmd("FocusLost", {
	desc = "Auto-save modified buffers without triggering autoformat",
	group = focus_group,
	callback = function()
		autosave("silent! lockmarks wall")
	end,
})
autocmd("BufHidden", {
	desc = "Auto-update readable buffers without triggering autoformat",
	group = focus_group,
	callback = function()
		if vim.bo.buftype == "" and vim.fn.filereadable(vim.fn.expand("%:p")) == 1 then
			autosave("silent lockmarks update")
		end
	end,
})

autocmd({ "CursorHold", "InsertEnter" }, {
	desc = "Clear search highlighting without injecting keys into CmdAtom",
	group = liu_augroup("nohlsearch"),
	-- Search state is restored after autocmds, so clear it outside the callback.
	callback = vim.schedule_wrap(function()
		vim.v.hlsearch = 0
	end),
})

autocmd({ "TextYankPost", "TextPutPost" }, {
	desc = "Highlight on operator",
	group = liu_augroup("hl_op"),
	callback = function(ev)
		local event = vim.v.event
		if event.regtype == "" or event.regname == "_" then
			return
		end
		local higroup
		if ev.event == "TextPutPost" then
			-- mini.operators "replace" uses temp register "x" -> @diff.delta
			higroup = event.regname == "x" and "@diff.delta" or "@diff.plus"
		end
		vim.hl.hl_op({
			higroup = higroup,
			timeout = vim.o.timeoutlen,
			priority = vim.hl.priorities.user + 111,
		})
	end,
})

local last_location_exclude_ft = { gitcommit = true, gitrebase = true }
autocmd("BufReadPost", {
	desc = "Go to the last location when opening a buffer",
	group = liu_augroup("last_location"),
	callback = function(args)
		if args.buf ~= api.nvim_get_current_buf() then
			return
		end
		if
			vim.bo[args.buf].buftype ~= ""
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
	group = liu_augroup("auto_create_dir"),
	callback = function(event)
		if event.match:match("^%w%w+://") then
			return
		end
		local file = vim.uv.fs_realpath(event.match) or event.match
		vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
	end,
})

autocmd("BufHidden", {
	desc = "Delete [No Name] buffers",
	group = liu_augroup("delete_noname_buffers"),
	callback = function(data)
		local buf = data.buf
		if data.file == "" and vim.bo[buf].buftype == "" and not vim.bo[buf].modified then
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
		end
	end,
})

autocmd("CursorHold", {
	desc = "Stop snippet when inactive",
	group = liu_augroup("snippet_stop"),
	callback = function()
		if vim.snippet.active() then
			vim.snippet.stop()
		end
	end,
})
