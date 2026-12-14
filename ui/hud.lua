-- ui/hud.lua
-- HUD 容器：状态栏 + 任务箭头 + 快捷栏。
-- 飘字不在这里（它是跨场景的服务，见 ui/floats.lua）。
local Coords = require("ui.coords")
local Status = require("ui.hud.status")
local QuestGuide = require("ui.hud.quest_guide")
local Hotbar = require("ui.hud.hotbar")

local HUD = {}

HUD.isHovering = false

function HUD.load() end

function HUD.draw()
    Status.draw()
    QuestGuide.draw()
    HUD.isHovering = Hotbar.draw() and true or false
end

function HUD.mousepressed(x, y, button)
    if button ~= 1 then return false end
    local vx, vy = Coords.toVirtual(x, y)
    return Hotbar.mousepressed(vx, vy)
end

function HUD.keypressed(key)
    return Hotbar.keypressed(key)
end

function HUD.useHotbarSlot(index)
    Hotbar.useSlot(index)
end

return HUD
