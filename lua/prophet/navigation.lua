local project = require("prophet.project")
local config = require("prophet.config")
local isml = require("prophet.isml")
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

local function property_at_cursor()
  local line = vim.api.nvim_get_current_line()
  local column = vim.api.nvim_win_get_cursor(0)[2] + 1
  local start, finish, key, bundle = line:find("Resource%.msg%s*%(%s*[\"']([^\"']+)[\"']%s*,%s*[\"']([^\"']+)")
  if start and column >= start and column <= finish then return key, bundle end
end

local function route_at_cursor()
  local line = vim.api.nvim_get_current_line()
  local column = vim.api.nvim_win_get_cursor(0)[2] + 1
  local patterns = { "URLUtils%.[%w_]+%s*%(%s*[\"']([^\"']+)", "url%s*=%s*[\"']([^\"']+)" }
  for _, pattern in ipairs(patterns) do
    local start, finish, route = line:find(pattern)
    if start and column >= start and column <= finish then return route end
  end
end

local function goto_property()
  local key, bundle = property_at_cursor()
  if not key then return nil end
  local root = project.root()
  for _, cartridge in ipairs(project.cartridges(root)) do
    local file = vim.fs.joinpath(cartridge.path, "cartridge", "templates", "resources", bundle .. ".properties")
    if vim.fn.filereadable(file) == 1 then
      for line_number, line in ipairs(vim.fn.readfile(file)) do
        if line:match("^" .. vim.pesc(key) .. "=") then
          vim.cmd("edit +" .. line_number .. " " .. vim.fn.fnameescape(file))
          return file
        end
      end
    end
  end
  return nil, "Could not resolve resource key: " .. key
end

local function goto_route()
  local route = route_at_cursor()
  if not route then return nil end
  local controller, action = route:match("^([%w_]+)%-(.+)$")
  if not controller then return nil, "Invalid SFCC route: " .. route end
  for _, item in ipairs(project.routes(project.root(), config.options.cartridges.paths)) do
    if item.controller == controller and item.action == action then
      vim.cmd("edit +" .. item.line .. " " .. vim.fn.fnameescape(item.path))
      return item.path
    end
  end
  return nil, "Could not resolve route: " .. route
end

function M.goto_reference()
  local property, property_error = goto_property()
  if property then return property end
  if property_error then return nil, property_error end
  local route, route_error = goto_route()
  if route then return route end
  if route_error then return nil, route_error end
  local reference, suffixes = reference_at_cursor()
  if not reference then return nil, "No SFCC template or script reference under the cursor" end
  local root = project.root()
  local target = project.resolve(root, reference, suffixes, config.options.cartridges.paths)
  if not target then return nil, "Could not resolve reference: " .. reference end
  vim.cmd("edit " .. vim.fn.fnameescape(target))
  return target
end

function M.routes()
  return project.routes(project.root(), config.options.cartridges.paths)
end

function M.symbols(bufnr)
  return isml.symbols(bufnr or 0)
end

function M.tag_at_cursor(bufnr)
  bufnr = bufnr or 0
  local line, column = vim.api.nvim_win_get_cursor(0)[1] - 1, vim.api.nvim_win_get_cursor(0)[2]
  for _, tag in ipairs(isml.parse(bufnr)) do
    if tag.line == line and column >= tag.column then return tag.name end
  end
end

return M
