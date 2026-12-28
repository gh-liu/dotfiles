vim.cmd([[
augroup liu/core
	autocmd!
	autocmd VimResized * wincmd =
	autocmd VimLeavePre * %argdel
augroup END

function! s:Autosave(cmd) abort
	let l:confirm = &confirm
	set noconfirm
	try
		execute a:cmd
	finally
		let &confirm = l:confirm
	endtry
endfunction

augroup liu/focus
	autocmd!
	autocmd FocusLost * call s:Autosave('silent! lockmarks wall')
	autocmd BufHidden * if &buftype ==# '' && filereadable(expand('%:p')) | call s:Autosave('silent lockmarks update') | endif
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
