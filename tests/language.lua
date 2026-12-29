local t = dofile("tests/helpers.lua")
local completion = require("prophet.completion")
local navigation = require("prophet.navigation")
local api = vim.api
local root = t.fixture()
local app = root .. "/z_app/cartridge/"
local base = root .. "/a_base/cartridge/"
local template = "templates/default/home/banner.isml"
local script = "scripts/products/find.js"
local bundle = "templates/resources/messages.properties"
t.file(root .. "/dw.json", { '{"cartridgesPath":"z_app:a_base"}' })
t.file(app .. template, { "<isprint value='app'/>" })
t.file(base .. template)
t.file(app .. script)
t.file(base .. script)
t.file(app .. "scripts/basket/main.js")
t.file(app .. "scripts/util/package.json", { '{"main":"index.js"}' })
t.file(app .. "scripts/util/index.js")
t.file(app .. "scripts/price.json", { "{}" })
t.file(app .. "scripts/price.js")
t.file(app .. "scripts/file.test.js")
t.file(app .. bundle, { "# comment", "home.title = Custom title" })
t.file(base .. bundle, { "home.title=Base title", "subtitle=Subtitle" })
t.file(app .. "templates/resources/customer.properties", { "home.other=Another", "name=Test" })
t.file(app .. "templates/default/util/modules.isml", { '<ismodule name="card"', ' template="home/banner" />' })
local controller = t.file(
	app .. "controllers/Home.js",
	{ "server.append('Show', fn);", "server.get('Custom',fn);", "server.extend(module.superModule);" }
)
local source = t.file(base .. "controllers/Home.js", {
	"server.get('Show', fn);",
	"res.render('home/banner');",
	"var a = require('*/cartridge/scripts/products/find');",
	"var b = require('~/cartridge/scripts/products/find');",
	"var text = Resource.msgf(",
	"    'home.title', 'messages', null, URLUtils.https('Home-Show'));",
	"ISML.renderTemplate('/home/banner.isml');",
	"var c = require('z_app/cartridge/scripts/util');",
	"var d = require('../scripts/products/find');",
	"// res.render('home/banner');",
	"res.render('home/' + name);",
	"require('../../../../outside');",
	"require('*/cartridge/scripts/price.json');",
	"require('*/cartridge/scripts/file.test');",
	"require('dw/web/URLUtils');",
})
local page = t.file(base .. "templates/default/test.isml", {
	"<isinclude",
	' template="home/banner"/>',
	"<isprint value=\"${Resource.msg('home.title', 'messages', null)}\"/>",
	"<iscard/>",
	'<isscript>var u = URLUtils.abs("Home-Show");</isscript>',
	'<!-- <isinclude template="home/banner" /> -->',
})
t.file(root .. "/outside.js")
t.index(root)
local function jump(from, line, match, path, lnum)
	local buf = t.open(from)
	local col = assert(api.nvim_buf_get_lines(buf, line - 1, line, false)[1]:find(match, 1, true))
	api.nvim_win_set_cursor(0, { line, col - 1 })
	local target, err = navigation.goto_reference()
	t.eq(path, target, match .. " " .. tostring(err))
	t.eq(path or from, api.nvim_buf_get_name(0))
	if lnum then
		t.eq(lnum, api.nvim_win_get_cursor(0)[1])
	end
end
jump(source, 2, "banner", app .. template)
jump(source, 3, "find", app .. script)
jump(source, 4, "find", base .. script)
jump(source, 6, "title", app .. bundle, 2)
jump(source, 6, "Home-", controller, 1)
jump(source, 7, "home", app .. template)
jump(source, 8, "util", app .. "scripts/util/index.js")
jump(source, 9, "products", base .. script)
jump(source, 10, "home", nil)
jump(source, 11, "home", nil)
jump(source, 12, "outside", nil)
jump(source, 13, "price", app .. "scripts/price.json")
jump(source, 14, "file", app .. "scripts/file.test.js")
jump(source, 15, "URL", nil)
t.eq("Salesforce Commerce Cloud API\ndw.web.URLUtils", navigation.hover())
jump(page, 2, "banner", app .. template)
jump(page, 3, "msg", app .. bundle, 2)
jump(page, 4, "card", app .. template)
jump(page, 5, "abs", controller, 1)
jump(page, 6, "banner", nil)
jump(controller, 1, "Show", source, 1)
jump(controller, 3, "super", source)
local function references(file, line, match)
	local buf = t.open(file)
	local col = api.nvim_buf_get_lines(buf, line - 1, line, false)[1]:find(match, 1, true)
	api.nvim_win_set_cursor(0, { line, col - 1 })
	vim.fn.setqflist({}, " ", { title = "Waiting", items = {} })
	vim.cmd("ProphetReferences")
	assert(vim.wait(1000, function()
		return vim.fn.getqflist({ title = 1 }).title == "Prophet references"
	end, 5))
	local list = vim.fn.getqflist()
	vim.cmd("cclose")
	return list
end
t.eq(2, #references(source, 1, "Show"))
t.eq(2, #references(page, 3, "messages"))
t.eq(2, #references(app .. bundle, 2, "title"))
t.eq(5, #references(app .. template, 1, "isprint"))
t.eq(1, #references(source, 3, "products"))
t.eq(2, #references(source, 4, "products"))
t.open(source)
api.nvim_win_set_cursor(0, { 6, 8 })
t.eq("home.title = Custom title\nz_app/cartridge/" .. bundle .. ":2", navigation.hover())
api.nvim_win_set_cursor(0, { 6, 52 })
t.eq("Home-Show [append]\nz_app/cartridge/controllers/Home.js:1", navigation.hover())
t.eq("Home-Show", navigation.symbols(0)[1].name)
t.open(controller)
local edit_buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(edit_buf, -1, -1, false, { "URLUtils.url('Home-Show');" })
local start, items = completion.complete(edit_buf, 1, 16)
t.eq(15, start)
t.eq(1, #items)
t.eq("Show", items[1].word)
api.nvim_buf_set_lines(edit_buf, 0, 1, false, { "server.append('',fn);" })
local _, all = completion.complete(edit_buf, 1, 15)
t.eq(1, #all)
t.eq("Show", all[1].word)
api.nvim_buf_set_lines(edit_buf, 0, 1, false, { "server.append('Show', fn);" })
local hidden = vim.o.hidden
vim.o.hidden = true
t.eq(3, #references(page, 5, "Home-Show"))
vim.cmd("buffer " .. edit_buf)
vim.cmd("silent edit!")
vim.o.hidden = hidden
t.open(app .. bundle)
api.nvim_buf_set_lines(0, 1, 2, false, { "home.title=Changed" })
vim.cmd("silent write")
t.eq("Changed", t.index(root).bundles.messages["home.title"].value)
local stale = t.file(app .. "scripts/stale.js")
vim.cmd("ProphetRefresh")
local saved = t.index(root)
assert(vim.uv.fs_unlink(stale))
assert(vim.uv.fs_symlink(root .. "/outside.js", stale))
assert(
	not require("prophet.references").resolve(
		saved,
		{ static = true, kind = "module", value = "*/cartridge/scripts/stale" },
		source
	)
)
local temp = t.buffer({}, app .. "controllers/Other.js")
local function suggestions(marked)
	local pos = assert(marked:find("|", 1, true))
	local line = marked:gsub("|", "")
	api.nvim_buf_set_lines(temp, 0, -1, false, { line })
	local start, items = completion.complete(temp, 1, pos - 1)
	local words = vim.tbl_map(function(item)
		return item.word
	end, items)
	return words, start
end
t.eq({ "dw/web/URLUtils" }, suggestions("require('dw/web/URLU|')"))
t.eq({ "*/cartridge/scripts/products/find" }, suggestions("require('*/cartridge/scripts/products/|')"))
t.eq({ "*/scripts/products/find" }, suggestions("require('*/scripts/products/f|')"))
t.eq({ "~/cartridge/scripts/products/find" }, suggestions("require('~/cartridge/scripts/products/|')"))
t.eq({ "home/banner" }, suggestions('res.render("home/|")'))
t.eq({ "home.title" }, suggestions("Resource.msgf('home.|','messages',null)"))
t.eq({ "messages" }, suggestions("Resource.msg('home.title','me|',null)"))
t.eq({ "Home-Custom", "Home-Show" }, suggestions("URLUtils.http('Home-|')"))
t.eq({ "append" }, suggestions("server.ap|"))
t.eq({}, suggestions("/* require('dw/|') */"))
t.eq({}, suggestions("URLUtils.no('Home-|')"))
t.eq({ "'Home-Custom'", "'Home-Show'" }, suggestions("URLUtils.url(|)"))
api.nvim_buf_set_name(temp, app .. "controllers/Preview.isml")
vim.bo[temp].filetype = "isml"
t.eq({ "iscard" }, suggestions("<iscar|"))
t.eq({ "home/banner" }, suggestions('<isinclude template="home/|"/>'))
t.eq({ "home.title" }, suggestions([[<isprint value="${Resource.msg('home.|','messages',null)}"/>]]))
vim.bo[temp].filetype = "javascript"
api.nvim_buf_set_name(temp, app .. "controllers/Try.js")
api.nvim_buf_set_lines(temp, 0, -1, false, { "" })
vim.cmd("doautocmd BufEnter")
assert(vim.bo[temp].omnifunc:find("prophet", 1, true))
local keys = api.nvim_replace_termcodes("irequire('dw/web/URLU<C-x><C-o><C-y>')<Esc>", true, false, true)
api.nvim_feedkeys(keys, "xt", false)
t.eq("require('dw/web/URLUtils')", api.nvim_get_current_line())
keys = api.nvim_replace_termcodes("orequire('*/cartridge/scripts/products/f<C-x><C-o><C-y>')<Esc>", true, false, true)
api.nvim_feedkeys(keys, "xt", false)
t.eq("require('*/cartridge/scripts/products/find')", api.nvim_get_current_line())
print("language tests passed")
