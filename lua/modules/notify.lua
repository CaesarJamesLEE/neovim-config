local utils = require("modules.utils")
local buffer_text, extend = utils.buffer_text, utils.extend

--general notification helper

---@class CaesarNotificationColors
---@field fg string foreground color for a notification level
---@field bg string background color for a notification level

---@class CaesarNotificationIcon
---@field nerd_font string icon for terminals with a nerd font
---@field unicode string unicode icon when nerd glyphs are unavailable
---@field icon_color string icon highlight color
---@field fallback string plain text icon

---@class CaesarNotificationOptions : snacks.notifier.Notif.opts
---@field title? string visible notification title
---@field icon? string explicit icon override

---@class CaesarNotifyModule
---@field colors table<string, CaesarNotificationColors> colors for each log level
---@field icons table<string, CaesarNotificationIcon> icons for each notification kind
---@field notify fun(title: string, message: string, level?: string|integer, kind?: string, opts?: CaesarNotificationOptions): any send a styled notification
---@field setup fun() refresh notification highlights
---@field amount fun(lines: string[], regtype: string, count?: integer): string format an edit size
---@field on_yank fun() report native yank, delete, and change operators
---@field put fun(lhs: string, mode: "n"|"x"): string record and replay a native put
---@field replace fun(lhs: "r"|"R"): string record and replay a native replacement
---@field finish_replace fun(mode: "r"|"R") report a completed replacement
---@field on_text_changed fun() detect a normal-mode replacement
---@field on_mode_changed fun(event: table<string, any>) detect the end of replace mode
---@field on_cmdline_leave fun() report a completed substitute command
---@field setup_replace_tracking fun() watch replacement keys after input is processed
---@field insert fun(lhs: "i"|"I"|"a"|"A"|"o"|"O"): string record and replay a native insert key
---@field on_insert_leave fun() report text added by a tracked insert session
---@type CaesarNotifyModule
local M = {}

--colors for `snacks` notification levels and their visible fields
M.colors = {
    error = { fg = "#ffb3bd", bg = "#5c1728" },
    warn = { fg = "#fff1a8", bg = "#574319" },
    info = { fg = "#a8f6ff", bg = "#15505c" },
    debug = { fg = "#cdb8ff", bg = "#38265d" },
    trace = { fg = "#b1f2d4", bg = "#174a3b" },
}

--nerd font, unicode, plain text icons with highlight
M.icons = {
    error = { nerd_font = "󰅙", unicode = "❌", icon_color = "#FF5E7A", fallback = "X" },
    warn = { nerd_font = "", unicode = "⚠️", icon_color = "#FFCF5E", fallback = "!" },
    debug = { nerd_font = "", unicode = "🐛", icon_color = "#BD5EFF", fallback = "?" },
    trace = { nerd_font = "󰙔", unicode = "🔍", icon_color = "#5EFFB8", fallback = "_" },
    edit = { nerd_font = "", unicode = "🖊️", icon_color = "#28187D", fallback = "*" },
    yank = { nerd_font = "", unicode = "📄", icon_color = "#5EF1FF", fallback = "y" },
    delete = { nerd_font = "󰆴", unicode = "🗑️", icon_color = "#FF5E7A", fallback = "d" },
    change = { nerd_font = "", unicode = "✏️", icon_color = "#BD5EFF", fallback = "c" },
    insert = { nerd_font = "", unicode = "✍️", icon_color = "#5EFFB8", fallback = "i" },
    replace = { nerd_font = "", unicode = "🔁", icon_color = "#FFCF5E", fallback = "r" },
    substitute = { nerd_font = "󰬲", unicode = "🔁", icon_color = "#FFCF5E", fallback = ":" },
    paste = { nerd_font = "", unicode = "📋", icon_color = "#5EFF6C", fallback = "p" },
    process = { nerd_font = "", unicode = "⛏️", icon_color = "#5EF1FF", fallback = "." },
    compiler = { nerd_font = "", unicode = "🖥️", icon_color = "#FF5E7A", fallback = ">" },
    emulator = { nerd_font = "󰆍", unicode = "💻", icon_color = "#FFCF5E", fallback = "-" },
    nerd_font = { nerd_font = "", unicode = "🔣", icon_color = "#FFCF5E", fallback = "~" },
    keymap = { nerd_font = "󰌌", unicode = "⌨️", icon_color = "#5EF1FF", fallback = "k" },
    generic = { nerd_font = "", unicode = "📢", icon_color = "#A8F6FF", fallback = "i" },
}

--wrap `vim.notify` to send notifications
---@param title string
---@param message string
---@param level? string|integer
---@param kind? string
---@param opts? CaesarNotificationOptions
---@return any
function M.notify(title, message, level, kind, opts)
    ---@type CaesarNotificationOptions
    local options = extend(opts or {})
    ---@type integer?
    local named_level = type(level) == "string" and vim.log.levels[level:upper()] or nil
    ---@type integer
    local severity = type(level) == "number" and level or named_level or vim.log.levels.INFO
    ---@type string
    local level_kind = ({
        [vim.log.levels.ERROR] = "error",
        [vim.log.levels.WARN] = "warn",
        [vim.log.levels.DEBUG] = "debug",
        [vim.log.levels.TRACE] = "trace",
    })[severity] or "generic"
    ---@type string
    local icon_kind = M.icons[kind or ""] and kind or level_kind
    ---@type CaesarNotificationIcon
    local icon = M.icons[icon_kind]
    ---@type boolean
    local has_nerd_font = require("modules.os").has_nerd_font
    options.title = options.title or title
    options.icon = options.icon or (has_nerd_font and icon.nerd_font or icon.unicode or icon.fallback)
    options.hl = extend(options.hl or {}, { icon = "CaesarNotifyIcon" .. icon_kind })
    return vim.notify(message, severity, options)
end

--apply level colors after a theme or notifier setup changes highlights
function M.setup()
    ---@type table<string, string>
    local suffixes = { error = "Error", warn = "Warn", info = "Info", debug = "Debug", trace = "Trace" }
    ---@type string[]
    local fields = { "", "Title", "Icon", "Border", "Footer" }
    for level, colors in pairs(M.colors) do
        for _, field in ipairs(fields) do
            vim.api.nvim_set_hl(0, "SnacksNotifier" .. field .. suffixes[level], {
                fg = colors.fg,
                bg = colors.bg,
                bold = field == "Title",
            })
        end
    end
    for kind, icon in pairs(M.icons) do
        vim.api.nvim_set_hl(0, "CaesarNotifyIcon" .. kind, { fg = icon.icon_color, bold = true })
    end
end

--format the size of an operator register or a put
---@param lines string[]
---@param regtype string
---@param count? integer
---@return string
function M.amount(lines, regtype, count)
    ---@type integer
    local multiplier = count or 1
    ---@type boolean
    local linewise = regtype == "V" or regtype:sub(1, 1) == "\022"
    ---@type integer
    local n = (linewise and #lines or vim.fn.strchars(table.concat(lines, "\n"))) * multiplier
    return n .. (linewise and (n == 1 and " line" or " lines") or (n == 1 and " char" or " chars"))
end

---@type boolean
local putting = false

--report native operators; clipboard writes belong to the keymaps
function M.on_yank()
    ---@type table<string, any>
    local event = vim.v.event
    ---@type string?
    local action = ({ y = "yanked", d = "deleted", c = "changed" })[event.operator]
    if not action or (event.operator == "y" and event.regname == "_") or (putting and event.operator ~= "y") then
        return
    end
    if event.operator == "y" then
        vim.highlight.on_yank({ higroup = "IncSearch", timeout = 300 })
    end
    M.notify(
        "Edit",
        M.amount(event.regcontents or {}, event.regtype or "v") .. " " .. action,
        "info",
        event.operator == "y" and "yank" or event.operator == "d" and "delete" or "change",
        { id = "native-edit" }
    )
end

--capture a put and return the original key as an expression mapping
---@param lhs string
---@param mode "n"|"x"
---@return string
function M.put(lhs, mode)
    ---@type string
    local register = vim.v.register
    ---@type integer
    local count = vim.v.count1
    ---@type table<string, any>
    local info = vim.fn.getreginfo(register)
    ---@type integer
    local buf = vim.api.nvim_get_current_buf()
    ---@type integer
    local before = vim.b[buf].changedtick
    if mode == "x" then
        putting = true
    end
    vim.schedule(function()
        putting = false
        if
            vim.api.nvim_buf_is_valid(buf)
            and vim.b[buf].changedtick ~= before
            and info.regcontents
            and #info.regcontents > 0
        then
            M.notify(
                "Edit",
                M.amount(info.regcontents, info.regtype or "v", count) .. " pasted",
                "info",
                "paste",
                { id = "native-edit" }
            )
        end
    end)
    return lhs
end

---@type {buf: integer, before: string, mode: "r"|"R"}?
local pending_replace

--finish normal r after its replacement key has been processed
function M.setup_replace_tracking()
    ---@type integer
    local namespace = vim.api.nvim_create_namespace("CaesarReplaceNotifications")
    vim.on_key(function(key)
        if not pending_replace or pending_replace.mode ~= "r" then
            return
        end
        if key == "\027" then
            pending_replace = nil
            return
        end
        vim.schedule(function()
            if pending_replace and pending_replace.mode == "r" then
                ---@type integer
                local buf = pending_replace.buf
                if vim.api.nvim_buf_is_valid(buf) then
                    ---@type string
                    local after = buffer_text(buf)
                    if after ~= pending_replace.before then
                        M.finish_replace("r")
                    elseif vim.api.nvim_get_mode().mode == "n" then
                        pending_replace = nil
                    end
                end
            end
        end)
    end, namespace)
end

--keep only the changed span for a replacement message
---@param before string
---@param after string
---@return string, string
local function changed_span(before, after)
    ---@type integer
    local first = 1
    while first <= #before and first <= #after and before:sub(first, first) == after:sub(first, first) do
        first = first + 1
    end
    ---@type integer, integer
    local old_last, new_last = #before, #after
    while old_last >= first and new_last >= first and before:sub(old_last, old_last) == after:sub(new_last, new_last) do
        old_last, new_last = old_last - 1, new_last - 1
    end
    return before:sub(first, old_last), after:sub(first, new_last)
end

---@class CaesarPendingInsert
---@field buf integer buffer where insert mode started
---@field before string complete text before the insert command
---@field line_count integer number of lines before the insert command

---@type CaesarPendingInsert?
local pending_insert

---record a native insert command without changing its count or register behavior
---@param lhs "i"|"I"|"a"|"A"|"o"|"O" insert command
---@return string lhs original key for an expression mapping
function M.insert(lhs)
    ---@type integer
    local buf = vim.api.nvim_get_current_buf()
    pending_insert = {
        buf = buf,
        before = buffer_text(buf),
        line_count = vim.api.nvim_buf_line_count(buf),
    }
    return lhs
end

---report the text added during one tracked insert session
function M.on_insert_leave()
    ---@type CaesarPendingInsert?
    local pending = pending_insert
    pending_insert = nil
    if not pending or not vim.api.nvim_buf_is_valid(pending.buf) then
        return
    end

    ---@type string
    local after = buffer_text(pending.buf)
    if after == pending.before then
        return
    end

    ---@type string, string
    local _, added = changed_span(pending.before, after)
    ---@type integer
    local added_lines = vim.api.nvim_buf_line_count(pending.buf) - pending.line_count
    ---@type boolean
    local linewise = added_lines > 0
    ---@type integer
    local amount = linewise and added_lines or vim.fn.strchars(added)
    if amount == 0 then
        return
    end

    M.notify(
        "Edit",
        amount
            .. (
                linewise and (amount == 1 and " line inserted" or " lines inserted")
                or (amount == 1 and " char inserted" or " chars inserted")
            ),
        "info",
        "insert",
        { id = "native-edit" }
    )
end

--remember the text before native r or R replaces it
---@param lhs "r"|"R"
---@return string
function M.replace(lhs)
    ---@type integer
    local buf = vim.api.nvim_get_current_buf()
    pending_replace = {
        buf = buf,
        before = buffer_text(buf),
        mode = lhs,
    }
    return lhs
end

--report the completed replacement, if text actually changed
---@param mode "r"|"R"
function M.finish_replace(mode)
    if not pending_replace or pending_replace.mode ~= mode then
        return
    end
    ---@type {buf: integer, before: string, mode: "r"|"R"}
    local pending = pending_replace
    pending_replace = nil
    if not vim.api.nvim_buf_is_valid(pending.buf) then
        return
    end
    ---@type string
    local after = buffer_text(pending.buf)
    if after == pending.before then
        return
    end
    ---@type string, string
    local old, new = changed_span(pending.before, after)
    M.notify("Edit", old .. " replaced to " .. new, "info", "replace", { id = "native-edit" })
end

--detect the end of a normal-mode r replacement
function M.on_text_changed()
    if pending_replace and pending_replace.mode == "r" then
        M.finish_replace("r")
    end
end

--detect the end of replace mode after R
---@param event table<string, any>
function M.on_mode_changed(event)
    if pending_replace and pending_replace.mode == "R" and event.match:match("^[Rr].*:n$") then
        M.finish_replace("R")
    end
end

--report the number of replacements after a native :substitute command
function M.on_cmdline_leave()
    if vim.fn.getcmdtype() ~= ":" then
        return
    end
    ---@type string
    local command = vim.fn.getcmdline()
    --check range offsets
    local range = "^[%%0-9.$,'<>%+%-]*"
    if not command:match(range .. "s[%s/|#]") and not command:match(range .. "substitute[%s/|#]") then
        return
    end
    ---@type integer
    local buf = vim.api.nvim_get_current_buf()
    ---@type integer
    local before = vim.b[buf].changedtick
    vim.schedule(function()
        if not vim.api.nvim_buf_is_valid(buf) or vim.b[buf].changedtick == before then
            return
        end
        ---@type string
        local status = vim.v.statusmsg or ""
        ---@type integer
        local count = tonumber(status:match("(%d+) substitutions? on")) or 1
        M.notify(
            "Edit",
            count .. (count == 1 and " occurrence" or " occurrences") .. " replaced in this buffer",
            "info",
            "substitute",
            { id = "native-edit" }
        )
    end)
end

return M
