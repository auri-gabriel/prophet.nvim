# prophet.nvim

Neovim tooling for Salesforce Commerce Cloud (SFCC) cartridges, inspired by
[Prophet](https://github.com/SqrTT/prophet).

This plugin provides a small, editor-native core:

- `.isml` and `.ds` file types with syntax highlighting.
- ISML tag validation through Neovim diagnostics.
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
    ignore = { "node_modules", "%.git", "%.zip$" },
  },
  diagnostics = { enabled = true },
  cartridges = {
    -- Empty means discover every directory that contains a cartridge folder.
    paths = {},
  },
})
```

Project configuration is read from `dw.json` at the workspace root. The file
is never printed or passed as a command-line argument. Configure authentication
through the selected deployment tool's supported credential mechanism.

## Commands

- `:ProphetValidate` — validate the current ISML buffer.
- `:ProphetFormat` — format ISML tag indentation.
- `:ProphetConfig` — validate and load the project's `dw.json`.
- `:ProphetGoto` — open the template or script reference under the cursor.
- `:ProphetControllers` — list controller files in quickfix.
- `:ProphetRoutes` — list discovered `Controller-Action` routes in quickfix.
- `:ProphetSymbols` — list ISML symbols in quickfix.
- `:ProphetRename` — rename an ISML tag pair.
- `:ProphetExplorer` — browse cartridge files in a floating window.
- `:ProphetLogs [filter]` — list local log files in quickfix.
- `:ProphetExportProperties` / `:ProphetImportProperties` — exchange resource values as CSV.
- `:ProphetOverrideTemplate` / `:ProphetOverrideScript` — copy the current file to another cartridge.
- `:ProphetCartridges` — show discovered cartridges in a quickfix list.
- `:ProphetUpload` — run the configured upload command.
- `:ProphetCleanUpload` — run the configured upload command with a clean flag.
- `:ProphetEnableUpload` / `:ProphetDisableUpload` — toggle upload-on-save.

Default mappings are intentionally not installed. A useful local mapping is:

```lua
vim.keymap.set("n", "<leader>pg", "<cmd>ProphetGoto<cr>")
vim.keymap.set("n", "<leader>pv", "<cmd>ProphetValidate<cr>")
```

## Verification

Run the included tests from this directory:

```sh
nvim --headless -u NONE -l tests/minimal.lua
```

