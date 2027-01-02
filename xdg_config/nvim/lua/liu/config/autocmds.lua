vim.cmd([[
augroup liu/core
	autocmd!
	autocmd VimResized * wincmd =
	autocmd VimLeavePre * %argdel
augroup END

augroup liu/last_location
	autocmd!
	autocmd BufReadPost * if str2nr(expand('<abuf>')) == bufnr('%')
				\ && &buftype ==# ''
				\ && !get(b:, 'disable_restore_cursor', 0)
				\ && &filetype !=# 'gitcommit' && &filetype !=# 'gitrebase'
				\ && line('.') == 1
				\ && line('''"') >= 1 && line('''"') <= line('$')
				\ | execute 'normal! g`"zvzz'
				\ | endif
augroup END
]])

local api = vim.api
local autocmd = api.nvim_create_autocmd

local function augroup(name)
	return api.nvim_create_augroup("liu/" .. name, { clear = true })
end

local function autosave(cmd)
	local confirm = vim.o.confirm
	vim.o.confirm = false
	local ok, err = pcall(vim.cmd, cmd)
	vim.o.confirm = confirm
	if not ok then
		error(err)
	end
end

local focus_group = augroup("focus")
autocmd("FocusLost", {
	group = focus_group,
	callback = function()
		autosave("silent! lockmarks wall")
	end,
})
autocmd("BufHidden", {
	group = focus_group,
	callback = function(ev)
		local buf = ev.buf
		if not api.nvim_buf_is_valid(buf) or not vim.bo[buf].modified or vim.bo[buf].buftype ~= "" then
			return
		end
		local path = api.nvim_buf_get_name(buf)
		if path == "" or vim.fn.filereadable(path) == 0 then
			return
		end
		api.nvim_buf_call(buf, function()
			autosave("silent! lockmarks update")
		end)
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
