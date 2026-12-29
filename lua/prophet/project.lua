local config = require("prophet.config")
local fs = require("prophet.fs")
local M = {}

local function can_scan(path)
	return path and path ~= vim.uv.os_homedir() and path ~= vim.fs.dirname(path)
end

local function is_workspace(path)
	for _, root in ipairs(config.options.workspace.roots) do
		if path == fs.absolute(root) then
			return true
		end
	end
	return false
end

local function has_config(path)
	return vim.uv.fs_lstat(path .. "/dw.json") or vim.uv.fs_lstat(path .. "/dw.js")
end

function M.root(start)
	local cwd = fs.absolute(vim.fn.getcwd())
	local filename = start or vim.api.nvim_buf_get_name(0)
	local path = filename == "" and cwd or fs.absolute(filename)
	local dir = fs.is_dir(path) and path or vim.fs.dirname(path)
	local fallback
	while can_scan(dir) do
		if has_config(dir) or is_workspace(dir) or vim.uv.fs_lstat(dir .. "/.git") then
			return dir
		end
		if vim.fs.basename(dir) == "cartridges" then
			fallback = vim.fs.dirname(dir)
		elseif fs.is_dir(dir .. "/cartridge") and not fallback then
			fallback = dir
		end
		dir = vim.fs.dirname(dir)
	end
	if fs.relative(cwd, path) and can_scan(cwd) and (not fallback or fs.relative(cwd, fallback)) then
		return cwd
	end
	return fallback or (fs.is_dir(path) and path or vim.fs.dirname(path))
end

local function valid_config(value)
	if type(value) ~= "table" or (vim.islist(value) and next(value) ~= nil) then
		return false
	end
	for _, key in ipairs({
		"hostname",
		"username",
		"password",
		"code-version",
		"version",
		"cartridgesPath",
		"cartridgePath",
	}) do
		if value[key] ~= nil and type(value[key]) ~= "string" then
			return false
		end
	end
	if value.cartridge ~= nil then
		if type(value.cartridge) ~= "table" or not vim.islist(value.cartridge) then
			return false
		end
		for _, name in ipairs(value.cartridge) do
			if type(name) ~= "string" or name == "" then
				return false
			end
		end
	end
	return true
end

function M.read_config(root)
	local filename = root .. "/dw.json"
	local ok, value
	if vim.uv.fs_lstat(filename) then
		local text = fs.read(filename, 1024 * 1024)
		if not text or not text:match("^%s*{") then
			return nil, "dw.json must be a readable JSON object"
		end
		ok, value = pcall(vim.json.decode, text)
	elseif fs.is_file(root .. "/dw.js") then
		local loader = config.options.workspace.load_dw_js
		if not loader then
			return nil, "dw.js requires an explicit workspace.load_dw_js callback"
		end
		ok, value = pcall(loader, root .. "/dw.js")
	else
		return nil, "No dw.json or dw.js in " .. root
	end
	if not ok or not valid_config(value) then
		return nil, "Invalid sandbox configuration. Check JSON syntax, cartridge lists and field types."
	end
	return value
end

local function discover(root, checkpoint)
	local found, sites, preferences, logs = {}, {}, {}, {}
	if can_scan(root) then
		fs.walk(root, function(path, name, kind)
			if checkpoint then
				checkpoint()
			end
			if kind == "directory" then
				if name == "cartridge" then
					local parent = vim.fs.dirname(path)
					table.insert(found, { name = vim.fs.basename(parent), path = parent, dir = path })
					return false
				end
				if is_workspace(path) or has_config(path) then
					return false
				end
			elseif name == "site.xml" then
				table.insert(sites, path)
			elseif name == "preferences.xml" then
				table.insert(preferences, path)
			elseif name:match("%.log$") then
				table.insert(logs, path)
			end
		end)
	end
	table.sort(found, function(a, b)
		if a.name == b.name then
			return a.path < b.path
		end
		return a.name < b.name
	end)
	table.sort(sites)
	table.sort(preferences)
	return found, sites, preferences, logs
end

local function precedence(configured, dw, sites)
	if #configured > 0 then
		return configured
	end
	local order = dw.cartridgesPath or dw.cartridgePath
	if not order or vim.trim(order) == "" then
		if dw.cartridge and #dw.cartridge > 0 then
			return dw.cartridge
		end
		for _, site in ipairs(sites) do
			local xml = fs.read(site, 4 * 1024 * 1024)
			order = xml and xml:match("<custom%-cartridges>(.-)</custom%-cartridges>")
			if order and vim.trim(order) ~= "" then
				break
			end
		end
	end
	return vim.split(order or "", ":", { plain = true, trimempty = true })
end

local function ordered(root, found, order)
	if #order == 0 then
		return found
	end
	local by_name, by_path, seen, result = {}, {}, {}, {}
	for _, cart in ipairs(found) do
		by_name[cart.name] = by_name[cart.name] or cart
		by_path[cart.path] = cart
		by_path[fs.relative(root, cart.path)] = cart
	end
	for _, item in ipairs(order) do
		local key = vim.trim(item):gsub("^%./", ""):gsub("/$", "")
		local cart = by_path[key] or by_name[key]
		if cart and not seen[cart.path] then
			seen[cart.path] = true
			table.insert(result, cart)
		end
	end
	return result
end

function M.at(root, configured, checkpoint)
	root = fs.absolute(root)
	local dw, err = M.read_config(root)
	dw = dw or {}
	local found, sites, preferences, logs = discover(root, checkpoint)
	local order = precedence(configured or config.options.cartridges.paths, dw, sites)
	-- Project contexts can be cached by editor features. Do not retain credentials.
	return {
		root = root,
		config_error = err,
		config = {
			hostname = dw.hostname,
			version = dw["code-version"] or dw.version,
			cartridge = dw.cartridge,
			cartridgesPath = dw.cartridgesPath or dw.cartridgePath,
		},
		ignore = config.options.upload.ignore,
		cartridges = ordered(root, found, order),
		all = found,
		preferences = preferences,
		logs = logs,
	}
end

function M.context(start, configured)
	return M.at(M.root(start), configured)
end

function M.cartridges(root, configured)
	return M.at(root, configured).cartridges
end

M.is_within = fs.within

function M.owner(context, path)
	if path and path ~= "" then
		for index, cart in ipairs(context.cartridges) do
			if fs.within(cart.dir, path) then
				return cart, index
			end
		end
	end
end

function M.cartridge_for(root, path, configured)
	return M.owner(M.at(root, configured), path)
end

function M.debug_path(ctx, path)
	local cart = M.owner(ctx, path)
	if cart and fs.within(ctx.root, path) and fs.is_file(path) then
		return "/" .. cart.name .. "/" .. fs.relative(cart.path, path)
	end
end

function M.source_path(ctx, remote)
	local name, tail = remote:match("^/?([%w_.%-]+)/cartridge/(.+)$")
	if not name or not fs.valid_relative(tail) then
		return nil
	end
	for _, cart in ipairs(ctx.cartridges) do
		if cart.name == name then
			local path = fs.join(cart.dir, tail)
			if path and fs.within(ctx.root, path) and fs.is_file(path) then
				return path
			end
		end
	end
end

function M.lookup(ctx, reference, suffixes, source)
	local search = ctx.cartridges
	local prefix, tail = reference:match("^/?([^/]+)/(.+)$")
	local name = reference:gsub("^/", "")
	if prefix == "~" or prefix == "*" then
		name = tail
		if prefix == "~" and source and source ~= "" then
			search = { (M.owner(ctx, source)) }
		end
	elseif prefix then
		for _, cart in ipairs(search) do
			if prefix == cart.name then
				search, name = { cart }, tail
				break
			end
		end
	end
	name = name:gsub("^cartridge/", "")
	if not fs.valid_relative(name) then
		return nil
	end
	if suffixes and suffixes[1] == ".isml" and not vim.startswith(name, "templates/") then
		name = "templates/default/" .. name
	end
	for _, cart in ipairs(search) do
		for _, suffix in ipairs(suffixes or { "" }) do
			local path = fs.join(cart.dir, name .. suffix)
			if fs.is_file(path) then
				return path, cart
			end
		end
	end
end

function M.resolve(root, reference, suffixes, configured, source)
	return M.lookup(M.at(root, configured), reference, suffixes, source or vim.api.nvim_buf_get_name(0))
end

function M.controllers(context)
	local files = {}
	for priority, cart in ipairs(context.cartridges) do
		fs.walk(cart.dir .. "/controllers", function(path, name, kind)
			if kind == "directory" then
				return false
			end
			if name:match("%.js$") then
				table.insert(files, { path = path, cartridge = cart, priority = priority })
			end
		end)
	end
	return files
end

function M.endpoints(controllers, checkpoint)
	local script = require("prophet.script")
	local document = require("prophet.document")
	local routes = {}
	for _, file in ipairs(controllers) do
		if checkpoint then
			checkpoint()
		end
		local text = fs.read(file.path)
		if text then
			vim.list_extend(routes, script.routes(document.new(text), file.path, file.cartridge, file.priority))
		end
	end
	table.sort(routes, script.route_order)
	return routes
end

function M.routes(root, configured)
	return M.endpoints(M.controllers(M.at(root, configured)))
end

return M
