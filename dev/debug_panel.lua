local App = require("core.app")
local Debug = {}
local Coords = require("ui.coords")
local Player = require("player")
local Config = require("config")
local StoryManager = require("StoryManager")
local StructureManager = require("StructureManager")

-- === 状态管理 ===
Debug.showUI = true
Debug.showHitboxes = true
Debug.activeTab = 1 -- 1:常规, 2:剧情, 3:传送
Debug.logs = {}
Debug.maxLogs = 20

-- === 1. 按钮列表初始化 ===

-- A. 常规功能
Debug.generalButtons = {
    { text = "HP 回满", func = function() if Player.data then Player.data.hp = Player.data.maxHp; Debug.log("HP已恢复") end end },
    { text = "MP 回满", func = function() if Player.data then Player.data.mp = Player.data.maxMp; Debug.log("MP已恢复") end end },
    { text = "金币 +1k", func = function() if Player.data then Player.addGold(1000); Debug.log("获得1000金币") end end },
    { text = "升级", func = function() if Player then Player.addLevel(1); Debug.log("已经升级，当前等级:"..Player.data.level)end end },
    { text = "速度 x2", func = function() if Player.data then Player.data.speed = 480; Debug.log("速度设为480") end end },
    { text = "速度重置", func = function() if Player.data then Player.data.speed = 240; Debug.log("速度重置") end end },
    { text = "强制保存", func = function() Config.save(); Debug.log("存档已保存") end },
}

-- B. 传送功能 (动态生成)
Debug.teleportButtons = {}

local function initTeleportButtons()
    Debug.teleportButtons = {}
    
    -- 辅助：执行传送
    local function doTeleport(typeFilter)
        local Game = require("game")
        local gx = math.floor(Player.data.x / Game.tileSize)
        local gy = math.floor(Player.data.y / Game.tileSize)
        
        local struct = StructureManager.findNearest(gx, gy, typeFilter)
        if struct then
            local Core = require("core")
            -- 计算门口坐标
            local doorGx = struct.gx + math.floor(struct.w / 2)
            local doorGy = struct.gy + struct.h + 1
            local safeX, safeY = Core.findSpawnPoint(doorGx * Game.tileSize, doorGy * Game.tileSize, 20)
            
            Player.data.x = safeX
            Player.data.y = safeY
            Debug.log("传送至: " .. struct.name)
        else
            Debug.log("未找到: " .. (typeFilter or "任意建筑"))
        end
    end

    -- 1. 特殊传送
    table.insert(Debug.teleportButtons, { text = ">>> 传送: BOSS <<<", func = Debug.teleportToBoss })
    table.insert(Debug.teleportButtons, { text = "传送: 最近建筑 (任意)", func = function() doTeleport(nil) end })
    
    -- 2. 动态读取所有建筑类型（模板表来自 StructureManager，数据源是 data/structures.json）
    local types = {}
    for _, entry in ipairs(StructureManager.data.types or {}) do
        table.insert(types, entry.name)
    end
    table.sort(types) -- 排序，保证列表稳定
    
    for _, name in ipairs(types) do
        table.insert(Debug.teleportButtons, {
            text = "传送: " .. name,
            func = function() doTeleport(name) end
        })
    end
end

-- === 辅助函数 ===
function Debug.log(msg)
    local time = os.date("%H:%M:%S")
    table.insert(Debug.logs, 1, {time = time, text = tostring(msg)})
    if #Debug.logs > Debug.maxLogs then table.remove(Debug.logs) end
    print("[Debug] " .. tostring(msg))
end

function Debug.teleportToBoss()
    local Monster = require("monster")
    for _, m in ipairs(Monster.list) do
        if m.isBoss then 
            local Core = require("core")
            -- 同样使用安全寻路防止卡进BOSS身体
            local sx, sy = Core.findSpawnPoint(m.x, m.y + 100, 20)
            Player.data.x = sx
            Player.data.y = sy
            Debug.log("已传送至 BOSS 附近")
            return 
        end
    end
    Debug.log("未找到 BOSS")
end

-- === 绘制相关 ===
function Debug.drawEntityHitbox(entity, camX, camY)
    if not Debug.showHitboxes or not entity then return end
    local x, y = entity.x - camX, entity.y - camY
    love.graphics.setColor(0, 1, 0, 1); love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", x, y, entity.w or 32, entity.h or 32)
    love.graphics.setColor(1, 1, 1, 1)
end

function Debug.drawMapGrid(camX, camY, tileSize, screenW, screenH)
    if not Debug.showHitboxes then return end
    local Map = require("map")
    local startCol = math.floor(camX / tileSize); local endCol = math.floor((camX + screenW) / tileSize) + 1
    local startRow = math.floor(camY / tileSize); local endRow = math.floor((camY + screenH) / tileSize) + 1
    
    -- 绘制红色阻挡格
    love.graphics.setColor(1, 0, 0, 0.3)
    for r = startRow, endRow do
        for c = startCol, endCol do
            local box = Map.getTileCollision(Map.getTile(c, r), c, r)
            if box then
                local dx, dy = c*tileSize+box.x-camX, r*tileSize+box.y-camY
                love.graphics.rectangle("fill", dx, dy, box.w, box.h)
                love.graphics.setColor(1, 0, 0, 0.8)
                love.graphics.rectangle("line", dx, dy, box.w, box.h)
                love.graphics.setColor(1, 0, 0, 0.3)
            end
        end
    end
    
    -- 绘制蓝色建筑框
    love.graphics.setLineWidth(2)
    love.graphics.setColor(0, 0.5, 1, 0.8)
    for _, s in ipairs(StructureManager.history) do
        local sx = s.gx * tileSize - camX
        local sy = s.gy * tileSize - camY
        local sw, sh = s.w * tileSize, s.h * tileSize
        if sx+sw > 0 and sx < screenW and sy+sh > 0 and sy < screenH then
            love.graphics.rectangle("line", sx, sy, sw, sh)
            love.graphics.print(s.name, sx, sy - 20)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function Debug.drawInfo(player, timer)
    if not Debug.showUI then return end
    local w, h = love.graphics.getDimensions()
    
    -- 1. 左侧监控
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.rectangle("fill", 5, 5, 260, 100)
    love.graphics.setColor(0, 1, 0)
    love.graphics.setFont(App.fonts.normal or love.graphics.getFont())
    love.graphics.print("FPS: " .. love.timer.getFPS(), 10, 10)
    if player then
        love.graphics.print(string.format("Pos: %.0f, %.0f", player.x, player.y), 10, 30)
        local gx, gy = math.floor(player.x/32), math.floor(player.y/32)
        love.graphics.print(string.format("Grid: [%d, %d]", gx, gy), 10, 50)
    end

    -- 2. 右侧面板
    local panelW, panelH = 320, 550
    local panelX = w - panelW - 10
    local panelY = 50
    
    love.graphics.setColor(0.1, 0.1, 0.1, 0.95)
    love.graphics.rectangle("fill", panelX, panelY, panelW, panelH)
    love.graphics.setColor(0.5, 0.5, 0.5)
    love.graphics.rectangle("line", panelX, panelY, panelW, panelH)
    
    -- Tabs
    local tabs = {"功能", "剧情", "传送"}
    local tabW = panelW / 3
    for i, t in ipairs(tabs) do
        local tx = panelX + (i-1)*tabW
        love.graphics.setColor(Debug.activeTab == i and {0.3,0.3,0.3} or {0.15,0.15,0.15})
        love.graphics.rectangle("fill", tx, panelY, tabW, 30)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(t, tx, panelY + 5, tabW, "center")
    end

    local contentY = panelY + 40
    
    if Debug.activeTab == 1 then
        -- [常规功能]
        local btnW, btnH = 140, 30
        local gap = 10
        for i, btn in ipairs(Debug.generalButtons) do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            local bx = panelX + 10 + col * (btnW + gap)
            local by = contentY + row * (btnH + gap)
            btn.rect = {x=bx, y=by, w=btnW, h=btnH}
            
            local mx, my = love.mouse.getPosition()
            local isHover = mx >= bx and mx <= bx+btnW and my >= by and my <= by+btnH
            love.graphics.setColor(isHover and {0.4,0.4,0.4} or {0.25,0.25,0.25})
            love.graphics.rectangle("fill", bx, by, btnW, btnH)
            love.graphics.setColor(1,1,1)
            love.graphics.printf(btn.text, bx, by+5, btnW, "center")
        end
        
        -- 日志
        local logY = contentY + 200
        local logH = panelH - 250
        love.graphics.setColor(0, 0, 0, 0.5); love.graphics.rectangle("fill", panelX+5, logY, panelW-10, logH)
        love.graphics.setColor(1, 0.8, 0.2); love.graphics.print("--- 系统日志 ---", panelX+10, logY - 20)
        
        love.graphics.setScissor(panelX+5, logY, panelW-10, logH)
        local currentY = logY + 5
        local font = love.graphics.getFont()
        for i, logEntry in ipairs(Debug.logs) do
            love.graphics.setColor(1, 1, 1, 1 - (i-1)*0.05)
            local width, wrappedText = font:getWrap(logEntry.text, panelW - 20)
            for _, line in ipairs(wrappedText) do
                love.graphics.print(line, panelX + 10, currentY)
                currentY = currentY + 18
            end
            currentY = currentY + 5
        end
        love.graphics.setScissor()

    elseif Debug.activeTab == 2 then
        -- [剧情变量]
        local progress = (Player.data and Player.data.progress) or {}
        local i = 0
        for k, v in pairs(progress) do
            local rowY = contentY + i * 30
            love.graphics.setColor(0.4, 0.8, 1); love.graphics.print(k, panelX + 10, rowY)
            love.graphics.setColor(1, 1, 0); love.graphics.print(tostring(v), panelX + 180, rowY)
            love.graphics.setColor(0.3, 0.3, 0.3)
            love.graphics.rectangle("fill", panelX+220, rowY, 20, 20)
            love.graphics.rectangle("fill", panelX+250, rowY, 20, 20)
            love.graphics.setColor(0,1,0); love.graphics.print("+", panelX+226, rowY)
            love.graphics.setColor(1,0,0); love.graphics.print("-", panelX+256, rowY)
            i = i + 1
        end
        
    elseif Debug.activeTab == 3 then
        -- [传送列表]
        -- 懒加载按钮
        if #Debug.teleportButtons == 0 then initTeleportButtons() end
        
        local btnW, btnH = 280, 30
        local gap = 5
        -- 支持滚动 (简单实现)
        local startY = contentY
        
        for i, btn in ipairs(Debug.teleportButtons) do
            local bx = panelX + 20
            local by = startY + (i-1) * (btnH + gap)
            
            if by < panelY + panelH - 40 then -- 简单裁剪
                btn.rect = {x=bx, y=by, w=btnW, h=btnH}
                
                local mx, my = love.mouse.getPosition()
                local isHover = mx >= bx and mx <= bx+btnW and my >= by and my <= by+btnH
                love.graphics.setColor(isHover and {0.4,0.4,0.4} or {0.25,0.25,0.25})
                love.graphics.rectangle("fill", bx, by, btnW, btnH)
                love.graphics.setColor(1,1,1)
                love.graphics.printf(btn.text, bx, by+5, btnW, "center")
            end
        end
    end
    
    love.graphics.setColor(1, 1, 1)
end

-- === 交互 ===
function Debug.mousepressed(x, y, button)
    if not Debug.showUI or button ~= 1 then return false end
    
    local w = love.graphics.getDimensions()
    local panelW, panelH = 320, 550
    local panelX = w - panelW - 10
    local panelY = 50
    
    -- 1. Tab 切换
    if y >= panelY and y <= panelY + 30 then
        local tabW = panelW / 3
        if x >= panelX and x <= panelX + tabW then Debug.activeTab = 1 return true end
        if x >= panelX + tabW and x <= panelX + tabW*2 then Debug.activeTab = 2 return true end
        if x >= panelX + tabW*2 and x <= panelX + panelW then Debug.activeTab = 3 return true end
    end
    
    -- 2. 内容点击
    if Debug.activeTab == 1 then
        for _, btn in ipairs(Debug.generalButtons) do
            if btn.rect and x >= btn.rect.x and x <= btn.rect.x + btn.rect.w and y >= btn.rect.y and y <= btn.rect.y + btn.rect.h then
                btn.func(); return true
            end
        end
    elseif Debug.activeTab == 2 then
        local contentY = panelY + 40
        local progress = (Player.data and Player.data.progress) or {}
        local i = 0
        for k, v in pairs(progress) do
            local rowY = contentY + i * 30
            -- [+]
            if x >= panelX+220 and x <= panelX+240 and y >= rowY and y <= rowY+20 then
                StoryManager.addVar(k, 1)
                local newVal = StoryManager.getVar(k)
                Debug.log(k.." -> "..newVal)
                -- 变量对上了哪个任务的 stepVar，就按那个任务的规则补 BOSS
                local Quests = require("systems.quests")
                for _, qid in ipairs(Quests.ids()) do
                    local def = Quests.get(qid)
                    if def.stepVar == k then
                        local state = Quests.state(qid)
                        if state == "active" then
                            local Monster = require("monster")
                            local hasBoss = false
                            for _, m in ipairs(Monster.list) do if m.isBoss then hasBoss = true break end end
                            if not hasBoss then
                                local spawn = Quests.bossSpawn(qid) or { x = 0, y = -3200 }
                                Monster.spawnBoss(spawn.x, spawn.y)
                                Debug.log("BOSS Generated")
                            end
                        elseif state == "killed" then
                            Debug.log(qid .. " 可交付")
                        end
                    end
                end
                return true
            end
            -- [-]
            if x >= panelX+250 and x <= panelX+270 and y >= rowY and y <= rowY+20 then
                StoryManager.addVar(k, -1); Debug.log(k.." -1"); return true
            end
            i = i + 1
        end
    elseif Debug.activeTab == 3 then
        if #Debug.teleportButtons == 0 then initTeleportButtons() end
        for _, btn in ipairs(Debug.teleportButtons) do
            if btn.rect and x >= btn.rect.x and x <= btn.rect.x + btn.rect.w and y >= btn.rect.y and y <= btn.rect.y + btn.rect.h then
                btn.func(); return true
            end
        end
    end
    
    if x >= panelX and x <= panelX + panelW and y >= panelY and y <= panelY + panelH then return true end
    return false
end

return Debug