-- Java properties use logical lines. Keep the physical range and the original
-- key separator so that unrelated records and comments survive a CSV import.
local M = {}
local escapes = { t = "\t", r = "\r", n = "\n", f = "\f" }
local encoded = { ["\\"] = "\\\\" }
for key, value in pairs(escapes) do
	encoded[value] = "\\" .. key
end
local bom = "\239\187\191"

local function unicode(text, offset)
	local hex = text:match("^\\u(%x%x%x%x)", offset)
	if not hex then
		return
	end
	local code = tonumber(hex, 16)
	local next_pos = offset + 6
	if code >= 0xD800 and code < 0xDC00 then
		local low = text:match("^\\u(%x%x%x%x)", next_pos)
		low = low and tonumber(low, 16)
		if not low or low < 0xDC00 or low > 0xDFFF then
			return
		end
		code = 0x10000 + (code - 0xD800) * 0x400 + low - 0xDC00
		next_pos = next_pos + 6
	elseif code == 0 or (code >= 0xDC00 and code <= 0xDFFF) then
		return
	end
	return vim.fn.nr2char(code, true), next_pos
end

local function decode(text)
	local parts, start = {}, 1
	while true do
		local pos = text:find("\\", start, true)
		if not pos then
			table.insert(parts, text:sub(start))
			return table.concat(parts)
		end
		table.insert(parts, text:sub(start, pos - 1))
		local c = text:sub(pos + 1, pos + 1)
		if c == "u" then
			local value, after = unicode(text, pos)
			if not value then
				return
			end
			table.insert(parts, value)
			start = after
		else
			table.insert(parts, escapes[c] or c)
			start = pos + 2
		end
	end
end

local function split(text)
	local start = text:match("^[ \t\f]*()")
	local i = start
	while i <= #text do
		local c = text:sub(i, i)
		if c == "\\" then
			i = i + 2
		elseif c:match("[ \t\f=:]") then
			break
		else
			i = i + 1
		end
	end
	local value_start = text:match("^[ \t\f]*[=:]?[ \t\f]*()", i) or i
	local prefix = text:sub(1, value_start - 1)
	if value_start == i then
		prefix = prefix .. "="
	end
	return decode(text:sub(start, i - 1)), decode(text:sub(value_start)), prefix
end

function M.parse(lines)
	local entries, invalid = {}, nil
	local line = 1
	while line <= #lines do
		local start = line
		local text = lines[line]
		if line == 1 then
			text = text:gsub("^" .. bom, "")
		end
		if not text:match("^%s*$") and not text:match("^%s*[#!]") then
			while #(text:match("(\\*)$")) % 2 == 1 and line < #lines do
				line = line + 1
				text = text:sub(1, -2) .. lines[line]:gsub("^[ \t\f]*", "")
			end
			local key, value, prefix = split(text)
			if not key or not value then
				invalid = invalid or "Invalid Unicode escape on properties line " .. start
			elseif key ~= "" then
				table.insert(entries, { line = start, last = line, key = key, value = value, prefix = prefix })
			end
		end
		line = line + 1
	end
	return entries, invalid
end

local function encode(text, key)
	text = text:gsub("[\\\r\n\t\f]", encoded)
	if key then
		return (text:gsub("([ #!:=])", "\\%1"))
	end
	return (text:gsub("^ ", "\\ "))
end

function M.merge(text, values)
	local prefix = text:sub(1, 3) == bom and bom or ""
	local content = text:sub(#prefix + 1)
	local eol = content:match("\r\n") or content:match("[\r\n]") or "\n"
	local trailing = content == "" or content:match("[\r\n]$")
	local lines = vim.split(content:gsub("\r\n?", "\n"), "\n", { plain = true })
	if lines[#lines] == "" then
		table.remove(lines)
	end
	local entries, err = M.parse(lines)
	if err then
		return nil, err
	end
	local used, count = {}, 0
	local changes = {}
	for i = #entries, 1, -1 do
		local entry = entries[i]
		local value = values[entry.key]
		if value ~= nil and not used[entry.key] then
			used[entry.key] = true
			if value ~= entry.value then
				count = count + 1
				changes[entry.line] = { last = entry.last, text = entry.prefix .. encode(value) }
			end
		end
	end
	local result, line = {}, 1
	while line <= #lines do
		local change = changes[line]
		table.insert(result, change and change.text or lines[line])
		line = change and (change.last + 1) or (line + 1)
	end
	local keys = vim.tbl_keys(values)
	table.sort(keys)
	for _, key in ipairs(keys) do
		if not used[key] then
			table.insert(result, encode(key, true) .. "=" .. encode(values[key]))
			count = count + 1
		end
	end
	if count == 0 then
		return text, 0
	end
	return prefix .. table.concat(result, eol) .. (trailing and eol or ""), count
end

return M
