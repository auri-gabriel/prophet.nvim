local uv = vim.uv
local fs = require("prophet.fs")
local project = require("prophet.project")
local transaction = require("prophet.transaction")
local index = require("prophet.index")
local M = {}
local directory_mode = tonumber("755", 8)

local directories = {
	"controllers",
	"experience/pages",
	"experience/components",
	"forms/default",
	"pipelines",
	"scripts",
	"static/default",
	"templates/default",
	"templates/resources",
	"webreferences",
	"webreferences2",
}

local function metadata(path, name)
	local descriptor = ([=[<?xml version="1.0" encoding="UTF-8"?>
<projectDescription>
	<name>%s</name>
	<comment/>
	<projects/>
	<buildSpec>
		<buildCommand>
			<name>com.demandware.studio.core.beehiveElementBuilder</name>
			<arguments/>
		</buildCommand>
	</buildSpec>
	<natures>
		<nature>com.demandware.studio.core.beehiveNature</nature>
	</natures>
</projectDescription>
]=]):format(name)
	local tern = [=[{
	"ecmaVersion": 5,
	"plugins": {"guess-types": {}, "outline": {}, "demandware": {}}
}
]=]
	local properties = ("demandware.cartridges.%s.multipleLanguageStorefront=true\ndemandware.cartridges.%s.id=%s\n"):format(
		name,
		name,
		name
	)
	return {
		{ path = path .. "/.project", after = descriptor },
		{ path = path .. "/.tern-project", after = tern },
		{ path = path .. "/cartridge/" .. name .. ".properties", after = properties },
	}
end

local function allowed(relative)
	if not fs.valid_relative(relative) then
		return false
	end
	for part in relative:gmatch("[^/]+") do
		if part == ".git" or part == "node_modules" then
			return false
		end
	end
	return true
end

local function mkdir(path)
	local ok = pcall(vim.fn.mkdir, path, "p")
	return ok and fs.is_dir(path)
end

function M.cartridge(ctx, relative)
	if not allowed(relative) then
		return nil, "Use a path relative to the workspace"
	end
	local root = ctx.root
	if not relative:find("/", 1, true) and fs.is_dir(root .. "/cartridges") then
		relative = "cartridges/" .. relative
	end
	local name = vim.fs.basename(relative)
	if not name:match("^[%w_][%w_%-]*$") or name == "cartridge" then
		return nil, "Use letters, digits, underscores and hyphens in the cartridge name"
	end
	local path = fs.join(root, relative)
	if not path or uv.fs_lstat(path) then
		return nil, "Invalid path or existing cartridge directory"
	end
	for _, cart in ipairs(ctx.all) do
		if fs.relative(cart.path, path) then
			return nil, "Choose a directory outside existing cartridges"
		end
	end
	local dir = vim.fs.dirname(path)
	while dir ~= root do
		if vim.fs.basename(dir) == "cartridge" or uv.fs_lstat(dir .. "/dw.json") or uv.fs_lstat(dir .. "/dw.js") then
			return nil, "Select the intended workspace first"
		end
		dir = vim.fs.dirname(dir)
	end
	if not mkdir(vim.fs.dirname(path)) or not uv.fs_mkdir(path, directory_mode) then
		return nil, "Cannot create cartridge directory"
	end
	for _, subdir in ipairs(directories) do
		if not mkdir(path .. "/cartridge/" .. subdir) then
			return nil, "Incomplete cartridge. Cannot create " .. subdir
		end
	end
	local ok, err = transaction.apply(root, metadata(path, name))
	index.invalidate(root)
	if not ok then
		return nil, err
	end
	return path
end

function M.item(ctx, dir, relative, folder)
	local path = allowed(relative) and fs.join(dir, relative)
	if not path or not fs.within(ctx.root, path) or uv.fs_lstat(path) then
		return nil, "Invalid path or item already exists"
	end
	local owner = project.owner({ cartridges = ctx.all }, dir)
	if not owner then
		return nil, "Select a directory inside a cartridge"
	end
	if folder then
		if not mkdir(vim.fs.dirname(path)) or not uv.fs_mkdir(path, directory_mode) then
			return nil, "Cannot create folder"
		end
	else
		local ok, err = transaction.apply(ctx.root, { { path = path, after = "" } })
		if not ok then
			return nil, err
		end
	end
	index.invalidate(ctx.root)
	return path
end

function M.prompt(ctx, dir, kind, name, done)
	local function create(value)
		if not value or value == "" then
			return
		end
		local path, err
		if kind == "cartridge" then
			path, err = M.cartridge(ctx, value)
		else
			path, err = M.item(ctx, dir, value, kind == "folder")
		end
		if not path then
			vim.notify("Prophet: " .. err, vim.log.levels.ERROR)
		elseif done then
			done(path)
		elseif kind == "file" then
			if not pcall(vim.cmd, "edit " .. vim.fn.fnameescape(path)) then
				vim.notify("Prophet: created " .. path)
			end
		else
			vim.notify("Prophet: created " .. path)
		end
	end
	if name and name ~= "" then
		create(name)
	else
		vim.ui.input({ prompt = "New " .. kind .. " path: " }, create)
	end
end

function M.setup(command)
	for _, kind in ipairs({ "Cartridge", "File", "Folder" }) do
		command("ProphetCreate" .. kind, function(args)
			local source = vim.api.nvim_buf_get_name(0)
			local root = project.root(source)
			local dir = fs.is_dir(source) and source or vim.fs.dirname(source)
			index.get(root, function(data)
				if data then
					M.prompt(data.ctx, dir, kind:lower(), args.args)
				end
			end)
		end, { nargs = "?" })
	end
end

return M
