-- ui/shop/dialogue.lua
-- 商店的「对话」页：商人台词 + 接任务 / 交任务按钮。
--
-- 台词与流程全部来自数据：台词在 data/story.json，步骤/按钮文案/BOSS 坐标/奖励在 data/quests.json。
-- 这里只负责画与点，不再自己判断 step 数字。
local App = require("core.app")
local Coords = require("ui.coords")
local Quests = require("systems.quests")
local Inventory = require("inventory")
local Floats = require("ui.floats")
local Player = require("player")

local S = require("ui.shop.shared")

local Dialogue = {}

-- 台词区的几何（绘制与点击共用）
local function questButtonRect(shop)
    return S.WIN.x + 60, S.WIN.y + 260, 120, 40
end

function Dialogue.draw(shop)
    local vx0 = S.WIN.x + 40
    local vy0 = S.WIN.y + 80

    love.graphics.setColor(S.COLORS.gold)
    local merchant = shop.merchant
    local name = merchant and require("merchant").displayName(merchant) or "商人"
    love.graphics.print(name, Coords.toScreen(vx0, vy0))

    local sx, sy = Coords.toScreen(vx0, vy0 + 30)
    local sw, sh = Coords.toScreen(S.WIN.w - 80, 200)
    love.graphics.setColor(0, 0, 0, 0.3)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 5, 5)

    local questId = (shop.merchant and shop.merchant.questId) or "kill_boss"
    local dialogue = Quests.greetText(questId)

    local btnText
    if Quests.canAccept(questId) then
        btnText = Quests.buttonText(questId, "accept")
    elseif Quests.canTurnIn(questId) then
        btnText = Quests.buttonText(questId, "turnIn")
    end

    love.graphics.setColor(S.COLORS.text)
    local tx, ty = Coords.toScreen(vx0 + 20, vy0 + 50)
    local tw = Coords.toScreen(S.WIN.w - 120, 0)
    love.graphics.printf(dialogue or "", tx, ty, tw, "left")

    if not btnText then return end

    local bx, by, bw, bh = questButtonRect(shop)
    local sbx, sby = Coords.toScreen(bx, by)
    local sbw, sbh = Coords.toScreen(bw, bh)

    local mx, my = Coords.mouse()
    local hovered = mx >= bx and mx <= bx + bw and my >= by and my <= by + bh

    love.graphics.setColor(hovered and { 0.2, 0.8, 0.2 } or { 0.2, 0.6, 0.2 })
    love.graphics.rectangle("fill", sbx, sby, sbw, sbh, 5)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf(btnText, sbx, sby + (sbh - App.fonts.normal:getHeight()) / 2, sbw, "center")
end

function Dialogue.click(shop, vx, vy, button)
    if button ~= 1 then return false end

    local questId = (shop.merchant and shop.merchant.questId) or "kill_boss"
    local accepting = Quests.canAccept(questId)
    local turningIn = Quests.canTurnIn(questId)
    if not accepting and not turningIn then return false end

    local bx, by, bw, bh = questButtonRect(shop)
    if vx < bx or vx > bx + bw or vy < by or vy > by + bh then return false end

    if accepting then
        local effects = Quests.accept(questId)
        if effects and effects.spawnBoss then
            require("monster").spawnBoss(effects.spawnBoss.x, effects.spawnBoss.y)
        end
        Floats.add(Quests.toastText(questId, "accept") or "已接受任务",
            Player.data.x, Player.data.y - 60, { 0.4, 1, 0.4 })
    else
        local reward = Quests.turnIn(questId) or {}
        for _, item in ipairs(reward) do
            Inventory:addItem(item.id, item.count or 1, item.category)
        end
        Floats.add(Quests.toastText(questId, "turnIn") or "任务完成",
            Player.data.x, Player.data.y - 60, { 1, 0.9, 0.3 })
    end

    return true
end

return Dialogue
