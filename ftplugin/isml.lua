if vim.b.did_ftplugin then
	return
end
vim.b.did_ftplugin = 1
vim.bo.commentstring = "<iscomment>%s</iscomment>"
if vim.bo.omnifunc == "" then
	vim.bo.omnifunc = "v:lua.require'prophet.completion'.omnifunc"
end
vim.b.undo_ftplugin = "setlocal commentstring< omnifunc<"
