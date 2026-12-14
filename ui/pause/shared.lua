-- ui/pause/shared.lua
-- 暂停菜单各面板共用的状态常量与绘制/查询helper。
-- 约定：所有需要菜单状态的函数都接收 pm（PauseMenu 状态表）作为第一个参数。
local App = require("core.app")
local Layout = require("layout")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local UIGrid = require("UIGrid")
local Config = require("config")

local S = {}

S.SIDEBAR_W = 120
S.WIN_W = Layout.virtualWidth - 40
S.WIN_H = Layout.virtualHeight - 40
S.PANEL_BG = { 0.15, 0.15, 0.18, 0.95 }

S.navButtons = {
    { key = "equip",  text = "状态 & 装备" },
    { key = "item",   text = "物品背包" },
    { key = "craft",  text = "合成制作" },
    { key = "skill",  text = "魔法技能" },
    { key = "quest",  text = "任务列表" },
    { key = "system", text = "系统设置" },
    { key = "exit",   text = "返回标题" },
}

S.itemTabs = { "全部", "药水", "素材", "关键物品" }
S.itemCategories = { nil, "potion", "material", "key_item" }
S.equipmentSlots = {
    { key = "main_hand",  name = "主手" }, { key = "off_hand",  name = "副手" },
    { key = "head",       name = "头部" }, { key = "body",      name = "身体" },
    { key = "legs",       name = "腿部" }, { key = "accessory1", name = "饰品1" },
    { key = "accessory2", name = "饰品2" }, { key = "accessory3", name = "饰品3" },
}

function S.getCraftListLayout()
    return { x = 440, y = 100, w = 320, h = 450, headerH = 40, itemH = 70, gap = 5 }
end

function S.getSkillLayout()
    local listX, listY = 160, 60
    local listW = Layout.virtualWidth - listX - 20
    local listH = Layout.virtualHeight - 100
    return {
        x = listX, y = listY, w = listW, h = listH,
        itemH = 70, gap = 10, headerH = 50,
    }
end

-- 当前标签页对应的道具列表
function S.getCurrentList(pm)
    if pm.activeTab == "equip" then
        local list = {}
        for _, item in ipairs(Config.data.inventory) do
            local def = ItemManager.get(item.id)
            if def and (def.category == "equipment" or def.category == "weapon") then
                table.insert(list, item)
            end
        end
        return list
    elseif pm.activeTab == "item" then
        local cat = S.itemCategories[pm.itemSubTab]
        if cat == nil then return Config.data.inventory end
        return Inventory.getItemsByCategory(cat)
    elseif pm.activeTab == "craft" then
        return Inventory.getItemsByCategory("material")
    end
    return {}
end

-- 悬停装备时与当前装备的属性差
function S.getStatDiff(targetItem)
    local diff = { attack = 0, defense = 0 }
    local def = ItemManager.get(targetItem.id)
    if not def or not def.slot then return diff end

    local targetSlot = def.slot
    local itemToReplace = nil

    if targetSlot == "accessory" then
        local slots = { "accessory1", "accessory2", "accessory3" }
        local foundEmpty = false
        for _, s in ipairs(slots) do
            local isOccupied = false
            for _, item in ipairs(Config.data.inventory) do
                if item.equipSlot == s then isOccupied = true; break end
            end
            if not isOccupied then targetSlot = s; foundEmpty = true; break end
        end
        if not foundEmpty then targetSlot = "accessory1" end
    end

    for _, item in ipairs(Config.data.inventory) do
        if item.equipSlot == targetSlot then itemToReplace = item; break end
    end

    if itemToReplace then
        local oldDef = ItemManager.get(itemToReplace.id)
        if oldDef then
            if oldDef.attack then diff.attack = diff.attack - oldDef.attack end
            if oldDef.defense then diff.defense = diff.defense - oldDef.defense end
        end
    end

    if def.attack then diff.attack = diff.attack + def.attack end
    if def.defense then diff.defense = diff.defense + def.defense end
    return diff
end

-- 道具格子渲染器（装备页 / 物品页 / 合成页共用）
function S.createSlotRenderer(items)
    return function(index, x, y, w, h, state)
        local item = items[index]
        if state.hovered then
            love.graphics.setColor(1, 1, 1, 0.2)
            love.graphics.rectangle("fill", x, y, w, h)
            love.graphics.setColor(1, 1, 1, 0.5)
            love.graphics.rectangle("line", x, y, w, h)
        end
        if state.selected then
            love.graphics.setColor(1, 1, 0, 0.2)
            love.graphics.rectangle("fill", x, y, w, h)
            love.graphics.setColor(1, 1, 0, 0.8)
            love.graphics.rectangle("line", x, y, w, h)
        end
        if not item then return end

        if item.equipSlot then
            love.graphics.setColor(0, 0.6, 0, 0.3)
            love.graphics.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
            love.graphics.setColor(0, 1, 0, 0.5)
            love.graphics.rectangle("line", x + 2, y + 2, w - 4, h - 4)
        end

        local img, quad = ItemManager.getIcon(item.id)
        love.graphics.setColor(1, 1, 1, 1)
        if img then
            local iw, ih
            if quad then _, _, iw, ih = quad:getViewport() else iw, ih = img:getWidth(), img:getHeight() end
            local s = math.min(w / iw, h / ih) * 0.85
            local dx, dy = x + (w - iw * s) / 2, y + (h - ih * s) / 2
            if quad then love.graphics.draw(img, quad, dx, dy, 0, s, s)
            else love.graphics.draw(img, dx, dy, 0, s, s) end
        end

        if item.count and item.count > 1 then
            love.graphics.setFont(App.fonts.normal)
            love.graphics.setColor(0, 0, 0)
            love.graphics.print(item.count, x + w - 20 + 1, y + h - 20 + 1)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(item.count, x + w - 20, y + h - 20)
        end
        if item.equipSlot then
            love.graphics.setFont(App.fonts.small)
            love.graphics.setColor(1, 1, 0)
            love.graphics.print("E", x + 3, y + 1)
        end
    end
end

-- 菜单底板 + 左侧导航栏
function S.drawPanelBase(pm)
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, Layout.virtualWidth, Layout.virtualHeight)

    local sx, sy = Layout.toScreen(20, 20)
    local sw, sh = Layout.toScreen(S.WIN_W, S.WIN_H)
    love.graphics.setColor(S.PANEL_BG)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 10)
    love.graphics.setColor(0.5, 0.5, 0.5)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", sx, sy, sw, sh, 10)

    local lineX = Layout.toScreen(S.SIDEBAR_W + 20, 0)
    love.graphics.line(lineX, sy, lineX, sy + sh)

    love.graphics.setFont(App.fonts.normal)
    local mx, my = love.mouse.getPosition()
    local vx, vy = Layout.toVirtual(mx, my)
    for i, btn in ipairs(S.navButtons) do
        local bx, by = 30, 40 + (i - 1) * 60
        local bw, bh = S.SIDEBAR_W - 20, 40
        local sbx, sby = Layout.toScreen(bx, by)
        local sbw, sbh = Layout.toScreen(bw, bh)

        if pm.activeTab == btn.key then
            love.graphics.setColor(0.2, 0.6, 1, 0.8)
        elseif vx >= bx and vx <= bx + bw and vy >= by and vy <= by + bh then
            love.graphics.setColor(1, 1, 1, 0.2)
        else
            love.graphics.setColor(1, 1, 1, 0.05)
        end
        love.graphics.rectangle("fill", sbx, sby, sbw, sbh, 6)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(btn.text, sbx, sby + (sbh - App.fonts.normal:getHeight()) / 2, sbw, "center")
    end
end

-- 悬停道具的 tooltip（原 PauseMenu.draw 尾部的统一逻辑）
function S.drawTooltip(pm)
    if pm.activeTab ~= "equip" and pm.activeTab ~= "item" and pm.activeTab ~= "craft" then
        return
    end
    if not UIGrid.hoveredSlotIndex or UIGrid.actionMenu or UIGrid.dragItem then return end

    local items = S.getCurrentList(pm)
    local idx = math.floor(UIGrid.scrollOffset) + UIGrid.hoveredSlotIndex
    local item = items[idx]
    if not item then return end

    local def = ItemManager.get(item.id)
    if not def then return end

    local text = def.name .. "\n" .. (def.description or "")
    if pm.activeTab == "equip" and not item.equipSlot then
        local diff = S.getStatDiff(item)
        if diff.attack ~= 0 or diff.defense ~= 0 then
            text = text .. "\n----------\n"
            if diff.attack ~= 0 then text = text .. string.format("攻: %+d ", diff.attack) end
            if diff.defense ~= 0 then text = text .. string.format("防: %+d", diff.defense) end
        end
        text = text .. "\n[左键: 装备]"
    elseif pm.activeTab == "equip" and item.equipSlot then
        text = text .. "\n\n[左键: 卸下]"
    end
    UIGrid.setTooltip(text)
end

return S
