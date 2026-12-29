local M = {}
local config = require("prophet.config")
local project = require("prophet.project")
local isml = require("prophet.isml")
local navigation = require("prophet.navigation")
local upload = require("prophet.upload")

local function command(name, fn)
  vim.api.nvim_create_user_command(name, fn, {})
end

function M.setup(opts)
  config.setup(opts)
  local group = vim.api.nvim_create_augroup("Prophet", { clear = true })
  vim.filetype.add({ extension = { isml = "isml", ds = "dwscript" } })
  vim.api.nvim_create_autocmd("BufEnter", { group = group, pattern = "*.isml", callback = function(args)
    if config.options.diagnostics.enabled then isml.validate(args.buf) end
  end })
  vim.api.nvim_create_autocmd("BufWritePost", { group = group, pattern = "*.isml", callback = function(args)
    if config.options.diagnostics.enabled then isml.validate(args.buf) end
    upload.on_save()
  end })
  command("ProphetValidate", function() isml.validate(0); vim.notify("Prophet: ISML validated") end)
  command("ProphetConfig", function()
    local root = project.root()
    local value, err = project.read_config(root)
    if not value then vim.notify("Prophet: " .. err, vim.log.levels.ERROR); return end
    vim.notify("Prophet: loaded dw.json from " .. root)
  end)
  command("ProphetGoto", function()
    local target, err = navigation.goto_reference()
    if not target then vim.notify(err, vim.log.levels.WARN) end
  end)
  command("ProphetUpload", function() upload.upload() end)
  command("ProphetCleanUpload", function() upload.clean_upload() end)
  command("ProphetEnableUpload", function() upload.toggle(true) end)
  command("ProphetDisableUpload", function() upload.toggle(false) end)
  command("ProphetCartridges", function()
    local root = project.root()
    local cartridges = project.cartridges(root, config.options.cartridges.paths)
    vim.fn.setqflist(vim.tbl_map(function(item) return { filename = item.path, text = item.name } end, cartridges), "r")
    vim.cmd("copen")
  end)
end

M.validate = isml.validate
M.project = project
return M
