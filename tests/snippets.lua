local t = dofile("tests/helpers.lua")
local snippets = require("prophet.snippets")
local api = vim.api
local function test(ft)
	local buf = t.buffer({ "" })
	vim.bo[buf].filetype = ft
	local catalog = snippets.catalog(buf)
	local keys = vim.tbl_keys(catalog)
	table.sort(keys)
	for _, name in ipairs(keys) do
		vim.snippet.stop()
		api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
		api.nvim_win_set_cursor(0, { 1, 0 })
		assert(snippets.expand(name), name)
		local result = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
		assert(#result > 0 and not result:find("${%d"), name .. " " .. result)
	end
	vim.snippet.stop()
	return #keys
end
t.eq(144, test("isml"))
t.eq(378, test("javascript"))
local b = t.buffer({ "reqURLUtils" })
vim.bo[b].filetype = "dwscript"
api.nvim_win_set_cursor(0, { 1, 10 })
vim.cmd("ProphetSnippet reqURLUtils")
t.eq("var URLUtils = require('dw/web/URLUtils');", api.nvim_get_current_line())
vim.snippet.stop()
api.nvim_buf_set_lines(b, 0, -1, false, { "<isif" })
vim.bo[b].filetype = "isml"
api.nvim_win_set_cursor(0, { 1, 4 })
vim.cmd("ProphetSnippet isif")
t.eq('<isif condition="">', api.nvim_buf_get_lines(b, 0, 1, false)[1])
assert(vim.snippet.active({ direction = 1 }))
vim.snippet.stop()
api.nvim_buf_set_lines(b, 0, -1, false, { "    <isprint" })
api.nvim_win_set_cursor(0, { 1, 11 })
vim.cmd("ProphetSnippet isprint")
assert(vim.startswith(api.nvim_get_current_line(), "    <isprint "), api.nvim_get_current_line())
vim.snippet.stop()
local before = api.nvim_buf_get_lines(b, 0, -1, false)
assert(not snippets.expand("invalid"))
t.eq(before, api.nvim_buf_get_lines(b, 0, -1, false))
print("snippet tests passed")
