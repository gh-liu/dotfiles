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
require("liu.lsp")
