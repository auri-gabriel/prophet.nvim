local config = require("prophet.config")
local project = require("prophet.project")
local M = { enabled = false, adapter = nil }

function M.configure()
  M.enabled = config.options.upload.enabled and config.options.upload.on_save
end

function M.set_adapter(adapter)
  if type(adapter) ~= "table" or type(adapter.upload) ~= "function" then return nil, "Upload adapter must provide upload" end
  M.adapter = adapter
  return true
end

local function ignored(path)
  for _, pattern in ipairs(config.options.upload.ignore or {}) do
    if path:match(pattern) then return true end
  end
  return false
end

local function run(extra)
  local root = project.root()
  if M.adapter then return M.adapter.upload(root, extra or {}, function() end) end
  local command = vim.deepcopy(config.options.upload.command)
  for _, argument in ipairs(extra or {}) do command[#command + 1] = argument end
  if #command == 0 or vim.fn.executable(command[1]) ~= 1 then
    return nil, "Upload command is not executable: " .. tostring(command[1])
  end
  vim.notify("Prophet: running " .. table.concat(command, " "))
  vim.system(command, { cwd = root, text = true }, function(result)
    vim.schedule(function()
      if result.code == 0 then vim.notify("Prophet: upload completed")
      else vim.notify("Prophet: upload failed\n" .. (result.stderr or result.stdout or "unknown error"), vim.log.levels.ERROR) end
    end)
  end)
end

function M.upload() return run() end
function M.clean_upload() return run({ config.options.upload.clean_flag }) end
function M.toggle(value) M.enabled = value; vim.notify("Prophet: upload-on-save " .. (value and "enabled" or "disabled")) end
function M.on_save()
  local filename = vim.api.nvim_buf_get_name(0)
  if M.enabled and config.options.upload.enabled and not ignored(filename) then run() end
end

return M
