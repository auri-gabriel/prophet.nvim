local project = require("prophet.project")
local fs = require("prophet.fs")
local M = {}

function M.cartridges(ctx)
	local list = ctx.config.cartridge
	if not list or #list == 0 then
		return ctx.cartridges
	end
	return vim.tbl_filter(function(cart)
		return vim.tbl_contains(list, cart.name)
	end, ctx.cartridges)
end

function M.ignored(ctx, relative)
	local lower = relative:lower()
	local name = vim.fs.basename(lower)
	if
		name == "dw.json"
		or name == "dw.js"
		or name == ".env"
		or name:match("^%.env%.")
		or name:match("%.pem$")
		or name:match("%.key$")
		or name:match("%.p12$")
		or name:match("^%.prophet%-")
		or name:match("%.sw[pox]$")
		or name:match("~$")
	then
		return true
	end
	for part in lower:gmatch("[^/]+") do
		if part == ".git" or part == "node_modules" then
			return true
		end
	end
	for _, pattern in ipairs(ctx.ignore) do
		local ok, match = pcall(string.find, relative, pattern)
		if not ok then
			error("Invalid upload ignore pattern")
		end
		if match then
			return true
		end
	end
	return false
end

function M.entry(ctx, cartridges, path, deleted)
	local cart = project.owner({ cartridges = cartridges }, path)
	local relative = fs.relative(ctx.root, path)
	if not cart or not fs.within(ctx.root, path) or not fs.valid_relative(relative) or M.ignored(ctx, relative) then
		return
	end
	if deleted then
		local _, _, code = vim.uv.fs_lstat(path)
		if code ~= "ENOENT" then
			return
		end
	elseif not fs.is_file(path) then
		return
	end
	return {
		path = path,
		relative = relative,
		remote = cart.name .. "/" .. fs.relative(cart.path, path),
		deleted = deleted or false,
	}
end

function M.changes(ctx, cartridges, paths)
	local files = {}
	local keys = vim.tbl_keys(paths)
	table.sort(keys)
	for _, path in ipairs(keys) do
		local entry = M.entry(ctx, cartridges, path, paths[path])
		if entry then
			table.insert(files, entry)
		end
	end
	return files
end

function M.manifest(ctx, cartridges, checkpoint)
	local files = {}
	for _, cart in ipairs(cartridges) do
		fs.walk(cart.dir, function(path, _, kind)
			checkpoint()
			if kind == "directory" then
				return not M.ignored(ctx, fs.relative(ctx.root, path))
			end
			local file = M.entry(ctx, { cart }, path, false)
			if file then
				table.insert(files, file)
			end
		end)
	end
	return files
end
return M
