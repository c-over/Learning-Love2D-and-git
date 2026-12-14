local App = require("core.app")
local GameUI = {}
local Map = require("map")
local Player = require("player")
local Coords = require("ui.coords")
local Config = require("config")
local CreativeManager = require("CreativeManager")
local ItemManager = require("ItemManager")
local MagicManager = require("MagicManager")
local Inventory = require("inventory")

-- === 状态 ===
GameUI.floatingTexts = {}
GameUI.isHovering = false 

-- === 配置 ===
local HOTBAR_SLOTS = 10 
local SLOT_SIZE = 50
local SLOT_MARGIN = 5
local statusMargin = 15
local statusBarW = 240
local statusBarH = 26

local COLORS = {
    hp      = {0.9, 0.3, 0.3, 1},
    mp      = {0.3, 0.5, 0.9, 1},
    exp     = {0.4, 0.8, 0.4, 1},
    bg_bar  = {0.2, 0.2, 0.2, 0.8},
    text    = {1, 1, 1, 1},
    shadow  = {0, 0, 0, 0.8}
}
local BUFF_ICON_MAP = {
    ["invisible"] = 3, -- 隐身术 ID
    ["poison"]    = 5  -- 毒咒术 ID
}
function GameUI.load() end

-- === 飘字系统 ===
function GameUI.addFloatText(text, x, y, color)
    -- [安全修复] 强制转为字符串，防止 nil 导致后续绘制崩溃
    if text == nil then return end
    text = tostring(text)

    table.insert(GameUI.floatingTexts, {
        text = text,
        x = x,
        y = y,
        oy = 0, 
        life = 1.5,
        color = color or {1, 1, 1, 1}
    })
end

-- === 快捷栏逻辑 ===
local function getHotbarItems()
    local list = {}
    for _, item in ipairs(Config.data.inventory) do
        local def = ItemManager.get(item.id)
        if def and (def.slot or def.usable) and def.category ~= "material" and def.category ~= "key_item" then
            table.insert(list, item)
        end
        if #list >= HOTBAR_SLOTS then break end
    end
    return list
end

function GameUI.useHotbarSlot(index)
    if App.flags.creative then
        -- 切换画笔
        local tile = CreativeManager.hotbar[index]
        if tile then
            CreativeManager.selectedTile = tile
            -- 提示
            GameUI.addFloatText("画笔: "..tile, Player.data.x, Player.data.y-50, {0,1,0})
        end
    else
        local validItems = getHotbarItems()
        local item = validItems[index]
        
        if item then
            if item.equipSlot then
                Player.unequipItem(item)
            else
                local def = ItemManager.get(item.id)
                if def.slot then
                    Player.equipItem(item)
                elseif def.usable then
                    -- 快捷栏使用物品是在游戏场景中，直接飘字在玩家头顶
                    local ok, msg = ItemManager.use(item.id, Player)
                    if ok then 
                        Inventory:removeItem(item.id, 1) 
                        GameUI.addFloatText(msg, Player.data.x, Player.data.y - 20, {0,1,0})
                    else
                        GameUI.addFloatText(msg, Player.data.x, Player.data.y - 20, {1,0,0})
                    end
                end
            end
        end
    end
end

-- === 更新 ===
function GameUI.update(dt)
    for i = #GameUI.floatingTexts, 1, -1 do
        local f = GameUI.floatingTexts[i]
        f.life = f.life - dt
        f.oy = f.oy - dt * 40 
        if f.life <= 0 then table.remove(GameUI.floatingTexts, i) end
    end
end

-- === 绘制飘字 (独立函数) ===
function GameUI.drawFloatTexts()
    local font = App.fonts.medium or love.graphics.getFont()
    love.graphics.setFont(font)
    
    local w, h = love.graphics.getDimensions()
    
    -- 判断是否需要摄像机偏移
    -- 只有在 "game" 或 "battle" 场景，且不是在菜单覆盖下时，才应用摄像机
    -- 但你的需求是：快捷栏使用(在游戏里) -> 玩家头顶；菜单使用 -> 屏幕顶部
    -- 我们可以通过判断当前场景来决定
    local useCamera = (App.scene == "game" or App.scene == "battle")
    
    local camX, camY = 0, 0
    if useCamera and package.loaded["game"] and package.loaded["game"].player then
        local p = require("game").player
        camX = p.x - w/2
        camY = p.y - h/2
    end

    for _, f in ipairs(GameUI.floatingTexts) do
        local sx, sy
        
        if useCamera then
            -- 游戏模式：世界坐标 - 摄像机
            sx = f.x - camX
            sy = f.y - camY + f.oy
        else
            -- 菜单模式：传入的就是屏幕虚拟坐标 (800x600 基于 Layout)
            -- 直接转屏幕坐标
            sx, sy = Coords.toScreen(f.x, f.y + f.oy)
        end
        
        -- 阴影
        love.graphics.setColor(0, 0, 0, f.life)
        love.graphics.print(f.text, sx + 2, sy + 2)
        
        -- 本体
        love.graphics.setColor(f.color[1], f.color[2], f.color[3], f.life)
        love.graphics.print(f.text, sx, sy)
    end
    love.graphics.setColor(1, 1, 1)
end
-- === 绘制状态栏 ===
local function drawStatusBar()
    -- 1. 基础布局参数
    local vX = Coords.virtualWidth - statusBarW - statusMargin
    local vY = statusMargin
    -- 容器高度：3个条(26) + 2个间距(8) + 内边距(10)
    local containerH = statusBarH * 3 + 8 * 2 + 10 
    
    local sX, sY = Coords.toScreen(vX, vY)
    local sW, sH = Coords.toScreen(statusBarW, statusBarH)
    local sContainerH = select(2, Coords.toScreen(0, containerH))
    local _, sGap = Coords.toScreen(0, 8) 
    local _, sPad = Coords.toScreen(0, 5)

    -- 2. 绘制主状态栏背景
    love.graphics.setColor(0, 0, 0, 0.4)
    love.graphics.rectangle("fill", sX - sPad, sY - sPad, sW + sPad*2, sContainerH, 10, 10)

    -- 3. 绘制 HP/MP/EXP 条
    local function drawBar(label, cur, max, color, index)
        local drawY = sY + (index - 1) * (sH + sGap)
        
        -- 底槽
        love.graphics.setColor(COLORS.bg_bar)
        love.graphics.rectangle("fill", sX, drawY, sW, sH, 6, 6)
        
        -- 进度
        local ratio = math.max(0, math.min(cur / max, 1))
        love.graphics.setColor(color)
        love.graphics.rectangle("fill", sX, drawY, sW * ratio, sH, 6, 6)
        
        -- 高光装饰
        love.graphics.setColor(1, 1, 1, 0.2)
        love.graphics.rectangle("fill", sX, drawY, sW * ratio, sH * 0.4, 6, 6)

        -- 文字
        local font = App.fonts.medium or love.graphics.getFont()
        love.graphics.setFont(font)
        local text = string.format("%d / %d", math.floor(cur), math.floor(max))
        if label == "EXP" then text = string.format("%.1f%%", (cur/max)*100) end
        
        local tx = sX + 10
        local ty = drawY + (sH - font:getHeight())/2 - 2
        
        -- 文字阴影
        love.graphics.setColor(COLORS.shadow)
        love.graphics.print(label, tx + 1, ty + 1)
        love.graphics.printf(text, sX, ty + 1, sW - 10, "right")

        -- 文字本体
        love.graphics.setColor(COLORS.text)
        love.graphics.print(label, tx, ty)
        love.graphics.printf(text, sX, ty, sW - 10, "right")
    end

    drawBar("HP", Player.data.hp, Player.data.maxHp, COLORS.hp, 1)
    drawBar("MP", Player.data.mp, Player.data.maxMp, COLORS.mp, 2)
    local nextLevelExp = Player.data.level * 100
    drawBar("EXP", Player.data.exp, nextLevelExp, COLORS.exp, 3)
    
    -- === [修改] 绘制 Buff 列表 (使用图标) ===
    if Player.data.buffs then
        -- 容器高度计算保持不变，这里直接从 Buff 绘制开始
        local containerH = statusBarH * 3 + 8 * 2 + 10
        local buffStartY = statusMargin + containerH + 5 
        local buffH = 24                       
        local buffGap = 4                      
        local count = 0
        
        for id, buff in pairs(Player.data.buffs) do
            if buff.timer > 0 then
                local currentY = buffStartY + count * (buffH + buffGap)
                
                local bsx, bsy = Coords.toScreen(Coords.virtualWidth - statusBarW - statusMargin, currentY)
                local bsw, bsh = Coords.toScreen(statusBarW, buffH)
                
                -- A. 背景
                love.graphics.setColor(0, 0, 0, 0.6)
                love.graphics.rectangle("fill", bsx, bsy, bsw, bsh, 4)
                
                -- B. [核心修改] 绘制图标
                local magicId = BUFF_ICON_MAP[id]
                local iconDrawn = false
                
                if magicId then
                    local img, quad = MagicManager.getIcon(magicId)
                    if img then
                        love.graphics.setColor(1, 1, 1)
                        
                        -- 计算缩放：让图标适应 buffH 的高度 (留一点边距)
                        local iconTargetSize = bsh - 4
                        local iw, ih
                        if quad then _,_,iw,ih = quad:getViewport() else iw,ih = img:getWidth(), img:getHeight() end
                        
                        local scale = iconTargetSize / ih
                        
                        if quad then
                            love.graphics.draw(img, quad, bsx + 2, bsy + 2, 0, scale, scale)
                        else
                            love.graphics.draw(img, bsx + 2, bsy + 2, 0, scale, scale)
                        end
                        iconDrawn = true
                    end
                end
                
                -- 兜底：如果没找到图标，还是画个色块
                if not iconDrawn then
                    local c = {0.5, 0.5, 0.5}
                    if id == "poison" then c = {0.8, 0.2, 0.8} end
                    love.graphics.setColor(c)
                    love.graphics.rectangle("fill", bsx + 4, bsy + 4, bsh - 8, bsh - 8, 2)
                end
                
                -- C. 文字信息
                local buffName = id
                if id == "invisible" then buffName = "隐身"
                elseif id == "poison" then buffName = "中毒" end
                
                love.graphics.setColor(1, 1, 1)
                love.graphics.setFont(App.fonts.small or love.graphics.getFont())
                
                -- 文字左对齐 (避开图标)
                love.graphics.print(buffName, bsx + bsh + 5, bsy + 5)
                
                -- 倒计时右对齐
                local timeStr = string.format("%.1fs", buff.timer)
                love.graphics.printf(timeStr, bsx, bsy + 5, bsw - 5, "right")
                
                count = count + 1
            end
        end
    end

    love.graphics.setColor(1, 1, 1)
end
-- 绘制任务指引箭头
local function drawQuestGuide()
    local StoryManager = require("StoryManager")
    local step = StoryManager.getVar("boss_quest_step")
    
    if step ~= 1 then return end
    
    local Monster = require("monster")
    local boss = nil
    for _, m in ipairs(Monster.list) do
        if m.isBoss then boss = m; break end
    end
    
    if not boss then return end 
    
    -- 计算相对位置 (世界坐标)
    local px, py = Player.data.x, Player.data.y
    local dx = boss.x - px
    local dy = boss.y - py
    local dist = math.sqrt(dx*dx + dy*dy)
    
    -- 距离判断
    if dist < Coords.virtualWidth / 2 then return end
    
    -- === [核心修复] 计算屏幕中心 ===
    
    -- 1. 获取虚拟分辨率的中心 (400, 300)
    local vCx = Coords.virtualWidth / 2
    local vCy = Coords.virtualHeight / 2
    
    -- 2. 计算角度
    local angle = math.atan2(dy, dx)
    
    -- 3. 计算箭头在虚拟坐标系下的位置 (半径设为虚拟高度的 40%)
    local vRadius = math.min(Coords.virtualWidth, Coords.virtualHeight) * 0.4
    local vArrowX = vCx + math.cos(angle) * vRadius
    local vArrowY = vCy + math.sin(angle) * vRadius
    
    -- 4. [关键] 将虚拟位置转换为屏幕实际位置进行绘制
    local sArrowX, sArrowY = Coords.toScreen(vArrowX, vArrowY)
    
    -- === 绘制 ===
    local font = App.fonts.medium or love.graphics.getFont()
    love.graphics.setFont(font)
    
    love.graphics.push()
    love.graphics.translate(sArrowX, sArrowY) -- 使用转换后的屏幕坐标
    love.graphics.rotate(angle) 
    
    love.graphics.setColor(1, 0, 0, 0.8) 
    love.graphics.polygon("fill", 10, 0, -10, 5, -10, -5) 
    
    love.graphics.pop()
    
    local distText = math.floor(dist / 32) .. "m" 
    love.graphics.setColor(1, 1, 1)
    -- 文字也要画在转换后的坐标旁
    love.graphics.print(distText, sArrowX - 10, sArrowY + 15)
    love.graphics.setColor(1, 1, 1)
end

-- === 主绘制 ===
function GameUI.draw()
    drawStatusBar()
    drawQuestGuide()
    local w = Coords.virtualWidth
    local h = Coords.virtualHeight
    local totalW = HOTBAR_SLOTS * (SLOT_SIZE + SLOT_MARGIN)
    local startX = (w - totalW) / 2
    local startY = h - SLOT_SIZE - 10
    local mx, my = love.mouse.getPosition()
    local vx, vy = Coords.toVirtual(mx, my)
    GameUI.isHovering = false 
    
    local hotbarItems = getHotbarItems()
    
    for i = 1, HOTBAR_SLOTS do
        local x = startX + (i-1) * (SLOT_SIZE + SLOT_MARGIN)
        local y = startY
        local sx, sy = Coords.toScreen(x, y)
        local ss, _ = Coords.toScreen(SLOT_SIZE, 0)
        local hovered = (vx >= x and vx <= x + SLOT_SIZE and vy >= y and vy <= y + SLOT_SIZE)
        if hovered then GameUI.isHovering = true end
        
        love.graphics.setColor(0, 0, 0, 0.5)
        love.graphics.rectangle("fill", sx, sy, ss, ss, 4)
        love.graphics.setColor(1, 1, 1, hovered and 0.8 or 0.3)
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", sx, sy, ss, ss, 4)
        -- === 内容绘制 ===
        if App.flags.creative then
            -- [创造模式] 绘制 Tile
            local tileKey = CreativeManager.hotbar[i]
            if tileKey then
                local quad = Map.quads[tileKey]
                if not quad and Map.quads[tileKey] and type(Map.quads[tileKey])=="table" then 
                     quad = Map.quads[tileKey][15] -- 集合取中心
                end
                
                if quad then
                    local tex = Map.mainBatch:getTexture()
                    local _,_,qw,qh = quad:getViewport()
                    local s = (ss * 0.8) / qw
                    love.graphics.draw(tex, quad, sx+ss*0.1, sy+ss*0.1, 0, s, s)
                end
            end
        else
        local item = hotbarItems[i]
        if item then
            local img, quad = ItemManager.getIcon(item.id)
            if img then
                love.graphics.setColor(1, 1, 1)
                local scale = (ss * 0.8) / (quad and select(3, quad:getViewport()) or img:getWidth())
                if quad then love.graphics.draw(img, quad, sx+ss*0.1, sy+ss*0.1, 0, scale, scale)
                else love.graphics.draw(img, sx+ss*0.1, sy+ss*0.1, 0, scale, scale) end
            end
            if item.count > 1 then
                love.graphics.setFont(App.fonts.small)
                love.graphics.print(item.count, sx + ss - 15, sy + ss - 15)
            end
            if item.equipSlot then
                love.graphics.setColor(0, 1, 0)
                love.graphics.print("E", sx + 2, sy + 2)
            end
        end
        
        local keyNum = i
        if i == 10 then keyNum = 0 end
        love.graphics.setColor(1, 1, 1, 0.5)
        love.graphics.setFont(App.fonts.small)
        love.graphics.print(keyNum, sx + 2, sy - 12)
        end
    end
    
    local handX = startX - 120
    local function drawHand(slotKey, label, offsetX)
        local hx = handX + offsetX
        local shx, shy = Coords.toScreen(hx, startY)
        local shs = select(2, Coords.toScreen(0, 50))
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
                if quad then love.graphics.draw(img, quad, shx+5, shy+5, 0, scale, scale)
                else love.graphics.draw(img, shx+5, shy+5, 0, scale, scale) end
            end
        end
        love.graphics.setColor(1, 1, 1, 0.7)
        love.graphics.print(label, shx, shy - 15)
    end
    drawHand("main_hand", "主手", 0)
    drawHand("off_hand", "副手", 60)
    
    love.graphics.setColor(1, 1, 1)
end

-- === 输入处理 ===
function GameUI.mousepressed(x, y, button)
    local vx, vy = Coords.toVirtual(x, y)
    local w = Coords.virtualWidth
    local h = Coords.virtualHeight
    
    local totalW = HOTBAR_SLOTS * (SLOT_SIZE + SLOT_MARGIN)
    local startX = (w - totalW) / 2
    local startY = h - SLOT_SIZE - 10
    
    if button == 1 then
        for i = 1, HOTBAR_SLOTS do
            local bx = startX + (i-1) * (SLOT_SIZE + SLOT_MARGIN)
            if vx >= bx and vx <= bx + SLOT_SIZE and vy >= startY and vy <= startY + SLOT_SIZE then
                GameUI.useHotbarSlot(i)
                return true
            end
        end
    end
    return false
end

function GameUI.keypressed(key)
    -- 尝试转为数字
    local n = tonumber(key)

    if n then
        -- 处理 1-9 键
        if n >= 1 and n <= 9 then
            GameUI.useHotbarSlot(n)
            return true
            
        -- 处理 0 键 (映射到第 10 格)
        elseif n == 0 then
            GameUI.useHotbarSlot(10)
            return true
        end
    end

    -- 如果以后有其他 UI 快捷键（比如 Q 键切换主副手），也可以加在这里
    -- if key == "q" then ... end

    return false
end

return GameUI