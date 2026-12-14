-- ui/pause/system.lua
-- 「系统设置」页：暂为占位（真正的设置在 settings 场景里）。
local App = require("core.app")
local Coords = require("ui.coords")
local S = require("ui.pause.shared")

local System = {}

function System.draw()
    love.graphics.setColor(1, 1, 1, 0.5)
    love.graphics.setFont(App.fonts.title)
    local w = Coords.virtualWidth
    local _, y = Coords.toScreen(0, 300)
    love.graphics.printf("系统设置\n(功能开发中)", S.SIDEBAR_W, y, w - S.SIDEBAR_W, "center")
end

return System
