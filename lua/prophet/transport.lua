local config = require("prophet.config")
local fs = require("prophet.fs")
local project = require("prophet.project")
local M = {}

local source = debug.getinfo(1, "S").source:sub(2)
local plugin = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(fs.absolute(source))))
local messages = {
	config = "Check remote.workspaces, the sandbox hostname and credentials",
	missing = "Install Python 3 or configure remote.python",
	tls = "The sandbox TLS connection failed",
	network = "The sandbox did not respond",
	oversize = "The sandbox response exceeds the size limit",
	xml = "The sandbox returned an invalid WebDAV directory listing",
	binary = "This command supports UTF-8 text files only",
	path = "Invalid sandbox path",
	cancelled = "Operation cancelled",
	invalid = "The remote helper returned an invalid result",
}

function M.message(err)
	local status = tonumber(err and err.status)
	if status == 401 then
		return "HTTP 401. Check the sandbox credentials"
	end
	if status == 404 then
		return "HTTP 404. Check the remote path or code version"
	end
	if status == 412 then
		return "HTTP 412. The file changed on the sandbox. Refresh it first"
	end
	if status then
		return ("Sandbox request failed (HTTP %d)"):format(status)
	end
	return messages[err and err.reason] or "Sandbox request failed"
end

function M.trusted(root, host)
	if type(host) ~= "string" or not host:match("^[%w.%-]+$") then
		return false
	end
	for dir, name in pairs(config.options.remote.workspaces) do
		if
			type(dir) == "string"
			and type(name) == "string"
			and fs.absolute(dir) == root
			and host:lower() == name:lower()
		then
			return true
		end
	end
	return false
end

-- Credentials live in the stdin request only. Keep them out of contexts,
-- command lines, status messages and per-workspace job records.
function M.settings(root)
	local dw = project.read_config(root)
	if not dw or not M.trusted(root, dw.hostname) then
		return nil, { reason = "config" }
	end
	local options = config.options.remote
	local auth = dw
	if options.credentials then
		local ok, value = pcall(options.credentials, root, dw.hostname)
		if not ok or type(value) ~= "table" then
			return nil, { reason = "config" }
		end
		auth = value
	end
	if
		type(auth.username) ~= "string"
		or auth.username == ""
		or type(auth.password) ~= "string"
		or auth.password == ""
	then
		return nil, { reason = "config" }
	end
	return {
		hostname = dw.hostname,
		username = auth.username,
		password = auth.password,
		timeout = options.timeout,
		version = dw["code-version"] or dw.version,
	}
end

function M.command(script)
	local python = vim.fn.exepath(config.options.remote.python)
	local path = fs.join(plugin, "python/" .. script)
	if python == "" or not fs.is_file(path) then
		return nil, { reason = "missing" }
	end
	return { python, "-I", "-B", "-S", path }
end

function M.request(root, op, params, done)
	local settings, err = M.settings(root)
	if not settings then
		return nil, err
	end
	local cmd, failure = M.command("bridge.py")
	if not cmd then
		return nil, failure
	end
	local ok, payload = pcall(vim.json.encode, { config = settings, op = op, params = params })
	if not ok then
		return nil, { reason = "invalid" }
	end
	local cancelled = false
	local started, process = pcall(vim.system, cmd, { stdin = payload, stderr = false, text = true }, function(result)
		vim.schedule(function()
			if cancelled then
				return
			end
			local parsed, reply = pcall(vim.json.decode, result.stdout or "")
			if result.code ~= 0 or not parsed or type(reply) ~= "table" then
				done(nil, { reason = "invalid" })
			elseif reply.ok == true and type(reply.data) == "table" then
				done(reply.data)
			else
				done(nil, type(reply.error) == "table" and reply.error or { reason = "invalid" })
			end
		end)
	end)
	if not started then
		return nil, { reason = "missing" }
	end
	return function()
		cancelled = true
		pcall(process.kill, process, 15)
	end
end
return M
