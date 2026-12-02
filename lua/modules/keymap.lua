local notify = require("modules.notify").notify
local autocmd = require("modules.autocmd").autocmd
local utils = require("modules.utils")
local as_list, extend = utils.as_list, utils.extend

--general keymap registration helper
--support global, buffer local, filetype driven and event driven keymap registrations
---@class CaesarKeymapModule
---@field key fun(mode: CaesarKeymapMode|CaesarKeymapMode[]|string, lhs: string, rhs: string|function, desc?: string|CaesarKeymapOptions, event_or_opts?: string|CaesarKeymapOptions, filetype?: string|string[]): boolean
---@type CaesarKeymapModule
local M = {}

---@alias CaesarKeymapMode
---| "n" #normal
---| "i" #insert
---| "v" #visual and select
---| "x" #visual
---| "s" #select
---| "o" #operator-pending
---| "c" #command-line
---| "t" #terminal
---| "l" #language mapping
---| ""  #normal, visual, select and operator-pending
---| "!" #insert and command-line

---@class CaesarKeymapOptions
---@field buffer? integer|boolean buffer handle; `true` or `0` means the current buffer
---@field desc? string mapping description
---@field silent? boolean suppress command echo
---@field expr? boolean evaluate the right-hand side as an expression
---@field remap? boolean allow recursive expansion
---@field filetype? string|string[] attach only to these filetypes; implies the filetype event
---@field event? string|string[] attach a buffer-local map when these buffer events fire
---@field pattern? string|string[] event pattern; defaults to filetype names for filetype
---@field augroup? string name root for the mapping autocommand group
---@field overwrite? boolean replace an existing map in the same scope

---@type table<string, boolean>
local valid_modes = {
    n = true,
    i = true,
    v = true,
    x = true,
    s = true,
    o = true,
    c = true,
    t = true,
    l = true,
    [""] = true,
    ["!"] = true,
}

--expand combined modes so conflict checks cover every mode a map would affect
---@type table<string, string[]>
local combined_modes = {
    [""] = { "n", "x", "s", "o" },
    v = { "x", "s" },
    ["!"] = { "i", "c" },
}

---@type table<string, table<string, {rhs: string|function, desc: string?}>>
local registered = {}

---normalize and expand mapping modes
---@param mode? CaesarKeymapMode|CaesarKeymapMode[]
---@return string[]
local function normalize_modes(mode)
    ---@type string[], table<string, boolean>
    local result, seen = {}, {}

    for _, m in ipairs(as_list(mode)) do
        assert(valid_modes[m], "Invalid keymap mode: " .. tostring(m))

        for _, expanded in ipairs(combined_modes[m] or { m }) do
            if not seen[expanded] then
                seen[expanded] = true
                result[#result + 1] = expanded
            end
        end
    end

    assert(#result > 0, "At least one mapping mode is required")

    return result
end

---normalize key notation for comparison
---@param lhs string key sequence
---@return string
local function normalize_lhs(lhs)
    return vim.api.nvim_replace_termcodes(lhs, true, true, true)
end

---find an existing mapping for a specific mode and key
---@param mode string key mode
---@param lhs string key sequence
---@param buffer? integer|boolean key buffer
---@return table?
local function find_mapping(mode, lhs, buffer)
    ---@type string
    local target = normalize_lhs(lhs)

    --compare raw key codes because equivalent key spellings can differ
    ---@param mappings table[]
    ---@return table?
    local function find(mappings)
        for _, mapping in ipairs(mappings) do
            local existing = mapping.lhsraw or normalize_lhs(mapping.lhs)
            if existing == target then
                return mapping
            end
        end
    end

    --find buffer-local maps
    if buffer ~= nil then
        return find(vim.api.nvim_buf_get_keymap(buffer, mode))
    end

    --find global maps
    return find(vim.api.nvim_get_keymap(mode))
end

---register a keymap
---@param mode? CaesarKeymapMode|CaesarKeymapMode[] mapping mode(s)
---@param lhs string key sequence
---@param rhs string|function command, key sequence, or lua callback function
---@param opts CaesarKeymapOptions native mapping options plus helper fields
---@return boolean #whether the mapping was registered
local function register(mode, lhs, rhs, opts)
    ---@type string[]
    local modes = normalize_modes(mode)

    local buffer = opts.buffer
    if buffer == true or buffer == 0 then
        buffer = vim.api.nvim_get_current_buf()
    end

    if not opts.overwrite then
        for _, m in ipairs(modes) do
            local existing = find_mapping(m, lhs, buffer)

            if existing then
                notify(
                    "Keymap",
                    string.format(
                        "Key %s is already mapped in mode %s.\nExisting: %s\nRequested: %s",
                        lhs,
                        m,
                        existing.desc or existing.rhs or "Lua callback",
                        opts.desc or "No description"
                    ),
                    "error",
                    "keymap"
                )
                return false
            end
        end
    end

    ---@type CaesarKeymapOptions
    local native_opts = extend(opts)
    native_opts.buffer = buffer

    native_opts.filetype = nil
    native_opts.event = nil
    native_opts.pattern = nil
    native_opts.augroup = nil
    native_opts.overwrite = nil

    vim.keymap.set(modes, lhs, rhs, native_opts)

    return true
end

--defer a mapping until its event fires, then attach it to the event buffer
--filetype and lspattach mappings also cover buffers that are already ready
---@param mode? CaesarKeymapMode|CaesarKeymapMode[] mapping mode(s)
---@param lhs string key sequence
---@param rhs string|function command, key sequence, or lua callback function
---@param opts CaesarKeymapOptions deferred mapping options
---@return boolean Whether registration succeeded
local function create_triggered_mapping(mode, lhs, rhs, opts)
    ---@type string[]
    local filetypes = as_list(opts.filetype)
    ---@type string|string[]
    local event = opts.event or "FileType"
    assert(opts.event or #filetypes > 0, "event or filetype is required")
    assert(opts.buffer == nil, "event/filetype mappings choose their buffer from the event")
    if opts.filetype then
        assert(#filetypes > 0, "filetype cannot be empty")
    end

    ---@type string
    local name = opts.augroup or (#filetypes > 0 and table.concat(filetypes, "_") or "Event")

    registered[name] = registered[name] or {}

    ---@type string
    local signature = table.concat({
        table.concat(normalize_modes(mode), ","),
        lhs,
        table.concat(filetypes, ","),
        table.concat(as_list(event), ","),
        table.concat(as_list(opts.pattern), ","),
    }, ":")

    if registered[name][signature] then
        ---@type {rhs: string|function, desc: string?}
        local previous = registered[name][signature]
        if previous.rhs == rhs and previous.desc == opts.desc then
            return true
        end
        notify("Keymap", "Conflicting event mapping registration for " .. lhs, "error", "keymap")
        return false
    end

    ---@type table<integer, boolean>
    local attached = {}
    --a repeated event must not recreate or repeatedly report the same map
    ---@param bufnr integer
    ---@return boolean?
    local function attach(bufnr)
        if attached[bufnr] then
            return true
        end

        if not vim.api.nvim_buf_is_valid(bufnr) then
            return
        end

        ---@type string
        local ft = vim.bo[bufnr].filetype

        if #filetypes > 0 and not vim.tbl_contains(filetypes, "*") and not vim.tbl_contains(filetypes, ft) then
            return
        end

        ---@type CaesarKeymapOptions
        local local_opts = extend(opts, {
            buffer = bufnr,
        })

        ---@type boolean
        local success = register(mode, lhs, rhs, local_opts)
        attached[bufnr] = success

        return success
    end

    local autocmd_id = autocmd(
        name,
        event,
        opts.pattern or (vim.tbl_contains(as_list(event), "FileType") and #filetypes > 0 and filetypes or nil),
        "Keymap: " .. lhs,
        function(event)
            attach(event.buf)
        end
    )
    if not autocmd_id then
        return false
    end

    registered[name][signature] = { rhs = rhs, desc = opts.desc }

    --filetype and lspattach can have fired before this declaration was loaded
    if vim.tbl_contains(as_list(event), "FileType") or vim.tbl_contains(as_list(event), "LspAttach") then
        for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_valid(bufnr) and vim.api.nvim_buf_is_loaded(bufnr) then
                local filetype_ready = vim.tbl_contains(as_list(event), "FileType") and vim.bo[bufnr].filetype ~= ""
                local lsp_ready = vim.tbl_contains(as_list(event), "LspAttach")
                    and #vim.lsp.get_clients({ bufnr = bufnr }) > 0
                if filetype_ready or lsp_ready then
                    attach(bufnr)
                end
            end
        end
    end
    return true
end

---create a neovim keymap
---
---support global, buffer local, filetype driven, and event driven mappings
---deferred mappings reuse a named augroup and attach to matching buffers
---use `key(lhs, rhs, desc, "", "markdown")` for a filetype mapping
---or `key(lhs, rhs, desc, "LspAttach", "*")` for all LSP buffers.
---an options table remains available for buffer, expr, and overwrite settings.
---existing mappings in the same scope are protected unless `overwrite = true`
---filetype mappings attach to current and future matching buffers
---@param mode CaesarKeymapMode|CaesarKeymapMode[]|string mapping mode(s), or lhs for normal mode
---@param lhs string key sequence
---@param rhs string|function mapping action
---@param desc? string|CaesarKeymapOptions description or options
---@param event_or_opts? string|CaesarKeymapOptions event name (empty for FileType) or options
---@param filetype? string|string[] filetype(s); `"*"` matches every filetype
---@return boolean success whether the mapping was registered successfully
function M.key(mode, lhs, rhs, desc, event_or_opts, filetype)
    --three arguments with no explicit mode use normal mode
    if type(mode) == "string" and not valid_modes[mode] then
        mode, lhs, rhs, desc, event_or_opts, filetype = "n", mode, lhs, rhs, desc, event_or_opts
    end

    local opts
    if type(desc) == "table" then
        opts = extend(desc)
        desc = nil
    end

    local ok, result = pcall(function()
        assert(
            event_or_opts == nil or type(event_or_opts) == "string" or type(event_or_opts) == "table",
            "Invalid keymap event or options"
        )
        assert(filetype == nil or type(filetype) == "string" or type(filetype) == "table", "Invalid keymap filetype")

        opts = extend({ silent = true }, opts or {}, type(event_or_opts) == "table" and event_or_opts or {})
        if type(event_or_opts) == "string" and event_or_opts ~= "" then
            opts.event = event_or_opts
        end
        if filetype ~= nil then
            opts.filetype = filetype
        end
        if desc ~= nil then
            opts.desc = desc
        end

        --a <Plug> right-hand side needs recursive expansion to reach the plugin map
        if type(rhs) == "string" and rhs:match("^<Plug>") and opts.remap == nil then
            opts.remap = true
        end

        assert(type(lhs) == "string" and lhs ~= "", "Invalid key")
        assert(type(rhs) == "string" or type(rhs) == "function", "Invalid keymap action")

        if opts.filetype or opts.event then
            return create_triggered_mapping(mode, lhs, rhs, opts)
        end

        return register(mode, lhs, rhs, opts)
    end)

    if not ok then
        notify("Keymap", tostring(result), "error", "keymap")
        return false
    end

    return result
end

return M
