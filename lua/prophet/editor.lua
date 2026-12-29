local api = vim.api
local config = require("prophet.config")
local isml = require("prophet.isml")
local M = {}

local function warn(err)
	if err then
		vim.notify("Prophet: " .. err, vim.log.levels.WARN)
	end
end

function M.setup(group, command)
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
	command("ProphetHover", function()
		local info = isml.hover(0)
		if not info then
			return warn("No ISML information at the cursor")
		end
		vim.lsp.util.open_floating_preview(vim.split(info, "\n"), "plaintext", { border = "rounded", max_width = 80 })
	end)
end

return M
