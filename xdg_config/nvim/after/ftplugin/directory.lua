-- display directory path in win bar
vim.wo[0][0].statusline = "%#Directory#[dir]%* %f"
vim.bo[0].bufhidden = "delete"
