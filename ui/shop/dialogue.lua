-- ui/shop/dialogue.lua
-- 商店的「对话」页：商人台词 + 接任务 / 交任务按钮。
local App = require("core.app")
local Coords = require("ui.coords")
local StoryManager = require("StoryManager")
local Player = require("player")
local Inventory = require("inventory")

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
    love.graphics.print(shop.merchant and shop.merchant.name or "商人", Coords.toScreen(vx0, vy0))

    local sx, sy = Coords.toScreen(vx0, vy0 + 30)
    local sw, sh = Coords.toScreen(S.WIN.w - 80, 200)
    love.graphics.setColor(0, 0, 0, 0.3)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 5, 5)

    -- 剧情变量：0 未接 / 1 进行中 / 2 已击杀 / 3 已完成
    local step = StoryManager.getVar("boss_quest_step")
    local dialogue, btnText

    if step == 0 then
        dialogue = StoryManager.getText("merchant.greet_quest_start")
        btnText = "接受任务"
    elseif step == 1 then
        dialogue = StoryManager.getText("merchant.greet_quest_active")
    elseif step == 2 then
        dialogue = StoryManager.getText("merchant.greet_quest_killed")
        btnText = "交付任务"
    else
        dialogue = StoryManager.getText("merchant.greet_quest_done")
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

    local step = StoryManager.getVar("boss_quest_step")
    if step ~= 0 and step ~= 2 then return false end

    local bx, by, bw, bh = questButtonRect(shop)
    if vx < bx or vx > bx + bw or vy < by or vy > by + bh then return false end

    if step == 0 then
        StoryManager.setVar("boss_quest_step", 1)
        Player.addOrUpdateQuest(
            "kill_boss",
            StoryManager.getText("quest.boss_title"),
            StoryManager.getText("quest.boss_desc_start")
        )
        require("monster").spawnBoss(0, -3200)
    else
        StoryManager.setVar("boss_quest_step", 3)
        Inventory:addItem(20, 1, "equipment")
        Player.addOrUpdateQuest(
            "kill_boss",
            StoryManager.getText("quest.boss_title") .. " (完成)",
            StoryManager.getText("quest.boss_desc_done")
        )
    end

    return true
end

return Dialogue
