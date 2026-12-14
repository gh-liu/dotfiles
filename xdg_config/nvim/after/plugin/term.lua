-- Terminal UX: `\ / `- split openers, terminal nav/quit maps, auto-hide statusline,
-- OSC 7 buffer-local :bcd, and OSC 133 shell prompt gutter signs.

-- Section: Open terminals and navigate in terminal mode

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
tnoremap <C-q> <C-\><C-n><cmd>quit<cr>
]])

local api = vim.api
local aug_term = api.nvim_create_augroup("liu.term", { clear = true })
local ns_term_prompt = api.nvim_create_namespace("liu.term.prompt")
local laststatus_save

-- Section: Manage terminal window presentation

local function is_current_terminal(buf)
	return api.nvim_get_current_buf() == buf
		and vim.fn.win_gettype() ~= "autocmd"
		and vim.bo[buf].buftype == "terminal"
end

api.nvim_create_autocmd({ "BufEnter", "TermOpen" }, {
	group = aug_term,
	callback = function(ev)
		if not is_current_terminal(ev.buf) then
			return
		end
		if ev.event == "TermOpen" then
			vim.wo[0][0].signcolumn = "auto"
			vim.cmd.startinsert()
		end
		if vim.o.laststatus ~= 0 then
			laststatus_save = vim.o.laststatus
			vim.o.laststatus = 0
		end
	end,
})

api.nvim_create_autocmd("BufLeave", {
	group = aug_term,
	callback = function(ev)
		if is_current_terminal(ev.buf) and laststatus_save ~= nil then
			vim.o.laststatus = laststatus_save
			laststatus_save = nil
		end
	end,
})

-- Section: Handle shell directory and prompt notifications

api.nvim_create_autocmd("TermRequest", {
	group = aug_term,
	desc = "Handle OSC 7 cwd and OSC 133 shell prompt marks",
	callback = function(ev)
		local seq = ev.data.sequence
		local path = seq:match("^\027%]7;file://[^/]*(/.*)$")
		if path then
			local dir = vim.uri.decode(path)
			if vim.fn.isdirectory(dir) == 0 then
				vim.notify("invalid dir: " .. dir, vim.log.levels.WARN)
				return
			end
			if api.nvim_buf_is_valid(ev.buf) then
				api.nvim_buf_call(ev.buf, function()
					vim.cmd.bcd(dir)
				end)
			end
			return
		end

		if seq:match("^\027%]133;A") then
			local lnum = ev.data.cursor and ev.data.cursor[1] ---@type integer?
			if not lnum or lnum < 1 then
				return
			end
			local row = lnum - 1
			if row >= api.nvim_buf_line_count(ev.buf) then
				return
			end
			api.nvim_buf_clear_namespace(ev.buf, ns_term_prompt, row, -1)
			api.nvim_buf_set_extmark(ev.buf, ns_term_prompt, row, 0, {
				sign_text = "∙",
				sign_hl_group = "SpecialChar",
			})
		end
	end,
})
