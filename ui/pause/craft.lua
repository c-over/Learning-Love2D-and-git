-- ui/pause/craft.lua
-- 「合成制作」页：左侧素材格 + 右侧配方列表。
local App = require("core.app")
local Layout = require("layout")
local ItemManager = require("ItemManager")
local UIGrid = require("UIGrid")
local Crafting = require("Crafting")
local GameUI = require("game_ui")
local S = require("ui.pause.shared")

local Craft = { gridConfig = "menu_craft_bag" }

function Craft.init()
    UIGrid.config(Craft.gridConfig, { cols = 4, rows = 6, slotSize = 56, margin = 8, startX = 160, startY = 100 })
end

function Craft.draw(pm)
    UIGrid.useConfig(Craft.gridConfig)
    local currentItems = S.getCurrentList(pm)
    UIGrid.drawAll(S.createSlotRenderer(currentItems), currentItems, UIGrid.hoveredSlotIndex)
    UIGrid.drawScrollbar(#currentItems)

    local L = S.getCraftListLayout()
    local sx, sy = Layout.toScreen(L.x, L.y)
    local sw, sh = Layout.toScreen(L.w, L.h)
    love.graphics.setColor(0, 0, 0, 0.3)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 8)
    love.graphics.setColor(1, 1, 1, 0.2)
    love.graphics.rectangle("line", sx, sy, sw, sh, 8)
    love.graphics.setColor(1, 0.8, 0.2)
    local sTitleX, sTitleY = Layout.toScreen(L.x + 10, L.y + 10)
    love.graphics.setFont(App.fonts.medium)
    love.graphics.print("制作列表", sTitleX, sTitleY)

    local _, sHeaderH = Layout.toScreen(0, L.headerH)
    love.graphics.setScissor(sx, sy + sHeaderH, sw, sh - sHeaderH - 10)

    local startY = L.y + L.headerH + 5 - pm.craftScroll
    local displayList = {}
    for _, r in ipairs(Crafting.recipes) do
        if Crafting.isRecipeVisible(r) then table.insert(displayList, r) end
    end
    pm.visibleRecipes = displayList

    for i, recipe in ipairs(displayList) do
        local vItemY = startY + (i - 1) * (L.itemH + L.gap)
        if vItemY + L.itemH > L.y and vItemY < L.y + L.h then
            local sItemX, sItemY = Layout.toScreen(L.x + 10, vItemY)
            local sItemW, sItemH = Layout.toScreen(L.w - 20, L.itemH)

            local canCraft = Crafting.canCraft(recipe)
            local res = ItemManager.get(recipe.resultId)

            local mx, my = love.mouse.getPosition()
            if mx >= sItemX and mx <= sItemX + sItemW and my >= sItemY and my <= sItemY + sItemH then
                love.graphics.setColor(1, 1, 1, 0.1)
                love.graphics.rectangle("fill", sItemX, sItemY, sItemW, sItemH, 5)
            end

            if canCraft then love.graphics.setColor(0.3, 0.8, 0.3) else love.graphics.setColor(0.3, 0.3, 0.3) end
            love.graphics.rectangle("line", sItemX, sItemY, sItemW, sItemH, 5)

            love.graphics.setColor(1, 1, 1)
            local img, quad = ItemManager.getIcon(recipe.resultId)
            if img then
                local s = select(2, Layout.toScreen(0, 48)) / (quad and select(3, quad:getViewport()) or img:getWidth())
                if quad then love.graphics.draw(img, quad, sItemX + 5, sItemY + 5, 0, s, s)
                else love.graphics.draw(img, sItemX + 5, sItemY + 5, 0, s, s) end
            end

            love.graphics.setFont(App.fonts.normal)
            love.graphics.setColor(canCraft and { 1, 1, 1 } or { 0.6, 0.6, 0.6 })
            love.graphics.print(res.name, sItemX + 70, sItemY + 5)

            love.graphics.setFont(App.fonts.small)
            love.graphics.setColor(0.7, 0.7, 0.7)
            local reqText = ""
            for _, mat in ipairs(recipe.materials) do
                reqText = reqText .. ItemManager.get(mat.id).name .. "x" .. mat.count .. " "
            end
            love.graphics.print(reqText, sItemX + 70, sItemY + 35)

            if canCraft then
                love.graphics.setFont(App.fonts.normal)
                love.graphics.setColor(0, 1, 0)
                love.graphics.print("制作", sItemX + sItemW - 50, sItemY + 25)
            end
        end
    end
    love.graphics.setScissor()
end

-- Shift 点击可连做 5 次
function Craft.click(pm, vx, vy, button, isShift)
    local L = S.getCraftListLayout()
    if not (vx > L.x and vx < L.x + L.w and vy > L.y + L.headerH and vy < L.y + L.h) then
        return false
    end

    local relativeY = vy - L.y - L.headerH + pm.craftScroll
    local index = math.floor(relativeY / (L.itemH + L.gap)) + 1
    local displayList = pm.visibleRecipes or {}
    if index <= 0 or index > #displayList then return false end

    App.audio.playButton()
    local recipe = displayList[index]
    local loop = isShift and 5 or 1
    local success, failReason = 0, ""

    for _ = 1, loop do
        local res, msg = Crafting.craft(recipe)
        if res then
            success = success + 1
        else
            failReason = msg
            break
        end
    end

    local tipX, tipY = Layout.virtualWidth / 2 - 50, 60
    if GameUI.addFloatText then
        if success > 0 then
            GameUI.addFloatText("制作成功 x" .. success, tipX, tipY, { 0, 1, 0 })
        else
            GameUI.addFloatText(failReason, tipX, tipY, { 1, 0, 0 })
        end
    end
    return true
end

return Craft
