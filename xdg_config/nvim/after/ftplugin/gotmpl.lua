vim.bo.commentstring = "{{/* %s */}}"

vim.lsp.semantic_tokens.enable(false, { bufnr = 0 })
local undo = "setlocal commentstring< | lua vim.lsp.semantic_tokens.enable(true, { bufnr = 0 })"
vim.b.undo_ftplugin = vim.b.undo_ftplugin and (vim.b.undo_ftplugin .. " | " .. undo) or undo
