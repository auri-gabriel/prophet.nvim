local t = dofile("tests/helpers.lua")
local project = require("prophet.project")
local plugin = require("prophet")
local root = t.fixture()
local app = root .. "/cartridges/z_app"
local base = root .. "/other/a_base"
local dw = root .. "/dw.json"
local main = t.file(app .. "/cartridge/controllers/Home.js")
local script = "cartridge/scripts/util.js"
local local_script = t.file(base .. "/" .. script)
local first_script = t.file(app .. "/" .. script)
local template = t.file(app .. "/cartridge/templates/default/home/banner.isml")
local ignored = t.file(root .. "/node_modules/unwanted/cartridge/file.js")
t.file(dw, { '{"cartridgesPath":"z_app:a_base:z_app:missing","password":"not-a-real-secret"}' })

local function names(list)
	return vim.tbl_map(function(cart)
		return cart.name
	end, list)
end
local context = project.context(main)
t.eq(root, context.root)
t.eq({ "z_app", "a_base" }, names(context.cartridges), "respect dw.json order")
assert(not vim.inspect(context):find("not-a-real-secret", 1, true))
t.eq({ "a_base", "z_app" }, names(project.cartridges(root, { base, "cartridges/z_app", base })))
t.eq({ "z_app" }, names(project.cartridges(root, { "z_app" })))
t.eq({}, project.cartridges(root, { "../other", "unknown" }))
t.eq(nil, project.cartridge_for(root, ignored))
t.eq(first_script, project.resolve(root, "*/cartridge/scripts/util", { ".js" }, nil, local_script))
t.eq(local_script, project.resolve(root, "~/cartridge/scripts/util", { ".js" }, nil, local_script))
t.eq(local_script, project.resolve(root, "a_base/cartridge/scripts/util", { ".js" }))
t.eq(first_script, project.resolve(root, "*/scripts/util", { ".js" }))
t.eq(template, project.resolve(root, "home/banner", { ".isml" }))
t.eq(nil, project.resolve(root, "../dw.json", { "" }))
t.eq(nil, project.resolve(root, "*/cartridge/../../a_base/" .. script, { "" }))

local outside = t.fixture()
t.file(outside .. "/leak.js")
assert(vim.uv.fs_symlink(outside, app .. "/cartridge/linked"))
assert(vim.uv.fs_symlink(outside .. "/absent", app .. "/cartridge/broken"))
t.eq(nil, project.resolve(root, "*/cartridge/linked/leak.js", { "" }))
assert(not project.is_within(app, app .. "/cartridge/linked/new-file"))
assert(not project.is_within(app, app .. "/cartridge/broken/new-file"))
assert(project.is_within(app, app .. "/cartridge/new-file"))

t.file(dw, { '{"cartridge":["a_base"]}' })
t.eq({ "a_base" }, names(project.cartridges(root)))
t.file(dw, { '{"cartridgePath":"z_app:a_base"}' })
t.eq({ "z_app", "a_base" }, names(project.cartridges(root)))
t.file(dw, { "{}" })
t.file(root .. "/metadata/site.xml", { "<site><custom-cartridges>z_app:a_base</custom-cartridges></site>" })
t.eq({ "z_app", "a_base" }, names(project.cartridges(root)))
for _, invalid in ipairs({ "[]", "broken", '{"cartridge":[1]}', '{"cartridgesPath":42}', '{"version":[]}' }) do
	t.file(dw, { invalid })
	local value, err = project.read_config(root)
	assert(not value and err)
end
local nested = root .. "/nested"
t.file(nested .. "/dw.js", { "throw new Error('Never executed')" })
local other = t.file(nested .. "/z_app/cartridge/scripts/test.js")
t.eq(nested, project.root(other))
local value, err = project.read_config(nested)
assert(not value and err:find("dw.js", 1, true))
plugin.setup({
	workspace = {
		roots = { root, nested },
		load_dw_js = function(path)
			t.eq(nested .. "/dw.js", path)
			return { cartridgesPath = "z_app" }
		end,
	},
})
t.eq(nested, project.context(other).root)
t.eq(nested .. "/z_app", project.context(other).cartridges[1].path)
t.eq(app, project.context(main).cartridges[1].path)
plugin.setup()
local duplicate = t.fixture()
t.file(duplicate .. "/dw.json", { '{"cartridgesPath":"app"}' })
t.file(duplicate .. "/b/app/cartridge/second.js")
t.file(duplicate .. "/a/app/cartridge/first.js")
t.eq(duplicate .. "/a/app", project.cartridges(duplicate)[1].path)
t.eq(duplicate .. "/b/app", project.cartridges(duplicate, { "b/app" })[1].path)
print("project tests passed")
