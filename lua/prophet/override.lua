local api = vim.api
local project = require("prophet.project")
local fs = require("prophet.fs")
local script = require("prophet.script")
local transaction = require("prophet.transaction")
local index = require("prophet.index")
local M = {}

local function stub(contents)
	if script.exports_server(contents) then
		return "var server = require('server');\nserver.extend(module.superModule);\n\n\n\nmodule.exports = server.exports();\n",
			4
	end
	return "var base = module.superModule;\n\n\n\nmodule.exports = base;\n", 3
end

local function destination(ctx, source, cart_path, mode)
	local current, priority = project.owner(ctx, source)
	if not current or not fs.within(ctx.root, source) or not fs.is_file(source) then
		return nil, "Select a saved file in an active cartridge"
	end
	local relative = fs.relative(current.dir, source)
	local template = relative:match("^templates/.+%.isml$")
	if not template and not relative:match("%.js$") then
		return nil, "Select a template or a JavaScript file"
	end
	if mode ~= "copy" and (mode ~= "stub" or template) then
		return nil, "Invalid override mode"
	end
	for position, cart in ipairs(ctx.cartridges) do
		if cart.path == cart_path and current ~= cart then
			if mode == "stub" and position >= priority then
				return nil, "A module.superModule override requires a higher-priority cartridge"
			end
			local path = fs.join(cart.dir, relative)
			if path and fs.within(ctx.root, path) then
				return path
			end
		end
	end
	return nil, "Invalid override destination"
end

function M.create(ctx, source, cart_path, mode, replace)
	local path, err = destination(ctx, source, cart_path, mode)
	if not path then
		return nil, err
	end
	local before = fs.read(path)
	if before and not replace then
		return path
	end
	local contents = fs.read(source)
	if not contents then
		return nil, "Cannot read source file"
	end
	local line
	if mode == "stub" then
		contents, line = stub(contents)
	end
	local ok, failure = transaction.apply(ctx.root, { { path = path, before = before, after = contents } })
	if not ok then
		return nil, failure
	end
	index.invalidate(ctx.root)
	return path, nil, line
end

local function warn(message)
	vim.notify("Prophet: " .. message, vim.log.levels.WARN)
end

function M.pick(ctx, source, mode, done)
	local current, priority = project.owner(ctx, source)
	if not current then
		return nil, "Select a file inside an active cartridge"
	end
	local choices = {}
	for position, cart in ipairs(ctx.cartridges) do
		if current ~= cart and (mode ~= "stub" or position < priority) then
			table.insert(choices, cart)
		end
	end
	if #choices == 0 then
		return nil, mode == "stub" and "No higher-priority destination cartridge" or "No other cartridge is available"
	end
	vim.ui.select(choices, {
		prompt = "Override in cartridge",
		format_item = function(item)
			return fs.relative(ctx.root, item.path)
		end,
	}, function(target)
		if not target then
			return
		end
		local path, err = destination(ctx, source, target.path, mode)
		if not path then
			return warn(err)
		end
		local function perform(replace)
			local file, failure, line = M.create(ctx, source, target.path, mode, replace)
			if not file then
				return warn(failure)
			end
			if done then
				return done(file, line)
			end
			local ok = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(file))
			if ok and line then
				api.nvim_win_set_cursor(0, { line, 0 })
			elseif not ok then
				warn("Open " .. file .. " after saving your changes")
			end
		end
		if fs.is_file(path) then
			vim.ui.select(
				{ "Open existing", "Cancel", "Overwrite" },
				{ prompt = "Existing override: " .. path },
				function(action)
					if action == "Open existing" then
						perform(false)
					elseif action == "Overwrite" then
						perform(true)
					end
				end
			)
		else
			perform(false)
		end
	end)
	return true
end

function M.copy_current()
	return M.pick(project.context(), api.nvim_buf_get_name(0), "copy")
end

function M.setup(command)
	local function select(kind, mode)
		local buf = api.nvim_get_current_buf()
		local path = api.nvim_buf_get_name(buf)
		if vim.bo[buf].modified then
			return warn("Save the source before creating an override")
		end
		if not path:match(kind == "template" and "%.isml$" or "%.js$") then
			return warn("Select a " .. kind .. " file")
		end
		if mode ~= "copy" and mode ~= "stub" then
			return warn("Choose copy or stub")
		end
		index.get(project.root(path), function(data)
			if not data then
				return
			end
			local _, err = M.pick(data.ctx, path, mode)
			if err then
				warn(err)
			end
		end)
	end
	command("ProphetOverrideTemplate", function()
		select("template", "copy")
	end)
	command("ProphetOverrideScript", function(args)
		select("script", args.args ~= "" and args.args or "copy")
	end, {
		nargs = "?",
		complete = function()
			return { "copy", "stub" }
		end,
	})
end

return M
