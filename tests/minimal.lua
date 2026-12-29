vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.swapfile = false
local prophet = require("prophet")
prophet.setup()
assert(vim.filetype.match({ filename = "example.isml" }) == "isml")
assert(vim.filetype.match({ filename = "example.ds" }) == "dwscript")
local buffer = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { '<isml:if condition="true">', "hello", "</isml:if>" })
assert(#prophet.validate(buffer) == 0)
vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "<isml:if>" })
assert(#prophet.validate(buffer) == 1)
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/app_storefront/cartridge/templates/default", "p")
vim.fn.writefile({ "<h1>ok</h1>" }, root .. "/app_storefront/cartridge/templates/default/home.isml")
assert(prophet.project.resolve(root, "~/templates/default/home", { ".isml" }) ~= nil)
local cartridges = prophet.project.cartridges(root)
assert(#cartridges == 1 and cartridges[1].name == "app_storefront")
local completion = require("prophet.completion")
vim.api.nvim_set_current_buf(buffer)
vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "<isml:" })
vim.api.nvim_win_set_cursor(0, { 1, 6 })
assert(#completion.omnifunc(0, "") > 0)
vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "  <isml:if>", "  hello", "  </isml:if>" })
assert(prophet.validate(buffer)[1] == nil)
assert(require("prophet.isml").format(buffer))
assert(vim.api.nvim_buf_get_lines(buffer, 0, -1, false)[1] == "<isml:if>")
assert(#require("prophet.isml").symbols(buffer) == 1)
assert(require("prophet.isml").rename_tag(buffer, "if", "loop"))
assert(vim.api.nvim_buf_get_lines(buffer, 0, 1, false)[1] == "<isml:loop>")
local properties = require("prophet.properties")
local properties_file = root .. "/app_storefront/cartridge/templates/default.properties"
vim.fn.writefile({ "# greeting", "hello=Hello, world", "quoted:key=Value" }, properties_file)
local csv = root .. "/translations.csv"
assert(properties.export(root, csv) == 2)
vim.fn.writefile(
	{ "key,value,file,locale", 'hello,"Hi, world",app_storefront/cartridge/templates/default.properties,default' },
	csv
)
assert(properties.import(root, csv) == 1)
assert(vim.fn.readfile(properties_file)[2] == "hello=Hi, world")
local upload = require("prophet.upload")
assert(upload.set_adapter({
	upload = function()
		return true
	end,
}))
prophet.setup({ upload = { enabled = true, on_save = true } })
assert(upload.enabled)
local controller_dir = root .. "/app_storefront/cartridge/controllers"
vim.fn.mkdir(controller_dir, "p")
vim.fn.writefile({ "function Show()", "end", "exports.Edit = function() end" }, controller_dir .. "/Home.js")
local routes = prophet.project.routes(root)
assert(#routes == 2 and routes[1].name == "Home-Edit")
assert(
	prophet.project.cartridge_for(root, root .. "/app_storefront/cartridge/templates/default/home.isml").name
		== "app_storefront"
)
local completion_items = require("prophet.completion").omnifunc
vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "server." })
vim.api.nvim_win_set_cursor(0, { 1, 7 })
assert(#completion_items(0, "") == 3)
dofile("tests/project.lua")
dofile("tests/isml.lua")
dofile("tests/script.lua")
dofile("tests/language.lua")
dofile("tests/resources.lua")
dofile("tests/transactions.lua")
dofile("tests/translations.lua")
dofile("tests/cartridge.lua")
dofile("tests/explorer.lua")
dofile("tests/logs.lua")
dofile("tests/diagnostics.lua")
dofile("tests/snippets.lua")
print("prophet.nvim tests passed")
