local api = vim.api
local refs = require("prophet.references")
local index = require("prophet.index")
local isml = require("prophet.isml")
local script = require("prophet.script")
local properties = require("prophet.properties")
local fs = require("prophet.fs")
local project = require("prophet.project")
local work = require("prophet.work")
local M = {}

local function current()
	local doc = refs.buffer(0)
	return refs.at(doc, doc:cursor()), api.nvim_buf_get_name(0), doc
end

local function resolve(ref, source)
	if not ref then
		return nil, "No SFCC reference under the cursor"
	end
	local data, err = index.get()
	if not data then
		return nil, err
	end
	local result = refs.resolve(data, ref, source)
	if not result then
		return nil, "No local definition for " .. ref.value
	end
	return result, nil, data
end

function M.goto_reference()
	if vim.bo.filetype == "dwlog" or api.nvim_buf_get_name(0):match("%.log$") then
		return require("prophet.logs").goto_reference()
	end
	local item, err = resolve(current())
	if not item then
		return nil, err
	end
	local ok = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(item.path))
	if not ok then
		return nil, "Could not open the definition. Check for unsaved changes."
	end
	api.nvim_win_set_cursor(0, { math.min(item.line or 1, api.nvim_buf_line_count(0)), (item.col or 1) - 1 })
	return item.path
end

function M.hover()
	local ref, source, doc = current()
	if ref and ref.kind == "module" and vim.tbl_contains(require("prophet.classes"), ref.value) then
		return "Salesforce Commerce Cloud API\n" .. ref.value:gsub("/", ".")
	end
	local item, _, data = resolve(ref, source)
	if not item then
		return doc.tags and isml.hover(0) or nil
	end
	local lines = {}
	if item.name then
		table.insert(lines, item.name .. " [" .. item.method .. "]")
	elseif item.value then
		table.insert(lines, (ref.key or ref.value) .. " = " .. item.value)
	else
		table.insert(lines, ref.value)
	end
	local location = fs.relative(data.ctx.root, item.path)
	table.insert(lines, location .. (item.line and (":" .. item.line) or ""))
	return table.concat(lines, "\n")
end

local function quickfix(title, entries)
	vim.fn.setqflist({}, " ", { title = title, items = entries })
	vim.cmd("copen")
end

function M.list(group, filter)
	index.get(nil, function(data)
		if not data then
			return
		end
		local entries = {}
		for _, item in ipairs(data[group]) do
			local name = item.name or vim.fs.basename(item.path)
			if name:lower():find(filter:lower(), 1, true) then
				local label = item.method and ("%s, %s"):format(item.method, item.cartridge) or item.cartridge.name
				table.insert(entries, {
					filename = item.path,
					lnum = item.line or 1,
					col = item.col or 1,
					text = ("%s [%s]"):format(name, label),
				})
			end
		end
		quickfix("Prophet " .. group, entries)
	end)
end

-- Retain the synchronous Lua API. User commands wait for the shared index.
function M.routes()
	return project.routes(project.root())
end

function M.symbols(buf)
	buf = buf or 0
	local path = api.nvim_buf_get_name(buf)
	local result = {}
	if path:match("%.properties$") then
		for _, entry in ipairs(properties.parse(api.nvim_buf_get_lines(buf, 0, -1, false))) do
			table.insert(result, { lnum = entry.line - 1, col = 0, name = entry.key })
		end
	elseif path:match("%.js$") or path:match("%.ds$") then
		for _, route in ipairs(script.routes(refs.buffer(buf), path, {}, 1)) do
			table.insert(result, {
				lnum = route.line - 1,
				col = route.col - 1,
				name = route.name,
				label = route.name .. " [" .. route.method .. "]",
			})
		end
	else
		return isml.symbols(buf)
	end
	return result
end

-- Resolve from an open buffer when possible. A user may be editing a call
-- before the changed source is saved to the workspace.
local function sources()
	local loaded = {}
	for _, buf in ipairs(api.nvim_list_bufs()) do
		if api.nvim_buf_is_loaded(buf) then
			loaded[api.nvim_buf_get_name(buf)] = buf
		end
	end
	return function(path)
		local buf = loaded[path]
		if buf and api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == path then
			return refs.buffer(buf)
		end
		return refs.read(path)
	end
end

local function target(data, ref, path)
	if path:match("%.properties$") then
		local line = api.nvim_win_get_cursor(0)[1]
		for _, entry in ipairs(properties.parse(api.nvim_buf_get_lines(0, 0, -1, false))) do
			if line >= entry.line and line <= (entry.last or entry.line) then
				return { path = path, line = entry.line }
			end
		end
		return
	end
	if ref and (ref.kind == "extend" or ref.kind == "endpoint") then
		return { name = vim.fs.basename(path):gsub("%.js$", "") .. "-" .. ref.value }
	elseif ref then
		return refs.resolve(data, ref, path)
	elseif path:match("%.js$") or path:match("%.ds$") or path:match("%.isml$") or path:match("%.json$") then
		return { path = path }
	end
end

local function matches(data, definition, ref, path)
	if not ref.static or ref.kind == "bundle" or ref.kind == "endpoint" then
		return false
	end
	if definition.name then
		return ref.kind == "route" and ref.value == definition.name
	end
	if definition.line and ref.kind ~= "key" then
		return false
	end
	local item = refs.resolve(data, ref, path)
	return item and item.path == definition.path and item.line == definition.line
end

local cancel_search
function M.references()
	local ref, source = current()
	local data, err = index.get()
	if not data then
		return nil, err
	end
	local definition = target(data, ref, source)
	if not definition then
		return nil, "Select a local template, module, resource key or route"
	end
	if cancel_search then
		cancel_search()
	end
	local read = sources()
	cancel_search = work.start(function(checkpoint)
		local entries = {}
		for _, path in ipairs(data.sources) do
			checkpoint()
			if not index.current(data) then
				return
			end
			local doc = fs.within(data.ctx.root, path) and read(path)
			if doc then
				for _, candidate in ipairs(refs.all(doc)) do
					if matches(data, definition, candidate, path) then
						local row, col = doc:position(candidate.start)
						table.insert(
							entries,
							{ filename = path, lnum = row + 1, col = col + 1, text = candidate.value }
						)
					end
				end
			end
		end
		return entries
	end, function(entries, failure)
		if failure then
			vim.notify("Prophet: reference search failed", vim.log.levels.WARN)
		elseif entries then
			quickfix("Prophet references", entries)
		else
			vim.notify("Prophet: project changed. Run the reference search again.")
		end
	end)
	return true
end

return M
