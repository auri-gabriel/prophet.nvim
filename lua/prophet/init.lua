local M = {}
local config = require("prophet.config")
local project = require("prophet.project")
local isml = require("prophet.isml")
local navigation = require("prophet.navigation")
local properties = require("prophet.properties")
local ui = require("prophet.ui")
local override = require("prophet.override")
local upload = require("prophet.upload")
local completion = require("prophet.completion")

local function command(name, fn, opts)
	vim.api.nvim_create_user_command(name, fn, opts or {})
end

function M.setup(opts)
	config.setup(opts)
	upload.configure()
	local group = vim.api.nvim_create_augroup("Prophet", { clear = true })
	vim.filetype.add({ extension = { isml = "isml", ds = "dwscript" } })
	vim.api.nvim_create_autocmd("BufEnter", {
		group = group,
		pattern = "*.isml",
		callback = function(args)
			vim.bo[args.buf].omnifunc = "v:lua.require'prophet.completion'.omnifunc"
			if config.options.diagnostics.enabled then
				isml.validate(args.buf)
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = group,
		pattern = { "*.isml", "*.ds", "*.js", "*.json", "*.css" },
		callback = function(args)
			if config.options.diagnostics.enabled then
				isml.validate(args.buf)
			end
			upload.on_save()
		end,
	})
	command("ProphetValidate", function()
		isml.validate(0)
		vim.notify("Prophet: ISML validated")
	end)
	command("ProphetFormat", function()
		if isml.format(0) then
			vim.notify("Prophet: ISML formatted")
		else
			vim.notify("Prophet: buffer already formatted")
		end
	end)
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
	command("ProphetControllers", function()
		local entries = {}
		for _, cartridge in ipairs(project.cartridges(project.root(), config.options.cartridges.paths)) do
			local controllers = vim.fs.find(function(name)
				return name:match("Controller%.js$")
			end, { type = "file", path = vim.fs.joinpath(cartridge.path, "cartridge", "controllers"), limit = 500 })
			for _, filename in ipairs(controllers) do
				entries[#entries + 1] = { filename = filename, text = cartridge.name }
			end
		end
		vim.fn.setqflist(entries, "r")
		vim.cmd("copen")
	end)
	command("ProphetRoutes", function()
		local entries = vim.tbl_map(function(route)
			return { filename = route.path, lnum = route.line, text = route.name }
		end, navigation.routes())
		vim.fn.setqflist(entries, "r")
		vim.cmd("copen")
	end)
	command("ProphetSymbols", function()
		local entries = vim.tbl_map(function(symbol)
			return { bufnr = 0, lnum = symbol.lnum + 1, col = symbol.col + 1, text = symbol.name }
		end, navigation.symbols(0))
		vim.fn.setqflist(entries, "r")
		vim.cmd("copen")
	end)
	command("ProphetRename", function()
		local old_name = navigation.tag_at_cursor(0)
		if not old_name then
			vim.notify("Prophet: place the cursor on an ISML tag", vim.log.levels.WARN)
			return
		end
		vim.ui.input({ prompt = "Rename isml:" .. old_name .. " to: " }, function(new_name)
			if not new_name then
				return
			end
			local changed, err = isml.rename_tag(0, old_name, new_name)
			if err then
				vim.notify("Prophet: " .. err, vim.log.levels.ERROR)
			elseif changed then
				vim.notify("Prophet: renamed isml:" .. old_name)
			else
				vim.notify("Prophet: tag not found", vim.log.levels.WARN)
			end
		end)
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
