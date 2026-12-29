local config = require("prophet.config")
local project = require("prophet.project")
local files = require("prophet.upload.files")
local watch = require("prophet.upload.watch")
local work = require("prophet.work")
local M = { enabled = false }
local states = {}
local flush

local function notify(message, level)
	vim.notify("Prophet: " .. message, level)
end

local function state(root)
	states[root] = states[root] or { enabled = M.enabled, paths = {} }
	return states[root]
end

local function stop(timer)
	if timer and not timer:is_closing() then
		timer:stop()
		timer:close()
	end
end

function M.cancel(root)
	local s = states[root or project.root()]
	if not s then
		return
	end
	local job = s.job
	stop(s.timer)
	s.timer, s.paths, s.job = nil, {}, nil
	if job then
		stop(job.timer)
		if job.cancel then
			pcall(job.cancel)
		end
	end
end

function M.configure()
	watch.stop_all()
	for root in pairs(states) do
		M.cancel(root)
	end
	states = {}
	M.enabled = config.options.upload.enabled and config.options.upload.on_save
end

function M.set_adapter(adapter)
	if adapter ~= nil and (type(adapter) ~= "table" or type(adapter.upload) ~= "function") then
		return nil, "Upload adapter must provide upload"
	end
	M.adapter = adapter
	return true
end

function M.busy(root)
	local s = states[root or project.root()]
	return s ~= nil and (s.job ~= nil or s.timer ~= nil or next(s.paths) ~= nil)
end

local function finish(job, err, quiet)
	local s = state(job.root)
	if s.job ~= job then
		return
	end
	s.job = nil
	if err then
		notify(err, vim.log.levels.ERROR)
	elseif not quiet then
		notify("Upload completed")
	end
	if not s.timer and next(s.paths) then
		flush(job.root)
	end
end

local function failure(result)
	local status = tonumber(result.status)
	if status == 401 then
		return "Upload rejected (HTTP 401). Check the sandbox credentials."
	end
	if status == 404 then
		return "Upload target not found (HTTP 404). Check the code version."
	end
	if status then
		return ("Upload failed (HTTP %d)"):format(status)
	end
	if result.reason == "command" then
		return "Configure an executable upload.command"
	end
	if result.reason == "config" then
		return "Check the sandbox configuration and trusted workspace"
	end
	if result.reason == "missing" then
		return "Upload helper is unavailable"
	end
	if tonumber(result.exit) then
		return ("Upload failed (exit %d)"):format(result.exit)
	end
	return "Upload failed"
end

local function run(job, request, adapter)
	local s = state(job.root)
	local options = config.options.upload
	local completed = false
	local function done(result)
		if completed or s.job ~= job then
			return
		end
		completed = true
		job.cancel = nil
		if result == true or result == nil then
			return finish(job)
		end
		result = type(result) == "table" and result or {}
		local status = tonumber(result.status)
		local transient = result.transient
			or status == 429
			or status == 408
			or (status and status >= 500 and status < 600)
		if transient and status ~= 401 and status ~= 404 and job.retries < options.retries then
			job.retries = job.retries + 1
			job.timer = vim.defer_fn(function()
				if s.job == job then
					run(job, request, adapter)
				end
			end, options.retry_ms * job.retries)
		else
			finish(job, failure(result))
		end
	end
	local extra = request.mode == "clean" and { options.clean_flag } or {}
	local ok, cancel, err = pcall(adapter.upload, job.root, extra, done, request)
	if not ok then
		done(false)
	elseif not completed then
		if type(cancel) == "function" then
			job.cancel = cancel
		elseif cancel == true then
			done(true)
		elseif cancel == false or err then
			done(err or false)
		end
	end
end

local function start(root, mode, paths)
	local s = state(root)
	if s.job then
		return nil, "An upload is already running for this workspace"
	end
	local adapter = M.adapter or require("prophet.upload.command")
	local job = { root = root, retries = 0 }
	s.job = job
	local cancel = work.start(function(checkpoint)
		local ctx = project.at(root, nil, checkpoint)
		if ctx.config_error and (vim.uv.fs_lstat(root .. "/dw.json") or vim.uv.fs_lstat(root .. "/dw.js")) then
			return { error = "Check the sandbox configuration before uploading" }
		end
		local cartridges = files.cartridges(ctx)
		local selected = {}
		if mode == "changes" then
			selected = files.changes(ctx, cartridges, paths)
		elseif adapter.manifest then
			selected = files.manifest(ctx, cartridges, checkpoint)
		end
		return { mode = mode, ctx = ctx, cartridges = cartridges, files = selected }
	end, function(request)
		if s.job ~= job then
			return
		end
		if not request then
			return finish(job, "Cannot prepare upload. Check ignore patterns and cartridge paths.")
		end
		if request.error then
			return finish(job, request.error)
		end
		if mode == "changes" and #request.files == 0 then
			return finish(job, nil, true)
		end
		if #request.cartridges == 0 then
			return finish(job, "No active cartridges to upload")
		end
		job.cancel = nil
		run(job, request, adapter)
	end)
	if s.job == job and not job.cancel then
		job.cancel = cancel
	end
	return true
end

flush = function(root)
	local s = state(root)
	s.timer = nil
	if s.job or not next(s.paths) then
		return
	end
	local paths = s.paths
	s.paths = {}
	start(root, "changes", paths)
end

function M.enqueue_batch(root, paths)
	local s = state(root)
	for path, deleted in pairs(paths) do
		s.paths[path] = deleted
	end
	stop(s.timer)
	s.timer = vim.defer_fn(function()
		if states[root] == s then
			flush(root)
		end
	end, config.options.upload.debounce_ms)
end

function M.on_save(buf)
	local path = type(buf) == "string" and buf or vim.api.nvim_buf_get_name(buf or 0)
	if not path:find("/cartridge/", 1, true) then
		return
	end
	local root = project.root(path)
	if state(root).enabled and not watch.active(root) then
		M.enqueue_batch(root, { [path] = false })
	end
end

function M.upload(root)
	return start(root or project.root(), "full")
end
function M.clean_upload(root)
	return start(root or project.root(), "clean")
end

function M.toggle(value, root)
	root = root or project.root()
	local s = state(root)
	s.enabled = value
	if not value then
		stop(s.timer)
		s.timer, s.paths = nil, {}
	end
	notify("Upload on save " .. (value and "enabled" or "disabled") .. " for " .. root)
end

function M.setup(group, command)
	M.configure()
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = group,
		pattern = "*/cartridge/*",
		callback = function(event)
			M.on_save(event.buf)
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.configure })
	local function start_command(fn, root)
		local _, err = fn(root)
		if err then
			notify(err, vim.log.levels.WARN)
		end
	end
	command("ProphetUpload", function()
		start_command(M.upload)
	end)
	command("ProphetCleanUpload", function()
		local root = project.root()
		vim.ui.select(
			{ "Cancel", "Clean and upload" },
			{ prompt = "Replace deployed cartridges from " .. root .. "?" },
			function(choice)
				if choice == "Clean and upload" then
					start_command(M.clean_upload, root)
				end
			end
		)
	end)
	command("ProphetCancelUpload", function()
		M.cancel()
	end)
	command("ProphetWatch", function(args)
		local root = project.root()
		local function start_watch()
			local _, err = watch.start(root, args.bang, M.enqueue_batch)
			if err then
				notify(err, vim.log.levels.WARN)
			end
		end
		if not args.bang then
			return start_watch()
		end
		vim.ui.select({ "Cancel", "Mirror deletions" }, {
			prompt = "Also delete remote files removed under " .. root .. "?",
		}, function(choice)
			if choice == "Mirror deletions" then
				start_watch()
			end
		end)
	end, { bang = true })
	command("ProphetStopWatch", function()
		local root = project.root()
		if watch.active(root) then
			watch.stop(root)
			local s = state(root)
			stop(s.timer)
			s.timer, s.paths = nil, {}
			notify("Stopped watching " .. root)
		end
	end)
	command("ProphetEnableUpload", function()
		M.toggle(true)
	end)
	command("ProphetDisableUpload", function()
		M.toggle(false)
	end)
end
return M
