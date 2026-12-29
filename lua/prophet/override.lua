local project = require("prophet.project")
local fs = require("prophet.fs")
local config = require("prophet.config")
local M = {}

local function copy_file(source, destination)
	vim.fn.mkdir(vim.fs.dirname(destination), "p")
	local contents = vim.fn.readfile(source, "b")
	vim.fn.writefile(contents, destination, "b")
end

function M.copy_current()
	local source = vim.api.nvim_buf_get_name(0)
	local root = project.root(source)
	local current = project.cartridge_for(root, source, config.options.cartridges.paths)
	if not current then
		return nil, "Current file is not inside an SFCC cartridge"
	end
	local relative = fs.relative(current.path, source)
	if not relative or not vim.startswith(relative, "cartridge/") then
		return nil, "Current file is outside the cartridge directory"
	end
	local choices = {}
	for _, cartridge in ipairs(project.cartridges(root, config.options.cartridges.paths)) do
		if cartridge.path ~= current.path then
			choices[#choices + 1] = cartridge
		end
	end
	if #choices == 0 then
		return nil, "No other cartridge is available"
	end
	vim.ui.select(choices, {
		prompt = "Override in cartridge: ",
		format_item = function(item)
			return item.name
		end,
	}, function(target)
		if not target then
			return
		end
		local destination = fs.join(target.path, relative)
		if not destination then
			vim.notify("Prophet: invalid override destination", vim.log.levels.ERROR)
			return
		end
		local function perform()
			copy_file(source, destination)
			vim.notify("Prophet: copied to " .. destination)
		end
		if vim.fn.filereadable(destination) == 1 then
			vim.ui.select({ "Cancel", "Overwrite" }, { prompt = "File exists: " .. destination }, function(choice)
				if choice == "Overwrite" then
					perform()
				end
			end)
		else
			perform()
		end
	end)
	return true
end

return M
