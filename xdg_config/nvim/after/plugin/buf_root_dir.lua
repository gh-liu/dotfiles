-- Directory navigation & auto-root:
--   cdc / cdu / cdr / cd-  window-local :lcd (file dir, parent, git root, previous)
--   cD                     tabpage-local :tcd to project root (also runs on VimEnter)
if vim.g.loaded_buf_root_dir ~= nil then
	return
end
vim.g.loaded_buf_root_dir = true

local default_markers = {
	".git",
	"go.mod",
	".nvimrc",
	".nvim.lua",
	".projections.json",
}

local function buf_root_dir(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
		return
	end
	return vim.fs.root(buf, { vim.b[buf].buf_root_dirs or default_markers })
end

local function chdir_to_root(root)
	vim.fn.chdir(root, "tabpage")
	vim.api.nvim_echo({ { "chdir to " .. root, "WarningMsg" } }, true, {})
end

-- Section: Window-local directory navigation

vim.keymap.set("n", "cdc", function()
	local name = vim.api.nvim_buf_get_name(0)
	local dir = name ~= "" and vim.fs.dirname(name) or ""
	if dir ~= "" and vim.fn.isdirectory(dir) == 1 then
		vim.cmd.lcd(dir)
	end
end, { desc = "lcd to current file directory" })
vim.keymap.set("n", "cdu", "<Cmd>lcd ..<CR>", { desc = "lcd to parent directory" })
vim.keymap.set("n", "cd-", "<Cmd>lcd -<CR>", { desc = "lcd to previous directory" })
vim.keymap.set("n", "cdr", function()
	local root = vim.fs.root(0, ".git")
	if root then
		vim.cmd.lcd(root)
	else
		vim.notify("Not inside a Git repository", vim.log.levels.WARN)
	end
end, { desc = "lcd to git root" })
-- Section: Tab-local project root

vim.keymap.set("n", "cD", function()
	local root = buf_root_dir()
	if root then
		chdir_to_root(root)
	end
end, { desc = "tcd to project root" })

vim.api.nvim_create_autocmd("VimEnter", {
	group = vim.api.nvim_create_augroup("liu/auto_root", { clear = true }),
	desc = "Find project root and chdir tabpage",
	once = true,
	callback = function()
		if vim.v.this_session ~= "" then
			return
		end
		local root = buf_root_dir(vim.api.nvim_get_current_buf())
		if root and root ~= vim.fn.getcwd(-1, 0) then
			chdir_to_root(root)
		end
	end,
})
