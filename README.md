# prophet.nvim

Neovim tooling for Salesforce Commerce Cloud (SFCC) cartridges, inspired by
[Prophet](https://github.com/SqrTT/prophet).

This plugin provides a small, editor-native core:

- `.isml` and `.ds` file types with syntax highlighting.
- ISML and HTML tag matching, local hover help and ISML diagnostics.
- Cartridge-aware navigation for `isinclude`, `isdecorate`, `ismodule`,
  `res.render`, `Resource.msg`, and `require('~/...')` / `require('*/...')`
  references.
- Native omnifunc completion for ISML tags and cartridge templates/scripts.
- Resource key completion and ISML formatting, symbols, and tag rename.
- URLUtils route completion/navigation and controller action discovery.
- Cartridge override workflows for templates and scripts.
- A core-Neovim cartridge explorer, local log quickfix, and properties CSV tools.
- Safe opt-in upload-on-save for cartridge files with configurable ignore patterns.
- Quick-find for controller files.
- `dw.json` discovery and validation.
- Configurable upload commands with optional upload-on-save.
- Commands for listing cartridges and jumping to referenced templates/scripts.

The plugin does not implement the Prophet SDAPI debugger. Neovim DAP support
requires a separately configured debug adapter, and SFCC debugger compatibility
must be verified against the target sandbox.

## Requirements

- Neovim 0.10 or newer.
- An SFCC project containing one or more `cartridge` directories.
- Optional: `sfcc-ci` or another deployment command for upload support.
- Optional Python 3.10 or newer for direct sandbox requests. The helper uses
  the standard library. Local editing requires no Python packages.

## Installation

With lazy.nvim:

```lua
{
  dir = "/path/to/prophet.nvim",
  config = function()
    require("prophet").setup()
  end,
}
```

For a normal plugin manager, add this directory to `runtimepath` and call
`require("prophet").setup()`.

## Configuration

```lua
require("prophet").setup({
  upload = {
    enabled = false,
    -- The command receives the project root as its working directory.
    command = { "sfcc-ci", "code:deploy" },
    on_save = false,
    debounce_ms = 400,
    watch_ms = 1500,
    retries = 3,
    retry_ms = 2000,
    ignore = { "node_modules", "%.git", "%.zip$" },
  },
  diagnostics = { enabled = true, scripts = true, es5 = false, profile = "core" },
  workspace = { roots = {} },
  cartridges = {
    -- Optional ordered list of cartridge names or paths relative to the workspace.
    -- Example: { "app_custom", "cartridges/app_storefront_base" }
    paths = {},
  },
})
```

The current buffer selects the workspace. Prophet looks up the nearest
`dw.json`, `dw.js`, configured workspace root or Git root. For projects without
these markers, open Neovim in the project directory. Use `workspace.roots`
to mark separate project directories in one session. Nested workspaces with
their own configuration are independent. Discovery skips symbolic links,
`.git` and `node_modules`.

Cartridge order comes from the first available source below.

1. `cartridges.paths` in your Neovim configuration.
2. `cartridgesPath` (or `cartridgePath`) in `dw.json`, separated by colons.
3. The `cartridge` array in `dw.json`.
4. `<custom-cartridges>` in a project `site.xml`.
5. All discovered cartridges, sorted by name and path.

An explicit list limits the search to those cartridges. Use relative paths to
disambiguate duplicate names. `~/cartridge/...` uses the current cartridge.
`*/cartridge/...` uses the first match in the cartridge path. Template names
such as `home/banner` refer to `cartridge/templates/default/home/banner.isml`.

Local editing works without credentials. Prophet never executes project
JavaScript. For projects with only `dw.js`, you can supply a trusted
`workspace.load_dw_js = function(path) ... end` that returns a configuration
table. The callback runs during discovery, so keep it fast and side-effect free.
Use `:ProphetConfig` to check configuration syntax and field types.

## Commands

- `:ProphetValidate` — validate the current ISML or JavaScript buffer.
- `:ProphetSnippet [name]` — insert a snippet or select one for the current file type.
- `:[range]ProphetFormat` — indent markup using the buffer's shift width.
- `:ProphetConfig` — validate and load the project's `dw.json`.
- `:ProphetGoto` — open the definition of the reference under the cursor.
- `:ProphetReferences` — list literal uses in project scripts and templates.
- `:ProphetRefresh` — rebuild the current workspace index.
- `:ProphetControllers [filter]` — list controller files in quickfix.
- `:ProphetControllerTree [filter]` — browse controllers and their actions in a floating window.
- `:ProphetRoutes [filter]` — list `Controller-Action` registrations, methods and cartridges.
- `:ProphetSymbols` — list markup, controller actions or resource keys in quickfix.
- `:ProphetHover` — show tag help, a resource value, an API name or the resolved path.
- `:ProphetMatch` — jump between opening and closing tag names.
- `:ProphetRename [name]` — rename the tag under the cursor and its matching partner.
- `:ProphetExplorer` — browse cartridge files in a floating window.
- `:ProphetLogs [filter]` — list local logs by filename in quickfix.
- `:ProphetRefreshLogs` — rescan local logs with the last filter.
- `:ProphetLogLocations` — collect local stack trace targets in quickfix.
- `:ProphetRemoteLogs [filter]` — select a remote log, newest first.
- `:ProphetSandbox [folder]` — browse sandbox files.
- `:ProphetRemoteRefresh` — reload the current remote file.
- `:ProphetCleanLog` — confirm before clearing the current remote log.
- `:ProphetCancelRemote` — cancel a pending sandbox operation in this workspace.
- `:ProphetExportProperties[!] [file]` — export one row per key and file.
- `:ProphetExportTranslations[!] [file]` — export one column per locale.
- `:ProphetImportProperties [file]` — import either CSV format.
- `:ProphetCreateCartridge [path]` — create the standard directories and project metadata.
- `:ProphetCreateFolder [path]` / `:ProphetCreateFile [path]` — create an item beside the current cartridge file.
- `:ProphetOverrideTemplate` / `:ProphetOverrideScript [copy|stub]` — open or create an override.
- `:ProphetCartridges` — show discovered cartridges in a quickfix list.
- `:ProphetUpload` — run the configured upload command.
- `:ProphetCleanUpload` — confirm a clean upload of the current project.
- `:ProphetCancelUpload` — cancel the current upload and pending saves.
- `:ProphetWatch[!]` / `:ProphetStopWatch` — start or stop watching active cartridges.
- `:ProphetEnableUpload` / `:ProphetDisableUpload` — toggle save uploads for this workspace.

Default mappings are intentionally not installed. A useful local mapping is:

```lua
vim.keymap.set("n", "<leader>pg", "<cmd>ProphetGoto<cr>")
vim.keymap.set("n", "<leader>pv", "<cmd>ProphetValidate<cr>")
```

## SFCC navigation and completion

Use `<C-x><C-o>` in a cartridge script or ISML expression. Prophet keeps a
custom JavaScript omnifunc if one is already set. The following forms support
completion and navigation.

| Form | Target |
| --- | --- |
| `require` | Wildcard, current, named and relative cartridge modules, including directory aliases from `main.js` and `package.json` |
| `require('dw/...')` | SFCC class names and local `.d.ts` declarations under `types/`, `@types/` or the workspace root |
| `res.render`, `ISML.renderTemplate`, `isinclude`, `isdecorate`, `ismodule` | Default templates and custom tags declared in `*modules*.isml` |
| `Resource.msg`, `Resource.msgf` | Literal keys and bundles in `templates/resources` |
| `URLUtils.url`, `http`, `https`, `abs` | Controller actions in cartridge order |
| `server.append`, `prepend`, `replace` | Actions in lower-priority copies of the same controller |

Use `:ProphetGoto` on `module.superModule` to open the next implementation.
Use `:ProphetReferences` on a call, a resource definition or a route. For all
uses of a module or template, place the cursor outside a reference in that
file. The search includes unsaved edits in indexed files. The scanner skips
computed arguments. It does not evaluate JavaScript.

Prophet builds an index per workspace in small batches. On a large project,
wait for indexing before retrying a lookup. Saving a source file invalidates
the index. Run `:ProphetRefresh` after changes outside Neovim.

## Controllers

Run `:ProphetRoutes Home-` to see the route chain for `controllers/Home.js`.
The scanner recognizes literal actions passed to `server.get`, `post`, `use`,
`append`, `prepend` and `replace`, including multiline calls. It also recognizes
legacy exports and retains top-level function lookup for controllers without
SFRA registrations. It skips computed route names. Select a quickfix entry to
open the declaration. Duplicate routes follow cartridge order.

### JavaScript diagnostics

With a JavaScript Tree-sitter parser on Neovim's runtime path, Prophet checks
server-side scripts for syntax errors and warns about top-level imports
that have no global use. It skips `dw/` imports for this warning. Checks run
on read, save and leaving insert mode. Set `diagnostics.scripts = false` to
disable automatic JavaScript diagnostics.

Set `diagnostics.es5 = true` to flag `let` and `const` declarations in older
storefronts. This check works without a Tree-sitter parser. It covers those
two declarations only. Completion and navigation also work without the
parser.

## ISML editing

Use `:ProphetSnippet isif` or `:ProphetSnippet isinclude_template` for ISML
and `:ProphetSnippet div` for HTML. In JavaScript and DS, use
`:ProphetSnippet reqURLUtils` to insert a class import or
`:ProphetSnippet initService` for a service definition. Use command-line tab
completion to find names. Snippets use Neovim's built-in snippet engine.

Use `<C-x><C-o>` in insert mode for tag, attribute and value completion.
For example, type `<isinc` to complete `isinclude`. Move the cursor onto a
tag name to highlight its pair. Use `:ProphetMatch` to jump to it. The
formatter changes leading indentation on markup lines and leaves text,
multiline attributes, comments, script bodies and styles intact.

Diagnostics run when you enter or save an ISML buffer. The native validator
checks tag pairs and branch placement, required attributes, duplicate
attributes, unclosed or empty expressions, and disabled output encoding.
Set individual rules to `false` in the nearest project `.htmlhintrc` file to
disable them. JSON comments are accepted. Core keys are `tag-pair`,
`tags-check`, `attr-no-duplication`, `expression` and `encoding-off-warn`.

Set `diagnostics.profile = "prophet"` to enable additional checks for literal
attribute values, self-closing tags, custom module includes, localization,
ARIA values, IDs, external links, lowercase names, inline styles, empty
sources, HTML comments and div elements without classes. You can also enable
individual rules in the core profile. For example, use this `.htmlhintrc`.

```json
{
  "sfcc-custom-tags": true,
  "unsafe-external-link": true,
  "no-whitespace-in-id-attr": true,
  "id-unique": true,
  "max-length": 120,
  "tags-check": {
    "isbadge": { "attrsRequired": ["id", ["mode", "small", "big"]], "selfclosing": true }
  }
}
```

These native rules cover a subset of HTMLHint. They skip computed values
when checking enumerated attributes.

## Cartridges and overrides

Open `:ProphetExplorer` to reveal the current file. Press `<CR>` to toggle a
directory or open a file. Use `h` and `l` to collapse and expand. Press `a`
to create a file, `A` for a folder, `c` for a cartridge or `o` to override
the selected file. The tree marks cartridges outside the active path as
inactive. In `:ProphetControllerTree`, press `<CR>` on an action to jump to
its declaration or `o` to open its controller. Both views use `r` to refresh
and `q` to close.

Run `:ProphetCreateCartridge app_custom`. A bare name goes in the workspace's
`cartridges` directory if it exists. Otherwise the workspace root is used.
Give a relative path such as `store/cartridges/app_custom` to choose a parent.
If you use an explicit cartridge path, add the new name in the intended
position. Prophet leaves the configuration unchanged.

Save the source before running an override command. Both commands copy the
source by default. Use `:ProphetOverrideScript stub` to extend the next
implementation with `module.superModule`. This mode offers higher-priority
cartridges and generates a controller or a plain module. For an existing
override, choose whether to open it, cancel or overwrite it.

## Logs

Open a local log with `:ProphetLogs error`. Use `:ProphetGoto` on a line such
as `app_custom/cartridge/controllers/Home.js:42:5` or
`/app_custom/cartridge/scripts/order.js#20`. If the line contains several
paths, place the cursor on a specific one. Only existing files in the active
cartridge path are eligible. Prophet leaves the original log text intact.

## Direct sandbox access

All direct requests require an explicit mapping in your Neovim configuration.
The absolute workspace root and hostname must match the project. Keep this
mapping in your own configuration. Do not build it from project files.

```lua
require("prophet").setup({
  remote = {
    workspaces = {
      ["/absolute/path/to/store"] = "your-sandbox.example.com",
    },
    python = "python3",
    timeout = 30, -- seconds per HTTPS request
  },
})
```

Supply `hostname`, `username` and `password` in an untracked `dw.json`. To keep
credentials outside the project, supply `remote.credentials = function(root,
host) ... end` that returns a table with `username` and `password`. The helper
receives credentials over standard input. It verifies TLS certificates and
does not follow redirects.

Use `:ProphetSandbox` to browse `Impex`, `Temp`, `Realmdata` or `Static`.
Use `:ProphetRemoteLogs error` to select a sandbox log. Files open in
read-only scratch buffers with swap and modelines disabled. The viewer
accepts UTF-8 text up to 12 MiB. Use `:ProphetRemoteRefresh` to read the
file again or `:ProphetGoto` to open a local stack frame. Clearing a log
replaces its remote contents. It does not remove local files.

## Translation CSV

Use `:ProphetExportTranslations translations.csv` for the Prophet format.
The header starts with `PropertyFile,Key,default`. The next columns include
languages and regional locales from `SiteLocales` in workspace
`preferences.xml` files and locale suffixes such as `_pt_BR`. Each cell uses
the first matching cartridge. Missing translations stay blank.

Run `:ProphetImportProperties translations.csv` and select the destination
cartridge. Only nonempty cells update files in `cartridge/templates/resources`.
Prophet keeps comments, unrelated keys and existing separators. It skips
unchanged values. An import can create a missing bundle or locale file.

Use `:ProphetExportProperties` for the original Neovim format
`key,value,file,locale`. This format refers to existing properties files
under active cartridges' `templates` directories. An empty value clears a
key's value. The file column determines the target.

Both commands prompt for a filename if you omit it. Use `!` on export to
replace an existing CSV without a prompt. Imports validate the complete
file before writing. Resolve unsaved changes in destination buffers first.
Field values can contain commas, quotes and line breaks. When using a
spreadsheet, import the columns as text to preserve literal values.

## Uploads

The default adapter runs the configured argument list directly in the
workspace. Use a deployment command that works with your project and your
own credential provider. Keep passwords out of `upload.command`. The plugin
does not echo command arguments or process output.

Use `:ProphetEnableUpload` to enable automatic saves for one workspace in
this session. Set both `upload.enabled` and `upload.on_save` to `true` to
enable them by default. Saves must belong to an active cartridge and pass
the `dw.json` cartridge list, if present. Ignore patterns are Lua patterns
on workspace-relative paths. The plugin skips symbolic links, credentials
files, editor backups, `.git` and `node_modules`.

The command receives `PROPHET_MODE` (`full`, `clean` or `changes`) and two
JSON arrays of relative paths in `PROPHET_FILES` and `PROPHET_DELETED`.
Full and clean command uploads have empty arrays. The external command
controls what it deploys. A command that ignores these arrays can deploy
the entire project on each batch. The plugin serializes uploads per root.

For a Lua adapter, call `require("prophet.upload").set_adapter(adapter)`.
Implement `adapter.upload(root, extra_args, done, request)`. Return `true` for
synchronous success or return a cancellation function for asynchronous work.
Call `done(true)` on success or `done({ status = 503 })` on failure. The
request contains `mode`, `ctx`, `cartridges` and `files`. Set `adapter.manifest`
to `true` for a file list on full uploads. The plugin retries transient HTTP
failures up to `upload.retries` times. HTTP 401 and 404 stop immediately.
Pass `nil` to `set_adapter` to restore the configured adapter.

Use `:ProphetWatch` to include changes outside Neovim. The first scan sets a
baseline without uploading. Subsequent scans compare file size, modification
time and inode at the `watch_ms` interval. While the watcher runs it handles
saved changes too. Restart it after changing the cartridge list. This is a
session setting. Use `:ProphetStopWatch` to stop polling and clear pending
changes. Use `:ProphetCancelUpload` to cancel a running deployment.

By default, a deleted file stays on the sandbox. Use `:ProphetWatch!` and
confirm to send deletions of previously observed files to the adapter. The
command adapter only provides the paths. The external command decides
whether to delete remote files.

## Verification

Run the included tests from this directory:

```sh
nvim --headless -u NONE -i NONE -n -l tests/minimal.lua
python3 -I -B -S -m unittest discover -s tests -p 'test_*.py'
```

The tests use temporary workspaces and fake sandbox responses. They do not
contact a live sandbox.

