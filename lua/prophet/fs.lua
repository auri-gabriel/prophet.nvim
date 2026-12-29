local uv = vim.uv
local M = {}

function M.absolute(path)
	return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"), { expand_env = false })
end

function M.relative(root, path)
	if root == path then
		return ""
	end
	local prefix = root:gsub("/$", "") .. "/"
	if vim.startswith(path, prefix) then
		return path:sub(#prefix + 1)
	end
end

function M.valid_relative(path)
	if type(path) ~= "string" or path == "" or path:find("[\\:%c]") then
		return false
	end
	for _, part in ipairs(vim.split(path, "/", { plain = true })) do
		if part == "" or part == "." or part == ".." then
			return false
		end
	end
	return true
end

-- A missing leaf can still have a symlink parent. Check each existing component
-- before allowing a read, a new file, or a new directory in a cartridge.
function M.join(root, relative)
	if not M.valid_relative(relative) or not M.is_dir(root) then
		return nil
	end
	local path = root
	for part in relative:gmatch("[^/]+") do
		path = vim.fs.joinpath(path, part)
		local stat, _, code = uv.fs_lstat(path)
		if (stat and stat.type == "link") or (not stat and code ~= "ENOENT") then
			return nil
		end
	end
	return path
end

function M.within(root, path)
	root, path = M.absolute(root), M.absolute(path)
	local relative = M.relative(root, path)
	return relative == "" and M.is_dir(root) or M.join(root, relative) ~= nil
end

function M.is_file(path)
	local stat = path and uv.fs_lstat(path)
	return stat and stat.type == "file" and vim.fn.filereadable(path) == 1 or false
end

function M.is_dir(path)
	local stat = path and uv.fs_lstat(path)
	return stat and stat.type == "directory" or false
end

function M.read(path, max_bytes)
	if not M.is_file(path) then
		return nil
	end
	local file = io.open(path, "rb")
	if not file then
		return nil
	end
	local content = file:read(max_bytes and max_bytes + 1 or "*a")
	file:close()
	if content and (not max_bytes or #content <= max_bytes) then
		return content
	end
end

-- Use libuv's directory types to avoid following links, even in recursive scans.
function M.walk(root, visit)
	if not M.is_dir(root) then
		return
	end
	local scan = uv.fs_scandir(root)
	if not scan then
		return
	end
	while true do
		local name, kind = uv.fs_scandir_next(scan)
		if not name then
			break
		end
		if name ~= ".git" and name ~= "node_modules" and (kind == "file" or kind == "directory") then
			local path = vim.fs.joinpath(root, name)
			if visit(path, name, kind) ~= false and kind == "directory" then
				M.walk(path, visit)
			end
		end
	end
end

return M
