local notify = require("modules.notify").notify
local utils = require("modules.utils")
local extend, group_name = utils.extend, utils.group_name

--general autocommand registration helper
---@class CaesarAutocmdModule
---@field autocmd fun(name: string?, event: string|string[], pattern: string|string[]?, description: string?, callback: function|string, options?: CaesarAutocmdOptions): integer?
---@type CaesarAutocmdModule
local M = {}

---@alias CaesarAutocmdCallback fun(event: table<string, any>)
---@alias CaesarAutocmdEvent string|string[]
---@class CaesarAutocmdOptions : vim.api.keyset.create_autocmd
---@field clear? boolean clear existing commands in the named group before registration

---create an autocommand with an optional augroup
---
---the augroup is created if missing and reused otherwise
---existing autocmds are preserved unless `clear = true`
---@param name? string augroup name
---@param event CaesarAutocmdEvent event(s) to listen for
---@param pattern? string|string[] filename pattern(s)
---@param description? string autocommand description
---@param callback CaesarAutocmdCallback|string lua callback function or ex command
---@param options? CaesarAutocmdOptions additional options
---@return integer? id created autocmd id, or `nil` on failure
function M.autocmd(name, event, pattern, description, callback, options)
    options = options or {}

    --keep a failed registration from aborting plugin setup
    --report the api error
    local ok, result = pcall(function()
        assert(event ~= nil, "Autocmd event is required")
        assert(
            type(callback) == "function" or type(callback) == "string",
            "Autocmd callback must be a function or command"
        )

        local opts = extend(options)

        if name and name ~= "" then
            opts.group = vim.api.nvim_create_augroup(group_name("Caesar", name, "Autocmd"), {
                clear = opts.clear == true,
            })
        end

        opts.clear = nil

        if pattern ~= nil then
            opts.pattern = pattern
        end

        if description ~= nil then
            opts.desc = description
        end

        if type(callback) == "function" then
            opts.callback = callback
        else
            opts.command = callback
        end

        return vim.api.nvim_create_autocmd(event, opts)
    end)

    if not ok then
        notify("Autocmd", tostring(result), "error", "autocmd")
        return nil
    end

    return result
end

return M
