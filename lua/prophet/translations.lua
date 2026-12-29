local fs = require("prophet.fs")
local M = {}
local resources = "templates/resources/"

local function valid_locale(name)
	return name:match("^[a-z][a-z][a-z]?$") or name:match("^[a-z][a-z][a-z]?_[A-Za-z0-9]+$")
end

local function add_locale(set, locale)
	if valid_locale(locale) then
		set[locale] = true
		set[locale:match("^[a-z]+")] = true
	end
end

local function site_locales(context)
	local set = {}
	for _, path in ipairs(context.preferences) do
		local xml = fs.read(path, 4 * 1024 * 1024) or ""
		xml = xml:gsub("<!%-%-.-%-%->", "")
		for attrs, values in xml:gmatch("<preference%s+([^>]+)>(.-)</preference%s*>") do
			if attrs:match([=[=%s*["']SiteLocales["']]=]) then
				for locale in values:gmatch("[^:]+") do
					add_locale(set, vim.trim(locale))
				end
			end
		end
	end
	return set
end

-- A bundle can contain underscores. Only strip recognized locale suffixes.
function M.identify(path, known)
	local name = vim.fs.basename(path):gsub("%.properties$", "")
	local bundle, locale = name:match("^(.+)_([a-z][a-z][a-z]?_[A-Z][A-Z])$")
	if not bundle then
		bundle, locale = name:match("^(.+)_([a-z][a-z][a-z]?)$")
		if locale and #locale == 3 and not (known and known[locale]) then
			bundle = nil
		end
	end
	if bundle then
		return bundle, locale
	end
	return name, "default"
end

local function sorted(map)
	local keys = vim.tbl_keys(map)
	table.sort(keys)
	return keys
end

function M.rows(context, files, records)
	local locales = site_locales(context)
	local bundles = {}
	for _, path in ipairs(files) do
		if vim.endswith(vim.fs.dirname(path), "/cartridge/templates/resources") then
			local name, locale = M.identify(path, locales)
			add_locale(locales, locale)
			bundles[name] = bundles[name] or {}
			local values, err = records(path)
			if not values then
				return nil, err
			end
			for key, value in pairs(values) do
				local entry = bundles[name][key] or {}
				entry[locale] = entry[locale] or value
				bundles[name][key] = entry
			end
		end
	end
	local columns = vim.tbl_keys(locales)
	table.sort(columns, function(a, b)
		if #a == #b then
			return a < b
		end
		return #a < #b
	end)
	table.insert(columns, 1, "default")
	local rows = { vim.list_extend({ "PropertyFile", "Key" }, columns) }
	for _, name in ipairs(sorted(bundles)) do
		local bundle = bundles[name]
		for _, key in ipairs(sorted(bundle)) do
			local row = { name, key }
			for _, locale in ipairs(columns) do
				table.insert(row, bundle[key][locale] or "")
			end
			table.insert(rows, row)
		end
	end
	return rows
end

function M.header(row)
	if row[1] ~= "PropertyFile" or row[2] ~= "Key" or row[3] ~= "default" then
		return false
	end
	local seen = {}
	for i = 4, #row do
		local locale = row[i]
		if not valid_locale(locale) or seen[locale] then
			return false
		end
		seen[locale] = true
	end
	return true
end

function M.group(context, cart_path, rows)
	local target
	for _, cart in ipairs(context.cartridges) do
		if cart.path == cart_path then
			target = cart
		end
	end
	if not target then
		return nil, "Select a cartridge in this workspace"
	end
	local grouped, seen = {}, {}
	for i = 2, #rows do
		local row = rows[i]
		local name, key = row[1], row[2]
		if not name:match("^[%w_%-][%w_.%-]*$") or key == "" then
			return nil, "Invalid bundle or key in CSV record " .. i
		end
		seen[name] = seen[name] or {}
		if seen[name][key] then
			return nil, "Duplicate key in CSV record " .. i
		end
		seen[name][key] = true
		for col = 3, #row do
			if row[col] ~= "" then
				local suffix = col == 3 and "" or "_" .. rows[1][col]
				local path = fs.join(target.dir, resources .. name .. suffix .. ".properties")
				if not path or not fs.within(context.root, path) then
					return nil, "Invalid resource destination"
				end
				grouped[path] = grouped[path] or {}
				if grouped[path][key] ~= nil then
					return nil, "Conflicting destinations in CSV record " .. i
				end
				grouped[path][key] = row[col]
			end
		end
	end
	return grouped
end

return M
