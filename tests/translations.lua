local t = dofile("tests/helpers.lua")
local props = require("prophet.properties")
local fs = require("prophet.fs")
local csv = require("prophet.csv")
local root = t.fixture()
local top = root .. "/z_app"
local base = root .. "/a_base"
local res = "/cartridge/templates/resources/"
local path = root .. "/storefront.csv"
local input = root .. "/input.csv"
t.file(root .. "/dw.json", { '{"cartridgesPath":"z_app:a_base"}' })
t.file(
	root .. "/site/preferences.xml",
	{ '<preferences><preference preference-id="SiteLocales">en_US:pt_BR:pt_PT</preference></preferences>' }
)
t.file(
	root .. "/other/preferences.xml",
	{ "<preference preference-id='SiteLocales'>", "  fr_CA:pt_BR", "</preference>" }
)
t.file(root .. "/hidden/dw.json", { "{}" })
t.file(root .. "/hidden/preferences.xml", { '<preference preference-id="SiteLocales">it_IT</preference>' })
t.file(top .. res .. "common.properties", { "# don't touch", "hello = My store", "check=Okay", "check=Revised" })
t.file(top .. res .. "common_pt_BR.properties", { "hello=Loja" })
t.file(top .. res .. "button_text.properties", { [[btn\:buy=Buy]] })
t.file(base .. res .. "common.properties", { "hello=Store", [[cart=Cart, \"thanks\"\nsecond line]] })
t.file(base .. res .. "common_pt.properties", { "hello=Minha loja" })
t.file(base .. res .. "common_pt_BR.properties", { "hello=Outra loja", "cart=Carrinho" })
t.file(base .. res .. "common_de.properties", { "cart=Warenkorb" })
t.file(top .. "/cartridge/scripts/private.properties", { "secret=Ignore" })
t.file(root .. "/secret.properties", { "secret=Ignore" })
t.eq(4, props.export_translations(root, path))
local records = assert(csv.read(fs.read(path)))
t.eq({ "PropertyFile", "Key", "default", "de", "en", "fr", "pt", "en_US", "fr_CA", "pt_BR", "pt_PT" }, records[1])
t.eq({ "button_text", "btn:buy", "Buy", "", "", "", "", "", "", "", "" }, records[2])
t.eq({ "common", "cart", 'Cart, "thanks"\nsecond line', "Warenkorb", "", "", "", "", "", "Carrinho", "" }, records[3])
t.eq({ "common", "check", "Revised", "", "", "", "", "", "", "", "" }, records[4])
t.eq({ "common", "hello", "My store", "", "", "", "Minha loja", "", "", "Loja", "" }, records[5])
assert(not props.export_translations(root, path))
t.eq(nil, props.import(root, path))
t.eq(nil, props.import(root, path, root .. "/hidden"))
local original = fs.read(top .. res .. "common.properties")
for _, bad in ipairs({
	{ "PropertyFile,Key,default,../xx", "common,hello,Wrong,Bad" },
	{ "PropertyFile,Key,default", "common,hello,Wrong", "../other,hello,Wrong" },
	{ "PropertyFile,Key,default", "common,hello,Wrong", "common,hello,Again" },
	{ "PropertyFile,Key,default,fr,fr", "common,hello,Wrong,1,2" },
	{ "PropertyFile,Key,default,pt_BR", "common,hello,Wrong" },
	{ "key,value,file,locale", "key,Wrong,secret.properties,default" },
	{ "key,value,file,locale", "key,Wrong,../secret.properties,default" },
	{
		"key,value,file,locale",
		"hello,Wrong,z_app/cartridge/templates/resources/common.properties,default",
		"key,Wrong,secret.properties,default",
	},
	{ "key,value,file,locale", "hello,Wrong,z_app/cartridge/scripts/private.properties,default" },
	{ "bad,header", "common,hello" },
}) do
	t.file(input, bad)
	local result, err = props.import(root, input, top)
	assert(not result and err, vim.inspect(bad))
	t.eq(original, fs.read(top .. res .. "common.properties"))
end
local data = {
	{ "PropertyFile", "Key", "default", "pt_BR", "en_US" },
	{ "common", "hello", 'Hello, "world"', "", "Hi" },
	{ "common", "multi", "One\nTwo", "Uma\nDuas", "" },
	{ "new_bundle", "a=b", "Added", "", "" },
}
t.file(input, vim.split(csv.write(data), "\n", { plain = true }))
t.eq(5, props.import(root, input, top))
t.eq(0, props.import(root, input, top))
t.eq(
	[[# don't touch
hello = Hello, "world"
check=Okay
check=Revised
multi=One\nTwo
]],
	fs.read(top .. res .. "common.properties")
)
t.eq("hello=Loja\nmulti=Uma\\nDuas\n", fs.read(top .. res .. "common_pt_BR.properties"))
t.eq("hello=Hi\n", fs.read(top .. res .. "common_en_US.properties"))
t.eq("a\\=b=Added\n", fs.read(top .. res .. "new_bundle.properties"))
t.eq(nil, fs.read(top .. res .. "new_bundle_pt_BR.properties"))
t.eq("hello=Minha loja\n", fs.read(base .. res .. "common_pt.properties"))
local flat = root .. "/flat.csv"
assert(props.export(root, flat) > 5)
assert(not fs.read(flat):find("secret", 1, true))
t.eq(0, props.import(root, flat))
local old = vim.ui.select
local selected = false
vim.ui.select = function(choices, _, callback)
	selected = true
	callback(choices[1])
end
t.open(top .. res .. "common.properties")
vim.cmd("ProphetImportProperties " .. vim.fn.fnameescape(input))
vim.ui.select = old
assert(selected)
print("translation workflow tests passed")
