local t = dofile("tests/helpers.lua")
local api = vim.api
local plugin = require("prophet")
local sandbox = require("prophet.sandbox")
local transport = require("prophet.transport")
local root = t.fixture()
local localfile = t.file(root .. "/app/cartridge/controllers/Home.js", { "var a;", "var b;" })
t.file(root .. "/dw.json", { vim.json.encode({ hostname = "demo.invalid", username = "user", password = "secret" }) })
t.open(localfile)
plugin.setup({ remote = { workspaces = { [root] = "demo.invalid" } } })
t.index(root)
local select, request, notify = vim.ui.select, transport.request, vim.notify
local calls = {}
local stopped = false
local slow = false
local next_read = "ERROR\n  at app/cartridge/controllers/Home.js#2\n"
local choices, choose
local messages = {}
vim.notify = function(msg)
	table.insert(messages, msg)
end
transport.request = function(dir, op, args, done)
	t.eq(root, dir)
	table.insert(calls, { op, args })
	if slow then
		return function()
			stopped = true
		end
	end
	if op == "list" then
		done({
			{ name = "error-old.log", mtime = 1, size = 20 },
			{ name = "debug.log", mtime = 3, size = 21 },
			{ name = "error-new.log", mtime = 2, size = 32 },
			{ name = "dir", directory = true },
			{ name = "../error.log", mtime = 10, size = 9 },
		})
	elseif op == "read" then
		done({ text = next_read, etag = '"1"' })
	elseif op == "clean_log" then
		done({})
	else
		error(op)
	end
	return function() end
end
vim.ui.select = function(list, _, cb)
	choices = list
	choose = cb
end
vim.cmd("ProphetRemoteLogs error")
t.eq(2, #choices)
t.eq("error-new.log", choices[1].name)
choose(choices[1])
local log = api.nvim_get_current_buf()
t.eq({ "read", { path = "Logs/error-new.log" } }, calls[2])
assert(vim.bo.readonly and not vim.bo.modifiable and not vim.bo.swapfile and not vim.bo.modeline)
t.eq("nofile", vim.bo.buftype)
t.eq("dwlog", vim.bo.filetype)
t.eq(2, api.nvim_win_get_cursor(0)[1])
vim.cmd("ProphetCleanLog")
choose("Cancel")
t.eq(2, #calls)
vim.cmd("ProphetCleanLog")
next_read = "cleared\n"
choose("Clear log")
t.eq({ "clean_log", { path = "Logs/error-new.log", etag = '"1"' } }, calls[3])
t.eq("cleared", api.nvim_get_current_line())
next_read = "Another\n  at app/cartridge/controllers/Home.js:2\n"
vim.cmd("ProphetRemoteRefresh")
t.eq(log, api.nvim_get_current_buf())
api.nvim_win_set_cursor(0, { 2, 0 })
vim.cmd("ProphetGoto")
t.eq(localfile, api.nvim_buf_get_name(0))
t.eq(2, api.nvim_win_get_cursor(0)[1])
vim.cmd("ProphetSandbox")
t.eq({ "Impex", "Temp", "Realmdata", "Static" }, choices)
choose("Temp")
t.eq("Temp", calls[#calls][2].path)
t.eq("dir", choices[1].name)
choose(choices[1])
t.eq("Temp/dir", calls[#calls][2].path)
slow = true
vim.cmd("ProphetRemoteLogs")
assert(sandbox.busy(root))
vim.cmd("ProphetCancelRemote")
assert(stopped and not sandbox.busy(root))
local before = #calls
vim.cmd("ProphetSandbox Temp/../Impex")
t.eq(before, #calls)
vim.ui.select, transport.request, vim.notify = select, request, notify
plugin.setup()
print("sandbox tests passed")
