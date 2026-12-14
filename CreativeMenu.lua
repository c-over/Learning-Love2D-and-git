local App = require("core.app")
local CreativeMenu = {}
local Layout = require("layout")
local UIGrid = require("UIGrid")
local Map = require("map")
local CreativeManager = require("CreativeManager")

-- 配置
local WIN_W = Layout.virtualWidth - 80
local WIN_H = Layout.virtualHeight - 80

function CreativeMenu.load()
    -- 配置 Grid 显示所有 Tiles
    UIGrid.config("creative_tiles", {
        cols = 10, rows = 6,
        slotSize = 56, margin = 8,
        startX = 60, startY = 80
    })
end

function CreativeMenu.draw()
    -- 1. 背景
    local sx, sy = Layout.toScreen(40, 40)
    local sw, sh = Layout.toScreen(WIN_W, WIN_H)
    
    love.graphics.setColor(0.1, 0.1, 0.15, 0.95)
    love.graphics.rectangle("fill", sx, sy, sw, sh, 8)
    love.graphics.setColor(0.4, 0.8, 0.4) -- 绿色边框表示创造模式
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", sx, sy, sw, sh, 8)
    
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(App.fonts.large)
    love.graphics.print("创造模式素材库", sx + 20, sy + 15)
    love.graphics.setFont(App.fonts.normal)
    love.graphics.print("左键: 选择画笔 | 右键: 放入快捷栏", sx + 250, sy + 22)
    
    -- 2. 绘制 Grid
    UIGrid.useConfig("creative_tiles")
    local list = CreativeManager.allTiles
    
    local function render(idx, x, y, w, h, state)
        local key = list[idx]
        if not key then return end
        
        -- 高亮
        if key == CreativeManager.selectedTile then
            love.graphics.setColor(0, 1, 0, 0.3)
            love.graphics.rectangle("fill", x, y, w, h)
            love.graphics.setColor(0, 1, 0, 0.8)
            love.graphics.rectangle("line", x, y, w, h)
        elseif state.hovered then
            love.graphics.setColor(1, 1, 1, 0.2)
            love.graphics.rectangle("fill", x, y, w, h)
        end
        
        -- 绘制 Tile
        love.graphics.setColor(1, 1, 1)
        local quad = Map.quads[key]
        -- 处理 sand_set 这种 table 情况，取中心块用于展示
        if not quad and Map.quads[key] and Map.quads[key][15] then
             quad = Map.quads[key][15]
        end
        
        if quad then
            local tex = Map.mainBatch:getTexture()
            local _,_,qw,qh = quad:getViewport()
            local s = (w * 0.7) / qw
            -- 居中绘制
            love.graphics.draw(tex, quad, x + (w-qw*s)/2, y + (h-qh*s)/2, 0, s, s)
        end
        
        -- 名字
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.setFont(App.fonts.small)
        love.graphics.printf(key, x, y + h - 14, w, "center")
    end
    
    UIGrid.drawAll(render, list, UIGrid.hoveredSlotIndex)
    UIGrid.drawScrollbar(#list)
end

function CreativeMenu.mousepressed(x, y, button)
    local vx, vy = Layout.toVirtual(x, y)
    
    if UIGrid.checkScrollbarPress(vx, vy, #CreativeManager.allTiles) then return end
    
    local idx = UIGrid.getIndexAtPosition(vx, vy)
    if idx then
        local realIdx = math.floor(UIGrid.scrollOffset) + idx
        local key = CreativeManager.allTiles[realIdx]
        
        if key then
            if button == 1 then
                -- 左键：设为画笔
                CreativeManager.selectedTile = key
                App.switchTo("game") -- 选完直接回游戏开始画
            elseif button == 2 then
                -- 右键：放入快捷栏第1格 (或轮询空位)
                -- 这里简单处理：放入当前选中的快捷栏位? 没有选中概念。
                -- 放入第1格
                CreativeManager.hotbar[1] = key
                if require("game_ui").addFloatText then
                    require("game_ui").addFloatText("已放入快捷栏 [1]", vx, vy, {0,1,0})
                end
            end
        end
    end
end

function CreativeMenu.wheelmoved(x, y)
    UIGrid.scroll(-y, #CreativeManager.allTiles)
end

function CreativeMenu.mousemoved(x, y)
    local vx, vy = Layout.toVirtual(x, y)
    if UIGrid.scrollbar.isDragging then
        UIGrid.updateScrollbarDrag(vx, vy, #CreativeManager.allTiles)
    else
        UIGrid.hoveredSlotIndex = UIGrid.getIndexAtPosition(vx, vy)
    end
end

function CreativeMenu.keypressed(key)
    if key == "escape" or key == "e" or key == "tab" then
        App.switchTo("game")
    end
end

return CreativeMenu