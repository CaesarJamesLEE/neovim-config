local notify = require("modules.notify").notify
local as_list = require("modules.utils").as_list

--host detection, process execution, and shell/compiler setup
---@class CaesarOS
---@field is_windows boolean whether the host is `windows`
---@field emulator "windows_terminal"|"konsole"|"wezterm"|"none" detected terminal emulator
---@field has_nerd_font boolean whether the selected terminal font appears to include nerd glyphs
---@field system fun(cmd: string|string[], opts?: CaesarProcessOptions): CaesarProcessResult run a process synchronously
---@field setup fun() configure neovim for the detected host
---@type CaesarOS
local M = {}

assert(vim.fn.has("nvim-0.12") == 1, "This configuration requires `neovim 0.12+`")

---@class CaesarProcessResult
---@field code integer exit code; -1: start failure; -2: timeout
---@field stdout string captured standard output
---@field stderr string captured standard error

---@class CaesarProcessOptions
---@field cwd? string current working directory
---@field env? table<string, string> additional environment variables
---@field stdin? string text to send to standard input
---@field timeout? integer maximum runtime in milliseconds; `nil`: wait indefinitely
---@field silent? boolean suppress process notifications

---@type string
local sysname = vim.uv.os_uname().sysname
M.is_windows = sysname == "Windows_NT"
M.emulator = vim.env.WEZTERM_PANE
    and "wezterm"
    or vim.env.WT_SESSION
        and "windows_terminal"
        or vim.env.KONSOLE_VERSION
            and "konsole"
            or "none"
--accept the boolean and string forms commonly used for global options
---@param value any
---@return boolean
local function enabled(value)
    return value == true or value == 1 or value == "1" or value == "true"
end

---@param name string font name or font listing
---@return boolean
local function is_nerd_font(name)
    name = name:lower()
    return name:find("nerd font", 1, true) ~= nil or name:match("[%s_-]nf[%s,%-_]*$") ~= nil
end

--resolve an executable without assuming it is on every host
---@param name string
---@return string?
local function exepath(name)
    local path = vim.fn.exepath(name)
    return path ~= "" and path or nil
end

--run a process synchronously and report its result through the active notifier
---@param cmd string|string[]
---@param opts? CaesarProcessOptions
---@return CaesarProcessResult
function M.system(cmd, opts)
    opts = opts or {}
    ---@type string
    local label = table.concat(as_list(cmd), " ")
    if not opts.silent then
        notify("Process", "Running: " .. label, "debug", "process")
    end

    ---@type string[], string[]
    local stdout, stderr = {}, {}
    ---@type boolean, integer
    local started, job = pcall(vim.fn.jobstart, cmd, {
        cwd = opts.cwd,
        env = opts.env,
        stdout_buffered = true,
        stderr_buffered = true,
        on_stdout = function(_, data)
            if data then
                vim.list_extend(stdout, data)
            end
        end,
        on_stderr = function(_, data)
            if data then
                vim.list_extend(stderr, data)
            end
        end,
    })

    ---@type integer
    local code
    if not started or job <= 0 then
        code, stderr = -1, { started and "Failed to start process" or tostring(job) }
    else
        if opts.stdin then
            vim.fn.chansend(job, opts.stdin)
        end
        vim.fn.chanclose(job, "stdin")
        code = vim.fn.jobwait({ job }, opts.timeout or -1)[1]
        if code == -1 then
            vim.fn.jobstop(job)
            code, stderr = -2, { "Process timed out" }
        end
    end

    ---@type CaesarProcessResult
    local result = { code = code, stdout = table.concat(stdout, "\n"), stderr = table.concat(stderr, "\n") }
    if not opts.silent then
        notify(
            "Process",
            label .. " exited with code " .. code .. (result.stderr ~= "" and (": " .. result.stderr) or ""),
            code == 0 and "info" or "error",
            "process"
        )
    end
    return result
end

---@return boolean
local function emulator_has_nerd_font()
    --wezterm
    if M.emulator == "wezterm" then
        --list wezterm fonts
        local result = M.system({ "wezterm", "ls-fonts" }, {
            silent = true,
            timeout = 5000,
            env = { HOME = vim.env.HOME or vim.fn.expand("~") },
        })
        return result.code == 0 and is_nerd_font(result.stdout)
    end

    --windows terminal
    if M.emulator == "windows_terminal" then
        local root = vim.env.LOCALAPPDATA
        if not root then
            return false
        end
        --windows terminal stores stable and preview settings in separate packages
        for _, package in ipairs({ "", "Preview" }) do
            local path = root
                .. "/Packages/Microsoft.WindowsTerminal"
                .. package
                .. "_8wekyb3d8bbwe/LocalState/settings.json"
            if vim.fn.filereadable(path) == 1 then
                local read_ok, lines = pcall(vim.fn.readfile, path)
                if read_ok then
                    --find `profiles > defaults > font > face` value
                    local parse_ok, settings = pcall(vim.json.decode, table.concat(lines, "\n"))
                    local profiles = parse_ok and type(settings) == "table" and settings.profiles
                    local defaults = type(profiles) == "table" and profiles.defaults
                    local configured_font = type(defaults) == "table" and defaults.font
                    local face = type(configured_font) == "table" and configured_font.face
                    if type(face) == "string" and is_nerd_font(face) then
                        return true
                    end
                end
            end
        end
        return false
    end

    --konsole
    if M.emulator == "konsole" then
        local home = vim.env.HOME
        if not home then
            return false
        end
        local result = M.system({
            "kreadconfig6",
            "--file",
            home .. "/.local/share/konsole/MyProfile.profile",
            "--group",
            "Appearance",
            "--key",
            "Font",
        }, { silent = true, timeout = 5000 })
        local face = result.stdout:match("^([^,\n]+)") or ""
        return result.code == 0 and is_nerd_font(face)
    end
    return false
end

M.has_nerd_font = enabled(vim.g.have_nerd_font)
    or enabled(vim.g.nerd_font)
    or (type(vim.g.guifont) == "string" and is_nerd_font(vim.g.guifont))
    or emulator_has_nerd_font()

--use gcc/clang/msvc compilers for c/c++ compilations
---@return string?, string? $C and C++ compiler paths, if available
local function select_compiler()
    --gcc compilers
    local gcc, gxx = exepath("gcc"), exepath("g++")
    if gcc and gxx then
        return gcc, gxx
    end

    --clang compilers
    local clang, clangxx = exepath("clang"), exepath("clang++")
    if clang and clangxx then
        return clang, clangxx
    end

    --MSVC compiler on windows
    local cl = M.is_windows and exepath("cl") or nil
    if cl and vim.env.VCINSTALLDIR then
        return cl, cl
    end
    return nil, nil
end

--set neovim's shell and compiler environment for this host
function M.setup()
    if M.emulator == "none" then
        notify(
            "Terminal",
            "Terminal emulator not recognized; Nerd Font detection supports `WezTerm`, `Windows Terminal`, and `Konsole`",
            "warn",
            "emulator"
        )
    elseif not M.has_nerd_font then
        notify("Nerd Font", "Set your terminal font to a Nerd Font to display icons correctly", "warn", "nerd_font")
    end

    --set shell
    if M.is_windows then
        vim.o.shell = exepath("pwsh.exe") and "pwsh.exe" or "powershell.exe"
        vim.o.shellcmdflag = "-NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command"
        vim.o.shellquote, vim.o.shellxquote = "", ""
        vim.o.shellredir = "2>&1 | Out-File -Encoding UTF8 %s"
        vim.o.shellpipe = "2>&1 | Tee-Object %s"
    else
        vim.o.shell = "zsh"
    end

    --set c compiler
    ---@type string?, string?
    local cc, cxx = select_compiler()
    if cc and cxx then
        vim.env.CC, vim.env.CXX = cc, cxx
    else
        notify("Compiler", "No usable C/C++ compiler (`GCC`/`Clang`/`MSVC` on Windows)", "error", "compiler")
    end
end

return M
