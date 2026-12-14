-- Terminal UX: `\ / `- split openers, terminal nav/quit maps, auto-hide statusline,
-- OSC 7 buffer-local :bcd, and OSC 133 shell prompt gutter signs.
if vim.g.loaded_term ~= nil then
	return
end
vim.g.loaded_term = true

-- Section: Open terminals and navigate in terminal mode

vim.keymap.set("n", "`\\", "<cmd>vsplit | term<cr>", { desc = "Open terminal in vertical split" })
vim.keymap.set("n", "`-", "<cmd>bo split | term<cr>", { desc = "Open terminal in bottom split" })

for _, map in ipairs({
	{ "jk", [[<C-\><C-n>]], "Exit terminal mode" },
	{ "<Esc>", [[<C-\><C-n>]], "Exit terminal mode" },
	{ "<C-p>", "<Up>", "Terminal previous history" },
	{ "<C-n>", "<Down>", "Terminal next history" },
	{ "<C-f>", "<Right>", "Terminal cursor right" },
	{ "<C-b>", "<Left>", "Terminal cursor left" },
	{ "<C-a>", "<Home>", "Terminal line start" },
	{ "<C-e>", "<End>", "Terminal line end" },
	{ "<C-q>", [[<C-\><C-n><cmd>quit<cr>]], "Quit terminal window" },
}) do
	vim.keymap.set("t", map[1], map[2], { desc = map[3] })
end

local api = vim.api
local aug_term = api.nvim_create_augroup("liu/term", { clear = true })
local ns_term_prompt = api.nvim_create_namespace("liu/term/prompt")
local laststatus_save

-- Section: Manage terminal window presentation

local function is_current_terminal(buf)
	return api.nvim_get_current_buf() == buf
		and vim.fn.win_gettype() ~= "autocmd"
		and vim.bo[buf].buftype == "terminal"
		and vim.b[buf].terminal_job_id ~= nil
end

local function restore_laststatus()
	if laststatus_save ~= nil then
		vim.o.laststatus = laststatus_save
		laststatus_save = nil
	end
end

local function sync_terminal_chrome(buf)
	if not is_current_terminal(buf) then
		return restore_laststatus()
	end
	if vim.fn.winnr("$") == 1 then
		if vim.o.laststatus ~= 0 then
			laststatus_save = vim.o.laststatus
			vim.o.laststatus = 0
		end
	else
		restore_laststatus()
		vim.wo[0][0].statusline = " "
	end
end

api.nvim_create_autocmd({ "BufEnter", "TermOpen", "WinEnter" }, {
	group = aug_term,
	callback = function(ev)
		if ev.event == "TermOpen" and is_current_terminal(ev.buf) then
			vim.wo[0][0].signcolumn = "auto"
			vim.cmd.startinsert()
		end
		sync_terminal_chrome(ev.buf)
	end,
})

api.nvim_create_autocmd("WinNew", {
	group = aug_term,
	callback = restore_laststatus,
})

api.nvim_create_autocmd("BufLeave", {
	group = aug_term,
	callback = function(ev)
		if is_current_terminal(ev.buf) then
			restore_laststatus()
		end
	end,
})

-- Section: Handle shell directory and prompt notifications

api.nvim_create_autocmd("TermRequest", {
	group = aug_term,
	desc = "Handle OSC 7 cwd and OSC 133 shell prompt marks",
	callback = function(ev)
		if not api.nvim_buf_is_valid(ev.buf) then
			return
		end
		local seq = ev.data.sequence
		local path = seq:match("^\027%]7;file://[^/]*(/.*)$")
		if path then
			local dir = vim.uri.decode(path)
			if vim.fn.isdirectory(dir) == 0 then
				vim.notify("invalid dir: " .. dir, vim.log.levels.WARN)
				return
			end
			api.nvim_buf_call(ev.buf, function()
				vim.cmd.bcd(dir)
			end)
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
