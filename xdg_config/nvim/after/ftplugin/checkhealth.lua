vim.wo[0][0].foldmethod = "expr"
vim.wo[0][0].foldexpr = "(getline(v:lnum-1)=~'^======='?'>1':1)"
vim.wo[0][0].wrap = false
