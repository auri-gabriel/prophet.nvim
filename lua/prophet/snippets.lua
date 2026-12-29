local api = vim.api
local M = {}
local scripts
local function script_catalog()
	if scripts then
		return scripts
	end
	scripts = {
		initService = [=[var LocalServiceRegistry = require('dw/svc/LocalServiceRegistry');
var ${1:service} = LocalServiceRegistry.createService('${2:id}', {
	createRequest: function (service, params) {
		return params;
	},
	parseResponse: function (service, client) {
		return client;
	}
});
$0]=],
	}
	for _, path in ipairs(require("prophet.classes")) do
		local name = path:match("[^/]+$")
		scripts["req" .. name] = ("var %s = require('%s');"):format(name, path)
	end
	return scripts
end

function M.catalog(buf)
	local ft = vim.bo[buf].filetype
	if ft == "isml" or ft == "html" then
		return require("prophet.markup_snippets")
	end
	if ft == "javascript" or ft == "dwscript" then
		return script_catalog()
	end
	return {}
end

local function names(base)
	local result = {}
	for name in pairs(M.catalog(0)) do
		if vim.startswith(name, base) then
			table.insert(result, name)
		end
	end
	table.sort(result)
	return result
end

function M.expand(name)
	local body = M.catalog(0)[name]
	if not body then
		return nil, "Unknown snippet for this file type"
	end
	if not vim.bo.modifiable or vim.bo.readonly then
		return nil, "Buffer is read-only"
	end
	local pos = api.nvim_win_get_cursor(0)
	local line = api.nvim_get_current_line()
	local finish = pos[2] + (vim.fn.mode():sub(1, 1) == "i" and 0 or 1)
	local prefix = line:sub(1, finish)
	local typed = prefix:match("<?[%w_]+$") or ""
	local word = typed:gsub("^<", "")
	if word == name and not line:sub(finish + 1, finish + 1):match("[%w_]") then
		local start = #prefix - #typed
		api.nvim_buf_set_text(0, pos[1] - 1, start, pos[1] - 1, #prefix, { "" })
		api.nvim_win_set_cursor(0, { pos[1], start })
	end
	vim.snippet.expand(body)
	return true
end

function M.setup(command)
	command("ProphetSnippet", function(args)
		local buf = api.nvim_get_current_buf()
		local tick = api.nvim_buf_get_changedtick(buf)
		local function apply(name)
			if not name then
				return
			end
			if api.nvim_get_current_buf() ~= buf or api.nvim_buf_get_changedtick(buf) ~= tick then
				return vim.notify("Prophet: original buffer changed", vim.log.levels.WARN)
			end
			local _, err = M.expand(name)
			if err then
				vim.notify("Prophet: " .. err, vim.log.levels.WARN)
			end
		end
		if args.args ~= "" then
			return apply(args.args)
		end
		local items = names("")
		if #items == 0 then
			return vim.notify("Prophet: select an ISML, HTML, JS or DS buffer")
		end
		vim.ui.select(items, { prompt = "Insert Prophet snippet" }, apply)
	end, { nargs = "?", complete = names })
end
return M
