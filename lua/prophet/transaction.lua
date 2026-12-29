-- Stage replacements on the destination filesystem. Verify the original
-- content before publishing and retain a recovery copy until the batch ends.
local api = vim.api
local uv = vim.uv
local fs = require("prophet.fs")
local M = {}

local function stage(dir, text, mode)
	local fd, path = uv.fs_mkstemp(vim.fs.joinpath(dir, ".prophet-XXXXXX"))
	if not fd then
		return nil
	end
	local ok = true
	local pos = 0
	while pos < #text do
		local count = uv.fs_write(fd, text:sub(pos + 1), pos)
		if not count or count == 0 then
			ok = false
			break
		end
		pos = pos + count
	end
	if mode and not uv.fs_fchmod(fd, mode % 512) then
		ok = false
	end
	if not uv.fs_close(fd) or not ok then
		uv.fs_unlink(path)
		return nil
	end
	return path
end

local function preflight(root, files)
	local by_path = {}
	for _, file in ipairs(files) do
		local path = file.path
		if
			not path
			or type(file.after) ~= "string"
			or fs.absolute(path) ~= path
			or not fs.within(root, path)
			or by_path[path]
		then
			return nil, "Invalid or duplicate destination"
		end
		by_path[path] = file
		local stat = uv.fs_lstat(path)
		if (stat and stat.type ~= "file") or (stat and not file.before) or fs.read(path) ~= file.before then
			return nil, "Destination exists or changed on disk: " .. path
		end
		file.mode = stat and stat.mode
	end
	for _, buf in ipairs(api.nvim_list_bufs()) do
		local file = by_path[api.nvim_buf_get_name(buf)]
		if file and api.nvim_buf_is_loaded(buf) then
			if vim.bo[buf].modified then
				return nil, "Destination has unsaved changes: " .. file.path
			end
			file.buf = buf
		end
	end
	return true
end

local function prepare(root, files)
	local ok, err = preflight(root, files)
	if not ok then
		return nil, err
	end
	for _, file in ipairs(files) do
		local dir = vim.fs.dirname(file.path)
		if not fs.is_dir(dir) and not pcall(vim.fn.mkdir, dir, "p") then
			return nil, "Cannot create directory: " .. dir
		end
		if not fs.within(root, file.path) then
			return nil, "Invalid destination"
		end
		file.temp = stage(dir, file.after, file.mode)
		if file.before then
			file.backup = stage(dir, file.before, file.mode)
		end
		if not file.temp or (file.before and not file.backup) then
			return nil, "Cannot prepare file: " .. file.path
		end
	end
	return preflight(root, files)
end

local function restore(files, last)
	local failed = {}
	for i = last, 1, -1 do
		local file = files[i]
		local ok
		if fs.read(file.path) == file.after then
			if file.backup then
				ok = uv.fs_rename(file.backup, file.path)
			else
				ok = uv.fs_unlink(file.path)
			end
		end
		if not ok then
			table.insert(failed, file.backup or file.path)
		end
		file.backup = nil
	end
	if #failed > 0 then
		return ". Check recovery files: " .. table.concat(failed, ", ")
	end
	return ""
end

local function publish(files)
	for i, file in ipairs(files) do
		local ok
		if file.before then
			ok = uv.fs_rename(file.temp, file.path)
			if ok then
				file.temp = nil
			end
		else
			-- A hard link fails if a file appeared after preflight.
			ok = uv.fs_link(file.temp, file.path)
		end
		if not ok then
			return nil, "Cannot write " .. file.path .. restore(files, i - 1)
		end
	end
	return true
end

function M.apply(root, changes)
	local files = {}
	for _, entry in ipairs(changes) do
		table.insert(files, { path = entry.path, before = entry.before, after = entry.after })
	end
	local ok, err = prepare(root, files)
	if ok then
		ok, err = publish(files)
	end
	for _, file in ipairs(files) do
		if file.temp then
			uv.fs_unlink(file.temp)
		end
		if file.backup then
			uv.fs_unlink(file.backup)
		end
		local buf = file.buf
		if
			ok
			and buf
			and api.nvim_buf_is_loaded(buf)
			and not vim.bo[buf].modified
			and api.nvim_buf_get_name(buf) == file.path
		then
			local reloaded = pcall(api.nvim_buf_call, buf, function()
				local view = vim.fn.winsaveview()
				vim.cmd("silent keepalt keepjumps edit")
				vim.fn.winrestview(view)
			end)
			if not reloaded then
				vim.notify("Prophet: reload " .. file.path, vim.log.levels.WARN)
			end
		end
	end
	return ok, err
end

return M
