local t = dofile("tests/helpers.lua")
local diagnostic = require("prophet.javascript")
local api = vim.api
local text = [=[// const fake
var First = require('*/cartridge/scripts/first');
var Second = require('*/cartridge/scripts/second');
var URLUtils = require('dw/web/URLUtils');
var Global = require('server');
Global.get('Index', function () {
	var nested = require('./helpers');
	return First.view(Second);
});
var shared = require('./shared');
module.exports = { value: shared };
const modern = "let a";
let localValue = 0;
]=]
local function codes(issues)
	return vim.tbl_map(function(issue)
		return issue.code .. " " .. (issue.lnum + 1)
	end, issues)
end
local warnings, parsed = diagnostic.check(text, true)
local results = { "es5 12", "es5 13" }
if parsed then
	results = { "global-require 2", "global-require 3", "es5 12", "es5 13" }
	t.eq(12, warnings[1].col)
	assert(warnings[1].message:find("First", 1, true))
	local issues = diagnostic.check("var b = ;\n")
	assert(#issues > 0 and issues[1].code == "syntax")
end
t.eq(results, codes(warnings))
t.eq({}, codes(diagnostic.check("let a = 'const';", false)))
t.eq({}, codes(diagnostic.check("var a = { let: 42 }; a.const = 1; // let\nvar b = /const/;", true)))
t.eq({ "es5 1" }, codes(diagnostic.check("const variable = 1;", true, false)))
local root = t.fixture()
t.file(root .. "/dw.json", { "{}" })
local file = t.file(root .. "/app/cartridge/scripts/service.js", { "const value = 1;" })
local client = t.file(root .. "/app/cartridge/client/default/js/site.js", { "const value = 1;" })
local other = t.file(root .. "/noncartridge.js", { "const value = 1;" })
local plugin = require("prophet")
plugin.setup({ diagnostics = { es5 = true } })
local buf = t.open(file)
t.eq({ "es5 1" }, codes(vim.diagnostic.get(buf, { namespace = diagnostic.namespace })))
api.nvim_buf_set_lines(buf, 0, -1, false, { "var value = 1;" })
vim.cmd("silent write")
t.eq({}, vim.diagnostic.get(buf, { namespace = diagnostic.namespace }))
for _, path in ipairs({ client, other }) do
	local id = t.open(path)
	t.eq({}, vim.diagnostic.get(id, { namespace = diagnostic.namespace }))
end
t.open(file)
api.nvim_buf_set_lines(buf, 0, -1, false, { "const value = 2;" })
vim.cmd("ProphetValidate")
t.eq({ "es5 1" }, codes(vim.diagnostic.get(buf, { namespace = diagnostic.namespace })))
plugin.setup({ diagnostics = { enabled = false } })
vim.cmd("silent write")
t.eq({}, vim.diagnostic.get(buf, { namespace = diagnostic.namespace }))
plugin.setup()
print("JavaScript diagnostics passed (Tree-sitter: " .. tostring(parsed) .. ")")
