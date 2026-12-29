local fs = require("prophet.fs")
local project = require("prophet.project")
local resource = require("prophet.resource")
local csv = require("prophet.csv")
local translations = require("prophet.translations")
local transaction = require("prophet.transaction")
local M = { parse = resource.parse }
local flat_header = { "key", "value", "file", "locale" }

local function files(context)
	local result = {}
	for _, cart in ipairs(context.cartridges) do
		local dir = fs.join(cart.dir, "templates")
		if dir then
			fs.walk(dir, function(path, name, kind)
				if kind == "file" and name:match("%.properties$") then
					table.insert(result, path)
				end
			end)
		end
	end
	return result
end

function M.files(root)
	return files(project.at(root))
end

local function records(path)
	local text = fs.read(path)
	if not text then
		return nil, "Cannot read " .. path
	end
	local entries, err = M.parse(vim.split(text, "\r?\n"))
	if err then
		return nil, path .. ": " .. err
	end
	local values = {}
	for _, entry in ipairs(entries) do
		values[entry.key] = entry.value
	end
	return values
end

local function flat(context, paths)
	local rows = { flat_header }
	for _, path in ipairs(paths) do
		local _, locale = translations.identify(path)
		local values, err = records(path)
		if not values then
			return nil, err
		end
		local keys = vim.tbl_keys(values)
		table.sort(keys)
		for _, key in ipairs(keys) do
			table.insert(rows, { key, values[key], fs.relative(context.root, path), locale })
		end
	end
	return rows
end

local function write(root, output, overwrite, format)
	local context = project.at(root)
	if #context.cartridges == 0 then
		return nil, "No cartridges in this workspace"
	end
	local rows, err = format(context, files(context), records)
	if not rows then
		return nil, err
	end
	local path = fs.absolute(output)
	if not path:lower():match("%.csv$") then
		return nil, "Choose a .csv file"
	end
	local before = overwrite and fs.read(path) or nil
	local ok, failure =
		transaction.apply(vim.fs.dirname(path), { { path = path, before = before, after = csv.write(rows) } })
	if not ok then
		return nil, failure
	end
	return #rows - 1
end

function M.export(root, output, overwrite)
	return write(root, output, overwrite, flat)
end

function M.export_translations(root, output, overwrite)
	return write(root, output, overwrite, translations.rows)
end

local function read(input)
	local text = fs.read(input)
	if not text then
		return nil, "Cannot read the selected CSV file"
	end
	local rows, err = csv.read(text)
	if not rows then
		return nil, err
	end
	local header = rows[1] or {}
	local matrix = translations.header(header)
	if not matrix and not vim.deep_equal(header, flat_header) then
		return nil, "Unsupported CSV header or invalid locale"
	end
	for i = 2, #rows do
		if #rows[i] ~= #header then
			return nil, "Wrong field count in CSV record " .. i
		end
	end
	return { rows = rows, matrix = matrix }
end

local function group(context, rows)
	local valid = {}
	for _, path in ipairs(files(context)) do
		valid[fs.relative(context.root, path)] = path
	end
	local grouped = {}
	for i = 2, #rows do
		local row = rows[i]
		local path = valid[row[3]]
		if not path or row[1] == "" then
			return nil, "Invalid file or key in CSV record " .. i
		end
		grouped[path] = grouped[path] or {}
		if grouped[path][row[1]] ~= nil then
			return nil, "Duplicate key in CSV record " .. i
		end
		grouped[path][row[1]] = row[2]
	end
	return grouped
end

local function apply(context, sheet, target)
	local grouped, err
	if sheet.matrix then
		grouped, err = translations.group(context, target, sheet.rows)
	else
		grouped, err = group(context, sheet.rows)
	end
	if not grouped then
		return nil, err
	end
	local changes, count = {}, 0
	local paths = vim.tbl_keys(grouped)
	table.sort(paths)
	for _, path in ipairs(paths) do
		if not fs.within(context.root, path) then
			return nil, "Invalid resource path"
		end
		local before = fs.read(path)
		local after, amount = resource.merge(before or "", grouped[path])
		if not after then
			return nil, path .. ": " .. amount
		end
		if before ~= after then
			count = count + amount
			table.insert(changes, { path = path, before = before, after = after })
		end
	end
	if #changes > 0 then
		local ok, failure = transaction.apply(context.root, changes)
		if not ok then
			return nil, failure
		end
		require("prophet.index").invalidate(context.root)
	end
	return count
end

function M.import(root, input, target)
	local sheet, err = read(input)
	if not sheet then
		return nil, err
	end
	return apply(project.at(root), sheet, target)
end

local function report(action, count, err)
	if not count then
		return vim.notify("Prophet: " .. err, vim.log.levels.ERROR)
	end
	vim.notify(("Prophet: %s %d %s"):format(action, count, action == "exported" and "rows" or "values"))
end

local function select_path(args, prompt, callback)
	local root = project.root()
	local function selected(path)
		if path and path ~= "" then
			callback(root, fs.absolute(path))
		end
	end
	if args.args ~= "" then
		selected(vim.fs.normalize((args.args:gsub("\\ ", " ")), { expand_env = false }))
	else
		vim.ui.input({ prompt = prompt, completion = "file" }, selected)
	end
end

function M.setup(command)
	local function exporter(fn)
		return function(args)
			select_path(args, "CSV output path: ", function(root, path)
				if fs.is_file(path) and not args.bang then
					vim.ui.select({ "Cancel", "Overwrite" }, { prompt = "Replace " .. path .. "?" }, function(choice)
						if choice == "Overwrite" then
							report("exported", fn(root, path, true))
						end
					end)
				else
					report("exported", fn(root, path, args.bang))
				end
			end)
		end
	end
	command("ProphetExportProperties", exporter(M.export), { nargs = "?", complete = "file", bang = true })
	command(
		"ProphetExportTranslations",
		exporter(M.export_translations),
		{ nargs = "?", complete = "file", bang = true }
	)
	command("ProphetImportProperties", function(args)
		select_path(args, "CSV input path: ", function(root, path)
			local sheet, err = read(path)
			if not sheet then
				return report("imported", nil, err)
			end
			local context = project.at(root)
			if not sheet.matrix then
				return report("imported", apply(context, sheet))
			end
			if #context.cartridges == 0 then
				return report("imported", nil, "No destination cartridges")
			end
			vim.ui.select(context.cartridges, {
				prompt = "Import translations into cartridge",
				format_item = function(cart)
					return fs.relative(root, cart.path)
				end,
			}, function(target)
				if target then
					report("imported", apply(context, sheet, target.path))
				end
			end)
		end)
	end, { nargs = "?", complete = "file" })
end
return M
