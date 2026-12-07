vim.cmd.inoreabbrev("<buffer> packu nvim: pack update")
vim.b.undo_ftplugin = (vim.b.undo_ftplugin or "") .. " | iunabbrev <buffer> packu"
