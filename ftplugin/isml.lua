vim.bo.commentstring = "<!-- %s -->"
vim.bo.shiftwidth = vim.bo.shiftwidth > 0 and vim.bo.shiftwidth or 2
vim.bo.expandtab = true
vim.bo.omnifunc = "v:lua.require'prophet.completion'.omnifunc"
