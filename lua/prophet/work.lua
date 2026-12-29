-- Let Neovim process input between batches of local filesystem work.
local M = {}
local slice_ns = 8 * 1000 * 1000

function M.start(run, finish)
	local cancelled = false
	local deadline
	local function checkpoint()
		if vim.uv.hrtime() >= deadline then
			coroutine.yield()
		end
	end
	local worker = coroutine.create(function()
		return run(checkpoint)
	end)
	local function step()
		if cancelled then
			return
		end
		deadline = vim.uv.hrtime() + slice_ns
		local ok, result = coroutine.resume(worker)
		if not ok then
			finish(nil, result)
		elseif coroutine.status(worker) == "dead" then
			finish(result)
		else
			vim.schedule(step)
		end
	end
	step()
	return function()
		cancelled = true
	end
end

return M
