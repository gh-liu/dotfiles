-- Unimpaired-style UI/option toggles: yuq (quickfix), yoz (foldmethod), and yo{s,w,d,h,l,p,i,f}.
vim.keymap.set("n", "yuq", function()
	local tab = vim.fn.tabpagenr()
	for _, win in ipairs(vim.fn.getwininfo()) do
		if win.tabnr == tab and win.quickfix == 1 and win.loclist == 0 then
			vim.cmd("cclose")
			return
		end
	end
	vim.cmd("copen")
end, { desc = "Toggle quickfix window" })

vim.keymap.set("n", "yoz", function()
	local option_name = "foldmethod"
	local option_values = { "manual", "indent", "expr", "marker", "syntax", "diff" }

	local option_value = vim.api.nvim_get_option_value(option_name, { scope = "local" })
	local idx = 0
	for i, value in ipairs(option_values) do
		if option_value == value then
			idx = i
		end
	end
	local idx1 = idx % #option_values + 1
	vim.api.nvim_set_option_value(option_name, option_values[idx1], { scope = "local" })
	vim.cmd([[setlocal ]] .. option_name .. "?")
end, { desc = "Cycle foldmethod" })

local toggle_local = function(key, option)
	vim.keymap.set("n", "yo" .. key, string.format("<cmd>setlocal %s! | setlocal %s?<cr>", option, option), {
		desc = "Toggle local " .. option,
	})
end
local toggle_global = function(key, option)
	vim.keymap.set("n", "yo" .. key, string.format("<cmd>set %s! | set %s?<cr>", option, option), {
		desc = "Toggle global " .. option,
	})
end

toggle_local("s", "spell")
toggle_local("w", "wrap")
vim.keymap.set("n", "yod", function()
	if vim.wo.diff then
		vim.cmd("diffoff")
	else
		vim.cmd("diffthis")
	end
	vim.cmd("setlocal diff?")
end, { desc = "Toggle diff mode" })
toggle_global("h", "hlsearch")
toggle_local("l", "list")
vim.keymap.set("n", "yop", function()
	if vim.wo.previewwindow then
		vim.wo[0][0].previewwindow = false
	else
		vim.cmd("pclose")
		vim.wo[0][0].previewwindow = true
	end
	vim.cmd("setlocal previewwindow?")
end, { desc = "Toggle previewwindow" })
toggle_global("i", "ignorecase")
toggle_local("f", "winfixbuf")
