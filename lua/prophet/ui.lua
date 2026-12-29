local project = require("prophet.project")
local fs = require("prophet.fs")
local M = {}

M.explorer = require("prophet.explorer").open

function M.logs(filter)
	local root = project.root()
	local files = vim.fs.find(function(name)
		return name:match("%.log$")
	end, { type = "file", path = root, limit = 500 })
	local entries = {}
	for _, path in ipairs(files) do
		if not filter or vim.fs.basename(path):lower():find(filter:lower(), 1, true) then
			entries[#entries + 1] = { filename = path, text = fs.relative(root, path) }
		end
	end
	table.sort(entries, function(a, b)
		return a.filename < b.filename
	end)
	vim.fn.setqflist(entries, "r")
	vim.cmd("copen")
	return #entries
end

return M
