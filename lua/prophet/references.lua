local api = vim.api
local document = require("prophet.document")
local isml = require("prophet.isml")
local markup = require("prophet.markup")
local project = require("prophet.project")
local fs = require("prophet.fs")
local script = require("prophet.script")
local M = {}

function M.buffer(buf)
	local ft = vim.bo[buf].filetype
	if
		ft == "isml"
		or api.nvim_buf_get_name(buf):match("%.isml$")
		or (ft == "" and (api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""):match("^%s*<"))
	then
		return isml.document(buf)
	end
	return document.new(table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
end

function M.read(path)
	local content = fs.read(path)
	if not content then
		return
	end
	if path:match("%.isml$") then
		return markup.parse(content)
	end
	return document.new(content)
end

function M.all(doc)
	if doc.refs then
		return doc.refs
	end
	doc.refs = script.scan(doc)
	for _, tag in ipairs(doc.tags or {}) do
		if tag.isml and not tag.closing then
			if tag.canonical == "isinclude" or tag.canonical == "isdecorate" or tag.canonical == "ismodule" then
				for _, attr in ipairs(tag.attributes) do
					if
						(attr.name == "template" or attr.name == "url")
						and attr.value
						and not attr.value:find("${", 1, true)
					then
						table.insert(doc.refs, {
							kind = attr.name == "url" and "route" or "template",
							head = attr.start,
							start = attr.value_start,
							stop = attr.value_stop,
							static = not tag.incomplete,
							value = attr.value,
						})
					end
				end
			elseif not require("prophet.tags")[tag.canonical] then
				table.insert(doc.refs, {
					kind = "custom",
					head = tag.start,
					start = tag.name_start,
					stop = tag.name_stop,
					static = true,
					value = tag.name,
				})
			end
		end
	end
	return doc.refs
end

function M.at(doc, pos, completing)
	for _, ref in ipairs(M.all(doc)) do
		if completing then
			if pos >= ref.start and pos <= ref.stop and ref.kind ~= "custom" then
				return ref
			end
		elseif ref.static and pos >= ref.head and pos <= ref.stop then
			return ref
		end
	end
	if completing and doc.tags then
		return isml.completion(doc, pos)
	end
end

local function script_target(index, value, source)
	local ctx = index.ctx
	local prefix, path = value:match("^/?([^/]+)/(.+)$")
	if prefix == "dw" then
		if not fs.valid_relative(value) then
			return
		end
		for _, folder in ipairs({ "types/", "@types/", "" }) do
			local file = fs.join(ctx.root, folder .. value .. ".d.ts")
			if fs.is_file(file) then
				return { path = file }
			end
		end
		return
	end
	if (prefix == "." or prefix == "..") and source then
		local cart = project.owner(ctx, source)
		local full = vim.fs.normalize(vim.fs.dirname(source) .. "/" .. value, { expand_env = false })
		if not cart or not fs.within(cart.dir, full) then
			return
		end
		prefix, path = "~", fs.relative(cart.path, full)
	end
	if not prefix or not fs.valid_relative(path) then
		return
	end
	local owner = project.owner(ctx, source)
	local key = path
	local explicit = path:match("%.js$") or path:match("%.json$") or path:match("%.ds$")
	if not vim.startswith(key, "cartridge/") then
		key = "cartridge/" .. key
	end
	for _, cart in ipairs(ctx.cartridges) do
		if prefix == "*" or cart.name == prefix or (prefix == "~" and owner == cart) then
			local file
			if explicit then
				file = index.files[cart.path][key]
			else
				file = index.modules[cart.path][key]
			end
			if file then
				return { path = file, cartridge = cart.name }
			end
		end
	end
end

local function target(index, ref, source)
	local ctx = index.ctx
	local value = ref.value
	if ref.kind == "module" then
		return script_target(index, value, source)
	elseif ref.kind == "super" then
		local owner, priority = project.owner(ctx, source)
		if owner then
			local relative = fs.relative(owner.dir, source)
			for i = priority + 1, #ctx.cartridges do
				local cart = ctx.cartridges[i]
				local path = fs.join(cart.dir, relative)
				if fs.is_file(path) then
					return { path = path, cartridge = cart.name }
				end
			end
		end
	elseif ref.kind == "key" or ref.kind == "bundle" then
		local bundle = index.bundles[ref.bundle or value]
		if bundle and (ref.kind == "bundle" or ref.bundle) then
			return bundle[ref.key or value]
		end
	elseif ref.kind == "route" or ref.kind == "extend" or ref.kind == "endpoint" then
		local priority
		if ref.kind ~= "route" then
			local _, own = project.owner(ctx, source)
			value = vim.fs.basename(source):gsub("%.js$", "") .. "-" .. value
			priority = ref.kind == "extend" and own or nil
		end
		for _, route in ipairs(index.routes) do
			if route.name == value and (not priority or route.priority > priority) then
				return route
			end
		end
	elseif ref.kind == "template" or ref.kind == "custom" then
		if ref.kind == "custom" then
			value = index.custom[value]
		end
		if value then
			local tpl = value:gsub("^/", ""):gsub("%.isml$", "")
			local hit = index.templates[tpl]
			if hit then
				return hit
			end
			local path, cart = project.lookup(ctx, value, { ".isml", "" }, source)
			if path and path:match("%.isml$") then
				return { path = path, cartridge = cart.name }
			end
		end
	end
end

function M.resolve(index, ref, source)
	if not ref or not ref.static then
		return
	end
	local result = target(index, ref, source)
	-- The filesystem may have changed since this workspace was indexed.
	if result and fs.within(index.ctx.root, result.path) and fs.is_file(result.path) then
		return result
	end
end

return M
