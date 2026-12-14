-- ui/pause/quest.lua
-- 「任务列表」页（只读展示，滚动由容器处理）。
local App = require("core.app")
local Coords = require("ui.coords")
local Player = require("player")
local S = require("ui.pause.shared")

local Quest = {}

function Quest.draw(pm)
    local sx, sy = Coords.toScreen(160, 60)
    local sw, sh = Coords.toScreen(S.WIN_W - 140, S.WIN_H - 80)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(App.fonts.large)
    love.graphics.print("当前任务", sx, sy)

    local quests = Player.data.quests or {}
    love.graphics.setScissor(sx, sy + 40, sw, sh - 40)
    local startY = sy + 50 - pm.questScroll

    if #quests == 0 then
        love.graphics.setFont(App.fonts.normal)
        love.graphics.setColor(0.6, 0.6, 0.6)
        love.graphics.print("暂无进行中的任务。", sx, startY)
    else
        for i, q in ipairs(quests) do
            local qy = startY + (i - 1) * 100
            if qy + 80 > sy then
                love.graphics.setColor(0.2, 0.2, 0.2, 0.5)
                love.graphics.rectangle("fill", sx, qy, sw, 80, 5)
                love.graphics.setColor(1, 0.8, 0.2)
                love.graphics.setFont(App.fonts.medium)
                love.graphics.print("★ " .. q.name, sx + 10, qy + 10)
                love.graphics.setColor(0.9, 0.9, 0.9)
                love.graphics.setFont(App.fonts.normal)
                love.graphics.printf(q.description, sx + 20, qy + 40, sw - 40, "left")
            end
        end
    end
    love.graphics.setScissor()
end

return Quest
