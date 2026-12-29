local project = require("prophet.project")
local config = require("prophet.config")
local M = {}

local function reference_at_cursor()
  local line = vim.api.nvim_get_current_line()
  local column = vim.api.nvim_win_get_cursor(0)[2] + 1
  local patterns = {
    { pattern = "template%s*=%s*[\"']([^\"']+)", suffixes = { ".isml", "" } },
    { pattern = "require%s*%(%s*[\"']([^\"']+)", suffixes = { ".js", "" } },
    { pattern = "res%.render%s*%(%s*[\"']([^\"']+)", suffixes = { ".isml", "" } },
  }
  for _, item in ipairs(patterns) do
    local start = 1
    while true do
      local a, b, value = line:find(item.pattern, start)
      if not a then break end
      if column >= a and column <= b then return value, item.suffixes end
      start = b + 1
    end
  end
end

function M.goto_reference()
  local reference, suffixes = reference_at_cursor()
  if not reference then return nil, "No SFCC template or script reference under the cursor" end
  local root = project.root()
  local target = project.resolve(root, reference, suffixes, config.options.cartridges.paths)
  if not target then return nil, "Could not resolve reference: " .. reference end
  vim.cmd("edit " .. vim.fn.fnameescape(target))
  return target
end

return M
