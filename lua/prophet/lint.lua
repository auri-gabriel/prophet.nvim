local tags = require("prophet.tags")
local M = {}
local profile = {}
for name in
	([[
	tagname-lowercase attr-lowercase src-not-empty inline-style-disabled
	tag-self-close localize-strings unsafe-external-link no-html-comment
	no-div-without-class aria-attr-has-proper-value sfcc-custom-tags
	no-aria-hidden-with-hidden-attr for-attr-is-allowed-for-label-and-output
	no-whitespace-in-id-attr tags-check
]]):gmatch("%S+")
do
	profile[name] = true
end

local aria = {
	autocomplete = "inline list both none",
	current = "page step location date time true false",
	haspopup = "false true menu listbox tree grid dialog",
	invalid = "grammar false spelling true",
	live = "off polite assertive",
	orientation = "vertical horizontal undefined",
	sort = "none ascending descending other",
	checked = "true false mixed undefined",
	pressed = "true false mixed undefined",
}
for name in ("atomic busy disabled modal multiline multiselectable readonly required"):gmatch("%w+") do
	aria[name] = "true false"
end
for name in ("expanded grabbed hidden selected"):gmatch("%w+") do
	aria[name] = "true false undefined"
end

local function literal(value)
	return value and not value:find("${", 1, true) and not value:find("{{", 1, true)
end

local function check_tags(tag, options, report)
	local fact = tags[tag.canonical]
	if not options or tag.legacy then
		return
	end
	local custom = type(options) == "table" and options[tag.name]
	local function allowed(attr, values)
		if attr and literal(attr.value) and #values > 0 and not vim.tbl_contains(values, attr.value) then
			report("tags-check", attr, "Invalid " .. attr.name .. " for <" .. tag.name .. ">", true)
		end
	end
	if type(custom) == "table" then
		if type(custom.selfclosing) == "boolean" and custom.selfclosing ~= tag.slash then
			report("tags-check", tag, custom.selfclosing and "Use a self-closing tag" or "Use a paired tag")
		end
		for _, field in ipairs({ "attrsRequired", "attrsOptional" }) do
			for _, group in ipairs(type(custom[field]) == "table" and custom[field] or {}) do
				local name = type(group) == "table" and group[1] or group
				if type(name) == "string" then
					local attr
					for part in name:gmatch("[^|]+") do
						attr = attr or tag.attrs[part]
					end
					if not attr and field == "attrsRequired" then
						report("tags-check", tag, "Missing " .. name:gsub("|", " or "), true)
					elseif attr and type(group) == "table" then
						allowed(attr, vim.list_slice(group, 2))
					end
				end
			end
		end
	elseif fact then
		if not fact.block and not tag.slash then
			report("tags-check", tag, "Use a self-closing tag")
		end
		for name, values in pairs(fact.values) do
			-- Content types and charsets in the completion menu are examples.
			if tag.name ~= "iscontent" or (name ~= "type" and name ~= "charset") then
				allowed(tag.attrs[name], values)
			end
		end
	end
end

local function attributes(doc, tag, ids, report)
	local name, attrs = tag.name, tag.attrs
	if doc.text:sub(tag.name_start, tag.name_stop - 1) ~= name then
		report("tagname-lowercase", tag, "Use a lowercase tag name")
	end
	if name == "div" and not attrs.class then
		report("no-div-without-class", tag, "Add a class or remove this div")
	end
	if name == "iscache" and attrs.status then
		report("no-deprecated-sfcc-iscache-status", attrs.status, "Remove the deprecated status attribute")
	end
	if name == "a" and attrs.target and attrs.target.value == "_blank" then
		local rel = attrs.rel and attrs.rel.value or ""
		local values = vim.split(rel:lower(), "%s+")
		if literal(rel) and not vim.tbl_contains(values, "noopener") and not vim.tbl_contains(values, "noreferrer") then
			report("unsafe-external-link", attrs.target, "Add noopener or noreferrer to rel")
		end
	end
	if not tag.isml and tag.self_closing and not tag.slash then
		report("tag-self-close", tag, "Use /> on a void element")
	end
	if attrs.hidden and attrs["aria-hidden"] then
		report("no-aria-hidden-with-hidden-attr", attrs["aria-hidden"], "Remove aria-hidden when hidden is set")
	end
	for _, attr in ipairs(tag.attributes) do
		local key, value = attr.name, attr.value
		if doc.text:sub(attr.start, attr.name_stop - 1) ~= key then
			report("attr-lowercase", attr, "Use a lowercase attribute name")
		end
		if value and attr.quote ~= '"' then
			report("attr-value-double-quotes", attr, "Use double quotes")
		end
		if key == "id" and literal(value) then
			if value:find("%s") then
				report("no-whitespace-in-id-attr", attr, "Remove whitespace from this ID", true)
			end
			if ids[value] then
				report("id-unique", attr, "Duplicate ID", true)
			end
			ids[value] = true
		elseif key == "style" then
			report("inline-style-disabled", attr, "Move inline styles to a stylesheet")
		elseif key == "for" and name ~= "label" and name ~= "output" then
			report("for-attr-is-allowed-for-label-and-output", attr, "Use for on label or output")
		elseif key == "src" and (not value or value:match("^%s*$")) then
			report("src-not-empty", attr, "Supply a source URL", true)
		elseif vim.startswith(key, "aria-") then
			local options = aria[key:sub(6)]
			if options and (not value or (literal(value) and not vim.tbl_contains(vim.split(options, " "), value))) then
				report("aria-attr-has-proper-value", attr, "Invalid " .. key .. " value")
			end
		end
	end
end

local function text_nodes(doc, report)
	local skipped = vim.list_extend(vim.list_extend({}, doc.tags), doc.raw)
	for _, range in ipairs(doc.scripts) do
		if not range.kind then
			table.insert(skipped, { start = range.start - 2, stop = range.stop + 1 })
		end
	end
	table.sort(skipped, function(a, b)
		return a.start < b.start
	end)
	table.insert(skipped, { start = #doc.text + 1, stop = #doc.text + 1 })
	local i = 1
	for _, range in ipairs(skipped) do
		if range.start > i then
			local text = doc.text:sub(i, range.start - 1)
			local first = text:find("%S")
			if first and text:find("%a") and not text:match("^%s*{{") and not text:match("^%s*<!") then
				report(
					"localize-strings",
					{ start = i + first - 1, stop = range.start },
					"Use Resource.msg for storefront text"
				)
			end
		end
		i = math.max(i, range.stop)
	end
end

function M.check(doc, settings, strict)
	local rules = vim.tbl_extend("force", strict and profile or {}, settings)
	local issues = vim.tbl_filter(function(entry)
		return rules[entry.code] ~= false
	end, doc.errors)
	if not next(rules) then
		return issues
	end
	local function report(code, range, message, err)
		if not rules[code] then
			return
		end
		local row, col = doc:position(range.start)
		local last, finish = doc:position(range.name_stop or range.stop)
		table.insert(issues, {
			lnum = row,
			col = col,
			end_lnum = last,
			end_col = finish,
			source = "prophet",
			code = code,
			message = message,
			severity = err and vim.diagnostic.severity.ERROR or vim.diagnostic.severity.WARN,
		})
	end
	local ids, custom, modules = {}, {}, nil
	for _, tag in ipairs(doc.tags) do
		if not tag.closing and not tag.incomplete then
			check_tags(tag, rules["tags-check"], report)
			attributes(doc, tag, ids, report)
			if tag.isml and not tags[tag.canonical] then
				table.insert(custom, tag)
			end
			if tag.canonical == "isinclude" and tag.attrs.template then
				local value = tag.attrs.template.value or ""
				if value:find("components/modules", 1, true) or value:find("util/modules", 1, true) then
					modules = tag
				end
			end
		end
	end
	if modules and #custom == 0 then
		report("sfcc-custom-tags", modules, "Unused custom tag include")
	elseif not modules then
		for _, tag in ipairs(custom) do
			report("sfcc-custom-tags", tag, "Include util/modules or components/modules for this custom tag")
		end
	end
	for _, range in ipairs(doc.raw) do
		if range.kind == "html_comment" then
			report("no-html-comment", range, "Use iscomment for server-side comments")
		end
	end
	if rules["localize-strings"] then
		text_nodes(doc, report)
	end
	local max = rules["max-length"]
	if type(max) == "number" and max > 0 then
		for line, start in ipairs(doc.starts) do
			local last = (doc.starts[line + 1] or #doc.text + 2) - 1
			if vim.fn.strchars(doc.text:sub(start, last - 1)) > max then
				report("max-length", { start = start, stop = last }, "Line exceeds " .. max .. " characters")
			end
		end
	end
	table.sort(issues, function(a, b)
		if a.lnum ~= b.lnum then
			return a.lnum < b.lnum
		end
		if a.col ~= b.col then
			return a.col < b.col
		end
		return a.code < b.code
	end)
	return issues
end
return M
