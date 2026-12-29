local M = {}
local config = require("prophet.config")
local project = require("prophet.project")
local isml = require("prophet.isml")
local navigation = require("prophet.navigation")
local properties = require("prophet.properties")
local ui = require("prophet.ui")
local override = require("prophet.override")
local upload = require("prophet.upload")
local editor = require("prophet.editor")

local function command(name, fn, opts)
	vim.api.nvim_create_user_command(name, fn, opts or {})
end

function M.setup(opts)
	config.setup(opts)
	upload.configure()
	local group = vim.api.nvim_create_augroup("Prophet", { clear = true })
	vim.filetype.add({ extension = { isml = "isml", ds = "dwscript" } })
	editor.setup(group, command)
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = group,
		pattern = { "*.isml", "*.ds", "*.js", "*.json", "*.css" },
		callback = function(args)
			upload.on_save()
		end,
	})
	command("ProphetConfig", function()
		local root = project.root()
		local value, err = project.read_config(root)
		if not value then
			vim.notify("Prophet: " .. err, vim.log.levels.ERROR)
			return
		end
		vim.notify("Prophet: loaded sandbox configuration from " .. root)
	end)
	command("ProphetGoto", function()
		local target, err = navigation.goto_reference()
		if not target then
			vim.notify(err, vim.log.levels.WARN)
		end
	end)
	command("ProphetControllers", function(args)
		local entries = {}
		for _, file in ipairs(project.controllers(project.context())) do
			local name = vim.fs.basename(file.path)
			if name:lower():find(args.args:lower(), 1, true) then
				table.insert(entries, { filename = file.path, text = name .. " [" .. file.cartridge.name .. "]" })
			end
		end
		vim.fn.setqflist({}, " ", { title = "Prophet controllers", items = entries })
		vim.cmd("copen")
	end, { nargs = "?" })
	command("ProphetRoutes", function(args)
		local entries = {}
		for _, route in ipairs(navigation.routes()) do
			if route.name:lower():find(args.args:lower(), 1, true) then
				table.insert(entries, {
					filename = route.path,
					lnum = route.line,
					col = route.col,
					text = ("%s [%s, %s]"):format(route.name, route.method, route.cartridge),
				})
			end
		end
		vim.fn.setqflist({}, " ", { title = "Prophet routes", items = entries })
		vim.cmd("copen")
	end, { nargs = "?" })
	command("ProphetSymbols", function()
		local entries = vim.tbl_map(function(symbol)
			return {
				bufnr = vim.api.nvim_get_current_buf(),
				lnum = symbol.lnum + 1,
				col = symbol.col + 1,
				text = symbol.label or symbol.name,
			}
		end, navigation.symbols(0))
		vim.fn.setqflist(entries, "r")
		vim.cmd("copen")
	end)
	command("ProphetExplorer", function()
		ui.explorer()
	end)
	command("ProphetLogs", function(args)
		ui.logs(args.args ~= "" and args.args or nil)
	end, { nargs = "?" })
	command("ProphetExportProperties", function()
		vim.ui.input({ prompt = "CSV output path: ", completion = "file" }, function(path)
			if not path or path == "" then
				return
			end
			local count = properties.export(project.root(), vim.fn.fnamemodify(path, ":p"))
			vim.notify("Prophet: exported " .. count .. " properties")
		end)
	end)
	command("ProphetImportProperties", function()
		vim.ui.input({ prompt = "CSV input path: ", completion = "file" }, function(path)
			if not path or path == "" then
				return
			end
			local count, err = properties.import(project.root(), vim.fn.fnamemodify(path, ":p"))
			if not count then
				vim.notify("Prophet: " .. err, vim.log.levels.ERROR)
			else
				vim.notify("Prophet: imported " .. count .. " properties")
			end
		end)
	end)
	command("ProphetOverrideTemplate", function()
		if not vim.api.nvim_get_current_buf() then
			return
		end
		local filename = vim.api.nvim_buf_get_name(0)
		if not filename:match("%.isml$") then
			vim.notify("Prophet: current buffer is not an ISML template", vim.log.levels.WARN)
			return
		end
		local ok, err = override.copy_current()
		if not ok and err then
			vim.notify("Prophet: " .. err, vim.log.levels.WARN)
		end
	end)
	command("ProphetOverrideScript", function()
		local filename = vim.api.nvim_buf_get_name(0)
		if not filename:match("%.js$") then
			vim.notify("Prophet: current buffer is not a JavaScript file", vim.log.levels.WARN)
			return
		end
		local ok, err = override.copy_current()
		if not ok and err then
			vim.notify("Prophet: " .. err, vim.log.levels.WARN)
		end
	end)
	command("ProphetUpload", function()
		upload.upload()
	end)
	command("ProphetCleanUpload", function()
		upload.clean_upload()
	end)
	command("ProphetEnableUpload", function()
		upload.toggle(true)
	end)
	command("ProphetDisableUpload", function()
		upload.toggle(false)
	end)
	command("ProphetCartridges", function()
		local root = project.root()
		local cartridges = project.cartridges(root, config.options.cartridges.paths)
		vim.fn.setqflist(
			vim.tbl_map(function(item)
				return { filename = item.path, text = item.name }
			end, cartridges),
			"r"
		)
		vim.cmd("copen")
	end)
end

M.validate = isml.validate
M.project = project
return M
