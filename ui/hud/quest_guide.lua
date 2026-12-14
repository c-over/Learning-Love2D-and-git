-- ui/hud/quest_guide.lua
-- 讨伐任务的方向箭头：只在「任务进行中且魔王离得远」时出现。
local App = require("core.app")
local Coords = require("ui.coords")
local Player = require("player")

local QuestGuide = {}

function QuestGuide.draw()
    local StoryManager = require("StoryManager")
    if StoryManager.getVar("boss_quest_step") ~= 1 then return end

    local Monster = require("monster")
    local boss
    for _, m in ipairs(Monster.list) do
        if m.isBoss then boss = m; break end
    end
    if not boss then return end

    local dx, dy = boss.x - Player.data.x, boss.y - Player.data.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < Coords.virtualWidth / 2 then return end

    local vCx, vCy = Coords.virtualWidth / 2, Coords.virtualHeight / 2
    local angle = math.atan2(dy, dx)
    local vRadius = math.min(Coords.virtualWidth, Coords.virtualHeight) * 0.4
    local sx, sy = Coords.toScreen(vCx + math.cos(angle) * vRadius, vCy + math.sin(angle) * vRadius)

    love.graphics.setFont(App.fonts.medium or love.graphics.getFont())

    love.graphics.push()
    love.graphics.translate(sx, sy)
    love.graphics.rotate(angle)
    love.graphics.setColor(1, 0, 0, 0.8)
    love.graphics.polygon("fill", 10, 0, -10, 5, -10, -5)
    love.graphics.pop()

    love.graphics.setColor(1, 1, 1)
    love.graphics.print(math.floor(dist / 32) .. "m", sx - 10, sy + 15)
    love.graphics.setColor(1, 1, 1)
end

return QuestGuide
