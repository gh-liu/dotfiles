-- Unimpaired-style UI/option toggles: yuq (quickfix), yoe (loclist), yoz (foldmethod), and yo{s,w,d,h,l,p,i,f}.
if vim.g.loaded_youmaps ~= nil then
	return
end
vim.g.loaded_youmaps = true

vim.keymap.set("n", "yuq", function()
	local tab = vim.fn.tabpagenr()
	for _, win in ipairs(vim.fn.getwininfo()) do
		if win.tabnr == tab and win.quickfix == 1 and win.loclist == 0 then
			return vim.cmd.cclose()
		end
	end
	vim.cmd.copen()
end, { desc = "Toggle quickfix window" })

vim.keymap.set("n", "yoe", function()
	if vim.fn.getloclist(0, { winid = 0 }).winid ~= 0 then
		vim.cmd.lclose()
	else
		vim.cmd.lopen()
	end
end, { desc = "Toggle location list window" })

local foldmethods = { "manual", "indent", "expr", "marker", "syntax", "diff" }
vim.keymap.set("n", "yoz", function()
	local idx = vim.fn.index(foldmethods, vim.wo.foldmethod) + 1
	vim.wo[0][0].foldmethod = foldmethods[(idx % #foldmethods) + 1]
	vim.cmd("setlocal foldmethod?")
end, { desc = "Cycle foldmethod" })

vim.keymap.set("n", "yod", function()
	vim.cmd(vim.wo.diff and "diffoff" or "diffthis")
	vim.cmd("setlocal diff?")
end, { desc = "Toggle diff mode" })

vim.keymap.set("n", "yop", function()
	if not vim.wo.previewwindow then
		vim.cmd.pclose()
	end
	vim.wo[0][0].previewwindow = not vim.wo.previewwindow
	vim.cmd("setlocal previewwindow?")
end, { desc = "Toggle previewwindow" })

for key, spec in pairs({
	s = { "setlocal", "spell" },
	w = { "setlocal", "wrap" },
	l = { "setlocal", "list" },
	f = { "setlocal", "winfixbuf" },
	h = { "set", "hlsearch" },
	i = { "set", "ignorecase" },
}) do
	vim.keymap.set("n", "yo" .. key, ("<cmd>%s %s! | %s %s?<cr>"):format(spec[1], spec[2], spec[1], spec[2]), {
		desc = "Toggle " .. spec[2],
	})
end
