local api = vim.api
local project = require("prophet.project")
local fs = require("prophet.fs")
local index = require("prophet.index")
local work = require("prophet.work")
local M = {}

local function root()
	if vim.bo.buftype == "quickfix" then
		local context = vim.fn.getqflist({ context = 1 }).context
		if type(context) == "table" and context.prophet_logs then
			return context.prophet_logs
		end
	end
	return vim.b.prophet_log_root or project.root()
end

local filters = {}
function M.list(filter, refresh)
	local workspace = root()
	if refresh then
		index.invalidate(workspace)
	end
	filter = filter or (refresh and filters[workspace]) or ""
	filters[workspace] = filter
	local count
	index.get(workspace, function(data)
		if not data then
			return
		end
		local items = {}
		for _, path in ipairs(data.ctx.logs) do
			if
				vim.fs.basename(path):lower():find(filter:lower(), 1, true)
				and fs.within(workspace, path)
				and fs.is_file(path)
			then
				table.insert(items, { filename = path, lnum = 1, text = fs.relative(workspace, path) })
			end
		end
		count = #items
		vim.fn.setqflist(
			{},
			" ",
			{ title = "Prophet local logs " .. filter, items = items, context = { prophet_logs = workspace } }
		)
		for _, item in ipairs(vim.fn.getqflist()) do
			if item.bufnr > 0 then
				vim.b[item.bufnr].prophet_log_root = workspace
			end
		end
		vim.cmd("copen")
	end)
	return count
end

function M.locations(ctx, text)
	local items = {}
	for start, path, line, col, stop in text:gmatch("()(/?[%w_.%-]+/cartridge/[%w_./%-]+)[:#](%d+):?(%d*)()") do
		local file = project.source_path(ctx, path)
		local lnum = tonumber(line)
		local column = tonumber(col) or 1
		if file and lnum > 0 and lnum < 2147483648 and column > 0 and column < 2147483648 then
			table.insert(items, { filename = file, lnum = lnum, col = column, start = start, stop = stop, text = path })
		end
	end
	return items
end

function M.goto_reference()
	local data, err = index.get(root())
	if not data then
		return nil, err
	end
	local locations = M.locations(data.ctx, api.nvim_get_current_line())
	local col = api.nvim_win_get_cursor(0)[2] + 1
	local selected = locations[1]
	for _, entry in ipairs(locations) do
		if col >= entry.start and col < entry.stop then
			selected = entry
			break
		end
	end
	if not selected then
		return nil, "No local cartridge location on this line"
	end
	local ok = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(selected.filename))
	if not ok then
		return nil, "Save the current file before opening this location"
	end
	api.nvim_win_set_cursor(0, { math.min(selected.lnum, api.nvim_buf_line_count(0)), selected.col - 1 })
	return selected.filename
end

local function collect()
	local buf = api.nvim_get_current_buf()
	local workspace = root()
	index.get(workspace, function(data)
		if not data or not api.nvim_buf_is_loaded(buf) then
			return
		end
		local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
		work.start(function(checkpoint)
			local items = {}
			for _, line in ipairs(lines) do
				checkpoint()
				vim.list_extend(items, M.locations(data.ctx, line))
			end
			return items
		end, function(items)
			if not items then
				return vim.notify("Prophet: could not parse log locations", vim.log.levels.ERROR)
			end
			vim.fn.setqflist(
				{},
				" ",
				{ title = "Prophet log locations", items = items, context = { prophet_logs = workspace } }
			)
			vim.cmd("copen")
		end)
	end)
end

function M.setup(group, command)
	api.nvim_create_autocmd("BufReadPost", {
		group = group,
		pattern = "*.log",
		callback = function(event)
			local workspace = vim.b[event.buf].prophet_log_root or project.root(api.nvim_buf_get_name(event.buf))
			if
				vim.b[event.buf].prophet_log_root
				or fs.is_file(workspace .. "/dw.json")
				or fs.is_file(workspace .. "/dw.js")
			then
				vim.bo[event.buf].filetype = "dwlog"
				vim.schedule(function()
					index.get(workspace)
				end)
			end
		end,
	})
	command("ProphetLogs", function(args)
		M.list(args.args)
	end, { nargs = "?" })
	command("ProphetRefreshLogs", function()
		M.list(nil, true)
	end)
	command("ProphetLogLocations", collect)
end
return M
