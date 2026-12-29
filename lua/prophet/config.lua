local M = {}

local defaults = {
	workspace = { roots = {} },
	remote = { workspaces = {}, timeout = 30, python = "python3" },
	diagnostics = { enabled = true, scripts = true, es5 = false, profile = "core" },
	upload = {
		enabled = false,
		command = { "sfcc-ci", "code:deploy" },
		clean_flag = "--clean",
		on_save = false,
		debounce_ms = 400,
		watch_ms = 1500,
		retries = 3,
		retry_ms = 2000,
		ignore = { "node_modules", "%.git", "%.zip$" },
	},
	cartridges = { paths = {} },
}

M.options = vim.deepcopy(defaults)

function M.setup(opts)
	M.options = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
	return M.options
end

return M
