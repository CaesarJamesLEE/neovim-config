--shared util helpers
local M = {}

---wrap value as a table
---@param value any
---@return any[]
function M.as_list(value)
    if value == nil then
        return {}
    end

    return type(value) == "table" and value or { value }
end

---merge tables
---@param ... table
---@return table
function M.extend(...)
    return vim.tbl_extend("force", {}, ...)
end

---add a prefix and suffix only when the root does not already have them
---@param prefix? string
---@param root string
---@param suffix? string
---@return string
function M.group_name(prefix, root, suffix)
    prefix, suffix = prefix or "", suffix or ""

    if root:sub(1, #prefix) ~= prefix then
        root = prefix .. root
    end

    if root:sub(-#suffix) ~= suffix then
        root = root .. suffix
    end

    return root
end

---@param bufnr integer
---@return string
function M.buffer_text(bufnr)
    return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
end

return M
