local api = vim.api
local fs = require("prophet.fs")
local project = require("prophet.project")
local transport = require("prophet.transport")
local M = {}
local jobs = {}
local folders = { "Impex", "Temp", "Realmdata", "Static" }

local function notify(message)
	vim.notify("Prophet: " .. message, vim.log.levels.WARN)
end

local function root()
	return vim.b.prophet_remote_root or project.root()
end

function M.busy(workspace)
	return jobs[workspace] ~= nil
end

function M.cancel(workspace)
	local job = jobs[workspace]
	if job then
		jobs[workspace] = nil
		if job.cancel then
			job.cancel()
		end
	end
end

function M.stop_all()
	for workspace in pairs(jobs) do
		M.cancel(workspace)
	end
end

function M.run(workspace, op, params, done, on_error)
	M.cancel(workspace)
	local job = {}
	jobs[workspace] = job
	local function finish(data, err)
		if jobs[workspace] ~= job then
			return
		end
		jobs[workspace] = nil
		if data then
			done(data)
		elseif on_error then
			on_error(err)
		else
			notify(transport.message(err))
		end
	end
	local cancel, err = transport.request(workspace, op, params, finish)
	job.cancel = cancel
	if not cancel then
		finish(nil, err)
	end
end

local function update(buf, data)
	local lines = vim.split(data.text:gsub("\r\n", "\n"), "\n", { plain = true })
	if #lines > 1 and lines[#lines] == "" then
		table.remove(lines)
	end
	local opts = vim.bo[buf]
	opts.readonly = false
	opts.modifiable = true
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.b[buf].prophet_etag = data.etag
	opts.modified = false
	opts.modifiable = false
	opts.readonly = true
end

local function read(workspace, path, buf)
	M.run(workspace, "read", { path = path }, function(data)
		if type(data.text) ~= "string" then
			return notify("Unexpected sandbox file response")
		end
		local log = vim.startswith(path, "Logs/")
		if buf then
			if not api.nvim_buf_is_loaded(buf) or vim.b[buf].prophet_remote_path ~= path then
				return
			end
			update(buf, data)
			return
		end
		buf = api.nvim_create_buf(false, true)
		local opts = vim.bo[buf]
		opts.modeline = false
		opts.swapfile = false
		opts.undofile = false
		opts.undolevels = -1
		opts.bufhidden = "wipe"
		vim.b[buf].prophet_remote_root = workspace
		vim.b[buf].prophet_remote_path = path
		if log then
			vim.b[buf].prophet_log_root = workspace
		end
		-- Keep remote paths out of local BufRead, modeline and filetype handlers.
		api.nvim_buf_set_name(buf, ("prophet://%d/%s"):format(buf, path))
		opts.filetype = log and "dwlog" or "text"
		update(buf, data)
		vim.cmd("split")
		api.nvim_win_set_buf(0, buf)
		if log then
			api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(buf), 0 })
			require("prophet.index").get(workspace)
		end
	end)
end

local function valid_name(name)
	return fs.valid_relative(name) and not name:find("/", 1, true)
end

local function browse(workspace, path, filter)
	local logs = path == "Logs"
	if not fs.valid_relative(path) or not (logs or vim.tbl_contains(folders, path:match("^[^/]+"))) then
		return notify("Choose a sandbox collection and a relative path")
	end
	M.run(workspace, "list", { path = path }, function(data)
		local entries = {}
		for _, entry in ipairs(data) do
			if
				valid_name(entry.name)
				and (
					not logs
					or (
						not entry.directory
						and vim.endswith(entry.name, ".log")
						and entry.name:lower():find(filter:lower(), 1, true)
					)
				)
			then
				table.insert(entries, entry)
			end
		end
		table.sort(entries, function(a, b)
			if logs and a.mtime ~= b.mtime then
				return (a.mtime or 0) > (b.mtime or 0)
			end
			if (a.directory == true) ~= (b.directory == true) then
				return a.directory == true
			end
			return a.name < b.name
		end)
		if #entries == 0 then
			return notify("No matching sandbox files")
		end
		vim.ui.select(entries, {
			prompt = logs and "Remote logs" or path,
			format_item = function(entry)
				if entry.directory then
					return entry.name .. "/"
				end
				local date = entry.mtime and entry.mtime > 0 and os.date("%Y-%m-%d %H:%M", entry.mtime) or ""
				return ("%s   %s  %d bytes"):format(entry.name, date, entry.size or 0)
			end,
		}, function(selected)
			if not selected then
				return
			end
			local target = path .. "/" .. selected.name
			if selected.directory then
				browse(workspace, target, filter)
			else
				read(workspace, target)
			end
		end)
	end)
end

local function clean()
	local buf = api.nvim_get_current_buf()
	local workspace, path = vim.b.prophet_remote_root, vim.b.prophet_remote_path
	if not workspace or not path or not path:match("^Logs/[^/]+%.log$") then
		return notify("Open a remote log first")
	end
	local etag = vim.b.prophet_etag
	vim.ui.select(
		{ "Cancel", "Clear log" },
		{ prompt = "Permanently clear " .. path .. " on the sandbox?" },
		function(choice)
			if choice ~= "Clear log" or not api.nvim_buf_is_loaded(buf) then
				return
			end
			M.run(workspace, "clean_log", { path = path, etag = etag }, function()
				read(workspace, path, buf)
			end)
		end
	)
end

function M.setup(group, command)
	M.stop_all()
	api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.stop_all })
	command("ProphetRemoteLogs", function(args)
		browse(root(), "Logs", args.args)
	end, { nargs = "?" })
	command("ProphetSandbox", function(args)
		local workspace = root()
		if args.args ~= "" then
			return browse(workspace, args.args, "")
		end
		vim.ui.select(folders, { prompt = "Sandbox folder" }, function(folder)
			if folder then
				browse(workspace, folder, "")
			end
		end)
	end, { nargs = "?" })
	command("ProphetRemoteRefresh", function()
		local path = vim.b.prophet_remote_path
		if not path then
			return notify("Open a remote file first")
		end
		read(root(), path, api.nvim_get_current_buf())
	end)
	command("ProphetCleanLog", clean)
	command("ProphetCancelRemote", function()
		M.cancel(root())
	end)
end
return M
