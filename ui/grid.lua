-- ui/grid.lua
-- 网格控件（原 UIGrid）：格子布局、滚动、滚动条、右键菜单、拖拽、tooltip。
-- 唯一坐标来源是 ui/coords，不再自己解算屏幕/虚拟换算。
local Coords = require("ui.coords")
local Widgets = require("ui.widgets")

local Grid = {}

-- === 基础状态 ===
Grid.configs = {}
Grid.activeConfig = nil

Grid.itemsPerPage = 0
Grid.scrollOffset = 0   -- 跳过的前导物品数（始终是整行的倍数）

Grid.hoveredSlotIndex = nil
Grid.selectedIndex = nil

Grid.scrollbar = { isDragging = false, dragStartY = 0, startOffset = 0 }
Grid.dragItem = nil
Grid.actionMenu = nil
Grid.pendingTooltip = nil

------------------------------------------------------------------------
-- 1. 配置
------------------------------------------------------------------------
function Grid.config(name, opts)
    local cfg = {
        cols = opts.cols or 5,
        rows = opts.rows or 4,
        slotSize = opts.slotSize or 64,
        margin = opts.margin or 10,
        startX = opts.startX or 100,
        startY = opts.startY or 100,
    }
    Grid.configs[name or "default"] = cfg
    if not Grid.activeConfig then
        Grid.activeConfig = cfg
        Grid.itemsPerPage = cfg.cols * cfg.rows
    end
    return cfg
end

function Grid.useConfig(name)
    local cfg = Grid.configs[name]
    if not cfg then cfg = Grid.config(name, { cols = 5, rows = 5 }) end
    if Grid.activeConfig ~= cfg then
        Grid.activeConfig = cfg
        Grid.itemsPerPage = cfg.cols * cfg.rows
        Grid.scrollOffset = 0
        Grid.scrollbar.isDragging = false
        Grid.hoveredSlotIndex = nil
        Grid.hideActionMenu()
    end
end

local function cfg()
    return Grid.activeConfig
end

------------------------------------------------------------------------
-- 2. 几何
------------------------------------------------------------------------
function Grid.getSlotRect(visualIndex)
    local c = cfg()
    local col = (visualIndex - 1) % c.cols
    local row = math.floor((visualIndex - 1) / c.cols)
    local x = c.startX + col * (c.slotSize + c.margin)
    local y = c.startY + row * (c.slotSize + c.margin)
    return x, y, c.slotSize, c.slotSize
end

function Grid.getIndexAtPosition(vx, vy)
    local c = cfg()
    local totalW = c.cols * (c.slotSize + c.margin) - c.margin
    local totalH = c.rows * (c.slotSize + c.margin) - c.margin
    if vx < c.startX or vx > c.startX + totalW or vy < c.startY or vy > c.startY + totalH then
        return nil
    end

    local col = math.floor((vx - c.startX) / (c.slotSize + c.margin))
    local row = math.floor((vy - c.startY) / (c.slotSize + c.margin))
    local relX = (vx - c.startX) % (c.slotSize + c.margin)
    local relY = (vy - c.startY) % (c.slotSize + c.margin)
    if relX > c.slotSize or relY > c.slotSize then return nil end
    if col < 0 or col >= c.cols or row < 0 or row >= c.rows then return nil end
    return row * c.cols + col + 1
end

------------------------------------------------------------------------
-- 3. 滚动
------------------------------------------------------------------------
function Grid.getMaxOffset(itemCount)
    local c = cfg()
    local totalRows = math.ceil(itemCount / c.cols)
    if totalRows <= c.rows then return 0 end
    return (totalRows - c.rows) * c.cols
end

function Grid.scroll(delta, itemCount)
    local maxOffset = Grid.getMaxOffset(itemCount)
    if maxOffset <= 0 then
        Grid.scrollOffset = 0
        return
    end

    local step = cfg().cols
    local newOffset = Grid.scrollOffset + delta * step
    -- 对齐到整行后夹紧，避免出现半行留白
    newOffset = math.floor(newOffset / step) * step
    Grid.scrollOffset = math.max(0, math.min(newOffset, maxOffset))
end

------------------------------------------------------------------------
-- 4. 滚动条
------------------------------------------------------------------------
local function getScrollbarLayout(itemCount)
    local c = cfg()
    local gridW = c.cols * (c.slotSize + c.margin) - c.margin
    local gridH = c.rows * (c.slotSize + c.margin) - c.margin
    local trackX = c.startX + gridW + 15
    local trackY = c.startY
    local trackW = 12
    local trackH = gridH

    local maxOffset = Grid.getMaxOffset(itemCount)
    local handleY, handleH = trackY, trackH
    if maxOffset > 0 then
        local totalRows = math.ceil(itemCount / c.cols)
        local handleH2 = math.max(30, trackH * (c.rows / totalRows))
        local availableH = trackH - handleH2
        handleY = trackY + (Grid.scrollOffset / maxOffset) * availableH
        handleH = handleH2
    end
    return trackX, trackY, trackW, trackH, handleY, handleH
end

function Grid.checkScrollbarPress(vx, vy, itemCount)
    if Grid.getMaxOffset(itemCount) <= 0 then return false end
    local tx, ty, tw, th = getScrollbarLayout(itemCount)
    if vx >= tx - 10 and vx <= tx + tw + 10 and vy >= ty and vy <= ty + th then
        Grid.scrollbar.isDragging = true
        Grid.scrollbar.dragStartY = vy
        Grid.scrollbar.startOffset = Grid.scrollOffset
        return true
    end
    return false
end

function Grid.updateScrollbarDrag(vx, vy, itemCount)
    if not Grid.scrollbar.isDragging then return end
    local _, _, _, trackH, _, handleH = getScrollbarLayout(itemCount)
    local availableH = trackH - handleH
    local maxOffset = Grid.getMaxOffset(itemCount)
    if availableH <= 0 or maxOffset <= 0 then return end

    local dy = vy - Grid.scrollbar.dragStartY
    local newOffset = Grid.scrollbar.startOffset + (dy / availableH) * maxOffset
    local step = cfg().cols
    newOffset = math.floor((newOffset + step / 2) / step) * step
    Grid.scrollOffset = math.max(0, math.min(newOffset, maxOffset))
end

function Grid.releaseScrollbar()
    Grid.scrollbar.isDragging = false
end

------------------------------------------------------------------------
-- 5. 绘制
------------------------------------------------------------------------
function Grid.drawAll(drawFunc, items, hoveredSlotIndex)
    local baseIndex = math.floor(Grid.scrollOffset) + 1
    Grid.pendingTooltip = nil

    local mx, my = Coords.mouse()

    for i = 1, Grid.itemsPerPage do
        local vx, vy, vw, vh = Grid.getSlotRect(i)
        Widgets.drawDebugBox(vx, vy, vw, vh)

        local sx, sy = Coords.toScreen(vx, vy)
        local sw, sh = Coords.toScreen(vw, vh)

        love.graphics.setColor(0.1, 0.1, 0.1, 0.8)
        love.graphics.rectangle("fill", sx, sy, sw, sh)
        love.graphics.setColor(0.5, 0.5, 0.5, 0.3)
        love.graphics.rectangle("line", sx, sy, sw, sh)

        local actualIndex = baseIndex + i - 1
        local state = {
            selected = (Grid.selectedIndex == i),
            hovered = (hoveredSlotIndex == i),
            dragTarget = (Grid.dragItem and Grid.getIndexAtPosition(mx, my) == i),
        }

        local item = items[actualIndex]
        local isBeingDragged = (Grid.dragItem and Grid.dragItem.item == item)
        if not isBeingDragged then
            drawFunc(actualIndex, sx, sy, sw, sh, state)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

function Grid.drawScrollbar(itemCount)
    if Grid.getMaxOffset(itemCount) <= 0 then return end
    local tx, ty, tw, th, hy, hh = getScrollbarLayout(itemCount)

    local sx, sy = Coords.toScreen(tx, ty)
    local sw, sh = Coords.toScreen(tw, th)
    love.graphics.setColor(1, 1, 1, 0.1)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 4)

    local hsx, hsy = Coords.toScreen(tx, hy)
    local hsw, hsh = Coords.toScreen(tw, hh)
    if Grid.scrollbar.isDragging then
        love.graphics.setColor(0.4, 0.8, 1, 0.9)
    else
        love.graphics.setColor(0.3, 0.6, 0.9, 0.6)
    end
    love.graphics.rectangle("fill", hsx, hsy, hsw, hsh, 4)
    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 6. 右键菜单
------------------------------------------------------------------------
function Grid.showActionMenu(visualIndex, options)
    local x, y, w = Grid.getSlotRect(visualIndex)
    Grid.actionMenu = { x = x + w, y = y, w = 100, h = 35, options = options }
    Grid.selectedIndex = visualIndex
end

function Grid.hideActionMenu()
    Grid.actionMenu = nil
    Grid.selectedIndex = nil
end

function Grid.clickActionMenu(vx, vy)
    if not Grid.actionMenu then return false end
    local m = Grid.actionMenu
    for i, opt in ipairs(m.options) do
        local itemY = m.y + (i - 1) * m.h
        if vx >= m.x and vx <= m.x + m.w and vy >= itemY and vy <= itemY + m.h then
            opt.action()
            Grid.hideActionMenu()
            return true
        end
    end
    return false
end

function Grid.drawActionMenu()
    if not Grid.actionMenu then return end
    local m = Grid.actionMenu
    for i, opt in ipairs(m.options) do
        local sx, sy = Coords.toScreen(m.x, m.y + (i - 1) * m.h)
        local sw, sh = Coords.toScreen(m.w, m.h)
        love.graphics.setColor(0.15, 0.15, 0.2, 0.95)
        love.graphics.rectangle("fill", sx, sy, sw, sh)
        love.graphics.setColor(0.6, 0.6, 0.6)
        love.graphics.rectangle("line", sx, sy, sw, sh)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(opt.text, sx, sy + (sh - 14) / 2, sw, "center")
    end
end

------------------------------------------------------------------------
-- 7. 拖拽
------------------------------------------------------------------------
function Grid.startDrag(visualIndex, item, items)
    local baseIndex = math.floor(Grid.scrollOffset) + 1
    Grid.dragItem = {
        item = item,
        visualIndex = visualIndex,
        actualIndex = baseIndex + visualIndex - 1,
    }
end

function Grid.endDrag(vx, vy, items)
    if not Grid.dragItem then return nil end

    local result = nil
    local targetVisual = Grid.getIndexAtPosition(vx, vy)
    if targetVisual then
        local baseIndex = math.floor(Grid.scrollOffset) + 1
        local targetActual = baseIndex + targetVisual - 1
        if targetActual <= #items and targetActual ~= Grid.dragItem.actualIndex then
            result = { sourceItem = Grid.dragItem.item, targetItem = items[targetActual] }
        end
    end

    Grid.dragItem = nil
    return result
end

function Grid.drawDraggingItem(ItemManager)
    if not Grid.dragItem then return end

    local item = Grid.dragItem.item
    local mx, my = love.mouse.getPosition()
    local img, quad = ItemManager.getIcon(item.id)
    if not img then return end

    local targetSize = 64 * 1.1
    local iw, ih
    if quad then _, _, iw, ih = quad:getViewport() else iw, ih = img:getWidth(), img:getHeight() end
    local scale = math.min(targetSize / iw, targetSize / ih)
    local drawW, drawH = iw * scale, ih * scale
    local dx, dy = mx - drawW / 2, my - drawH / 2

    love.graphics.setColor(0, 0, 0, 0.5)
    if quad then love.graphics.draw(img, quad, dx + 5, dy + 5, 0, scale, scale)
    else love.graphics.draw(img, dx + 5, dy + 5, 0, scale, scale) end

    love.graphics.setColor(1, 1, 1, 1)
    if quad then love.graphics.draw(img, quad, dx, dy, 0, scale, scale)
    else love.graphics.draw(img, dx, dy, 0, scale, scale) end

    if item.count and item.count > 1 then
        love.graphics.print(item.count, dx + drawW - 20, dy + drawH - 20)
    end
    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 8. Tooltip / 统一 overlayo
------------------------------------------------------------------------
function Grid.setTooltip(text)
    Grid.pendingTooltip = text
end

function Grid.drawTooltip(text)
    if not text or text == "" then return end

    local mx, my = love.mouse.getPosition()
    local font = love.graphics.getFont()
    local width, wrapped = font:getWrap(text, 250)
    local height = #wrapped * font:getHeight()
    local w, h = width + 20, height + 20

    local x, y = mx + 15, my + 15
    if x + w > love.graphics.getWidth() then x = mx - w - 10 end
    if y + h > love.graphics.getHeight() then y = my - h - 10 end

    love.graphics.setColor(0.1, 0.1, 0.12, 0.95)
    love.graphics.rectangle("fill", x, y, w, h, 4)
    love.graphics.setColor(1, 1, 1, 0.3)
    love.graphics.rectangle("line", x, y, w, h, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf(text, x + 10, y + 10, width, "left")
end

function Grid.drawOverlay(ItemManager)
    Grid.drawActionMenu()
    Grid.drawDraggingItem(ItemManager)
    if Grid.pendingTooltip and not Grid.actionMenu and not Grid.dragItem then
        Grid.drawTooltip(Grid.pendingTooltip)
    end
    Grid.pendingTooltip = nil
end

return Grid
