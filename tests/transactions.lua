local t = dofile("tests/helpers.lua")
local fs = require("prophet.fs")
local transaction = require("prophet.transaction")
local root = t.fixture()
local one = t.file(root .. "/one.properties", { "hello=old" })
local two = t.file(root .. "/two.properties", { "text=old" })
local new = root .. "/new/file.properties"
local before = fs.read(one)
local function write()
	return transaction.apply(root, {
		{ path = one, before = before, after = "hello=new\n" },
		{ path = new, after = "new=entry\n" },
		{ path = two, before = "text=old\n", after = "text=new\n" },
	})
end
local buf = t.open(two)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
local ok, err = write()
assert(not ok and err:match("unsaved"))
t.eq(before, fs.read(one))
t.eq(nil, fs.read(new))
vim.cmd("edit!")
t.file(two, { "text=other" })
assert(not write())
t.eq(before, fs.read(one))
t.file(two, { "text=old" })
local rename = vim.uv.fs_rename
vim.uv.fs_rename = function(from, to)
	if to == two then
		return nil, "Mock failure"
	end
	return rename(from, to)
end
ok, err = write()
vim.uv.fs_rename = rename
assert(not ok and err:find("write"))
t.eq(before, fs.read(one))
t.eq(nil, fs.read(new))
t.eq("text=old\n", fs.read(two))
assert(write())
t.eq("hello=new\n", fs.read(one))
t.eq("new=entry\n", fs.read(new))
t.eq("text=new\n", fs.read(two))
t.eq("text=new", vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1])
local outside = t.fixture()
assert(vim.uv.fs_symlink(outside, root .. "/link"))
assert(not transaction.apply(root, { { path = root .. "/link/new", after = "hello" } }))
assert(not transaction.apply(root, { { path = outside .. "/new", after = "hello" } }))
assert(not transaction.apply(root, { { path = two, after = "hello" } }))
assert(not fs.is_file(outside .. "/new"))
fs.walk(root, function(_, name)
	assert(not name:match("^%.prophet"))
end)
print("transaction tests passed")
