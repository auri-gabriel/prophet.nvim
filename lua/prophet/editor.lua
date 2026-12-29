local api = vim.api
local config = require("prophet.config")
local isml = require("prophet.isml")
local javascript = require("prophet.javascript")
local navigation = require("prophet.navigation")
local M = {}

local function warn(err)
	if err then
		vim.notify("Prophet: " .. err, vim.log.levels.WARN)
	end
end

function M.setup(group, command)
	javascript.setup(group)
	api.nvim_create_autocmd("BufEnter", {
		group = group,
		pattern = { "*.js", "*.ds" },
		callback = function(event)
			local file = api.nvim_buf_get_name(event.buf)
			local section = file:match("/cartridge/([^/]+)/")
			local opts = vim.bo[event.buf]
			if
				section
				and section ~= "static"
				and section ~= "client"
				and (opts.omnifunc == "" or opts.omnifunc == "javascriptcomplete#CompleteJS")
			then
				vim.b[event.buf].prophet_completion_fallback = opts.omnifunc
				opts.omnifunc = "v:lua.require'prophet.completion'.omnifunc"
			end
		end,
	})
	api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
		group = group,
		pattern = "*.isml",
		callback = function(event)
			local buf = event.buf
			if vim.bo[buf].omnifunc == "" then
				vim.bo[buf].omnifunc = "v:lua.require'prophet.completion'.omnifunc"
			end
			if config.options.diagnostics.enabled then
				isml.validate(buf)
			else
				isml.clear(buf)
			end
		end,
	})
	api.nvim_create_autocmd("CursorMoved", {
		group = group,
		pattern = "*.isml",
		callback = function(event)
			isml.highlight(event.buf)
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = group,
		callback = function(event)
			isml.forget(event.buf)
		end,
	})
	command("ProphetValidate", function()
		if api.nvim_buf_get_name(0):match("%.js$") then
			local issues, parsed = javascript.validate(0)
			local note = parsed and "" or " (JavaScript Tree-sitter parser unavailable)"
			vim.notify(("Prophet: %d JavaScript diagnostics%s"):format(#issues, note))
			return
		end
		local errors = isml.validate(0)
		vim.notify(("Prophet: %d ISML diagnostics"):format(#errors))
	end)
	command("ProphetFormat", function(args)
		isml.format(0, args.line1, args.line2)
	end, { range = "%" })
	command("ProphetMatch", function()
		local _, err = isml.match(0)
		warn(err)
	end)
	command("ProphetRename", function(args)
		local _, err = isml.rename(args.args)
		warn(err)
	end, { nargs = "?" })
	command("ProphetReferences", function()
		local _, err = navigation.references()
		warn(err)
	end)
	command("ProphetHover", function()
		local info = navigation.hover()
		if not info then
			return warn("No SFCC information at the cursor")
		end
		vim.lsp.util.open_floating_preview(vim.split(info, "\n"), "plaintext", { border = "rounded", max_width = 80 })
	end)
end

return M
