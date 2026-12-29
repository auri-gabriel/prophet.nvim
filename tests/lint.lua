local t = dofile("tests/helpers.lua")
local isml = require("prophet.isml")
local plugin = require("prophet")
local root = t.fixture()
t.file(root .. "/dw.json", { "{}" })
local opts = root .. "/.htmlhintrc"
local buf = t.buffer({}, root .. "/app/cartridge/templates/default/page.isml")
local function check(text)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n", { plain = true }))
	local diagnostics = isml.validate(buf)
	local codes = {}
	for _, d in ipairs(diagnostics) do
		table.insert(codes, d.code)
		assert(d.lnum < d.end_lnum or d.col < d.end_col, vim.inspect(d))
	end
	table.sort(codes)
	return codes
end
local example = [=[<div hidden aria-hidden="true" aria-busy="invalid" id="not allowed" for="id">
	<!-- SFCC comment -->
	<a target="_blank" href="/home">Untranslated</a>
	<iscache status="on" type="invalid" hour="1" />
	<iswidget />
</div>]=]
t.eq({}, check(example))
plugin.setup({ diagnostics = { profile = "prophet" } })
t.eq({
	"aria-attr-has-proper-value",
	"for-attr-is-allowed-for-label-and-output",
	"localize-strings",
	"no-aria-hidden-with-hidden-attr",
	"no-div-without-class",
	"no-html-comment",
	"no-whitespace-in-id-attr",
	"sfcc-custom-tags",
	"tags-check",
	"unsafe-external-link",
}, check(example))
t.eq(
	{},
	check([=[<isinclude template="util/modules" />
<iswidget />
<div class="name" aria-hidden="${hidden}">
	<iscomment>plain text</iscomment>
	<isscript>var x = 5;</isscript>
	<a href="${url}" target="_blank" rel="nofollow noopener">${Resource.msg('x','y',null)}</a>
</div>]=])
)
t.eq({ "sfcc-custom-tags" }, check('<isinclude template="components/modules"/>'))
t.eq({ "tags-check" }, check('<isprint value="foo">'))
t.eq({}, check('<isprint encoding="${mode}" value="foo"/>'))
plugin.setup()
t.file(opts, {
	"{",
	"  // Allow comments",
	'  "inline-style-disabled": true,',
	'  "id-unique": true, /* do not enable every check */',
	'  "src-not-empty": true, "attr-value-double-quotes": true, "attr-lowercase": true,',
	'  "tagname-lowercase": true, "no-deprecated-sfcc-iscache-status": true,',
	'  "no-div-without-class": false, "max-length": 45,',
	'  "tags-check": {"isbadge": {"attrsRequired":["id",["mode","small","big"]],"selfclosing":true}}',
	"}",
})
t.eq(
	{ "attr-lowercase", "attr-value-double-quotes", "inline-style-disabled", "tagname-lowercase" },
	check("<DIV STYLE='color:red'></DIV>")
)
t.eq({ "id-unique", "src-not-empty" }, check('<img id="foo" src="" /><div id="foo"></div>'))
t.eq({ "no-deprecated-sfcc-iscache-status" }, check('<iscache status="on" hour="2" type="daily"/>'))
t.eq({ "tags-check", "tags-check" }, check('<isbadge mode="wrong" />'))
t.eq({}, check('<isbadge mode="big" id="b" />'))
t.eq({ "max-length" }, check(string.rep("a", 46)))
t.eq({}, check(string.rep("é", 45)))
print("ISML rule tests passed")
