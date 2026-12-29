local project = require("prophet.project")
local fs = require("prophet.fs")
local properties = require("prophet.properties")
local markup = require("prophet.markup")
local work = require("prophet.work")
local M = {}
local pending, ready = {}, {}

local function register_tags(index, path)
	local text = fs.read(path)
	if not text then
		return
	end
	for _, tag in ipairs(markup.parse(text).tags) do
		if tag.canonical == "ismodule" and not tag.closing then
			local name, template = tag.attrs.name, tag.attrs.template
			if name and name.value and template and template.value and name.value:match("^[%w_%-]+$") then
				local key = "is" .. name.value:lower()
				index.custom[key] = index.custom[key] or template.value
			end
		end
	end
end

local function register_bundle(index, path, bundle, cart)
	local text = fs.read(path)
	if not text then
		return
	end
	local records = index.bundles[bundle] or {}
	index.bundles[bundle] = records
	local entries = properties.parse(vim.split(text, "\r?\n"))
	for i = #entries, 1, -1 do
		local item = entries[i]
		records[item.key] = records[item.key]
			or {
				path = path,
				line = item.line,
				value = item.value,
				cartridge = cart.name,
			}
	end
end

local function module_alias(dir, path)
	if vim.fs.basename(path) == "main.js" then
		return path
	end
	local ok, info = pcall(vim.json.decode, fs.read(path, 256 * 1024) or "")
	if ok and type(info) == "table" and type(info.main) == "string" then
		local name = info.main:gsub("^%./", "")
		if not name:match("%.js$") and not name:match("%.json$") then
			name = name .. ".js"
		end
		local target = fs.join(dir, name)
		if fs.is_file(target) then
			return target
		end
	end
end

local skipped = { client = true, static = true }
local function collect(index, cart, checkpoint)
	local modules = {}
	index.modules[cart.path] = modules
	index.files[cart.path] = {}
	fs.walk(cart.dir, function(path, name, kind)
		checkpoint()
		local relative = fs.relative(cart.dir, path)
		if kind == "directory" then
			if relative == "templates" or relative == "templates/default" then
				return true
			end
			return not skipped[name] and name:sub(1, 1) ~= "."
		end
		local template = relative:match("^templates/default/(.+)%.isml$")
		local bundle = relative:match("^templates/resources/([^/]+)%.properties$")
		if name:match("%.log$") then
			table.insert(index.ctx.logs, path)
		elseif template then
			index.templates[template] = index.templates[template] or { path = path, cartridge = cart.name }
			table.insert(index.sources, path)
			if name:lower():find("modules", 1, true) then
				register_tags(index, path)
			end
		elseif bundle then
			register_bundle(index, path, bundle, cart)
		elseif not relative:match("^templates/") and name:sub(1, 1) ~= "." then
			local js = name:match("%.js$") or name:match("%.ds$")
			if js then
				table.insert(index.sources, path)
			end
			if (js or name:match("%.json$")) and not relative:match("^controllers/") then
				if name == "main.js" or name == "package.json" then
					local dir = vim.fs.dirname(path)
					local alias = module_alias(dir, path)
					local key = fs.relative(cart.path, dir)
					if alias and (not modules[key] or name == "package.json") then
						modules[key] = alias
					end
				end
				if name ~= "package.json" then
					local key = "cartridge/" .. relative:gsub("%.%w+$", "")
					index.files[cart.path]["cartridge/" .. relative] = path
					if not modules[key] or name:match("%.js$") then
						modules[key] = path
					end
				end
			end
		end
	end)
end

function M.build(root, checkpoint)
	local context = project.at(root, nil, checkpoint)
	local index = { ctx = context, templates = {}, custom = {}, modules = {}, files = {}, bundles = {}, sources = {} }
	for _, cart in ipairs(context.cartridges) do
		collect(index, cart, checkpoint)
	end
	index.controllers = project.controllers(context)
	table.sort(context.logs)
	index.routes = project.endpoints(index.controllers, checkpoint)
	return index
end

function M.invalidate(root)
	for key, job in pairs(pending) do
		if not root or root == key then
			job.cancel()
			pending[key] = nil
		end
	end
	if root then
		ready[root] = nil
	else
		ready = {}
	end
end

function M.current(data)
	return ready[data.ctx.root] == data
end

function M.get(root, callback)
	root = root or project.root()
	if ready[root] then
		if callback then
			callback(ready[root])
		end
		return ready[root]
	end
	if pending[root] then
		if callback then
			table.insert(pending[root].callbacks, callback)
		end
		return nil, "Still indexing the project"
	end
	local job = { callbacks = callback and { callback } or {} }
	pending[root] = job
	job.cancel = work.start(function(checkpoint)
		return M.build(root, checkpoint)
	end, function(index, err)
		pending[root] = nil
		ready[root] = index
		if err then
			vim.notify("Prophet: could not index the project. Check the workspace configuration.", vim.log.levels.ERROR)
		end
		for _, cb in ipairs(job.callbacks) do
			cb(index, err)
		end
	end)
	if ready[root] then
		return ready[root]
	end
	if not pending[root] then
		return nil, "Could not index the project"
	end
	return nil, "Still indexing the project"
end

function M.setup(group, command)
	M.invalidate()
	vim.api.nvim_create_autocmd({ "BufWritePost", "FileChangedShellPost" }, {
		group = group,
		pattern = { "*.js", "*.ds", "*.isml", "*.properties", "*.json", "site.xml", ".project" },
		callback = function(event)
			local path = vim.api.nvim_buf_get_name(event.buf)
			if path ~= "" then
				M.invalidate(project.root(path))
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufReadPost", {
		group = group,
		pattern = { "*/cartridge/*.js", "*/cartridge/*.ds", "*/cartridge/*.isml" },
		callback = function(event)
			local path = vim.api.nvim_buf_get_name(event.buf)
			local root = project.root(path)
			vim.schedule(function()
				M.get(root)
			end)
		end,
	})
	command("ProphetRefresh", function()
		local root = project.root()
		M.invalidate(root)
		M.get(root, function(index)
			if index then
				vim.notify(("Prophet: indexed %d cartridges"):format(#index.ctx.cartridges))
			end
		end)
	end)
end

return M
