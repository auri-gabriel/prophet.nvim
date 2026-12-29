local t = dofile("tests/helpers.lua")
local api = vim.api
local root = t.fixture()
local base = root .. "/base/cartridge"
local app = root .. "/z_app/cartridge"
t.file(root .. "/dw.json", { '{"cartridgesPath":"z_app:base"}' })
local home = t.file(app .. "/controllers/Home.js", { "// hello", "server.append('Show',fn);", "server.get('One',fn);" })
t.file(base .. "/controllers/Home.js", { "server.get('Show',fn);" })
t.file(app .. "/controllers/Test.js", { "server.post('Send',fn);" })
t.file(root .. "/other/cartridge/scripts/other.js")
t.file(app .. "/scripts/customer.js")
t.file(app .. "/scripts/user.js")
local outside = t.file(root .. "/other-file")
assert(vim.uv.fs_symlink(outside, app .. "/controllers/leak"))
t.open(home)
t.index(root)

local function feed(keys)
	api.nvim_feedkeys(api.nvim_replace_termcodes(keys, true, false, true), "xt", false)
end
local function find(name)
	for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
		if line:find(name, 1, true) then
			return i
		end
	end
end
local function select(name)
	assert(
		vim.wait(200, function()
			return find(name) ~= nil
		end, 5),
		name
	)
	api.nvim_win_set_cursor(0, { find(name), 0 })
end
vim.cmd("ProphetExplorer")
t.eq("prophet-explorer", vim.bo.filetype)
assert(not vim.bo.modifiable)
assert(api.nvim_get_current_line():find("Home.js", 1, true))
assert(find("z_app") < find("base"))
assert(find("inactive"))
assert(not find("leak"))
assert(not find("user.js"))
feed("h")
assert(api.nvim_get_current_line():find("controllers", 1, true))
feed("h")
assert(not find("Home.js"))
select("scripts")
feed("<CR>")
assert(find("user.js"))
local original = vim.ui.input
vim.ui.input = function(_, callback)
	callback("generated")
end
feed("A")
vim.ui.input = original
select("generated")
assert(vim.uv.fs_stat(app .. "/scripts/generated"))
t.file(app .. "/scripts/added.js")
feed("r")
select("added.js")
feed("<CR>")
t.eq(app .. "/scripts/added.js", api.nvim_buf_get_name(0))
t.index(root)
vim.cmd("ProphetControllerTree Show")
assert(find("Home.js"))
assert(not find("Test.js"))
assert(not find("One"))
select("Show [append]")
feed("<CR>")
t.eq(home, api.nvim_buf_get_name(0))
t.eq(2, api.nvim_win_get_cursor(0)[1])
vim.cmd("ProphetControllerTree Nope")
assert(find("No matching controllers"))
feed("q")
t.eq(home, api.nvim_buf_get_name(0))
print("explorer tests passed")
