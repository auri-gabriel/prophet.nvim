-- Periodic snapshots work on systems where libuv cannot watch directories
-- recursively. Only files present in the previous snapshot can be deleted.
local uv = vim.uv
local fs = require("prophet.fs")
local project = require("prophet.project")
local files = require("prophet.upload.files")
local work = require("prophet.work")
local config = require("prophet.config")
local index = require("prophet.index")
local M = {}
local watching = {}

local function signature(stat)
	return table.concat({ stat.size, stat.mtime.sec, stat.mtime.nsec, stat.ino }, ":")
end

local function snapshot(watch, checkpoint)
	local ctx = watch.ctx
	local current = {}
	for _, cart in ipairs(watch.cartridges) do
		if not fs.within(ctx.root, cart.dir) or not fs.is_dir(cart.dir) then
			return
		end
		fs.walk(cart.dir, function(path, _, kind)
			checkpoint()
			if files.ignored(ctx, fs.relative(ctx.root, path)) then
				return false
			end
			if kind == "file" then
				local stat = uv.fs_lstat(path)
				if stat and stat.type == "file" then
					current[path] = signature(stat)
				end
			end
		end)
	end
	return current
end

local function changes(old, new, mirror)
	local paths = {}
	for path, stamp in pairs(new) do
		if old[path] ~= stamp then
			paths[path] = false
		end
	end
	local deleted = false
	for path in pairs(old) do
		if not new[path] then
			deleted = true
			if mirror then
				paths[path] = true
			end
		end
	end
	return paths, deleted
end

function M.stop(root)
	local watch = watching[root]
	watching[root] = nil
	if watch then
		if watch.cancel then
			watch.cancel()
		end
		if watch.timer and not watch.timer:is_closing() then
			watch.timer:stop()
			watch.timer:close()
		end
	end
end

function M.stop_all()
	for root in pairs(watching) do
		M.stop(root)
	end
end

function M.active(root)
	return watching[root] ~= nil
end
function M.ready(root)
	return watching[root] ~= nil and watching[root].previous ~= nil
end

function M.start(root, mirror, enqueue)
	if M.active(root) then
		return nil, "Already watching this project"
	end
	local watch = {}
	watching[root] = watch
	local function scan()
		if watching[root] ~= watch then
			return
		end
		watch.cancel = work.start(function(checkpoint)
			if not watch.ctx then
				watch.ctx = project.at(root, nil, checkpoint)
				if watch.ctx.config_error and (uv.fs_lstat(root .. "/dw.json") or uv.fs_lstat(root .. "/dw.js")) then
					return
				end
				watch.cartridges = files.cartridges(watch.ctx)
				if #watch.cartridges == 0 then
					return
				end
			end
			return snapshot(watch, checkpoint)
		end, function(current)
			if watching[root] ~= watch then
				return
			end
			if not current then
				M.stop(root)
				vim.notify(
					"Prophet: watch stopped. Check cartridge directories and configuration.",
					vim.log.levels.ERROR
				)
				return
			end
			if watch.previous then
				local paths, deleted = changes(watch.previous, current, mirror)
				if next(paths) or deleted then
					index.invalidate(root)
				end
				if next(paths) then
					enqueue(root, paths)
				end
			else
				vim.notify("Prophet: watching " .. root .. (mirror and " including deletions" or ""))
			end
			watch.previous = current
			watch.timer = vim.defer_fn(scan, config.options.upload.watch_ms)
		end)
	end
	scan()
	return true
end

return M
