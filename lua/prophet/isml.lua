local M = {}

local namespace = vim.api.nvim_create_namespace("prophet.isml")

function M.validate(bufnr)
  bufnr = bufnr or 0
  local diagnostics, stack = {}, {}
  local self_closing = { area = true, br = true, col = true, embed = true, hr = true, img = true, input = true, link = true, meta = true, param = true, source = true }
  for line_number, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    for closing, name, attributes, slash in line:gmatch("<(/?)isml:([%w_%-]+)(.-)(/?)>") do
      name = name:lower()
      if closing == "/" then
        local expected = table.remove(stack)
        if expected ~= name then
          diagnostics[#diagnostics + 1] = { lnum = line_number - 1, col = 0, severity = vim.diagnostic.severity.ERROR, message = "Unexpected closing ISML tag: " .. name }
          if expected then stack[#stack + 1] = expected end
        end
      elseif slash ~= "/" and not self_closing[name] then
        stack[#stack + 1] = name
      end
      if attributes:find("<", 1, true) then
        diagnostics[#diagnostics + 1] = { lnum = line_number - 1, col = 0, severity = vim.diagnostic.severity.WARN, message = "Malformed ISML tag attributes" }
      end
    end
  end
  while #stack > 0 do
    diagnostics[#diagnostics + 1] = { lnum = math.max(0, vim.api.nvim_buf_line_count(bufnr) - 1), col = 0, severity = vim.diagnostic.severity.ERROR, message = "Unclosed ISML tag: " .. table.remove(stack) }
  end
  vim.diagnostic.set(namespace, bufnr, diagnostics, {})
  return diagnostics
end

return M
