-- ui/pause/item.lua
-- 「物品背包」页：子标签、格子、拖拽、右键菜单、整理与丢弃。
local App = require("core.app")
local Layout = require("layout")
local Player = require("player")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local UIGrid = require("UIGrid")
local Config = require("config")
local GameUI = require("game_ui")
local S = require("ui.pause.shared")

local Item = { gridConfig = "menu_item_bag" }

function Item.init()
    UIGrid.config(Item.gridConfig, { cols = 9, rows = 6, slotSize = 56, margin = 8, startX = 170, startY = 90 })
end

------------------------------------------------------------------------
-- 丢弃重复装备（原挂在 Inventory 上的方法，只服务本页的一键整理）
------------------------------------------------------------------------
function Inventory:discardDuplicateEquipment()
    local inventory = Config.data.inventory
    local discardCount = 0
    local keptIds = {}

    for i = #inventory, 1, -1 do
        local item = inventory[i]
        local def = ItemManager.get(item.id)

        if def and (def.category == "equipment" or def.category == "weapon") then
            if item.equipSlot then
                keptIds[item.id] = true -- 已装备的强制保留
            elseif not keptIds[item.id] then
                keptIds[item.id] = true -- 保留第一件
            else
                table.remove(inventory, i)
                discardCount = discardCount + 1
            end
        end
    end

    if discardCount > 0 then Config.save() end
    return discardCount
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
function Item.draw(pm)
    UIGrid.useConfig(Item.gridConfig)
    local currentItems = S.getCurrentList(pm)

    -- 子标签
    local tabStartX, tabY = 160, 40
    local tabW, tabH = 80, 30
    for i, title in ipairs(S.itemTabs) do
        local tx = tabStartX + (i - 1) * (tabW + 10)
        local sx, sy = Layout.toScreen(tx, tabY)
        local sw, sh = Layout.toScreen(tabW, tabH)
        if pm.itemSubTab == i then
            love.graphics.setColor(0.2, 0.6, 1)
        else
            love.graphics.setColor(0.3, 0.3, 0.3)
        end
        love.graphics.rectangle("fill", sx, sy, sw, sh, 5)
        love.graphics.setColor(1, 1, 1)
        love.graphics.setFont(App.fonts.normal)
        love.graphics.printf(title, sx, sy + 5, sw, "center")
    end

    UIGrid.drawAll(S.createSlotRenderer(currentItems), currentItems, UIGrid.hoveredSlotIndex)
    UIGrid.drawScrollbar(#currentItems)

    -- 一键整理
    local btnW, btnH = 160, 40
    local btnX, btnY = Layout.toScreen(170, 520)
    love.graphics.setColor(0.3, 0.5, 0.3)
    love.graphics.rectangle("fill", btnX, btnY, btnW, btnH, 5)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf("一键整理", btnX, btnY + 10, btnW, "center")
    pm.sortBtnRect = { x = 170, y = 520, w = 160, h = 40 }

    -- 一键丢弃重复装备
    local discardW, discardH = 160, 40
    local discardX, discardY = Layout.toScreen(350, 520)
    love.graphics.setColor(0.7, 0.2, 0.2)
    love.graphics.rectangle("fill", discardX, discardY, discardW, discardH, 5)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf("丢弃重复装备", discardX, discardY + 10, discardW, "center")
    pm.discardBtnRect = { x = 350, y = 520, w = 160, h = 40 }
end

------------------------------------------------------------------------
-- 交互
------------------------------------------------------------------------
local function tipPosition()
    return Layout.virtualWidth / 2 - 50, 60
end

-- 右键菜单：使用 / 装备 / 丢弃（含 Shift 批量）
local function openActionMenu(vx, vy, idx, item, isShift)
    local def = ItemManager.get(item.id)
    local options = {}
    local amount = isShift and 10 or 1
    local suffix = isShift and " x10" or ""

    if App.flags.debug and def.stackable then
        local addCount = isShift and 100 or 1
        table.insert(options, { text = "Debug: 加" .. addCount, action = function()
            Inventory:addItem(item.id, addCount, def.category)
            UIGrid.hideActionMenu()
        end })
    end

    if def.usable then
        table.insert(options, { text = "使用" .. suffix, action = function()
            local successCount = 0
            local lastMsg = ""

            for _ = 1, amount do
                if item.count <= 0 then break end
                local ok, msg = ItemManager.use(item.id, Player)
                if ok then
                    Inventory:removeItem(item.id, 1, def.category)
                    successCount = successCount + 1
                    lastMsg = msg
                else
                    lastMsg = msg
                    break
                end
            end

            if successCount > 0 then
                -- 成功：飘在玩家头顶并回到游戏
                local msg = (amount > 1) and ("批量使用 x" .. successCount) or lastMsg
                if GameUI.addFloatText then
                    GameUI.addFloatText(msg, Player.data.x, Player.data.y - 40, { 0, 1, 0 })
                end
                App.switchTo("game")
            else
                if GameUI.addFloatText then
                    GameUI.addFloatText(lastMsg, vx, vy, { 1, 0, 0 })
                end
            end
            UIGrid.hideActionMenu()
        end })
    end

    if def.slot then
        local txt = item.equipSlot and "卸下" or "装备"
        table.insert(options, { text = txt, action = function()
            if item.equipSlot then Player.unequipItem(item) else Player.equipItem(item) end
            UIGrid.hideActionMenu()
        end })
    end

    if def.posable then
        table.insert(options, { text = "丢弃" .. suffix, action = function()
            local count = math.min(amount, item.count)
            Inventory:removeItem(item.id, count, def.category)
            if GameUI.addFloatText then
                GameUI.addFloatText("丢弃 x" .. count, vx, vy, { 1, 0.5, 0.5 })
            end
            UIGrid.hideActionMenu()
        end })
    end

    UIGrid.showActionMenu(idx, options)
end

function Item.click(pm, vx, vy, button, isShift)
    -- A. 子标签切换
    local tabStartX, tabY = 160, 40
    for i in ipairs(S.itemTabs) do
        local tx = tabStartX + (i - 1) * 90
        if vx >= tx and vx <= tx + 80 and vy >= tabY and vy <= tabY + 30 then
            App.audio.playButton()
            pm.itemSubTab = i
            UIGrid.scrollOffset = 0
            UIGrid.hideActionMenu()
            return true
        end
    end

    -- B. 一键整理
    if pm.sortBtnRect then
        local b = pm.sortBtnRect
        if vx >= b.x and vx <= b.x + b.w and vy >= b.y and vy <= b.y + b.h then
            App.audio.playButton()
            Inventory:sort()
            local tipX, tipY = tipPosition()
            if GameUI.addFloatText then GameUI.addFloatText("背包已整理", tipX, tipY, { 0, 1, 0 }) end
            return true
        end
    end

    -- C. 丢弃重复装备
    if pm.discardBtnRect then
        local b = pm.discardBtnRect
        if vx >= b.x and vx <= b.x + b.w and vy >= b.y and vy <= b.y + b.h then
            local count = Inventory:discardDuplicateEquipment()
            if GameUI.addFloatText then
                if count > 0 then
                    GameUI.addFloatText("已丢弃 " .. count .. " 件重复装备", vx, vy, { 1, 0.5, 0.5 })
                else
                    GameUI.addFloatText("没有重复装备", vx, vy, { 1, 1, 1 })
                end
            end
            return true
        end
    end

    -- D. 物品网格
    local cat = S.itemCategories[pm.itemSubTab]
    local currentItems = (cat == nil) and Config.data.inventory or Inventory.getItemsByCategory(cat)

    if UIGrid.checkScrollbarPress(vx, vy, #currentItems) then return true end
    if UIGrid.clickActionMenu(vx, vy) then return true end

    local idx = UIGrid.getIndexAtPosition(vx, vy)
    if not idx then return false end

    local realIdx = math.floor(UIGrid.scrollOffset) + idx
    local item = currentItems[realIdx]
    if not item then return false end

    -- Shift + 左键：快捷使用
    if isShift and button == 1 then
        local def = ItemManager.get(item.id)
        if def.usable then
            local ok, msg = ItemManager.use(item.id, Player)
            if ok then
                Inventory:removeItem(item.id, 1, def.category)
                if GameUI.addFloatText then GameUI.addFloatText(msg, vx, vy, { 0, 1, 0 }) end
            else
                if GameUI.addFloatText then GameUI.addFloatText(msg, vx, vy, { 1, 0, 0 }) end
            end
        end
        return true
    end

    if button == 1 then
        UIGrid.startDrag(idx, item, currentItems)
        pm.isDragging = true
    elseif button == 2 then
        openActionMenu(vx, vy, idx, item, isShift)
    end
    return true
end

return Item
