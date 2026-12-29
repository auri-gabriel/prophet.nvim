local api = vim.api
local document = require("prophet.document")
local config = require("prophet.config")
local script = require("prophet.script")
local M = { namespace = api.nvim_create_namespace("prophet.javascript") }

local scopes = {
	function_expression = true,
	function_declaration = true,
	arrow_function = true,
	generator_function = true,
	generator_function_declaration = true,
	method_definition = true,
}

function M.backend(path)
	local relative = path:match("/cartridge/(.+%.js)$")
	if not relative then
		return false
	end
	for section in relative:gmatch("([^/]+)/") do
		if
			section == "static"
			or section == "client"
			or section == "js"
			or section == "default"
			or section == "node_modules"
		then
			return false
		end
	end
	return true
end

local function report(issues, code, message, row, col, last, finish)
	table.insert(issues, {
		lnum = row,
		col = col,
		end_lnum = last,
		end_col = finish,
		message = message,
		source = "prophet",
		code = code,
		severity = code == "global-require" and vim.diagnostic.severity.WARN or vim.diagnostic.severity.ERROR,
	})
end

local function tree(text)
	local parser = vim.treesitter.get_string_parser(text, "javascript")
	local parsed = parser:parse()
	return parsed and parsed[1] and parsed[1]:root()
end

local function global_import(node, text)
	local name = node:field("name")[1]
	local call = node:field("value")[1]
	if not name or name:type() ~= "identifier" or not call or call:type() ~= "call_expression" then
		return
	end
	local fn = call:field("function")[1]
	local args = call:field("arguments")[1]
	if not fn or vim.treesitter.get_node_text(fn, text) ~= "require" or not args then
		return
	end
	for child in args:iter_children() do
		if child:named() and child:type() ~= "comment" then
			if child:type() == "string" and not vim.treesitter.get_node_text(child, text):match("^['\"]dw/") then
				return vim.treesitter.get_node_text(name, text), call
			end
			break
		end
	end
end

local function analyze(root, text, issues)
	local imports, used = {}, {}
	local stack = { { node = root, global = true } }
	while #stack > 0 do
		local item = table.remove(stack)
		local node = item.node
		local kind = node:type()
		local global = item.global and not scopes[kind]
		if node:missing() or kind == "ERROR" then
			report(
				issues,
				"syntax",
				kind == "ERROR" and "Invalid JavaScript syntax" or "Expected " .. kind,
				node:range()
			)
		else
			if global and kind == "variable_declarator" then
				local name, call = global_import(node, text)
				if name then
					imports[name] = call
				end
			elseif global and (kind == "identifier" or kind == "shorthand_property_identifier") then
				local parent = node:parent()
				if not parent or parent:type() ~= "variable_declarator" or parent:field("name")[1] ~= node then
					used[vim.treesitter.get_node_text(node, text)] = true
				end
			end
			if global or node:has_error() then
				for child in node:iter_children() do
					if child:named() or child:missing() then
						table.insert(stack, { node = child, global = global })
					end
				end
			end
		end
	end
	if not root:has_error() then
		for name, call in pairs(imports) do
			if not used[name] then
				report(
					issues,
					"global-require",
					"Move the import of " .. name .. " into the function that uses it",
					call:range()
				)
			end
		end
	end
end

function M.check(text, es5, parser)
	local issues = {}
	local ok, root
	if parser ~= false then
		ok, root = pcall(tree, text)
	end
	if ok and root then
		analyze(root, text, issues)
	end
	if es5 then
		local doc = document.new(text)
		for _, token in ipairs(script.modern_declarations(text)) do
			local row, col = doc:position(token.start)
			report(
				issues,
				"es5",
				"Use var instead of " .. token.word .. " for ES5 compatibility",
				row,
				col,
				row,
				col + #token.word
			)
		end
	end
	table.sort(issues, function(a, b)
		if a.lnum == b.lnum then
			return a.col < b.col
		end
		return a.lnum < b.lnum
	end)
	return issues, not not (ok and root)
end

function M.validate(buf)
	local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
	local issues, parsed = M.check(text, config.options.diagnostics.es5)
	vim.diagnostic.set(M.namespace, buf, issues)
	return issues, parsed
end

function M.setup(group)
	vim.diagnostic.reset(M.namespace)
	local options = config.options.diagnostics
	if not options.enabled or not options.scripts then
		return
	end
	api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "InsertLeave" }, {
		group = group,
		pattern = "*/cartridge/*.js",
		callback = function(event)
			if M.backend(api.nvim_buf_get_name(event.buf)) then
				M.validate(event.buf)
			end
		end,
	})
end
return M
