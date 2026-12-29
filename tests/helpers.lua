local M = {}

function M.eq(expected, actual, context)
	if not vim.deep_equal(expected, actual) then
		error(("%s\nexpected %s\ngot %s"):format(context or "Mismatch", vim.inspect(expected), vim.inspect(actual)), 2)
	end
end

function M.fixture()
	local root = vim.fn.tempname() .. " prophet"
	vim.fn.mkdir(root, "p")
	return root
end

function M.file(path, lines)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	assert(vim.fn.writefile(lines or {}, path) == 0)
	return path
end

function M.open(path)
	vim.cmd("edit " .. vim.fn.fnameescape(path))
	return vim.api.nvim_get_current_buf()
end

function M.index(root)
	local index = require("prophet.index")
	assert(
		vim.wait(2000, function()
			return index.get(root) ~= nil
		end, 5),
		"Timed out while indexing"
	)
	return index.get(root)
end

function M.buffer(lines, name)
	local buf = vim.api.nvim_create_buf(false, true)
	if name then
		vim.api.nvim_buf_set_name(buf, name)
	end
	vim.api.nvim_set_current_buf(buf)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	return buf
end

return M
