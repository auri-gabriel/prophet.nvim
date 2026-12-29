local config = require("prophet.config")
local project = require("prophet.project")
local M = { enabled = false }

local function run(extra)
  local root = project.root()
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
  if M.enabled and config.options.upload.enabled and config.options.upload.on_save then run() end
end

return M
