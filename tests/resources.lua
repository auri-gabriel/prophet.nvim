local t = dofile("tests/helpers.lua")
local resources = require("prophet.resource")
local csv = require("prophet.csv")

local text = table.concat({
	"  ! comment",
	"# extra",
	[[ key\ with\ space  :  hello\ world  ]],
	[[delim\:\==tab\t\#\!]],
	[[lines=Start \]],
	"   middle\\",
	"    end",
	[[single key]],
	[[two=escaped\\]],
	[[empty]],
	[[unicode=\u00C9 \uD83D\uDE00]],
	[[foo\ bar = \ lead\n]],
}, "\r\n")
local entries = resources.parse(vim.split(text, "\r\n", { plain = true }))
t.eq(8, #entries)
t.eq("key with space", entries[1].key)
t.eq("hello world  ", entries[1].value)
t.eq("delim:=", entries[2].key)
t.eq("tab\t#!", entries[2].value)
t.eq("Start middleend", entries[3].value)
t.eq(5, entries[3].line)
t.eq(7, entries[3].last)
t.eq("key", entries[4].value)
t.eq("escaped\\", entries[5].value)
t.eq("", entries[6].value)
t.eq("É 😀", entries[7].value)
t.eq(" lead\n", entries[8].value)

local merged, count =
	resources.merge(text, { ["key with space"] = " hi\nthere", lines = "other", single = "key", ["#add ="] = "value" })
t.eq(3, count)
assert(merged:find([[ key\ with\ space  :  \ hi\nthere]], 1, true))
assert(merged:find("lines=other\r\nsingle key", 1, true))
assert(merged:find([[\#add\ \==value]], 1, true))
assert(merged:find([[unicode=\u00C9 \uD83D\uDE00]], 1, true))
t.eq(text, resources.merge(text, {}))
t.eq("a=3\n", resources.merge("a=1\n", { a = "3" }))
t.eq("a = 1\na: 3", resources.merge("a = 1\na: 2", { a = "3" }))
t.eq("a=3\nb=4\n", resources.merge("", { b = "4", a = "3" }))
t.eq("\239\187\191a=b", resources.merge("\239\187\191a=a", { a = "b" }))
t.eq(nil, resources.merge([[abc=\uD800]], { abc = "3" }))
t.eq(nil, resources.merge([[abc=\u123Z]], { abc = "3" }))

local rows =
	{ { "one", "two", "three", "four" }, { "A, test", 'a "quote"', "line\nsecond", "" }, { "", " ", "ABC\r\n123", "" } }
t.eq(rows, csv.read("\239\187\191" .. csv.write(rows)))
t.eq({ { "a", "b", "c" }, { "co,co", "", "" } }, csv.read('a,b,c\r\n"co,co",,\r\n'))
for _, broken in ipairs({ 'bad"input', '"unfinished', '"ok"x,wrong', "a,b\000x" }) do
	local parsed, err = csv.read(broken)
	assert(not parsed and err)
end
print("resource and CSV tests passed")
