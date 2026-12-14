-- core/version.lua
-- 版本号的唯一来源：项目根目录的 VERSION 文件（纯文本，例如 0.2.0）。
-- 标题界面、启动日志、打包脚本都读它，避免版本号散落在代码里各写一份。
local Version = {}

local function readVersion()
    local content = love.filesystem.read("VERSION")
    if not content then
        print("[Version] 缺 VERSION 文件，按 0.0.0 处理")
        return "0.0.0"
    end
    -- 只取第一行，去掉空白和可能出现的 BOM
    local first = content:match("^%s*([^%s\r\n]+)")
    if not first then return "0.0.0" end
    return (first:gsub("\239\187\191", ""))
end

Version.string = readVersion()
Version.display = "v" .. Version.string

return Version
