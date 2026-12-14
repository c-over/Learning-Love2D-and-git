-- shop_ui.lua
-- 商店容器：窗口外框、页签、金币、离开按钮、输入分发。
-- 页面内容在 ui/shop/dialogue.lua（对话）与 ui/shop/trade.lua（买入/卖出）。
local App = require("core.app")
local Coords = require("ui.coords")
local Widgets = require("ui.widgets")
local Grid = require("ui.grid")
local Config = require("config")

local S = require("ui.shop.shared")
local Dialogue = require("ui.shop.dialogue")
local Trade = require("ui.shop.trade")

local ShopUI = {}

-- === 状态 ===
ShopUI.merchant = nil
ShopUI.previousScene = nil
ShopUI.priceTable = {}       -- [itemId] = 商人定价
ShopUI.activeTab = 1
ShopUI.hoveredTabIndex = nil
ShopUI.hoveredButtonIndex = nil
ShopUI.tooltip = nil
ShopUI.tip = nil              -- 一次性提示（买入/卖出/一键出售）
ShopUI.floats = {}            -- { text, color, life }

ShopUI.buttons = {
    {
        x = 650, y = 520, w = 120, h = 40,
        text = "离开商店",
        onClick = function()
            Config.save()
            App.switchTo(ShopUI.previousScene or "game")
        end,
    },
}

Trade.init()

local function setTab(i)
    ShopUI.activeTab = i
    Grid.scrollOffset = 0
    Grid.hoveredSlotIndex = nil
    ShopUI.tooltip = nil
end

local function currentPanel()
    if ShopUI.activeTab == 1 then return Dialogue end
    return Trade
end

------------------------------------------------------------------------
-- 生命周期
------------------------------------------------------------------------
function ShopUI.open(merchant)
    ShopUI.merchant = merchant
    ShopUI.previousScene = App.scene
    ShopUI.tooltip = nil
    ShopUI.tip = nil
    ShopUI.floats = {}

    ShopUI.priceTable = {}
    if merchant and merchant.items then
        for _, item in ipairs(merchant.items) do
            if item.id and item.price then
                ShopUI.priceTable[item.id] = item.price
            end
        end
    end

    setTab(1)
    App.switchTo("shop")
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
function ShopUI.draw()
    local win = S.WIN
    local sx, sy = Coords.toScreen(win.x, win.y)
    local sw, sh = Coords.toScreen(win.w, win.h)

    love.graphics.setColor(S.COLORS.panel)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 10, 10)
    love.graphics.setLineWidth(2)
    love.graphics.setColor(S.COLORS.border)
    love.graphics.rectangle("line", sx, sy, sw, sh, 10, 10)
    love.graphics.setLineWidth(1)

    -- 页签
    local vmx, vmy = Coords.mouse()
    for i, tab in ipairs(S.TABS) do
        local tx, ty, tw, th = S.tabRect(i)
        local stx, sty = Coords.toScreen(tx, ty)
        local stw, sth = Coords.toScreen(tw, th)

        if ShopUI.activeTab == i then
            love.graphics.setColor(S.COLORS.tabActive)
        elseif ShopUI.hoveredTabIndex == i then
            local c = S.COLORS.tabActive
            love.graphics.setColor(c[1], c[2], c[3], 0.7)
        else
            love.graphics.setColor(S.COLORS.tabInactive)
        end
        love.graphics.rectangle("fill", stx, sty, stw, sth, 5, 5)

        love.graphics.setColor(S.COLORS.text)
        love.graphics.printf(tab, stx, sty + (sth - 14) / 2, stw, "center")
    end

    S.drawGold(win.x + win.w - 120, win.y + 20)

    currentPanel().draw(ShopUI)

    -- tooltip 与一次性飘字
    if ShopUI.tooltip then Grid.drawTooltip(ShopUI.tooltip) end

    if ShopUI.tip then
        table.insert(ShopUI.floats, { text = ShopUI.tip.text, color = ShopUI.tip.color, x = vmx, y = vmy, life = 1.2 })
        ShopUI.tip = nil
    end

    love.graphics.setFont(App.fonts.normal)
    for i = #ShopUI.floats, 1, -1 do
        local f = ShopUI.floats[i]
        f.life = f.life - love.timer.getDelta()
        if f.life <= 0 then
            table.remove(ShopUI.floats, i)
        else
            f.y = f.y - love.timer.getDelta() * 30
            local fx, fy = Coords.toScreen(f.x, f.y)
            love.graphics.setColor(f.color[1], f.color[2], f.color[3], f.life / 1.2)
            love.graphics.print(f.text, fx, fy)
        end
    end

    -- 底部按钮
    for i, btn in ipairs(ShopUI.buttons) do
        local bx, by = Coords.toScreen(btn.x, btn.y)
        local bw, bh = Coords.toScreen(btn.w, btn.h)

        love.graphics.setColor(ShopUI.hoveredButtonIndex == i and S.COLORS.tabActive or S.COLORS.tabInactive)
        love.graphics.rectangle("fill", bx, by, bw, bh, 5, 5)
        love.graphics.setColor(S.COLORS.border)
        love.graphics.rectangle("line", bx, by, bw, bh, 5, 5)

        love.graphics.setColor(S.COLORS.text)
        love.graphics.printf(btn.text, bx, by + (bh - 14) / 2, bw, "center")
    end

    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 交互
------------------------------------------------------------------------
function ShopUI.keypressed(key)
    if key == "escape" then
        App.switchTo(ShopUI.previousScene or "game")
    elseif key == "1" or key == "2" or key == "3" then
        setTab(tonumber(key))
    end
end

function ShopUI.mousepressed(x, y, button)
    local vx, vy = Coords.toVirtual(x, y)
    local isShift = love.keyboard.isDown("lshift", "rshift")

    -- 1. 页签
    for i = 1, #S.TABS do
        local tx, ty, tw, th = S.tabRect(i)
        if vx >= tx and vx <= tx + tw and vy >= ty and vy <= ty + th then
            setTab(i)
            return
        end
    end

    -- 2. 当前页
    if currentPanel().click(ShopUI, vx, vy, button, isShift) then return end

    -- 3. 离开商店
    if Widgets.mousepressed(x, y, button, ShopUI.buttons) then return end
end

function ShopUI.mousemoved(x, y)
    local vx, vy = Coords.toVirtual(x, y)

    ShopUI.hoveredTabIndex = nil
    for i = 1, #S.TABS do
        local tx, ty, tw, th = S.tabRect(i)
        if vx >= tx and vx <= tx + tw and vy >= ty and vy <= ty + th then
            ShopUI.hoveredTabIndex = i
            break
        end
    end

    if ShopUI.activeTab ~= 1 and Trade.move then
        Trade.move(ShopUI, vx, vy)
    else
        Grid.hoveredSlotIndex = nil
    end

    ShopUI.hoveredButtonIndex = Widgets.mousemoved(x, y, ShopUI.buttons)
end

function ShopUI.wheelmoved(x, y)
    if ShopUI.activeTab ~= 1 then Trade.wheel(ShopUI, y) end
end

return ShopUI
