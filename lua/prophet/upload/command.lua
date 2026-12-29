local M = {}
local config = require("prophet.config")

function M.upload(root, extra, done, request)
	local cmd = vim.deepcopy(config.options.upload.command)
	if not vim.islist(cmd) or #cmd == 0 or type(cmd[1]) ~= "string" or vim.fn.executable(cmd[1]) ~= 1 then
		return nil, { reason = "command" }
	end
	vim.list_extend(cmd, extra)
	local files, deleted = {}, {}
	for _, entry in ipairs(request.files) do
		table.insert(entry.deleted and deleted or files, entry.relative)
	end
	local process = vim.system(cmd, {
		cwd = root,
		stdout = false,
		stderr = false,
		env = {
			PROPHET_MODE = request.mode,
			PROPHET_FILES = vim.json.encode(files),
			PROPHET_DELETED = vim.json.encode(deleted),
		},
	}, function(result)
		vim.schedule(function()
			done(result.code == 0 and result.signal == 0 or { exit = result.code })
		end)
	end)
	return function()
		pcall(process.kill, process, 15)
	end
end
return M
