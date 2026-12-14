-- ui/shop/trade.lua
-- 商店的「买入 / 卖出」页：网格、价格角标、一键出售、tooltip。
local App = require("core.app")
local Coords = require("ui.coords")
local Widgets = require("ui.widgets")
local Grid = require("ui.grid")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local Player = require("player")

local S = require("ui.shop.shared")

local Trade = {}

function Trade.init()
    Grid.config("shop_buy", S.GRID)
    Grid.config("shop_sell", S.GRID)
end

function Trade.configName(shop)
    return (shop.activeTab == S.BUY) and "shop_buy" or "shop_sell"
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
local function slotRenderer(shop, items)
    local isBuy = (shop.activeTab == S.BUY)

    return function(index, x, y, w, h, state)
        local item = items[index]
        if not item then return end
        local def = ItemManager.get(item.id)
        if not def then return end

        local opts = {
            background = S.COLORS.slotBg,
            round = 4,
            hovered = state.hovered,
            hoverFill = state.hovered and { 1, 1, 1, 0.1 } or nil,
            hoverLine = state.hovered and S.COLORS.tabActive or nil,
            iconId = item.id,
            iconScale = 0.7,
            iconOffsetY = -5,
        }

        if isBuy then
            local price = item.price or 9999
            opts.footerText = "$" .. price
            opts.footerColor = (Player.data.gold >= price) and S.COLORS.priceOk or S.COLORS.priceNo

            if item.stock then
                opts.cornerText = "剩余:" .. item.stock
                opts.cornerColor = (item.stock <= 3) and { 1, 0.3, 0.3 } or { 1, 1, 1 }
            else
                opts.cornerText = "∞"
                opts.cornerColor = { 0.5, 0.5, 1 }
            end
        else
            local sellPrice = S.getSellPrice(shop, item.id)
            if sellPrice > 0 then
                opts.footerText = "+" .. sellPrice
                opts.footerColor = S.COLORS.gold
            else
                opts.footerText = "--"
                opts.footerColor = { 0.5, 0.5, 0.5 }
            end
            opts.count = item.count
            opts.countPos = "tr"
            opts.countColor = { 1, 1, 1 }
        end

        Widgets.drawSlot(x, y, w, h, opts)
    end
end

function Trade.draw(shop)
    local items = S.currentItems(shop)
    Grid.useConfig(Trade.configName(shop))
    Grid.drawAll(slotRenderer(shop, items), items, Grid.hoveredSlotIndex)
    Grid.drawScrollbar(#items)

    if shop.activeTab == S.SELL then
        -- 一键出售重复装备
        local b = S.SELL_ALL
        local vx, vy = Coords.mouse()
        local hovered = vx >= b.x and vx <= b.x + b.w and vy >= b.y and vy <= b.y + b.h

        local bx, by = Coords.toScreen(b.x, b.y)
        local bw, bh = Coords.toScreen(b.w, b.h)

        love.graphics.setColor(hovered and { 0.8, 0.3, 0.3 } or { 0.6, 0.2, 0.2 })
        love.graphics.rectangle("fill", bx, by, bw, bh, 5)
        love.graphics.setColor(1, 1, 1)
        love.graphics.setFont(App.fonts.normal)
        love.graphics.printf("一键出售重复装备", bx, by + Coords.px(10), bw, "center")
    end

    -- tooltip：悬停格子的物品说明 + 当前页签的价格
    shop.tooltip = nil
    if Grid.hoveredSlotIndex then
        local item = items[math.floor(Grid.scrollOffset) + Grid.hoveredSlotIndex]
        if item then
            local def = ItemManager.get(item.id)
            if def then
                local text = def.name .. "\n" .. (def.description or "没有描述。")
                if shop.activeTab == S.BUY then
                    text = text .. "\n\n买入价: " .. (item.price or 0)
                else
                    local sellPrice = S.getSellPrice(shop, item.id)
                    if sellPrice > 0 then
                        text = text .. "\n\n卖出价: " .. sellPrice
                    else
                        text = text .. "\n\n(该商人不收购此物品)"
                    end
                end
                shop.tooltip = text
            end
        end
    end
end

------------------------------------------------------------------------
-- 交互
------------------------------------------------------------------------
-- 返回 true 表示本次点击已被吸收
function Trade.click(shop, vx, vy, button, isShift)
    if button ~= 1 then return false end

    -- 1. 一键出售
    if shop.activeTab == S.SELL then
        local b = S.SELL_ALL
        if vx >= b.x and vx <= b.x + b.w and vy >= b.y and vy <= b.y + b.h then
            local gold, count = Inventory:sellDuplicateEquipment()
            if count and count > 0 then
                shop.tip = { text = "一键出售: +" .. gold, color = { 1, 1, 0 } }
            end
            return true
        end
    end

    -- 2. 网格格子
    local items = S.currentItems(shop)
    if Grid.checkScrollbarPress(vx, vy, #items) then return true end

    local visualIndex = Grid.getIndexAtPosition(vx, vy)
    if not visualIndex then return false end

    local item = items[math.floor(Grid.scrollOffset) + visualIndex]
    if not item then return true end

    local def = ItemManager.get(item.id)
    local amount = isShift and 10 or 1

    if shop.activeTab == S.BUY then
        local buyPrice = item.price or 9999
        local bought = 0
        for _ = 1, amount do
            if Player.data.gold < buyPrice then break end
            if item.stock and item.stock <= 0 then break end

            Player.data.gold = Player.data.gold - buyPrice
            if def then Inventory:addItem(item.id, 1, def.category) end
            if item.stock then item.stock = item.stock - 1 end
            bought = bought + 1
        end
        if bought > 0 then
            shop.tip = { text = "购买成功 -" .. (buyPrice * bought), color = { 1, 0.8, 0 } }
        end
    else
        local unitPrice = S.getSellPrice(shop, item.id)
        local canSell = math.min(amount, item.count or 0)
        if canSell > 0 and unitPrice > 0 then
            local earned = unitPrice * canSell
            Player.data.gold = Player.data.gold + earned
            if def then Inventory:removeItem(item.id, canSell, def.category) end
            shop.tip = { text = "卖出 +" .. earned, color = { 1, 1, 0 } }
        end
    end

    return true
end

function Trade.move(shop, vx, vy)
    if Grid.scrollbar.isDragging then
        Grid.updateScrollbarDrag(vx, vy, #S.currentItems(shop))
    else
        Grid.hoveredSlotIndex = Grid.getIndexAtPosition(vx, vy)
    end
end

function Trade.wheel(shop, y)
    local count = #S.currentItems(shop)
    if count > 0 then Grid.scroll(-y, count) end
end

return Trade
