local tags = require("prophet.tags")
local document = require("prophet.document")
local M = {}

local raw = { isscript = true, iscomment = true, script = true, style = true, pre = true, textarea = true }
local void = {}
for name in ("area base br col embed hr img input link meta param source track wbr"):gmatch("%w+") do
	void[name] = true
end

local function issue(doc, code, message, start, stop, warn)
	local row, col = doc:position(start)
	local last, finish = doc:position(stop)
	table.insert(doc.errors, {
		lnum = row,
		col = col,
		end_lnum = last,
		end_col = finish,
		source = "prophet",
		code = code,
		message = message,
		severity = warn and vim.diagnostic.severity.WARN or vim.diagnostic.severity.ERROR,
	})
end

local function expression(doc, from)
	local text, quote, depth, i = doc.text, nil, 1, from + 2
	while i <= #text do
		local c = text:sub(i, i)
		if quote then
			if c == "\\" then
				i = i + 1
			elseif c == quote then
				quote = nil
			end
		elseif c == "'" or c == '"' or c == "`" then
			quote = c
		elseif c == "{" then
			depth = depth + 1
		elseif c == "}" then
			depth = depth - 1
			if depth == 0 then
				table.insert(doc.scripts, { start = from + 2, stop = i })
				if text:sub(from + 2, i - 1):match("^%s*$") then
					issue(doc, "expression", "Empty ISML expression", from, i + 1)
				end
				return i + 1
			end
		end
		i = i + 1
	end
	table.insert(doc.scripts, { start = from + 2, stop = #text + 1 })
	issue(doc, "expression", "Unclosed ISML expression", from, from + 2)
	return #text + 1
end

local function attribute_value(doc, attr, i)
	local text = doc.text
	local quote = text:sub(i, i):match("[\"']")
	attr.quote = quote
	i = i + (quote and 1 or 0)
	attr.value_start = i
	while i <= #text do
		local c = text:sub(i, i)
		if c == quote or (not quote and (c:match("[%s>]") or text:sub(i, i + 1) == "/>")) then
			break
		elseif text:sub(i, i + 1) == "${" then
			i = expression(doc, i)
		elseif c == "\\" and quote then
			i = i + 2
		else
			i = i + 1
		end
	end
	attr.value_stop = i
	attr.value = text:sub(attr.value_start, i - 1)
	return i + (quote and i <= #text and 1 or 0)
end

local function read_tag(doc, from)
	local text = doc.text
	local closing, name_start, original, i = text:match("^<(/?)()([%a][%w:_%.%-]*)()", from)
	if not original then
		return nil, from + 1
	end
	local name = original:lower()
	local canonical = name:gsub("^isml:", "is")
	local fact = tags[canonical]
	local row, col = doc:position(from)
	local tag = {
		line = row,
		column = col,
		start = from,
		name = name,
		name_start = name_start,
		name_stop = i,
		canonical = canonical,
		isml = vim.startswith(name, "is"),
		closing = closing == "/",
		attrs = {},
		attributes = {},
		legacy = vim.startswith(name, "isml:"),
	}
	while i <= #text do
		i = text:match("^%s*()", i)
		local slash, stop = text:match("^(/?)>()", i)
		if stop then
			tag.slash = slash == "/"
			tag.self_closing = tag.slash or void[name] or (fact and not fact.block) or false
			tag.stop = stop
			return tag, stop
		end
		local attr_name, next_pos = text:match("^([^%s/>=<]+)()", i)
		if not attr_name or text:sub(i, i + 1) == "${" then
			if text:sub(i, i + 1) == "${" then
				i = expression(doc, i)
			elseif text:sub(i, i) == "<" then
				break
			else
				i = i + 1
			end
		else
			local attr = { name = attr_name:lower(), start = i, name_stop = next_pos }
			i = text:match("^%s*()", next_pos)
			if text:sub(i, i) == "=" then
				i = attribute_value(doc, attr, text:match("^%s*()", i + 1))
			end
			attr.stop = i
			if tag.attrs[attr.name] and not (canonical == "ismodule" and attr.name == "attribute") then
				issue(doc, "attr-no-duplication", "Duplicate attribute " .. attr.name, attr.start, attr.name_stop)
			end
			tag.attrs[attr.name] = attr
			table.insert(tag.attributes, attr)
		end
	end
	tag.stop, tag.incomplete = math.min(i, #text + 1), true
	if tag.isml then
		issue(doc, "tag-pair", "Unterminated <" .. name .. ">", from, tag.name_stop)
	end
	return tag, tag.stop
end

local function check_attributes(doc, tag, fact)
	if tag.legacy or not fact then
		return
	end
	for _, group in ipairs(fact.required) do
		local present = false
		for key in group:gmatch("[%w%-]+") do
			if tag.attrs[key] then
				present = true
			end
		end
		if not present then
			issue(
				doc,
				"tags-check",
				"<" .. tag.name .. "> requires " .. group:gsub("|", " or "),
				tag.start,
				tag.name_stop
			)
		end
	end
	local encoding = tag.attrs.encoding
	if tag.name == "isprint" and encoding and encoding.value == "off" then
		issue(doc, "encoding-off-warn", "Output encoding is off", encoding.start, encoding.stop, true)
	end
	if fact.block and tag.slash then
		issue(doc, "tags-check", "<" .. tag.name .. "> requires a closing tag", tag.start, tag.name_stop, true)
	end
end

local function pair(doc)
	local blocks, html = {}, {}
	for index, tag in ipairs(doc.tags) do
		local stack = tag.isml and blocks or html
		local top = stack[#stack]
		local fact = tags[tag.canonical]
		if not tag.incomplete then
			if tag.closing then
				if top and top.name == tag.name then
					tag.pair, top.pair = top.index, index
					table.remove(stack)
				elseif tag.isml then
					issue(doc, "tag-pair", "Unexpected closing tag </" .. tag.name .. ">", tag.start, tag.name_stop)
				end
			else
				check_attributes(doc, tag, fact)
				if tag.canonical == "iselse" or tag.canonical == "iselseif" then
					if not top or top.canonical ~= "isif" or top.has_else then
						issue(doc, "tag-pair", "Unexpected <" .. tag.name .. "> branch", tag.start, tag.name_stop)
					elseif tag.canonical == "iselse" then
						top.has_else = true
					end
				end
				if not tag.self_closing and (not tag.isml or fact or tag.legacy) then
					tag.index = index
					table.insert(stack, tag)
				end
			end
		end
	end
	for _, tag in ipairs(blocks) do
		issue(doc, "tag-pair", "Unclosed <" .. tag.name .. ">", tag.start, tag.name_stop)
	end
end

function M.parse(text)
	local doc = document.new(text)
	doc.tags, doc.errors, doc.scripts, doc.raw = {}, {}, {}, {}
	local i, lower = 1, text:lower()
	while i <= #text do
		local from = text:find("[<$]", i)
		if not from then
			break
		end
		if text:sub(from, from + 3) == "<!--" then
			local stop = (text:find("-->", from + 4, true) or #text - 2) + 3
			table.insert(doc.raw, { start = from, stop = stop, kind = "html_comment" })
			i = stop
		elseif text:sub(from, from + 1) == "${" then
			i = expression(doc, from)
		else
			local tag, next_pos = read_tag(doc, from)
			i = next_pos
			if tag then
				table.insert(doc.tags, tag)
				if raw[tag.canonical] and not tag.closing and not tag.self_closing and not tag.incomplete then
					local close = lower:find("</" .. vim.pesc(tag.name) .. "%s*>", i) or #text + 1
					local range = { start = i, stop = close, kind = tag.canonical }
					table.insert(doc.raw, range)
					if tag.canonical == "isscript" then
						table.insert(doc.scripts, range)
					end
					i = close
				end
			end
		end
	end
	pair(doc)
	table.sort(doc.errors, function(a, b)
		if a.lnum == b.lnum then
			return a.col < b.col
		end
		return a.lnum < b.lnum
	end)
	return doc
end

return M
