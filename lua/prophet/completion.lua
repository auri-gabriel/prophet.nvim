local project = require("prophet.project")
local fs = require("prophet.fs")
local config = require("prophet.config")
local M = {}

local isml = require("prophet.isml")
local dw_modules = {
	"dw.catalog",
	"dw.content",
	"dw.crypto",
	"dw.io",
	"dw.net",
	"dw.object",
	"dw.order",
	"dw.system",
	"dw.template",
	"dw.util",
	"dw.web",
}
local server_methods = { "append", "prepend", "replace" }

local function items(values, kind)
	local result = {}
	for _, value in ipairs(values) do
		result[#result + 1] = { word = value, menu = kind }
	end
	return result
end

function M.omnifunc(findstart, base)
	if findstart == 1 then
		local line = vim.api.nvim_get_current_line()
		local column = vim.api.nvim_win_get_cursor(0)[2]
		local start = column
		while start > 0 and line:sub(start, start):match("[%w_./~-]") do
			start = start - 1
		end
		return start
	end
	local line = vim.api.nvim_get_current_line()
	local before = line:sub(1, vim.api.nvim_win_get_cursor(0)[2] + 1)
	local doc = isml.document(0)
	local pos = doc:cursor() + ((vim.fn.mode():sub(1, 1) == "i") and 0 or 1)
	local context = isml.completion(doc, pos)
	if context and context.kind ~= "template" and #context.values > 0 then
		local values = {}
		for _, value in ipairs(context.values) do
			if context.legacy then
				value = value:sub(3)
			end
			if vim.startswith(value, base) then
				table.insert(values, value)
			end
		end
		table.sort(values)
		return items(values, "ISML " .. context.kind)
	end
	if before:match("Resource%.msg[f]?%s*%(%s*[\"'][^\"']*$") then
		local result = {}
		for _, cartridge in ipairs(project.cartridges(project.root(), config.options.cartridges.paths)) do
			local resources = vim.fs.find(function(name)
				return name:match("%.properties$")
			end, {
				type = "file",
				path = vim.fs.joinpath(cartridge.path, "cartridge", "templates", "resources"),
				limit = 500,
			})
			for _, path in ipairs(resources) do
				for _, value in ipairs(vim.fn.readfile(path)) do
					local key = value:match("^([^#!][^=]*)=")
					if key and vim.startswith(key, base) then
						result[#result + 1] = { word = key, menu = vim.fs.basename(path) }
					end
				end
			end
		end
		return result
	end
	if before:match("URLUtils%.[%w_]+%s*%(%s*[\"'][^\"']*$") then
		local result = {}
		for _, route in ipairs(project.routes(project.root(), config.options.cartridges.paths)) do
			if vim.startswith(route.name, base) then
				result[#result + 1] = { word = route.name, menu = route.path }
			end
		end
		return result
	end
	if before:match("server%.[%w_]*$") then
		return items(
			vim.tbl_filter(function(method)
				return vim.startswith(method, base)
			end, server_methods),
			"server method"
		)
	end
	if before:match("require%s*%(%s*[\"']dw/[^\"']*$") then
		local normalized = base:gsub("/", ".")
		return items(
			vim.tbl_filter(function(module)
				return vim.startswith(module, normalized)
			end, dw_modules),
			"SFCC API"
		)
	end
	if before:match("template%s*=%s*[\"'][^\"']*$") or before:match("require%s*%(%s*[\"'][~*]?/?[^\"']*$") then
		local result = {}
		for _, cartridge in ipairs(project.cartridges(project.root(), config.options.cartridges.paths)) do
			local base_path = vim.fs.joinpath(cartridge.path, "cartridge")
			for _, path in
				ipairs(vim.fs.find(function(name)
					return name:match("%.isml$") or name:match("%.js$")
				end, { type = "file", path = base_path, limit = 500 }))
			do
				local relative = fs.relative(base_path, path)
				if vim.startswith(relative, base) then
					result[#result + 1] =
						{ word = relative:gsub("%.isml$", ""):gsub("%.js$", ""), menu = cartridge.name }
				end
			end
		end
		return result
	end
	return {}
end

return M
