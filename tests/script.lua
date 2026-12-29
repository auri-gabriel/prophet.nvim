local t = dofile("tests/helpers.lua")
local project = require("prophet.project")
local root = t.fixture()
local app = root .. "/z_app/cartridge/"
local base = root .. "/a_base/cartridge/"
t.file(root .. "/dw.json", { '{"cartridgesPath":"z_app:a_base"}' })
local home = t.file(app .. "controllers/Home.js", vim.fn.readfile("tests/fixtures/Home.js"))
local base_home =
	t.file(base .. "controllers/Home.js", { "server.get('Show', handler);", "server.get('Contact', handler);" })
t.file(base .. "controllers/Legacy.js", { "exports.Login = guard.ensure(['https'], login);" })
local routes = project.routes(root)
local actual = {}
for _, route in ipairs(routes) do
	table.insert(actual, ("%s %s %d"):format(route.name, route.method, route.line))
end
t.eq({
	"Home-Contact get 2",
	"Home-Index replace 19",
	"Home-List use 16",
	"Home-Send post 15",
	"Home-Send prepend 18",
	"Home-Show get 9",
	"Home-Show append 17",
	"Home-Show get 1",
	"Legacy-Login exports 1",
}, actual)
t.eq(home, routes[6].path)
t.eq(base_home, routes[8].path)
local script = require("prophet.script")
local doc = require("prophet.document")
local function analyze(text)
	return script.scan(doc.new(text))
end
local refs = analyze([[
var a = outer(Resource.msgf(
	'title', "home", null, URLUtils.https('Order-Show')));
var b = Resource.msg('title', 'other', null);
var c = URLUtils.other('Bad');
var d = URLUtils.url('Order-' + action);
var e = require('*/cartridge/scripts/helpers');
var f = require(dynamic);
var g = ISML.renderTemplate('/home/banner.isml');
var h = /server.get('Regex')/;
var j = module.superModule;
]])
local values = {}
for _, ref in ipairs(refs) do
	if ref.static then
		table.insert(values, ref.kind .. ": " .. ref.value)
	end
end
t.eq({
	"key: title",
	"bundle: home",
	"route: Order-Show",
	"key: title",
	"bundle: other",
	"module: */cartridge/scripts/helpers",
	"template: /home/banner.isml",
	"super: module.superModule",
}, values)
t.eq("home", refs[1].bundle)
t.eq("other", refs[4].bundle)
local escaped = analyze([[Resource.msg('we\'re', 'common', null)]])
t.eq("we're", escaped[1].value)
local partial = analyze("var x = Resource.msg('part")
assert(not partial[1].static)
t.eq("part", partial[1].value)
local incomplete = analyze("require(")
t.eq("module", incomplete[1].kind)
t.eq(true, incomplete[1].empty)
t.eq({}, analyze("// require('no')\n/* URLUtils.http('no') */"))
t.open(home)
t.index(root)
vim.cmd("ProphetControllers home")
t.eq(2, #vim.fn.getqflist())
vim.cmd("cclose")
vim.cmd("ProphetRoutes SHOW")
local entries = vim.fn.getqflist()
t.eq(3, #entries)
t.eq(home, vim.fn.bufname(entries[1].bufnr))
t.eq(9, entries[1].lnum)
t.eq(3, entries[1].col)
vim.cmd("cclose")
print("script tests passed")
