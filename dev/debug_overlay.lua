-- dev/debug_overlay.lua
-- 从 main.lua 抽出的 F3 调试层：网格、碰撞箱、状态面板。
-- 只在 App.flags.debug 为真时生效，正式游玩路径不受影响。
local App = require("core.app")
local Game = require("game")
local Player = require("player")
local Camera = require("world.camera")
local Debug = require("dev.debug_panel")

local DebugOverlay = {}

function DebugOverlay.draw()
    if not App.flags.debug then return end

    if App.scene == "game" and Game.player then
        local camX, camY = Camera.current()
        local w, h = love.graphics.getDimensions()
        Debug.drawMapGrid(camX, camY, Game.tileSize or 32, w, h)
        Debug.drawEntityHitbox(Game.player, camX, camY)
    end

    local pData = (App.scene == "game") and Player.data or nil
    Debug.drawInfo(pData, love.timer.getTime())
end

function DebugOverlay.mousepressed(x, y, button)
    if not App.flags.debug then return false end
    return Debug.mousepressed(x, y, button)
end

return DebugOverlay
