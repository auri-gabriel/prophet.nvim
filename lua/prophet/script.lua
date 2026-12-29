-- A lexical pass is enough for SFCC's literal call arguments. Do not evaluate
-- cartridge code or infer the value of concatenations or dynamic calls.
local M = {}

local methods = {
	URLUtils = { url = "route", http = "route", https = "route", abs = "route" },
	Resource = { msg = "key", msgf = "key" },
	server = {
		get = "endpoint",
		post = "endpoint",
		use = "endpoint",
		append = "extend",
		prepend = "extend",
		replace = "extend",
	},
	res = { render = "template" },
	ISML = { renderTemplate = "template" },
}
local before_regex = {
	["="] = true,
	["("] = true,
	["["] = true,
	[","] = true,
	["!"] = true,
	[":"] = true,
	["return"] = true,
	["?"] = true,
	[";"] = true,
	["{"] = true,
}

local function skip_string(text, i, limit, quote)
	local in_class = false
	while i < limit do
		local c = text:sub(i, i)
		if c == "\\" then
			i = i + 1
		elseif c == quote and not in_class then
			return i, true
		elseif c == "\n" and quote ~= "`" then
			break
		elseif quote == "/" then
			if c == "[" then
				in_class = true
			elseif c == "]" then
				in_class = false
			end
		end
		i = i + 1
	end
	return math.min(i, limit), false
end

local function tokens(text, start, stop)
	local result, i = {}, start
	while i < stop do
		local c, pair = text:sub(i, i), text:sub(i, i + 1)
		local last = result[#result]
		if c:match("%s") then
			i = text:match("^%s+()", i)
		elseif pair == "//" then
			i = text:find("\n", i + 2, true) or stop
		elseif pair == "/*" then
			i = (text:find("*/", i + 2, true) or stop) + 2
		elseif c == "'" or c == '"' or c == "`" or (c == "/" and (not last or before_regex[last.word])) then
			local finish, closed = skip_string(text, i + 1, stop, c)
			local literal = c == "'" or c == '"'
			table.insert(result, {
				word = literal and "string-literal" or "opaque",
				start = i,
				stop = finish + (closed and 1 or 0),
				value = literal and text:sub(i + 1, finish - 1) or nil,
				closed = closed,
			})
			i = finish + (closed and 1 or 0)
		else
			local word = text:match("^[%w_$]+", i) or c
			table.insert(result, { word = word, start = i, stop = i + #word })
			i = i + #word
		end
	end
	return result
end

function M.modern_declarations(text)
	local list = tokens(text, 1, #text + 1)
	local declarations = {}
	for i, token in ipairs(list) do
		if
			(token.word == "let" or token.word == "const")
			and (not list[i - 1] or list[i - 1].word ~= ".")
			and list[i + 1]
			and list[i + 1].word:match("^[%a_$%[{]")
		then
			table.insert(declarations, token)
		end
	end
	return declarations
end

local function argument(tokens, n, limit, kind, method, head)
	local token = tokens[n]
	local previous = tokens[n - 1]
	if not token or token.word == ")" then
		return {
			kind = kind,
			method = method,
			head = head,
			start = previous.stop,
			stop = token and token.start or limit,
			empty = true,
			value = "",
			static = false,
		}
	end
	if not token.value then
		return nil
	end
	local delimiter = tokens[n + 1]
	if delimiter and delimiter.word ~= "," and delimiter.word ~= ")" then
		return nil
	end
	local value = token.value:gsub([[\(['"\])]], "%1")
	return {
		kind = kind,
		method = method,
		head = head,
		start = token.start + 1,
		stop = token.stop - (token.closed and 1 or 0),
		value = value,
		static = token.closed and delimiter ~= nil and value ~= "",
	}
end

local function scan_range(doc, range, refs, declarations, helpers)
	local list = tokens(doc.text, range.start, range.stop)
	local function word(i)
		return list[i] and list[i].word
	end
	local depth = 0
	for i, token in ipairs(list) do
		local word1, word2, word3, word4 = token.word, word(i + 1), word(i + 2), word(i + 3)
		if word1 == "{" then
			depth = depth + 1
		elseif word1 == "}" then
			depth = math.max(depth - 1, 0)
		elseif word(i - 1) ~= "." then
			local kind, arg, method
			if word1 == "require" and word2 == "(" then
				kind, arg, method = "module", i + 2, "require"
			elseif methods[word1] and word2 == "." and word4 == "(" then
				kind, arg, method = methods[word1][word3], i + 4, word3
			elseif word1 == "module" and word2 == "." and word3 == "superModule" then
				table.insert(refs, {
					kind = "super",
					value = "module.superModule",
					static = true,
					start = token.start,
					stop = list[i + 2].stop,
					head = token.start,
				})
			elseif depth == 0 and word1 == "exports" and word2 == "." and word4 == "=" and word(i + 4) ~= "=" then
				table.insert(declarations, { value = word3, start = list[i + 2].start, method = "exports" })
			elseif depth == 0 and word1 == "function" and word3 == "(" then
				table.insert(helpers, { value = word2, start = list[i + 1].start, method = "function" })
			elseif word1 == "server" and word2 == "." then
				local field = list[i + 2]
				table.insert(refs, {
					kind = "method",
					head = list[i + 1].stop,
					start = list[i + 1].stop,
					stop = field and field.stop or list[i + 1].stop,
					value = word3 or "",
				})
			end
			if kind then
				local ref = argument(list, arg, range.stop, kind, method, token.start)
				if ref then
					table.insert(refs, ref)
					if kind == "key" and word(arg + 1) == "," then
						local bundle = argument(list, arg + 2, range.stop, "bundle", method, list[arg + 1].stop)
						if bundle then
							ref.bundle = bundle.static and bundle.value or nil
							bundle.key = ref.value
							table.insert(refs, bundle)
						end
					elseif ref.static and (kind == "endpoint" or kind == "extend") then
						table.insert(declarations, ref)
					end
				end
			end
		end
	end
end

function M.exports_server(text)
	local list = tokens(text, 1, #text + 1)
	for i = 1, #list - 3 do
		if
			list[i].word == "server"
			and list[i + 1].word == "."
			and list[i + 2].word == "exports"
			and list[i + 3].word == "("
		then
			return true
		end
	end
	return false
end

function M.scan(doc)
	local refs, declarations, helpers = {}, {}, {}
	for _, range in ipairs(doc.scripts or { { start = 1, stop = #doc.text + 1 } }) do
		scan_range(doc, range, refs, declarations, helpers)
	end
	-- Preserve the plugin's legacy top-level function lookup for controllers
	-- without SFRA registrations. Named middleware is never a route.
	for _, entry in ipairs(declarations) do
		if entry.method ~= "exports" then
			return refs, declarations
		end
	end
	vim.list_extend(declarations, helpers)
	return refs, declarations
end

function M.routes(doc, path, cart, priority)
	local controller = vim.fs.basename(path):gsub("%.js$", "")
	local _, declarations = M.scan(doc)
	local result = {}
	local seen = {}
	for _, entry in ipairs(declarations) do
		if entry.value:match("^[%w_%-]+$") and not (entry.method == "function" and seen[entry.value]) then
			local row, col = doc:position(entry.start)
			seen[entry.value] = true
			table.insert(result, {
				name = controller .. "-" .. entry.value,
				controller = controller,
				action = entry.value,
				method = entry.method,
				path = path,
				line = row + 1,
				col = col + 1,
				cartridge = cart.name,
				priority = priority,
			})
		end
	end
	return result
end

function M.route_order(a, b)
	if a.name ~= b.name then
		return a.name < b.name
	end
	if a.priority ~= b.priority then
		return a.priority < b.priority
	end
	if a.line ~= b.line then
		return a.line < b.line
	end
	return a.col < b.col
end

return M
