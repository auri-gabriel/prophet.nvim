-- HTMLHint accepts line and block comments. Leave comment markers inside
-- quoted strings (for example, URLs) intact.
local M = {}
function M.decode(text)
	local i, start, parts = 1, 1, {}
	while i <= #text do
		local char, pair = text:sub(i, i), text:sub(i, i + 1)
		if char == '"' then
			i = i + 1
			while i <= #text and text:sub(i, i) ~= '"' do
				if text:sub(i, i) == "\\" then
					i = i + 1
				end
				i = i + 1
			end
			i = i + 1
		elseif pair == "//" or pair == "/*" then
			table.insert(parts, text:sub(start, i - 1))
			table.insert(parts, " ")
			if pair == "//" then
				i = text:find("\n", i + 2, true) or #text + 1
			else
				local last = assert(text:find("*/", i + 2, true), "Unclosed JSON comment")
				i = last + 2
			end
			start = i
		else
			i = i + 1
		end
	end
	table.insert(parts, text:sub(start))
	return vim.json.decode(table.concat(parts))
end
return M
