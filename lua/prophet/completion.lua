local api = vim.api
local refs = require("prophet.references")
local project = require("prophet.project")
local index = require("prophet.index")
local M = {}

local function quote(text)
	return "'" .. text:gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end

local function modules(data, source, base, add)
	local owner = project.owner(data.ctx, source)
	local tail = base:match("^[*~]/(.*)$")
	local short = tail and not vim.startswith("cartridge/", tail) and not vim.startswith(tail, "cartridge/")
	local leading = vim.startswith(base, "/") and "/" or ""
	for _, cart in ipairs(data.ctx.cartridges) do
		for relative in pairs(data.modules[cart.path]) do
			local path = short and relative:gsub("^cartridge/", "") or relative
			add("*/" .. path, cart.name)
			if owner == cart then
				add("~/" .. path, cart.name)
			end
			add(leading .. cart.name .. "/" .. path, cart.name)
			if owner == cart and base:match("^%.") then
				local prefix = vim.fs.dirname(source) .. "/"
				local file = cart.path .. "/" .. relative
				local up = ""
				while not vim.startswith(file, prefix) and #prefix > #cart.dir + 1 do
					prefix = vim.fs.dirname(prefix:sub(1, -2)) .. "/"
					up = up .. "../"
				end
				if vim.startswith(file, prefix) then
					add((up == "" and "./" or up) .. file:sub(#prefix + 1), cart.name)
				end
			end
		end
	end
end

local function candidates(ctx, root, source, base)
	local result, seen = {}, {}
	local function add(word, menu, expansion)
		if vim.startswith(word, base) then
			local insert = ctx.empty and (expansion or quote(word)) or word
			if not seen[insert] and not insert:find("%c") then
				seen[insert] = true
				table.insert(result, { word = insert, menu = menu })
			end
		end
	end
	local kind = ctx.kind
	for _, name in ipairs(ctx.values or {}) do
		add(ctx.legacy and name:sub(3) or name, "ISML " .. kind)
	end
	if kind == "tag" and not ctx.legacy then
		for name in pairs(require("prophet.markup_snippets")) do
			if not vim.startswith(name, "is") and name ~= "html5" and name ~= "doctype" then
				add(name, "HTML tag")
			end
		end
	elseif kind == "method" then
		for _, name in ipairs({ "append", "prepend", "replace" }) do
			add(name, "server")
		end
	elseif kind == "module" and (base == "" or vim.startswith("dw/", base) or vim.startswith(base, "dw/")) then
		for _, name in ipairs(require("prophet.classes")) do
			add(name, "SFCC API")
		end
	end
	if kind == "attribute" or kind == "value" or kind == "method" or kind == "endpoint" or base:match("^dw/") then
		return result
	end
	local data = index.get(root)
	if not data then
		return result
	end
	if kind == "tag" then
		for name, path in pairs(data.custom) do
			add(name, path)
		end
	elseif kind == "module" then
		modules(data, source, base, add)
	elseif kind == "key" or kind == "bundle" then
		local bundles = vim.tbl_keys(data.bundles)
		table.sort(bundles)
		for _, bundle in ipairs(bundles) do
			local entries = data.bundles[bundle]
			if kind == "bundle" then
				if not ctx.key or entries[ctx.key] then
					add(bundle, "Resource bundle")
				end
			elseif not ctx.bundle or bundle == ctx.bundle then
				for key in pairs(entries) do
					add(key, bundle, quote(key) .. ", " .. quote(bundle) .. ", null")
				end
			end
		end
	elseif kind == "template" then
		local prefix = vim.startswith(base, "/") and "/" or ""
		for name, item in pairs(data.templates) do
			add(prefix .. name, item.cartridge)
		end
	elseif kind == "route" or kind == "extend" then
		local controller = vim.fs.basename(source):gsub("%.js$", "")
		local _, priority = project.owner(data.ctx, source)
		for _, route in ipairs(data.routes) do
			if kind == "route" then
				add(route.name, route.cartridge)
			elseif route.controller == controller and (not priority or route.priority > priority) then
				add(route.action, route.cartridge)
			end
		end
	end
	return result
end

-- The first pass of omnifunc asks for a byte column. Neovim can temporarily
-- remove the base text before calling the second pass, so keep the context.
local function context(buf, row, col)
	local doc = refs.buffer(buf)
	if not doc.starts[row] then
		return
	end
	local pos = doc.starts[row] + col
	local ref = refs.at(doc, pos, true)
	if not ref then
		return
	end
	local start = ref.empty and pos or ref.start
	if start < doc.starts[row] then
		return
	end
	return {
		ref = ref,
		start = start - doc.starts[row],
		base = doc.text:sub(start, pos - 1),
		source = api.nvim_buf_get_name(buf),
	}
end

local function complete(ctx, base)
	local result = candidates(ctx.ref, project.root(ctx.source), ctx.source, base)
	table.sort(result, function(a, b)
		return a.word < b.word
	end)
	return result
end

function M.complete(buf, row, col)
	local ctx = context(buf, row, col)
	if not ctx then
		return -2, {}
	end
	return ctx.start, complete(ctx, ctx.base)
end

local active
function M.omnifunc(findstart, base)
	local buf = api.nvim_get_current_buf()
	local pos = api.nvim_win_get_cursor(0)
	local col = pos[2]
	if vim.fn.mode():sub(1, 1) ~= "i" and col == #api.nvim_get_current_line() - 1 then
		col = col + 1
	end
	if findstart == 1 then
		active = context(buf, pos[1], col)
		if not active and vim.b[buf].prophet_completion_fallback == "javascriptcomplete#CompleteJS" then
			active = { buf = buf, fallback = true }
			return vim.fn["javascriptcomplete#CompleteJS"](findstart, base)
		end
		if active then
			active.buf = buf
		end
		return active and active.start or -2
	end
	local ctx = active and active.buf == buf and active or context(buf, pos[1], col)
	active = nil
	if ctx and ctx.fallback then
		return vim.fn["javascriptcomplete#CompleteJS"](findstart, base)
	end
	return ctx and complete(ctx, base) or {}
end

return M
