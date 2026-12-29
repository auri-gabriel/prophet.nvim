local M = {}

local namespace = vim.api.nvim_create_namespace("prophet.isml")
local tag_pattern = "<(/?)isml:([%w_%-]+)(.-)(/?)>"

function M.parse(bufnr)
  bufnr = bufnr or 0
  local tags = {}
  for line_number, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    for start, closing, name, attributes, slash in line:gmatch("()" .. tag_pattern) do
      tags[#tags + 1] = {
        line = line_number - 1,
        column = start - 1,
        closing = closing == "/",
        name = name:lower(),
        attributes = attributes,
        self_closing = slash == "/",
      }
    end
  end
  return tags
end

function M.validate(bufnr)
  bufnr = bufnr or 0
  local diagnostics, stack = {}, {}
  local self_closing = { area = true, br = true, col = true, embed = true, hr = true, img = true, input = true, link = true, meta = true, param = true, source = true }
  for _, tag in ipairs(M.parse(bufnr)) do
    local name, attributes = tag.name, tag.attributes
    if tag.closing then
      local expected = table.remove(stack)
      if expected ~= name then
        diagnostics[#diagnostics + 1] = { lnum = tag.line, col = tag.column, severity = vim.diagnostic.severity.ERROR, message = "Unexpected closing ISML tag: " .. name }
        if expected then stack[#stack + 1] = expected end
      end
    elseif not tag.self_closing and not self_closing[name] then
      stack[#stack + 1] = name
    end
    if attributes:find("<", 1, true) then
      diagnostics[#diagnostics + 1] = { lnum = tag.line, col = tag.column, severity = vim.diagnostic.severity.WARN, message = "Malformed ISML tag attributes" }
    end
  end
  while #stack > 0 do
    diagnostics[#diagnostics + 1] = { lnum = math.max(0, vim.api.nvim_buf_line_count(bufnr) - 1), col = 0, severity = vim.diagnostic.severity.ERROR, message = "Unclosed ISML tag: " .. table.remove(stack) }
  end
  vim.diagnostic.set(namespace, bufnr, diagnostics, {})
  return diagnostics
end

function M.format(bufnr)
  bufnr = bufnr or 0
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local depth, changed = 0, false
  for index, line in ipairs(lines) do
    local trimmed = vim.trim(line)
    local closing = trimmed:match("^</isml:") ~= nil
    if closing then depth = math.max(0, depth - 1) end
    if trimmed ~= "" and trimmed:match("^</?isml:") then
      local formatted = string.rep(" ", depth * vim.bo[bufnr].shiftwidth) .. trimmed
      if formatted ~= line then lines[index], changed = formatted, true end
    end
    for _ in trimmed:gmatch("<isml:[%w_%-]+[^>]*>") do
      if not trimmed:match("^</") and not trimmed:match("/>") and not trimmed:match("<isml:(else|elseif)") then depth = depth + 1 end
    end
  end
  if changed then vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines) end
  return changed
end

function M.symbols(bufnr)
  local result = {}
  for _, tag in ipairs(M.parse(bufnr)) do
    if not tag.closing and not tag.self_closing then
      result[#result + 1] = { lnum = tag.line, col = tag.column, name = "isml:" .. tag.name, kind = vim.lsp.protocol.SymbolKind.Object }
    end
  end
  return result
end

function M.rename_tag(bufnr, old_name, new_name)
  bufnr = bufnr or 0
  if not new_name or not new_name:match("^[%w_%-]+$") then return nil, "Invalid ISML tag name" end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local pattern = "(</?isml:)" .. vim.pesc(old_name) .. "([%s>/])"
  local changed = false
  for index, line in ipairs(lines) do
    local updated = line:gsub(pattern, "%1" .. new_name .. "%2")
    if updated ~= line then lines[index], changed = updated, true end
  end
  if changed then vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines) end
  return changed
end

return M
