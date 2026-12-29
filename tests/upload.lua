local t = dofile("tests/helpers.lua")
local upload = require("prophet.upload")
local plugin = require("prophet")
local api = vim.api
local root = t.fixture()
local other = t.fixture()
local cart = root .. "/cartridges/app/cartridge"
local js = t.file(cart .. "/scripts/a.js", { "var a=1;" })
local css = t.file(cart .. "/static/default/style.css")
local inactive = t.file(root .. "/cartridges/inactive/cartridge/scripts/app.js")
local foreign = t.file(other .. "/app/cartridge/scripts/app.js")
local dw =
	t.file(root .. "/dw.json", { '{"cartridgesPath":"app:inactive","cartridge":["app"],"password":"no-log-value"}' })
t.file(other .. "/dw.json", { "{}" })
local skipped = t.file(cart .. "/scripts/skip.js")
local secret = t.file(cart .. "/config/dw.json", { "{}" })
local outside = t.file(root .. "/outside.js")
local zip = t.file(cart .. "/archive.zip")
assert(vim.uv.fs_symlink(outside, cart .. "/scripts/leak.js"))
local original_notify = vim.notify
local messages = {}
vim.notify = function(message)
	table.insert(messages, message)
end
local requests, callbacks = {}, {}
local cancelled = 0
local function fake(cwd, extra, done, request)
	t.eq(cwd, request.ctx.root)
	assert(not vim.inspect(request):find("no-log-value", 1, true))
	table.insert(requests, request)
	table.insert(callbacks, done)
	return function()
		cancelled = cancelled + 1
	end
end
local function wait(n)
	assert(
		vim.wait(2000, function()
			return #requests >= n
		end, 5),
		"missing upload " .. n .. " " .. vim.inspect(messages)
	)
	t.eq(n, #requests)
end
assert(upload.set_adapter({ upload = fake }))
local opts = { debounce_ms = 10, retry_ms = 5, retries = 2, ignore = { "skip%.js$", "%.zip$" } }
plugin.setup({ upload = opts })
local buf = t.open(js)
vim.cmd("silent write")
vim.wait(45)
t.eq(0, #requests)
vim.cmd("ProphetEnableUpload")
for _, path in ipairs({ dw, skipped, secret, outside, zip, inactive, foreign, cart .. "/scripts/leak.js" }) do
	upload.on_save(path)
end
vim.wait(55)
t.eq(0, #requests)
t.open(js)
vim.cmd("silent write")
vim.cmd("silent write")
upload.on_save(css)
wait(1)
local first = requests[1]
t.eq("changes", first.mode)
t.eq(2, #first.files)
t.eq("app/cartridge/scripts/a.js", first.files[1].remote)
t.eq(css, first.files[2].path)
upload.on_save(js)
vim.wait(35)
t.eq(1, #requests)
callbacks[1](true)
wait(2)
callbacks[2]({ status = 503 })
wait(3)
callbacks[3]({ status = 401, message = "no-log-value" })
vim.wait(55)
t.eq(3, #requests)
assert(table.concat(messages, "\n"):find("401", 1, true))
upload.on_save(css)
wait(4)
callbacks[4]({ status = 404 })
vim.wait(55)
t.eq(4, #requests)
assert(table.concat(messages, "\n"):find("404", 1, true))
upload.on_save(css)
wait(5)
vim.cmd("ProphetCancelUpload")
callbacks[5]({ status = 503 })
t.eq(1, cancelled)
vim.cmd("ProphetDisableUpload")
upload.on_save(js)
vim.wait(55)
t.eq(5, #requests)
assert(upload.clean_upload(root))
wait(6)
t.eq("clean", requests[6].mode)
t.eq(1, #requests[6].cartridges)
local manifest = require("prophet.upload.files").manifest(requests[6].ctx, requests[6].cartridges, function() end)
t.eq(
	{ js, css },
	vim.tbl_map(function(entry)
		return entry.path
	end, manifest)
)
callbacks[6](true)
assert(upload.upload(root))
wait(7)
callbacks[7]({ status = 502 })
wait(8)
callbacks[8]({ status = 503 })
wait(9)
callbacks[9]({ status = 503 })
vim.wait(55)
t.eq(9, #requests)
assert(upload.set_adapter(nil))
local cmd = { "sh", "-c", "printf 'no-log-value' >&2; exit 1" }
plugin.setup({ upload = { command = cmd } })
assert(upload.upload(root))
assert(vim.wait(2000, function()
	return not upload.busy(root)
end, 5))
assert(not table.concat(messages, "\n"):find("no-log-value", 1, true))
assert(table.concat(messages, "\n"):find("exit 1", 1, true))
local config = require("prophet.config")
local result = root .. "/result"
plugin.setup({
	upload = {
		command = { "sh", "-c", [[printf '%s' "$PROPHET_FILES" > result]] },
		enabled = true,
		on_save = true,
		debounce_ms = 5,
	},
})
t.eq(3, #config.options.upload.command)
vim.cmd("buffer " .. buf)
vim.cmd("silent write")
assert(vim.wait(2000, function()
	return vim.uv.fs_stat(result) and not upload.busy(root)
end, 5))
t.eq({ "cartridges/app/cartridge/scripts/a.js" }, vim.json.decode(require("prophet.fs").read(result)))
vim.notify = original_notify
plugin.setup()
print("upload tests passed")
