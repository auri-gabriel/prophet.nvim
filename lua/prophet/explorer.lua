local api = vim.api
local fs = require("prophet.fs")
local index = require("prophet.index")
local project = require("prophet.project")
local create = require("prophet.create")
local override = require("prophet.override")
local M = {}

local function children(root, dir)
	local result = {}
	if not fs.within(root, dir) then
		return result
	end
	fs.walk(dir, function(path, name, kind)
		if not name:find("%c") then
			table.insert(result, { path = path, name = name, folder = kind == "directory" })
		end
		return false
	end)
	table.sort(result, function(a, b)
		if a.folder ~= b.folder then
			return a.folder
		end
		return a.name < b.name
	end)
	return result
end

local function add(view, node, depth, parent)
	node.depth = depth
	node.parent = parent
	node.key = node.key or node.path
	table.insert(view.nodes, node)
	return node.folder and view.expanded[node.key]
end

local function files(view)
	local ctx = view.data.ctx
	local function append(node, depth, parent)
		if add(view, node, depth, parent) then
			for _, child in ipairs(children(ctx.root, node.path)) do
				append(child, depth + 1, node)
			end
		end
	end
	local listed = {}
	local function cartridge(cart, inactive)
		if listed[cart.path] or cart.name:find("%c") then
			return
		end
		listed[cart.path] = true
		local name = fs.relative(ctx.root, cart.path)
		if name == "" then
			name = cart.name
		end
		append({ path = cart.dir, name = name .. (inactive and " (inactive)" or ""), folder = true }, 0)
	end
	for _, cart in ipairs(ctx.cartridges) do
		cartridge(cart, false)
	end
	for _, cart in ipairs(ctx.all) do
		cartridge(cart, true)
	end
end

local function controllers(view)
	local actions = {}
	for _, route in ipairs(view.data.routes) do
		actions[route.path] = actions[route.path] or {}
		table.insert(actions[route.path], route)
	end
	for _, file in ipairs(view.data.controllers) do
		local name = vim.fs.basename(file.path)
		local match = name:lower():find(view.filter, 1, true)
		local routes = vim.tbl_filter(function(route)
			return match or route.name:lower():find(view.filter, 1, true)
		end, actions[file.path] or {})
		if match or #routes > 0 then
			local node = { name = name .. " [" .. file.cartridge.name .. "]", path = file.path, folder = #routes > 0 }
			if view.expanded[node.path] == nil then
				view.expanded[node.path] = true
			end
			if add(view, node, 0) then
				for _, route in ipairs(routes) do
					add(view, {
						name = route.action .. " [" .. route.method .. "]",
						path = file.path,
						line = route.line,
						col = route.col,
						key = file.path .. ":" .. route.line .. ":" .. route.col,
					}, 1, node)
				end
			end
		end
	end
end

local function active(view)
	return api.nvim_win_is_valid(view.win) and api.nvim_win_get_buf(view.win) == view.buf
end

local function selected(view)
	return view.nodes[api.nvim_win_get_cursor(view.win)[1]]
end

local function render(view, focus)
	if not active(view) then
		return
	end
	view.nodes = {}
	if view.mode == "controllers" then
		controllers(view)
	else
		files(view)
	end
	local lines, position = {}, 1
	for i, node in ipairs(view.nodes) do
		local prefix = node.folder and (view.expanded[node.key] and "- " or "+ ") or "  "
		lines[i] = string.rep("  ", node.depth) .. prefix .. node.name
		if node.key == focus then
			position = i
		end
	end
	if #lines == 0 then
		lines = { view.mode == "controllers" and "No matching controllers" or "No cartridges. Press c to create one." }
	end
	vim.bo[view.buf].modifiable = true
	api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
	vim.bo[view.buf].modifiable = false
	api.nvim_win_set_cursor(view.win, { position, 0 })
end

local function reload(view, focus)
	index.get(view.root, function(data)
		if not data or not active(view) then
			return
		end
		view.data = data
		render(view, focus)
	end)
end

local function open(view, path, line, col)
	if not active(view) then
		return
	end
	if not fs.within(view.root, path) or not fs.is_file(path) then
		return vim.notify("Prophet: file is unavailable. Press r to refresh.", vim.log.levels.WARN)
	end
	api.nvim_win_close(view.win, true)
	local ok = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(path))
	if not ok then
		return vim.notify("Prophet: save changes before opening " .. path, vim.log.levels.WARN)
	end
	if line then
		api.nvim_win_set_cursor(0, { math.min(line, api.nvim_buf_line_count(0)), (col or 1) - 1 })
	end
end

local function mappings(view)
	local function map(key, desc, fn)
		vim.keymap.set("n", key, function()
			if active(view) then
				fn(selected(view))
			end
		end, { buffer = view.buf, silent = true, nowait = true, desc = desc })
	end
	for _, key in ipairs({ "q", "<Esc>" }) do
		map(key, "Close", function()
			api.nvim_win_close(view.win, true)
		end)
	end
	map("r", "Refresh", function(node)
		index.invalidate(view.root)
		reload(view, node and node.key)
	end)
	local function enter(node)
		if not node then
			return
		end
		if node.folder then
			view.expanded[node.key] = not view.expanded[node.key]
			render(view, node.key)
		else
			open(view, node.path, node.line, node.col)
		end
	end
	map("<CR>", "Toggle or open", enter)
	map("l", "Expand or open", function(node)
		if node and node.folder and view.expanded[node.key] then
			return
		end
		enter(node)
	end)
	map("h", "Collapse or select parent", function(node)
		if not node then
			return
		end
		if node.folder and view.expanded[node.key] then
			enter(node)
		elseif node.parent then
			render(view, node.parent.key)
		end
	end)
	if view.mode == "controllers" then
		map("o", "Open controller", function(node)
			if node then
				open(view, node.path, node.line, node.col)
			end
		end)
		return
	end
	for key, kind in pairs({ a = "file", A = "folder", c = "cartridge" }) do
		map(key, "Create " .. kind, function(node)
			if not view.data or (not node and kind ~= "cartridge") then
				return
			end
			local dir = node and (node.folder and node.path or vim.fs.dirname(node.path)) or view.root
			create.prompt(view.data.ctx, dir, kind, nil, function(path)
				if kind == "file" then
					return open(view, path)
				end
				view.expanded[dir] = true
				reload(view, kind == "cartridge" and path .. "/cartridge" or path)
			end)
		end)
	end
	map("o", "Override file", function(node)
		if not node or node.folder then
			return
		end
		local _, err = override.pick(view.data.ctx, node.path, "copy", function(path)
			open(view, path)
		end)
		if err then
			vim.notify("Prophet: " .. err, vim.log.levels.WARN)
		end
	end)
end

function M.open(mode, filter)
	local source = api.nvim_buf_get_name(0)
	local root = project.root(source)
	local buf = api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = "prophet-explorer"
	api.nvim_buf_set_lines(buf, 0, -1, false, { "Indexing cartridges…" })
	vim.bo[buf].modifiable = false
	local width = math.max(1, math.min(110, math.floor(vim.o.columns * 0.8)))
	local height = math.max(1, math.floor((vim.o.lines - 2) * 0.75))
	local win = api.nvim_open_win(buf, true, {
		relative = "editor",
		width = width,
		height = height,
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2),
		border = "rounded",
		title = mode == "controllers" and " Prophet controllers " or " Prophet cartridges ",
		footer = mode == "controllers" and " Enter toggle/jump • o open • r refresh • q close "
			or " Enter open • a file • A folder • c cartridge • o override • r refresh • q close ",
	})
	vim.wo[win].cursorline = true
	vim.wo[win].wrap = false
	local view =
		{ win = win, buf = buf, root = root, nodes = {}, expanded = {}, mode = mode, filter = (filter or ""):lower() }
	local dir = vim.fs.dirname(source)
	while dir and dir ~= root and fs.relative(root, dir) do
		view.expanded[dir] = true
		dir = vim.fs.dirname(dir)
	end
	mappings(view)
	reload(view, source)
	return view
end

return M
