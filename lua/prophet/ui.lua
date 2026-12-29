local project = require("prophet.project")
local fs = require("prophet.fs")
local M = {}

local function open_file(path)
	if path and vim.fn.filereadable(path) == 1 then
		vim.cmd("edit " .. vim.fn.fnameescape(path))
	end
end

function M.explorer()
	local context = project.context()
	local entries, line_paths = {}, {}
	for _, cartridge in ipairs(context.cartridges) do
		entries[#entries + 1] = "[" .. cartridge.name .. "]"
		for _, path in
			ipairs(vim.fs.find(function(name)
				return name:match("%.[%w]+$")
			end, { type = "file", path = vim.fs.joinpath(cartridge.path, "cartridge"), limit = 2000 }))
		do
			entries[#entries + 1] = "  " .. fs.relative(cartridge.path, path)
			line_paths[#entries] = path
		end
	end
	local buffer = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buffer, 0, -1, false, entries)
	vim.bo[buffer].buftype, vim.bo[buffer].bufhidden, vim.bo[buffer].filetype = "nofile", "wipe", "prophet-explorer"
	local window = vim.api.nvim_open_win(buffer, true, {
		relative = "editor",
		width = math.floor(vim.o.columns * 0.6),
		height = math.floor(vim.o.lines * 0.7),
		row = 2,
		col = 4,
		border = "rounded",
		title = " Prophet cartridges ",
	})
	vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buffer, silent = true })
	vim.keymap.set("n", "<CR>", function()
		local line = vim.api.nvim_win_get_cursor(window)[1]
		local path = line_paths[line]
		vim.api.nvim_win_close(window, true)
		open_file(path)
	end, { buffer = buffer, silent = true })
end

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
