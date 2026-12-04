vim.cmd([[
augroup liu.core
  autocmd!
  autocmd VimResized * wincmd =
augroup END
]])

local api = vim.api
local autocmd = api.nvim_create_autocmd
local augroup = api.nvim_create_augroup

---@param group_name string
local liu_augroup = function(group_name)
	return augroup("liu/" .. group_name, { clear = true })
end

local focus_group = liu_augroup("focus")
autocmd("FocusLost", {
	desc = "Auto-save modified buffers without triggering autoformat",
	group = focus_group,
	callback = function()
		local confirm = vim.go.confirm
		vim.g._liu_autosave = true
		vim.go.confirm = false
		pcall(vim.cmd, "silent! lockmarks wall")
		vim.go.confirm = confirm
		vim.g._liu_autosave = nil
	end,
})
autocmd("BufHidden", {
	desc = "Auto-update readable buffers without triggering autoformat",
	group = focus_group,
	callback = function()
		if vim.bo.buftype == "" and vim.fn.filereadable(vim.fn.expand("%:p")) == 1 then
			vim.g._liu_autosave = true
			pcall(vim.cmd, "silent lockmarks update")
			vim.g._liu_autosave = nil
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
			-- mini.operators "replace" uses temp register "x" → @diff.delta
			-- everything else (p/P, visual put, <C-r> paste) → @diff.plus
			higroup = event.regname == "x" and "@diff.delta" or "@diff.plus"
		end
		vim.hl.hl_op({
			higroup = higroup,
			timeout = vim.o.timeoutlen,
			priority = vim.hl.priorities.user + 111,
		})
	end,
})

-- last location {{{1
local last_location_exclude_ft = {
	gitcommit = true,
	gitrebase = true,
}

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
		then
			return
		end
		-- Stop if line is already specified (like during start with `nvim file +num`)
		if api.nvim_win_get_cursor(0)[1] > 1 then
			return
		end
		local mark_line = api.nvim_buf_get_mark(args.buf, [["]])[1]
		local n_lines = api.nvim_buf_line_count(args.buf)
		if not (1 <= mark_line and mark_line <= n_lines) then
			return
		end
		vim.cmd([[normal! g`"zvzz]])
	end,
})
-- }}}

autocmd("BufWritePre", {
	group = liu_augroup("auto_create_dir"),
	callback = function(event)
		if event.match:match("^%w%w+://") then
			return
		end
		---@diagnostic disable-next-line: undefined-field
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

-- vim: foldmethod=marker
