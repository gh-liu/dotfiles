vim.cmd([[
nnoremap `\ <cmd> vsplit <bar> term <cr>
nnoremap `- <cmd> bo split  <bar> term <cr>

tnoremap jk <C-\><C-n>
tnoremap <esc> <C-\><C-n>
tnoremap <C-p> <Up>
tnoremap <C-n> <Down>
tnoremap <C-f> <Right>
tnoremap <C-b> <Left>
tnoremap <C-a> <Home>
tnoremap <C-e> <End>
tnoremap <C-q> <C-\><C-n>:quit<cr>
]])

local aug_term = vim.api.nvim_create_augroup("liu.term", { clear = true })
local function is_current_terminal(buf)
	return vim.api.nvim_get_current_buf() == buf
		and vim.fn.win_gettype() ~= "autocmd"
		and vim.bo[buf].buftype == "terminal"
end

vim.api.nvim_create_autocmd({ "BufEnter", "TermOpen" }, {
	group = aug_term,
	callback = function(ev)
		if not is_current_terminal(ev.buf) then
			return
		end
		if ev.event == "TermOpen" then
			vim.wo[0][0].statusline = "%{get(b:,'term_title','')}"
			vim.wo[0][0].signcolumn = "auto"
			vim.cmd.startinsert()
		end
		if vim.o.laststatus ~= 0 then
			vim.g.laststatus_save = vim.o.laststatus
			vim.o.laststatus = 0
		end
	end,
})
vim.api.nvim_create_autocmd("BufLeave", {
	group = aug_term,
	callback = function(ev)
		if is_current_terminal(ev.buf) and vim.g.laststatus_save ~= nil then
			vim.o.laststatus = vim.g.laststatus_save
			vim.g.laststatus_save = nil
		end
	end,
})

vim.api.nvim_create_autocmd("TermRequest", {
	group = aug_term,
	desc = "Handles OSC 7 dir change requests",
	callback = function(ev)
		local path = ev.data.sequence:match("^\027%]7;file://[^/]*(/.*)$")
		if not path then
			return
		end
		-- OSC 7 supplies a local directory path; the shell may include its hostname.
		local dir = vim.uri_decode(path)
		if vim.fn.isdirectory(dir) == 0 then
			vim.notify("invalid dir: " .. dir, vim.log.levels.WARN)
			return
		end
		vim.b[ev.buf].osc7_dir = dir
		if vim.api.nvim_get_current_buf() == ev.buf then
			vim.cmd.lcd(dir)
		end
	end,
})

local ns_term_prompt = vim.api.nvim_create_namespace("liu.term.prompt")
local aug_term_prompt = vim.api.nvim_create_augroup("liu.term.prompt", { clear = true })
vim.api.nvim_create_autocmd("TermRequest", {
	group = aug_term_prompt,
	callback = function(ev)
		if string.match(ev.data.sequence, "^\027%]133;A") then
			-- OSC 133: shell-prompt
			local lnum = ev.data.cursor and ev.data.cursor[1] ---@type integer?
			if not lnum or lnum < 1 then
				return
			end
			local row = lnum - 1
			if row >= vim.api.nvim_buf_line_count(ev.buf) then
				return
			end
			-- Clean up stale extmarks at or below the new prompt line
			-- (e.g., after `clear`, the cursor jumps back and old marks become invalid)
			local marks = vim.api.nvim_buf_get_extmarks(ev.buf, ns_term_prompt, { row, 0 }, -1, {})
			for _, mark in ipairs(marks) do
				vim.api.nvim_buf_del_extmark(ev.buf, ns_term_prompt, mark[1])
			end
			vim.api.nvim_buf_set_extmark(ev.buf, ns_term_prompt, row, 0, {
				sign_text = "∙",
				sign_hl_group = "SpecialChar",
			})
		end
	end,
})
