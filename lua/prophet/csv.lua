local M = {}

local function quoted(text, start)
	local parts = {}
	while true do
		local pos = text:find('"', start, true)
		if not pos then
			return nil
		end
		table.insert(parts, text:sub(start, pos - 1))
		if text:sub(pos + 1, pos + 1) ~= '"' then
			return table.concat(parts), pos + 1
		end
		table.insert(parts, '"')
		start = pos + 2
	end
end

function M.read(text)
	if text:find("\0", 1, true) then
		return nil, "CSV contains a NUL byte"
	end
	text = text:gsub("^\239\187\191", "")
	local rows, row = {}, {}
	local i = 1
	while i <= #text or #row > 0 do
		local value
		if text:sub(i, i) == '"' then
			value, i = quoted(text, i + 1)
			if not value then
				return nil, "Unclosed quote in CSV record " .. (#rows + 1)
			end
		else
			local pos = text:find('[,"\r\n]', i) or #text + 1
			value = text:sub(i, pos - 1)
			i = pos
		end
		table.insert(row, value)
		local sep = text:sub(i, i)
		if sep == "" or sep == "\r" or sep == "\n" then
			if #row > 1 or row[1] ~= "" then
				table.insert(rows, row)
			end
			row = {}
			if sep == "\r" and text:sub(i + 1, i + 1) == "\n" then
				i = i + 1
			end
		elseif sep ~= "," then
			return nil, "Unexpected character in CSV record " .. (#rows + 1)
		end
		i = i + 1
	end
	return rows
end

function M.write(rows)
	local lines = {}
	for _, row in ipairs(rows) do
		local fields = {}
		for _, value in ipairs(row) do
			if value:find('[,"\r\n]') then
				value = '"' .. value:gsub('"', '""') .. '"'
			end
			table.insert(fields, value)
		end
		table.insert(lines, table.concat(fields, ","))
	end
	return table.concat(lines, "\n") .. "\n"
end

return M
