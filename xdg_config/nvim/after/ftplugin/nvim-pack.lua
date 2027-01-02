vim.wo[0][0].foldmethod = "expr"
vim.wo[0][0].foldexpr = "getline(v:lnum)=~'^# ' ? '>1' : getline(v:lnum)=~'^## ' ? '>2' : '='"
local undo = "setlocal foldmethod< foldexpr<"
vim.b.undo_ftplugin = vim.b.undo_ftplugin and (vim.b.undo_ftplugin .. " | " .. undo) or undo
