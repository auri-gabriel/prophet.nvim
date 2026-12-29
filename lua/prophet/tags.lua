-- Tag forms and attribute groups follow Prophet's SFCC language data and
-- tags-check rules. A pipe separates alternatives in a required group.
local M = {}

local function define(name, description, block, required, optional, values)
	local attrs = {}
	for attr in (required .. " " .. (optional or "")):gmatch("[%w%-]+") do
		table.insert(attrs, attr)
	end
	M[name] = {
		description = description,
		block = block,
		required = vim.split(required, " ", { trimempty = true }),
		attributes = attrs,
		values = values or {},
	}
end

define("isif", "Render the body when the condition is true.", true, "condition")
define("iselseif", "Test another condition in the current isif block.", false, "condition")
define("iselse", "Render the fallback branch of the current isif block.", false, "")
define("isloop", "Iterate over items or a range of numbers.", true, "items|iterator|begin alias|var|end", "status step")
define("iscontinue", "Continue with the next loop iteration.", false, "")
define("isnext", "Advance the iterator.", false, "")
define("isbreak", "Exit the current loop.", false, "")
define("iscomment", "Exclude the body from the rendered response.", true, "")
define("isscript", "Run server-side JavaScript.", true, "")
define("isdecorate", "Render this body inside a decorator template.", true, "template")
define("isreplace", "Insert the decorated content here.", false, "")
define("isinclude", "Include a local template or a remote URL.", false, "template|url", "sf-toolkit")
define("ismodule", "Declare a custom ISML tag and its template.", false, "name template", "attribute")
define(
	"isprint",
	"Format and encode an expression for the response.",
	false,
	"value",
	"encoding timezone padding style formatter",
	{
		encoding = {
			"on",
			"off",
			"htmlcontent",
			"htmlsinglequote",
			"htmldoublequote",
			"htmlunquote",
			"jshtml",
			"jsattribute",
			"jsblock",
			"jssource",
			"jsonvalue",
			"uricomponent",
			"uristrict",
			"xmlcontent",
			"xmlsinglequote",
			"xmldoublequote",
			"xmlcomment",
		},
		timezone = { "SITE", "INSTANCE", "utc" },
	}
)
define(
	"isset",
	"Set a named variable in the selected scope.",
	false,
	"name value scope",
	nil,
	{ scope = { "session", "request", "page", "pdict" } }
)
define(
	"isslot",
	"Render a configured content slot.",
	false,
	"id context description",
	"context-object preview-url",
	{ context = { "global", "category", "folder" } }
)
define(
	"iscache",
	"Set the page cache expiration time.",
	false,
	"hour|minute type",
	"status varyby if",
	{ type = { "relative", "daily" }, varyby = { "price_promotion" } }
)
define(
	"iscontent",
	"Set the content type and character encoding of the response.",
	false,
	"type charset",
	"encoding compact",
	{
		type = { "text/html" },
		charset = { "UTF-8" },
		encoding = { "on", "off", "html", "xml", "wml" },
		compact = {
			"true",
			"false",
		},
	}
)
define(
	"isredirect",
	"Redirect the response to a URL.",
	false,
	"location",
	"permanent",
	{ permanent = { "true", "false" } }
)
define("isstatus", "Set the HTTP response status.", false, "value")
define("iscomponent", "Include the result of a pipeline.", false, "pipeline")
define(
	"isobject",
	"Collect analytics for a storefront object.",
	true,
	"object view",
	nil,
	{ view = { "none", "searchhit", "recommendation", "setproduct", "detail" } }
)
define("isinputfield", "Render a form field.", false, "type formfield")
define("isactivedatahead", "Include active data in the page head.", false, "")
define("isactivedatacontext", "Set the category for active data.", false, "category")
define("isanalyticsoff", "Disable page analytics.", false, "")
define("iscontentasset", "Render a content asset.", false, "aid")
define("iscookie", "Set a response cookie.", false, "name value", "domain path max-age secure")
define(
	"isremove",
	"Remove a variable from its scope.",
	false,
	"name scope",
	nil,
	{ scope = { "page", "session", "request" } }
)
define("isselect", "Render an HTML selection list.", false, "name iterator description value", "condition encoding")
return M
