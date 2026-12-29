local M = {}

local function split_entry(line)
  if line:match("^%s*[#!]") then return nil end
  local index, escaped = nil, false
  for position = 1, #line do
    local character = line:sub(position, position)
    if character == "\\" then escaped = not escaped
    elseif not escaped and (character == "=" or character == ":") then index = position; break
    else escaped = false end
  end
  if not index then return nil end
  local key = vim.trim(line:sub(1, index - 1))
  if key == "" then return nil end
  return key, vim.trim(line:sub(index + 1))
end

function M.parse(lines)
  local entries = {}
  for line_number, line in ipairs(lines) do
    local key, value = split_entry(line)
    if key then entries[#entries + 1] = { key = key, value = value, line = line_number } end
  end
  return entries
end

function M.files(root)
  local files = vim.fs.find(function(name) return name:match("%.properties$") end, { type = "file", path = root, limit = 2000 })
  table.sort(files)
  return files
end

local function csv_escape(value)
  value = tostring(value or "")
  if value:find('[,\"\n]') then return '"' .. value:gsub('"', '\"\"') .. '"' end
  return value
end

local function csv_row(values)
  local escaped = {}
  for _, value in ipairs(values) do escaped[#escaped + 1] = csv_escape(value) end
  return table.concat(escaped, ",")
end

local function csv_parse(line)
  local result, value, quoted, index = {}, "", false, 1
  while index <= #line do
    local character = line:sub(index, index)
    if character == '"' then
      if quoted and line:sub(index + 1, index + 1) == '"' then value, index = value .. '"', index + 1
      else quoted = not quoted end
    elseif character == "," and not quoted then result[#result + 1], value = value, ""
    else value = value .. character end
    index = index + 1
  end
  result[#result + 1] = value
  return result
end

function M.export(root, output)
  local rows = { csv_row({ "key", "value", "file", "locale" }) }
  for _, path in ipairs(M.files(root)) do
    local relative = vim.fs.relpath(root, path)
    local locale = vim.fs.basename(path):match("%.([%w%-_]+)%.properties$") or "default"
    for _, entry in ipairs(M.parse(vim.fn.readfile(path))) do
      rows[#rows + 1] = csv_row({ entry.key, entry.value, relative, locale })
    end
  end
  vim.fn.writefile(rows, output)
  return #rows - 1
end

function M.import(root, input)
  local rows, grouped = vim.fn.readfile(input), {}
  for index, line in ipairs(rows) do
    if index > 1 and vim.trim(line) ~= "" then
      local fields = csv_parse(line)
      if #fields < 3 or fields[1] == "" or fields[3] == "" then return nil, "Invalid properties CSV row " .. index end
      grouped[fields[3]] = grouped[fields[3]] or {}
      grouped[fields[3]][fields[1]] = fields[2]
    end
  end
  local changed = 0
  for relative, values in pairs(grouped) do
    local path = vim.fs.joinpath(root, relative)
    if not vim.startswith(vim.fs.normalize(path), vim.fs.normalize(root) .. "/") or vim.fn.filereadable(path) ~= 1 then return nil, "Invalid properties file: " .. relative end
    local lines = vim.fn.readfile(path)
    for index, line in ipairs(lines) do
      local key = split_entry(line)
      if key and values[key] ~= nil then
        lines[index] = line:gsub("([=:]).*$", function(separator) return separator .. values[key] end, 1)
        changed = changed + 1
        values[key] = nil
      end
    end
    local additions = {}
    for key, value in pairs(values) do additions[#additions + 1] = key .. "=" .. value end
    vim.list_extend(lines, additions)
    local temp = path .. ".prophet.tmp"
    vim.fn.writefile(lines, temp)
    assert(os.rename(temp, path))
  end
  return changed
end

return M
