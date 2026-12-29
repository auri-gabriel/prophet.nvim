local M = {}

local function is_dir(path)
  return vim.fn.isdirectory(path) == 1
end

function M.root(start)
  local path = vim.fs.normalize(start or vim.api.nvim_buf_get_name(0))
  if path == "" then path = vim.loop.cwd() end
  if not is_dir(path) then path = vim.fs.dirname(path) end
  local found = vim.fs.find({ "dw.json", ".git" }, { upward = true, path = path })
  return found[1] and vim.fs.dirname(found[1]) or vim.loop.cwd()
end

function M.context(start, configured)
  local root = M.root(start)
  local config, config_error = M.read_config(root)
  return {
    root = root,
    config = config,
    config_error = config_error,
    cartridges = M.cartridges(root, configured),
  }
end

function M.read_config(root)
  local filename = vim.fs.joinpath(root, "dw.json")
  local file = io.open(filename, "r")
  if not file then return nil, "dw.json was not found at " .. root end
  local content = file:read("*a")
  file:close()
  local ok, value = pcall(vim.json.decode, content)
  if not ok or type(value) ~= "table" then return nil, "dw.json is not valid JSON" end
  return value
end

local function add_cartridge(result, path, seen)
  local real = vim.loop.fs_realpath(path) or path
  if not seen[real] and is_dir(vim.fs.joinpath(path, "cartridge")) then
    seen[real] = true
    result[#result + 1] = { name = vim.fs.basename(path), path = real }
  end
end

function M.cartridges(root, configured)
  local result, seen = {}, {}
  for _, relative in ipairs(configured or {}) do
    local path = vim.fs.is_absolute(relative) and relative or vim.fs.joinpath(root, relative)
    add_cartridge(result, path, seen)
  end
  if #result == 0 then
    for _, match in ipairs(vim.fs.find("cartridge", { type = "directory", limit = 100, path = root })) do
      add_cartridge(result, vim.fs.dirname(match), seen)
    end
  end
  table.sort(result, function(a, b) return a.name < b.name end)
  return result
end

function M.is_within(root, path)
  local root_real = vim.loop.fs_realpath(root) or vim.fs.normalize(root)
  local path_real = vim.loop.fs_realpath(path) or vim.fs.normalize(path)
  return path_real == root_real or vim.startswith(path_real, root_real .. "/")
end

function M.resolve(root, reference, suffixes, configured)
  local normalized = reference:gsub("^~/", ""):gsub("^%*/", "")
  for _, cartridge in ipairs(M.cartridges(root, configured)) do
    for _, suffix in ipairs(suffixes or { "" }) do
      local candidate = vim.fs.joinpath(cartridge.path, "cartridge", normalized .. suffix)
      if vim.fn.filereadable(candidate) == 1 and M.is_within(root, candidate) then return candidate, cartridge end
    end
  end
  return nil
end

return M
