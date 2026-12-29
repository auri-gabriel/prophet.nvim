local t = dofile("tests/helpers.lua")
local fs = require("prophet.fs")
local project = require("prophet.project")
local create = require("prophet.create")
local override = require("prophet.override")
local api = vim.api
local root = t.fixture()
local outside = t.fixture()
t.file(root .. "/dw.json", { '{"cartridgesPath":"app_custom:base"}' })
local source = t.file(root .. "/cartridges/base/cartridge/controllers/Home.js", {
	"var server = require('server');",
	"server.get('Show', handler);",
	"module.exports = server.exports();",
})
local ctx = project.at(root)
local target = root .. "/cartridges/app_custom"
assert(vim.uv.fs_symlink(outside, root .. "/external"))
for _, name in ipairs({
	"",
	".",
	"../unsafe",
	"bad:name",
	"/dest",
	"external/link",
	"cartridges/base",
	"cartridges/base/inside",
	"node_modules/test",
	".git/project",
	"name<xml>",
}) do
	assert(not create.cartridge(ctx, name), name)
end
t.eq(target, create.cartridge(ctx, "app_custom"))
assert(not create.cartridge(ctx, "app_custom"))
assert(fs.read(target .. "/.project"):find("com.demandware.studio.core.beehiveNature", 1, true))
t.eq(5, vim.json.decode(fs.read(target .. "/.tern-project")).ecmaVersion)
local metadata = fs.read(target .. "/cartridge/app_custom.properties")
assert(metadata:find(".id=app_custom", 1, true))
for _, dir in ipairs({
	"controllers",
	"experience/pages",
	"experience/components",
	"templates/default",
	"templates/resources",
	"scripts",
	"forms/default",
	"pipelines",
	"webreferences2",
	"webreferences",
	"static/default",
}) do
	assert(fs.is_dir(target .. "/cartridge/" .. dir), dir)
end
ctx = project.at(root)
local app = ctx.cartridges[1]
local base = ctx.cartridges[2]
t.eq(target, app.path)
local folder = app.dir .. "/scripts/store"
t.eq(folder, create.item(ctx, app.dir, "scripts/store", true))
t.eq(folder .. "/helper.js", create.item(ctx, folder, "helper.js", false))
assert(not create.item(ctx, folder, "helper.js", false))
assert(not create.item(ctx, folder, "../../escaped", true))
assert(not create.item(ctx, root, "escaped", true))
assert(vim.uv.fs_symlink(outside, folder .. "/link"))
assert(not create.item(ctx, folder, "link/new.js", false))
local normal = t.file(base.dir .. "/scripts/store/model.js", { "// server.exports()", "module.exports = {};" })
local template = t.file(base.dir .. "/templates/default/home/main.isml", { "<div>content</div>" })
local controller = app.dir .. "/controllers/Home.js"
local model = app.dir .. "/scripts/store/model.js"
local page = app.dir .. "/templates/default/home/main.isml"
t.eq(controller, override.create(ctx, source, app.path, "stub"))
assert(fs.read(controller):find("server.extend(module.superModule);", 1, true))
t.eq(model, override.create(ctx, normal, app.path, "stub"))
assert(fs.read(model):find("var base = module.superModule;", 1, true))
assert(not override.create(ctx, normal, base.path, "copy"))
assert(not override.create(ctx, controller, base.path, "stub"))
assert(not override.create(ctx, template, app.path, "stub"))
assert(not override.create(ctx, normal, outside, "copy"))
t.eq(page, override.create(ctx, template, app.path, "copy"))
t.eq(fs.read(template), fs.read(page))
t.file(page, { "customized" })
t.eq(page, override.create(ctx, template, app.path, "copy"))
t.eq("customized\n", fs.read(page))
t.open(template)
t.index(root)
local select = vim.ui.select
vim.ui.select = function(list, _, cb)
	cb(list[1])
end
vim.cmd("ProphetOverrideTemplate")
vim.ui.select = select
t.eq(page, api.nvim_buf_get_name(0))
t.eq("customized\n", fs.read(page))
t.index(root)
vim.cmd("ProphetCreateFile home_2.isml")
t.eq(app.dir .. "/templates/default/home/home_2.isml", api.nvim_buf_get_name(0))
t.index(root)
vim.cmd("ProphetCreateFolder features")
assert(fs.is_dir(app.dir .. "/templates/default/home/features"))
local inactive = assert(create.cartridge(ctx, "other/inactive"))
t.eq(root .. "/other/inactive", inactive)
t.eq(3, #project.at(root).all)
t.eq(2, #project.at(root).cartridges)
print("cartridge creation and override tests passed")
