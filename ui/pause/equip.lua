-- ui/pause/equip.lua
-- 「状态 & 装备」页：人物、装备槽、属性、装备箱。
local App = require("core.app")
local Layout = require("layout")
local Player = require("player")
local UIGrid = require("UIGrid")
local S = require("ui.pause.shared")

local Equip = { gridConfig = "menu_equip_bag" }

function Equip.init()
    UIGrid.config(Equip.gridConfig, { cols = 6, rows = 6, slotSize = 56, margin = 8, startX = 360, startY = 100 })
end

local function drawStat(label, base, d, col, row, sx, sy)
    local px = sx + col * 110
    local py = sy + row * 25
    love.graphics.setFont(App.fonts.normal)
    love.graphics.setColor(0.8, 0.8, 0.8)
    love.graphics.print(label, px, py)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(base, px + 50, py)
    if d and d ~= 0 then
        love.graphics.setColor(d > 0 and { 0, 1, 0 } or { 1, 0.3, 0.3 })
        love.graphics.print(string.format("%+d", d), px + 80, py)
    end
end

function Equip.draw(pm)
    UIGrid.useConfig(Equip.gridConfig)
    local currentItems = S.getCurrentList(pm)
    local leftX, leftY = 160, 60
    local pData = Player.data

    -- 人物立绘
    love.graphics.setColor(1, 1, 1)
    if pData.anim then
        local stateObj = pData.anim.idle or pData.anim.walk
        if stateObj and stateObj.image and stateObj.quads then
            local quad = nil
            if stateObj.quads[1] and stateObj.quads[1][1] then quad = stateObj.quads[1][1] end
            if quad then
                local sx, sy = Layout.toScreen(leftX + 20, leftY)
                love.graphics.draw(stateObj.image, quad, sx, sy, 0, 3, 3)
            end
        end
    end

    -- 装备槽
    local slotStartY = leftY + 110
    for i, slot in ipairs(S.equipmentSlots) do
        local y = slotStartY + (i - 1) * 35
        local sx, sy = Layout.toScreen(leftX, y)
        love.graphics.setColor(0, 0, 0, 0.3)
        love.graphics.rectangle("fill", sx, sy, 200, 30, 4)
        love.graphics.setColor(0.6, 0.6, 0.6)
        love.graphics.setFont(App.fonts.small)
        love.graphics.print(slot.name, sx + 5, sy + 8)

        local equippedDef = pData.equipment[slot.key]
        if equippedDef then
            love.graphics.setColor(1, 1, 0.5)
            love.graphics.setFont(App.fonts.normal)
            love.graphics.print(equippedDef.name, sx + 50, sy + 5)
        else
            love.graphics.setColor(0.3, 0.3, 0.3)
            love.graphics.print("-", sx + 50, sy + 5)
        end
    end

    -- 属性面板（悬停装备时显示差值）
    local statY = slotStartY + #S.equipmentSlots * 35 + 20
    local sx, sy = Layout.toScreen(leftX, statY)
    local diff = { attack = 0, defense = 0 }
    if UIGrid.hoveredSlotIndex then
        local idx = math.floor(UIGrid.scrollOffset) + UIGrid.hoveredSlotIndex
        local item = currentItems[idx]
        if item and not item.equipSlot then diff = S.getStatDiff(item) end
    end

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(App.fonts.medium)
    love.graphics.print("属性状态", sx, sy - 30)
    drawStat("攻击", pData.attack, diff.attack, 0, 0, sx, sy)
    drawStat("防御", pData.defense, diff.defense, 0, 1, sx, sy)
    drawStat("速度", pData.speed, 0, 0, 2, sx, sy)
    drawStat("金币", pData.gold, 0, 1, 0, sx, sy)
    drawStat("生命", pData.maxHp, 0, 1, 1, sx, sy)
    drawStat("魔力", pData.maxMp, 0, 1, 2, sx, sy)

    -- 装备箱
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(App.fonts.medium)
    love.graphics.print("装备箱", Layout.toScreen(380, 60))
    UIGrid.drawAll(S.createSlotRenderer(currentItems), currentItems, UIGrid.hoveredSlotIndex)
    UIGrid.drawScrollbar(#currentItems)
end

-- 返回 true 表示本次点击已被本页处理
function Equip.click(pm, vx, vy, button)
    local currentItems = S.getCurrentList(pm)
    if UIGrid.checkScrollbarPress(vx, vy, #currentItems) then return true end

    local idx = UIGrid.getIndexAtPosition(vx, vy)
    if idx then
        local realIdx = math.floor(UIGrid.scrollOffset) + idx
        local item = currentItems[realIdx]
        if button == 1 and item then
            if item.equipSlot then Player.unequipItem(item) else Player.equipItem(item) end
            return true
        end
    end
    return false
end

return Equip
