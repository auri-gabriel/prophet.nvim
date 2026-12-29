local t = dofile("tests/helpers.lua")
local plugin = require("prophet")
local transport = require("prophet.transport")
local root = t.fixture()
local host = "test.invalid"
local secret = "no-log-value"
t.file(
	root .. "/dw.json",
	{ vim.json.encode({ hostname = host, username = "test", password = secret, version = "v" }) }
)
local function configure(name, auth)
	plugin.setup({
		remote = {
			workspaces = { [root] = name },
			credentials = auth,
			python = vim.fn.executable("python3") == 1 and "python3" or "nvim",
		},
	})
end
assert(not transport.settings(root))
configure("other.invalid")
assert(not transport.settings(root))
configure(host, function()
	error(secret)
end)
local settings, err = transport.settings(root)
assert(not settings and not transport.message(err):find(secret))
configure(host, function()
	return { username = "one", password = "two" }
end)
t.eq("two", transport.settings(root).password)
configure(host)
local original = vim.system
local killed, callback = false, nil
vim.system = function(cmd, options, done)
	t.eq("test", vim.json.decode(options.stdin).config.username)
	t.eq(secret, vim.json.decode(options.stdin).config.password)
	assert(not vim.inspect(cmd):find(secret, 1, true))
	assert(not options.env)
	t.eq(false, options.stderr)
	callback = done
	return {
		kill = function()
			killed = true
		end,
	}
end
local reply
local cancel = assert(transport.request(root, "list", { path = "Logs" }, function(value, failure)
	reply = value or failure
end))
cancel()
assert(killed)
callback({ code = 0, stdout = '{"ok":true,"data":[]}' })
vim.wait(5)
t.eq(nil, reply)
assert(transport.request(root, "list", { path = "Logs" }, function(value, failure)
	reply = value or failure
end))
callback({ code = 1, stdout = secret })
assert(vim.wait(1000, function()
	return reply ~= nil
end, 5))
assert(not vim.inspect(reply):find(secret, 1, true))
vim.system = original
if vim.fn.executable("python3") == 1 then
	-- Exercise the actual stdin bridge. Unknown operations fail before an HTTP request.
	reply = nil
	assert(transport.request(root, "unknown", {}, function(value, failure)
		reply = value or failure
	end))
	assert(vim.wait(2000, function()
		return reply ~= nil
	end, 5))
	t.eq("operation", reply.reason)
end
plugin.setup()
print("transport tests passed")
