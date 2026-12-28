if vim.fn.has("nvim-0.14") == 0 then
	vim.notify("Need nvim 0.14 or bigger", vim.log.levels.ERROR)
	return
end

vim.loader.enable()

vim.cmd.colorscheme("nord")
vim.g.mapleader = " "
vim.g.maplocalleader = " "

local config_dir = vim.fn.stdpath("config")
vim.cmd.source(config_dir .. "/lua/liu/config/keymaps.vim")
vim.cmd.source(config_dir .. "/lua/liu/config/commands.vim")
require("liu.config.options")
require("liu.config.autocmds")
require("liu.pack")
require("liu.diagnostics")

-- Defer LSP stack until a file is opened or after UI startup settles.
local lsp_loaded = false
local function load_lsp()
	if lsp_loaded then
		return
	end
	lsp_loaded = true
	require("liu.lsp")
end

local lsp_boot = vim.api.nvim_create_augroup("liu/lsp_boot", { clear = true })
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "FileType" }, {
	group = lsp_boot,
	once = true,
	callback = load_lsp,
})
vim.api.nvim_create_autocmd("UIEnter", {
	group = lsp_boot,
	once = true,
	callback = function()
		vim.schedule(load_lsp)
	end,
})
