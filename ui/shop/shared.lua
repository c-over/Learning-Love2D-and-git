-- ui/shop/shared.lua
-- 商店三个页签共用的几何/配色/价格逻辑。
local Coords = require("ui.coords")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local Player = require("player")

local S = {}

S.WIN = { x = 80, y = 80, w = Coords.virtualWidth - 160, h = Coords.virtualHeight - 140 }

S.TABS = { "对话", "买入", "卖出" }
S.TAB = {
    w = 100, h = 35, gap = 5,
    startX = S.WIN.x + 20,
    y = S.WIN.y + 15,
}
S.BUY, S.SELL = 2, 3

S.GRID = { cols = 5, rows = 4, slotSize = 64, margin = 12, startX = 100, startY = 170 }

-- 一键出售按钮：画和点都从这里取，避免"画在上边、点在下边"
S.SELL_ALL = { x = S.WIN.x + 20, y = S.WIN.y + S.WIN.h - 60, w = 160, h = 40 }

S.GOLD_ICON_ID = 5

S.COLORS = {
    bg = { 0.1, 0.1, 0.15, 0.95 },
    panel = { 0.18, 0.18, 0.22, 1 },
    border = { 0.6, 0.5, 0.3, 1 },
    tabActive = { 0.2, 0.6, 1, 1 },
    tabInactive = { 0.3, 0.3, 0.35, 1 },
    text = { 1, 1, 1, 1 },
    gold = { 1, 0.9, 0.2, 1 },
    priceOk = { 0.5, 1, 0.5, 1 },
    priceNo = { 1, 0.3, 0.3, 1 },
    slotBg = { 0, 0, 0, 0.3 },
}

function S.tabRect(i)
    return S.TAB.startX + (i - 1) * (S.TAB.w + S.TAB.gap), S.TAB.y, S.TAB.w, S.TAB.h
end

-- 卖出单价：商人收购价的一半；商人不要就按物品原价一半
function S.getSellPrice(shop, itemId)
    if shop.priceTable[itemId] then
        return math.floor(shop.priceTable[itemId] * 0.5)
    end
    local def = ItemManager.get(itemId)
    if def and def.price then
        return math.floor(def.price * 0.5)
    end
    return 0
end

-- 背包里可卖的：不是关键物品、不是金币本身、单价 > 0
function S.getSellableItems(shop)
    local list = {}
    for _, category in ipairs(Inventory.categories) do
        for _, item in ipairs(Inventory.getItemsByCategory(category)) do
            local def = ItemManager.get(item.id)
            if def and def.category ~= "key_item" and item.id ~= S.GOLD_ICON_ID then
                if S.getSellPrice(shop, item.id) > 0 then
                    table.insert(list, item)
                end
            end
        end
    end
    return list
end

-- 当前页签的物品列表（对话页没有列表）
function S.currentItems(shop)
    if shop.activeTab == S.BUY then
        return shop.merchant and shop.merchant.items or {}
    elseif shop.activeTab == S.SELL then
        return S.getSellableItems(shop)
    end
    return {}
end

function S.drawGold(vx, vy)
    local iconImage, iconQuad = ItemManager.getIcon(S.GOLD_ICON_ID)
    local size = 24
    local sx, sy = Coords.toScreen(vx, vy)

    if iconImage then
        love.graphics.setColor(1, 1, 1)
        local iw, ih
        if iconQuad then _, _, iw, ih = iconQuad:getViewport() else iw, ih = iconImage:getWidth(), iconImage:getHeight() end
        local scale = size / math.max(iw, ih)
        if iconQuad then love.graphics.draw(iconImage, iconQuad, sx, sy, 0, scale, scale)
        else love.graphics.draw(iconImage, sx, sy, 0, scale, scale) end
        sx = sx + Coords.px(size + 5)
    else
        love.graphics.setColor(S.COLORS.gold)
        love.graphics.circle("fill", sx + Coords.px(10), sy + Coords.px(12), Coords.px(8))
        sx = sx + Coords.px(25)
    end

    love.graphics.setColor(1, 1, 1)
    love.graphics.print(tostring(Player.data.gold), sx, sy + Coords.px(4))
end

return S
