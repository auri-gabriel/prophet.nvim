local api = vim.api
local fs = require("prophet.fs")
local markup = require("prophet.markup")
local tags = require("prophet.tags")
local M = {}

local diagnostics = api.nvim_create_namespace("prophet.isml")
local highlights = api.nvim_create_namespace("prophet.matches")
local cache = {}

local function buffer_id(buf)
	return (not buf or buf == 0) and api.nvim_get_current_buf() or buf
end

function M.document(buf)
	buf = buffer_id(buf)
	local tick = api.nvim_buf_get_changedtick(buf)
	if not cache[buf] or cache[buf].tick ~= tick then
		local doc = markup.parse(table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
		doc.tick = tick
		cache[buf] = doc
	end
	return cache[buf]
end

function M.forget(buf)
	cache[buf] = nil
end

function M.parse(buf)
	return M.document(buf).tags
end

local function settings(buf)
	local filename = api.nvim_buf_get_name(buf)
	if filename == "" then
		return {}
	end
	local root = require("prophet.project").root(filename)
	local file = vim.fs.find(
		".htmlhintrc",
		{ upward = true, path = vim.fs.dirname(filename), stop = vim.fs.dirname(root), type = "file" }
	)[1]
	if file and fs.within(root, file) then
		local ok, rules = pcall(require("prophet.jsonc").decode, fs.read(file, 256 * 1024) or "")
		if ok and type(rules) == "table" then
			return rules
		end
	end
	return {}
end

function M.validate(buf)
	buf = buffer_id(buf)
	local rules = settings(buf)
	local strict = require("prophet.config").options.diagnostics.profile == "prophet"
	local errors = require("prophet.lint").check(M.document(buf), rules, strict)
	vim.diagnostic.set(diagnostics, buf, errors)
	return errors
end

function M.clear(buf)
	vim.diagnostic.reset(diagnostics, buf)
	api.nvim_buf_clear_namespace(buf, highlights, 0, -1)
end

function M.at_cursor(buf, include_attrs)
	local doc = M.document(buf)
	local pos = doc:cursor()
	for _, tag in ipairs(doc.tags) do
		if tag.start > pos then
			break
		end
		if pos < (include_attrs and tag.stop or tag.name_stop) then
			return tag
		end
	end
end

function M.completion(doc, pos)
	local prefix = doc.text:sub(doc.starts[doc:position(pos) + 1], pos - 1)
	for _, range in ipairs(doc.raw) do
		if pos >= range.start and pos < range.stop then
			return nil
		end
	end
	local name = prefix:match("</?([%w_:%-]*)$")
	if name then
		local legacy = vim.startswith(name, "isml:")
		return { kind = "tag", start = pos - #name + (legacy and 5 or 0), legacy = legacy, values = vim.tbl_keys(tags) }
	end
	for _, tag in ipairs(doc.tags) do
		local fact = tags[tag.canonical]
		if
			fact
			and not tag.closing
			and pos > tag.name_stop
			and (pos < tag.stop or tag.incomplete and pos == tag.stop)
		then
			for _, attr in ipairs(tag.attributes) do
				if attr.value_start and pos >= attr.value_start and pos <= attr.value_stop then
					local kind = attr.name == "template" and "template" or "value"
					return { kind = kind, start = attr.value_start, values = fact.values[attr.name] or {} }
				end
			end
			local start = pos - #prefix:match("[%w_%-]*$")
			local values = vim.tbl_filter(function(attr)
				return not tag.attrs[attr] or tag.attrs[attr].start == start or attr == "attribute"
			end, fact.attributes)
			return { kind = "attribute", start = start, values = values }
		end
	end
end

function M.match(buf)
	local tag = M.at_cursor(buf)
	if not tag or not tag.pair then
		return nil, "Place the cursor on a paired tag"
	end
	local doc = M.document(buf)
	local line, col = doc:position(doc.tags[tag.pair].name_start)
	api.nvim_win_set_cursor(0, { line + 1, col })
	return true
end

function M.highlight(buf)
	api.nvim_buf_clear_namespace(buf, highlights, 0, -1)
	local tag = M.at_cursor(buf)
	if tag and tag.pair then
		local doc = M.document(buf)
		for _, part in ipairs({ tag, doc.tags[tag.pair] }) do
			local line, col = doc:position(part.name_start)
			api.nvim_buf_set_extmark(buf, highlights, line, col, {
				end_col = col + #part.name,
				hl_group = "MatchParen",
				priority = 110,
			})
		end
	end
end

function M.hover(buf)
	local tag = M.at_cursor(buf, true)
	local fact = tag and tags[tag.canonical]
	if not fact then
		return nil
	end
	local lines = { "<" .. tag.name .. ">", fact.description }
	local pos = M.document(buf):cursor()
	for _, attr in ipairs(tag.attributes) do
		if attr.start <= pos and pos < attr.stop then
			local values = fact.values[attr.name]
			table.insert(lines, "Attribute: " .. attr.name)
			if values then
				table.insert(lines, "Values: " .. table.concat(values, ", "))
			end
		end
	end
	if #fact.required > 0 then
		table.insert(lines, "Required: " .. table.concat(fact.required, ", "))
	end
	if #fact.attributes > 0 then
		table.insert(lines, "Attributes: " .. table.concat(fact.attributes, ", "))
	end
	return table.concat(lines, "\n")
end

function M.symbols(buf)
	local result = {}
	for _, tag in ipairs(M.parse(buf)) do
		if not tag.closing and not tag.incomplete then
			local label = tag.name
			for _, key in ipairs({ "name", "template", "id" }) do
				local attr = tag.attrs[key]
				if attr and attr.value then
					label = label .. " " .. attr.value
					break
				end
			end
			table.insert(result, {
				lnum = tag.line,
				col = tag.column,
				name = tag.name,
				label = label,
				kind = vim.lsp.protocol.SymbolKind.Object,
			})
		end
	end
	return result
end

function M.format(buf, first, last)
	buf = buffer_id(buf)
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	local width = vim.bo[buf].shiftwidth
	if width == 0 then
		width = vim.bo[buf].tabstop
	end
	local depth, previous, changed = 0, nil, false
	for _, tag in ipairs(M.parse(buf)) do
		local row = tag.line + 1
		local line = lines[row]
		local branch = tag.canonical == "iselse" or tag.canonical == "iselseif"
		if tag.closing and tag.pair then
			depth = math.max(depth - 1, 0)
		end
		-- Only replace leading whitespace on a markup line. All other bytes
		-- (including line endings within strings and raw bodies) remain intact.
		if
			row ~= previous
			and row >= (first or 1)
			and row <= (last or #lines)
			and not tag.incomplete
			and tag.column == #line:match("^%s*")
		then
			local columns = math.max(0, depth - (branch and 1 or 0)) * width
			local tabstop = vim.bo[buf].tabstop
			local tabs = vim.bo[buf].expandtab and 0 or math.floor(columns / tabstop)
			local prefix = string.rep("\t", tabs) .. string.rep(" ", columns - tabs * tabstop)
			local updated = prefix .. line:sub(tag.column + 1)
			if updated ~= line then
				lines[row], changed = updated, true
			end
		end
		if not tag.closing and tag.pair then
			depth = depth + 1
		end
		previous = row
	end
	if changed then
		api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	end
	return changed
end

function M.rename_tag(buf, target, new_name)
	buf = buffer_id(buf)
	if not new_name or not new_name:match("^[%a][%w_:%.%-]*$") then
		return nil, "Invalid tag name"
	end
	local doc = M.document(buf)
	if type(target) == "string" then
		local old = target
		target = nil
		for _, tag in ipairs(doc.tags) do
			if not tag.closing and (tag.name == old or tag.name == "isml:" .. old) then
				if target then
					return nil, "Ambiguous tag name"
				end
				target = tag
			end
		end
	end
	if not target or target.incomplete or not (target.pair or target.self_closing) then
		return nil, "No complete tag at the cursor"
	end
	if target.legacy and not new_name:find(":", 1, true) then
		new_name = "isml:" .. new_name
	end
	local edits = { target }
	if target.pair then
		local pair = doc.tags[target.pair]
		if pair == nil or doc.tags[pair.pair] ~= target then
			return nil, "Tag changed during rename"
		end
		edits = target.closing and { target, pair } or { pair, target }
	end
	if not vim.bo[buf].modifiable then
		return nil, "Buffer is read-only"
	end
	api.nvim_buf_call(buf, function()
		for index, tag in ipairs(edits) do
			local line, col = doc:position(tag.name_start)
			if index > 1 then
				vim.cmd("undojoin")
			end
			api.nvim_buf_set_text(buf, line, col, line, col + #tag.name, { new_name })
		end
	end)
	return true
end

function M.rename(name)
	local buf = buffer_id()
	local tag = M.at_cursor(buf)
	if not tag then
		return nil, "Place the cursor on a tag name"
	end
	local tick = api.nvim_buf_get_changedtick(buf)
	local function apply(value)
		if not value then
			return
		end
		if not api.nvim_buf_is_loaded(buf) or api.nvim_buf_get_changedtick(buf) ~= tick then
			vim.notify("Prophet: buffer changed during rename", vim.log.levels.WARN)
			return
		end
		local _, err = M.rename_tag(buf, tag, value)
		if err then
			vim.notify("Prophet: " .. err, vim.log.levels.WARN)
		end
	end
	if name and name ~= "" then
		apply(name)
	else
		vim.ui.input({ prompt = "New tag name: ", default = tag.name }, apply)
	end
	return true
end

return M
