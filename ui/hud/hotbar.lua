-- ui/hud/hotbar.lua
-- 底部快捷栏（10 格）+ 主手/副手两个装备位。
-- 普通模式显示可用物品，创造模式显示地图素材（画笔）。
local App = require("core.app")
local Coords = require("ui.coords")
local Map = require("map")
local Player = require("player")
local Config = require("config")
local ItemManager = require("ItemManager")
local Inventory = require("inventory")
local Floats = require("ui.floats")

local Hotbar = {}

Hotbar.SLOTS = 10
Hotbar.SLOT_SIZE = 50
Hotbar.SLOT_MARGIN = 5

local CreativeManager = require("CreativeManager")

local function geometry()
    local totalW = Hotbar.SLOTS * (Hotbar.SLOT_SIZE + Hotbar.SLOT_MARGIN)
    local startX = (Coords.virtualWidth - totalW) / 2
    local startY = Coords.virtualHeight - Hotbar.SLOT_SIZE - 10
    return startX, startY
end

local function slotX(i, startX)
    return startX + (i - 1) * (Hotbar.SLOT_SIZE + Hotbar.SLOT_MARGIN)
end

local function items()
    local list = {}
    for _, item in ipairs(Config.data.inventory) do
        local def = ItemManager.get(item.id)
        if def and (def.slot or def.usable) and def.category ~= "material" and def.category ~= "key_item" then
            table.insert(list, item)
        end
        if #list >= Hotbar.SLOTS then break end
    end
    return list
end

------------------------------------------------------------------------
-- 使用
------------------------------------------------------------------------
function Hotbar.useSlot(index)
    if App.flags.creative then
        local tile = CreativeManager.hotbar[index]
        if tile then
            CreativeManager.selectedTile = tile
            Floats.add("画笔: " .. tile, Player.data.x, Player.data.y - 50, { 0, 1, 0 })
        end
        return
    end

    local item = items()[index]
    if not item then return end

    if item.equipSlot then
        Player.unequipItem(item)
        return
    end

    local def = ItemManager.get(item.id)
    if not def then return end

    if def.slot then
        Player.equipItem(item)
    elseif def.usable then
        local ok, msg = ItemManager.use(item.id, Player)
        if ok then
            Inventory:removeItem(item.id, 1)
            Floats.add(msg, Player.data.x, Player.data.y - 20, { 0, 1, 0 })
        else
            Floats.add(msg, Player.data.x, Player.data.y - 20, { 1, 0, 0 })
        end
    end
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
local function drawCreativeSlot(i, sx, sy, ss)
    local tileKey = CreativeManager.hotbar[i]
    if not tileKey then return end

    local quad = Map.quads[tileKey]
    if not quad and type(Map.quads[tileKey]) == "table" then
        quad = Map.quads[tileKey][15]
    end
    if not quad then return end

    local tex = Map.mainBatch:getTexture()
    local _, _, qw = quad:getViewport()
    local s = (ss * 0.8) / qw
    love.graphics.draw(tex, quad, sx + ss * 0.1, sy + ss * 0.1, 0, s, s)
end

local function drawItemSlot(item, sx, sy, ss)
    local img, quad = ItemManager.getIcon(item.id)
    if img then
        love.graphics.setColor(1, 1, 1)
        local scale = (ss * 0.8) / (quad and select(3, quad:getViewport()) or img:getWidth())
        if quad then love.graphics.draw(img, quad, sx + ss * 0.1, sy + ss * 0.1, 0, scale, scale)
        else love.graphics.draw(img, sx + ss * 0.1, sy + ss * 0.1, 0, scale, scale) end
    end
    if item.count and item.count > 1 then
        love.graphics.setFont(App.fonts.small)
        love.graphics.print(item.count, sx + ss - 15, sy + ss - 15)
    end
    if item.equipSlot then
        love.graphics.setColor(0, 1, 0)
        love.graphics.print("E", sx + 2, sy + 2)
    end
end

local function drawHand(slotKey, label, offsetX, startX, startY)
    local hx = startX - 120 + offsetX
    local shx, shy = Coords.toScreen(hx, startY)
    local shs = select(2, Coords.toScreen(0, Hotbar.SLOT_SIZE))

    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", shx, shy, shs, shs, 4)
    love.graphics.setColor(1, 0.8, 0.2, 0.5)
    love.graphics.rectangle("line", shx, shy, shs, shs, 4)

    local def = Player.data.equipment[slotKey]
    if def then
        local img, quad = ItemManager.getIcon(def.id)
        if img then
            love.graphics.setColor(1, 1, 1)
            local scale = (shs * 0.8) / (quad and select(3, quad:getViewport()) or img:getWidth())
            if quad then love.graphics.draw(img, quad, shx + 5, shy + 5, 0, scale, scale)
            else love.graphics.draw(img, quad, shx + 5, shy + 5, 0, scale, scale) end
        end
    end

    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.print(label, shx, shy - 15)
end

-- 返回鼠标是否停在快捷栏上（game.lua 用它避免"点 UI 却触发挖矿"）
function Hotbar.draw()
    local startX, startY = geometry()
    local vx, vy = Coords.mouse()
    local hovering = false
    local hotbarItems = items()

    for i = 1, Hotbar.SLOTS do
        local x = slotX(i, startX)
        local sx, sy = Coords.toScreen(x, startY)
        local ss = select(1, Coords.toScreen(Hotbar.SLOT_SIZE, 0))
        local hovered = vx >= x and vx <= x + Hotbar.SLOT_SIZE and vy >= startY and vy <= startY + Hotbar.SLOT_SIZE
        if hovered then hovering = true end

        love.graphics.setColor(0, 0, 0, 0.5)
        love.graphics.rectangle("fill", sx, sy, ss, ss, 4)
        love.graphics.setColor(1, 1, 1, hovered and 0.8 or 0.3)
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", sx, sy, ss, ss, 4)

        if App.flags.creative then
            drawCreativeSlot(i, sx, sy, ss)
        else
            local item = hotbarItems[i]
            if item then drawItemSlot(item, sx, sy, ss) end

            local keyNum = (i == 10) and 0 or i
            love.graphics.setColor(1, 1, 1, 0.5)
            love.graphics.setFont(App.fonts.small)
            love.graphics.print(keyNum, sx + 2, sy - 12)
        end
    end

    drawHand("main_hand", "主手", 0, startX, startY)
    drawHand("off_hand", "副手", 60, startX, startY)

    love.graphics.setColor(1, 1, 1)
    return hovering
end

------------------------------------------------------------------------
-- 输入
------------------------------------------------------------------------
function Hotbar.mousepressed(vx, vy)
    local startX, startY = geometry()
    for i = 1, Hotbar.SLOTS do
        local bx = slotX(i, startX)
        if vx >= bx and vx <= bx + Hotbar.SLOT_SIZE and vy >= startY and vy <= startY + Hotbar.SLOT_SIZE then
            Hotbar.useSlot(i)
            return true
        end
    end
    return false
end

-- 数字键 1-9、0(=第 10 格)
function Hotbar.keypressed(key)
    local n = tonumber(key)
    if not n then return false end

    if n >= 1 and n <= 9 then
        Hotbar.useSlot(n)
        return true
    elseif n == 0 then
        Hotbar.useSlot(10)
        return true
    end
    return false
end

return Hotbar
