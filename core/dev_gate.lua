-- core/dev_gate.lua
-- 开发工具的单一开关。
--
-- 目标：发行包里不应该带 F3 调试面板、素材查看器、创造模式、冒烟测试这些东西。
-- 判断依据只有一条：包内有没有 `dev/` 里的文件。
--   * 跑源码目录 → 有 → 开发状态；
--   * 跑 .love / 打包 exe（打包时排除 dev/）→ 没有 → 发行状态。
-- 另外 --dev / --smoke / --shots / --savecheck 可以在"有 dev 文件"的前提下强制打开。
--
-- 这个文件本身必须留在发行包里（所以放在 core/ 而不是 dev/），
-- 且不能 require 任何 dev.* 模块，否则打包后一启动就崩。

local DevGate = {}

DevGate.available = love.filesystem.getInfo("dev/selftest.lua") ~= nil
DevGate.enabled = DevGate.available
DevGate.reason = DevGate.available and "运行于源码目录" or "包内无开发工具"

-- 返回 ok, message
function DevGate.enable(reason)
    if not DevGate.available then
        return false, "包内没有 dev/ 目录，开发工具不可用"
    end
    DevGate.enabled = true
    DevGate.reason = reason or "显式开启"
    return true
end

-- 只在开关打开时才 require；关闭时返回 nil，调用方按 nil 处理
function DevGate.require(path)
    if not DevGate.enabled then return nil end
    return require(path)
end

return DevGate
