local App = require("core.app")
-- game.lua
local Game = {}
Game.keys = {}
local counter = 0
Game.justRespawned = false

local Map = require("map")
local Core = require("core")
local Coords = require("ui.coords")
local Floats = require("ui.floats")
local HUD = require("ui.hud") 
local Debug = require("debug_utils")
local Player = require("player")
local Config = require("config")
local Monster = require("monster")
local Merchant = require("merchant")
local ShopUI = require("shop_ui")
local Pickup = require("pickup")
local Battle = require("battle")
local CreativeManager = require("CreativeManager")
local PlayerAnimation = require("PlayerAnimation")


local menuHeight = 120
local w, h = love.graphics.getWidth(), love.graphics.getHeight()
-- 挖掘状态
Game.miningState = {
    active = false,
    timer = 0,
    maxTime = 1.5, -- 基础挖掘时间 (秒)
    targetGx = -1,
    targetGy = -1
}
function Game.load()
    Core.init() -- 确保 Core 加载了 Map
    Game.tileSize = 32
    Game.noiseScale = 0.12
    Game.wallThreshold = 0.40
    
    -- 加载音效
    Game.coinSound = App.audio.coin

    -- 确保 Player.data 存在 (由 main.lua 中的 Player.load() 初始化)
    if not Player.data then Player.data = {} end

    -- === [新增] 地图种子初始化 ===
    if not Player.data.seedX or not Player.data.seedY then
        -- 如果没有种子，生成随机的大数字作为偏移量
        -- love.math.random 范围很大，足以保证地图完全不同
        Player.data.seedX = love.math.random(1000, 999999)
        Player.data.seedY = love.math.random(1000, 999999)
        print("生成新地图种子:", Player.data.seedX, Player.data.seedY)
        
        -- 立即保存，确保种子被写入 save.json
        local Config = require("config")
        Config.updatePlayer(Player.data)
    else
        print("读取地图种子:", Player.data.seedX, Player.data.seedY)
    end

    -- 将种子应用到 Map 模块
    Map.seedX = Player.data.seedX or 0
    Map.seedY = Player.data.seedY or 0
    Map.data = {} -- [必须] 先清空覆盖层
    
    -- 2. 生成建筑 (这会填充 Map.data)
    local StructureManager = require("StructureManager")
    -- 范围设为 200格 (6400像素)，不需要太大，方便测试
    StructureManager.generateWorldPoints(0, 0, 200) 

    local targetX, targetY = 0, 0
    
    -- 如果是读档且有坐标，尝试使用存档坐标
    if Player.data.x and Player.data.x ~= 0 then
        targetX, targetY = Player.data.x, Player.data.y
    else
        -- 新游戏，目标原点
        targetX, targetY = 0, 0
    end
    
    -- 使用 Core 验证并修正坐标 (搜索半径 100格)
    local safeX, safeY = Core.findSpawnPoint(targetX, targetY, 100)
    Player.data.x = safeX
    Player.data.y = safeY

    -- 补充必须的运行时数据（这些是不存入 json 的）
    Player.data.w = Player.data.w or 16
    Player.data.h = Player.data.h or 20
    
    -- [关键] 重新加载动画 (因为存档里不存 image/quad userdata)
    -- 务必重新加载动画，否则 anim 字段是 nil
    Player.data.anim = PlayerAnimation.load("assets/Character/Idle.png", "assets/Character/Walk.png", 32, 32)
    
    -- 如果存档里没有速度等属性（兼容旧存档），则补全默认值
    Player.data.speed = Player.data.speed or 240

    -- 初始化 UI 按钮
    HUD.load()
    -- 商人生成
    local merchantTargetX = Player.data.x + 64
    local merchantTargetY = Player.data.y
    
    for _, npc in ipairs(Merchant.list) do
        -- 同样使用 Core 寻找最近的空地 (半径 20格)
        local nx, ny = Core.findSpawnPoint(merchantTargetX, merchantTargetY, 20)
        npc.x = nx
        npc.y = ny
        -- 如果玩家和商人重叠太近，稍微移开一点（可选）
    end
    -- 关联引用
    Game.player = Player.data
    
    print("\nplayer loaded complete (Game.load)")
    
    -- 初始计算一次属性 (应用装备加成)
    Player.recalcStats()
    -- BOSS生成
    if Player.data.questStatus == "active" then
        local Monster = require("monster")
        -- 检查 BOSS 是否存在，不存在则生成
        local hasBoss = false
        for _, m in ipairs(Monster.list) do if m.isBoss then hasBoss = true break end end
        
        if not hasBoss then
            -- 使用 Core 保证 BOSS 不会卡在树里或水里
            Monster.spawnBoss(0, -3200)
        end
    end
end
-- 掉落逻辑封装
local function triggerDrop(gx, gy, tileType)
    local tileSize = Game.tileSize
    -- 掉落物生成在格子中心
    local centerX = gx * tileSize + 16
    local centerY = gy * tileSize + 16
    
    if tileType == "tree" then
        local count = love.math.random(3, 5)
        for i=1, count do Pickup.create(centerX, centerY, "wood", 1) end
        
    elseif tileType == "rock" then
        local count = love.math.random(1, 3)
        for i=1, count do 
            -- 这里调用的是 pickup.lua 里注册的 "stone" 类型
            Pickup.create(centerX, centerY, "stone", 1) 
        end
    end
end
function Game.update(dt)
    counter = counter + dt
    local isMoving = Core.updatePlayerMovement(Game.player, dt, Game.tileSize)
    PlayerAnimation.update(Game.player.anim, dt, isMoving, {"down","up","right","left"})
    Monster.update(dt, Game.player, Game.tileSize, Core)
    Pickup.update(dt, Game.player, Game.tileSize, Core, App.audio.coin)
    local i, monster = Monster.checkCollision(Game.player, Core.aabbOverlap)
    if i then
        Battle.enterBattle(i, monster)
    end
    -- [创造模式交互]
    if App.flags.creative and not HUD.isHovering then
        local mx, my = love.mouse.getPosition()
        local camX = Game.player.x - love.graphics.getWidth()/2
        local camY = Game.player.y - love.graphics.getHeight()/2
        local worldX = mx + camX
        local worldY = my + camY
        local gx = math.floor(worldX / Game.tileSize)
        local gy = math.floor(worldY / Game.tileSize)
        
        local CM = require("CreativeManager")
        
        -- 1. 框选 (Shift + 左键拖拽)
        if love.keyboard.isDown("lshift") then
            if love.mouse.isDown(1) then
                if not CM.selection.active then
                    CM.selection.active = true
                    CM.selection.startX = worldX
                    CM.selection.startY = worldY
                end
                CM.selection.endX = worldX
                CM.selection.endY = worldY
            else
                -- 松开左键，导出
                if CM.selection.active then
                    local msg = CM.exportBlueprint()
                    if require("ui.floats").add then
                         -- 在屏幕中间提示
                         require("ui.floats").add(msg, Game.player.x, Game.player.y-60, {1,1,0})
                    end
                    CM.selection.active = false
                end
            end
        else
            -- 2. 绘制 (左键)
            if love.mouse.isDown(1) then
                if CM.selectedTile then
                    Map.setTile(gx, gy, CM.selectedTile)
                end
            end
            
            -- 3. 擦除 (右键 -> 变水/删除)
            if love.mouse.isDown(2) then
                -- 将格子还原为 "water" (即底层) 或者 nil (让生成算法接管? 不，通常设为特定值)
                -- 这里假设我们要把陆地擦成海
                Map.setTile(gx, gy, "water")
            end
            
            -- 中键：吸管 (吸取当前格子的材质)
            if love.mouse.isDown(3) then
                local t = Map.getTile(gx, gy)
                if t then CM.selectedTile = t end
            end
        end
    end
    -- === [核心修改] 持续挖掘逻辑 ===
    if love.mouse.isDown(1) and not HUD.isHovering then -- 确保没点在UI上
        local mx, my = love.mouse.getPosition()
        -- 转换世界坐标
        local camX = Game.player.x - love.graphics.getWidth()/2
        local camY = Game.player.y - love.graphics.getHeight()/2
        local wx, wy = mx + camX, my + camY
        
        local gx = math.floor(wx / Game.tileSize)
        local gy = math.floor(wy / Game.tileSize)
        local tile = Map.getTile(gx, gy)
        
        -- 检查距离
        local dist = math.sqrt((Game.player.x - wx)^2 + (Game.player.y - wy)^2)
        
        if dist < 100 and (tile == "tree" or tile == "rock") then
            -- 如果目标变了，重置计时器
            if gx ~= Game.miningState.targetGx or gy ~= Game.miningState.targetGy then
                Game.miningState.timer = 0
                Game.miningState.targetGx = gx
                Game.miningState.targetGy = gy
            end
            
            Game.miningState.active = true
            
            -- [修改] 根据目标类型调用不同的工具判定
            local speedMult = Player.getToolEfficiency(tile) -- 传入 "tree" 或 "rock"
            Game.miningState.timer = Game.miningState.timer + dt * speedMult
            
            -- 挖掘完成
            if Game.miningState.timer >= Game.miningState.maxTime then
                triggerDrop(gx, gy, tile)
                Map.setTile(gx, gy, "grass")
                -- 播放音效 (可选)
                Game.miningState.active = false
                Game.miningState.timer = 0
            end
        else
            Game.miningState.active = false
            Game.miningState.timer = 0
        end
    else
        Game.miningState.active = false
        Game.miningState.timer = 0
    end
    -- 飘字老化由 main 注册的全局 update（Floats.update）统一处理，这里不再重复调用
    local npc = Merchant.checkCollision(Game.player, aabbOverlap)
    if npc then
        Game.nearMerchant = npc
    else
        Game.nearMerchant = nil
    end
    
end

function Game.draw()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local camX = Game.player.x - w/2
    local camY = Game.player.y - h/2

    -- 1. 最底层：地图
    Map.draw(Game, camX, camY)

    -- 2. 中间层：玩家
    local spriteOffset = (32 - Game.player.w) / 2 
    love.graphics.setColor(1, 1, 1)
    PlayerAnimation.draw(Game.player.anim,
        Game.player.x - spriteOffset - camX,
        Game.player.y - (32 - Game.player.h) - camY,
        isMoving)

    -- 3. 中间层：实体 (怪物、商人、掉落物)
    -- 这些必须在菜单之前绘制！
    Monster.draw(camX, camY)
    Merchant.draw(camX, camY)
    Pickup.draw(camX, camY)

    if Game.nearMerchant then
        love.graphics.setColor(1,1,1)
        love.graphics.print("按 Z 键与 "..Game.nearMerchant.name.." 交谈", 200, 50)
    end
    -- DEBUG、绘制框选区域和预览
    if App.flags.creative then
        local CM = CreativeManager
        if CM.selection.active then
            local camX = Game.player.x - love.graphics.getWidth()/2
            local camY = Game.player.y - love.graphics.getHeight()/2
            local x = math.min(CM.selection.startX, CM.selection.endX) - camX
            local y = math.min(CM.selection.startY, CM.selection.endY) - camY
            local w = math.abs(CM.selection.endX - CM.selection.startX)
            local h = math.abs(CM.selection.endY - CM.selection.startY)
            
            love.graphics.setColor(0, 1, 1, 0.3)
            love.graphics.rectangle("fill", x, y, w, h)
            love.graphics.setColor(0, 1, 1, 1)
            love.graphics.rectangle("line", x, y, w, h)
        end
    end
    -- 4.绘制挖掘进度条
    if Game.miningState.active then
        local camX = Game.player.x - love.graphics.getWidth()/2
        local camY = Game.player.y - love.graphics.getHeight()/2
        
        local gx, gy = Game.miningState.targetGx, Game.miningState.targetGy
        local screenX = gx * Game.tileSize - camX
        local screenY = gy * Game.tileSize - camY
        
        -- 进度比例
        local progress = math.min(Game.miningState.timer / Game.miningState.maxTime, 1)
        
        -- 画一个小条
        love.graphics.setColor(0, 0, 0, 0.8)
        love.graphics.rectangle("fill", screenX + 4, screenY - 10, 24, 6)
        love.graphics.setColor(1, 0.8, 0.2)
        love.graphics.rectangle("fill", screenX + 5, screenY - 9, 22 * progress, 4)
        love.graphics.setColor(1, 1, 1)
    end
    -- 5. 最顶层：UI (菜单、状态栏)
    HUD.draw()
end

function Game.keypressed(key)
    local Floats = require("ui.floats")
local HUD = require("ui.hud")

    -- === 分支 A: 创造模式逻辑 ===
    if App.flags.creative then
        local CreativeManager = require("CreativeManager")
        
        -- Tab / E: 打开素材查看器 (充当创造模式背包)
        if key == "tab" or key == "e" then
            local AssetViewer = require("AssetViewer")
            AssetViewer.load() -- 重新加载以确保数据最新
            AssetViewer.currentMode = "tiles" -- 默认进入地图素材页
            App.switchTo("asset_viewer")
            return
        end
        
        -- Ctrl + C: 导出蓝图
        if key == "c" and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")) then
            local msg = CreativeManager.exportBlueprint() -- 假设你实现了这个函数
            if Floats.add then
                Floats.add(msg, Game.player.x, Game.player.y - 60, {1, 1, 0})
            end
            return
        end
        
        -- 数字键: 切换创造模式快捷栏 (GameUI 会处理 App.flags.creative 标记)
        if HUD.keypressed(key) then return end
        
        -- ESC: 打开系统菜单 (可选，或者直接不响应)
        if key == "escape" then
            require("PauseMenu").activeTab = "system"
            App.switchTo("menu")
            return
        end
        
        return -- 创造模式下不执行后面的生存逻辑
    end

    -- === 分支 B: 生存模式逻辑 ===

    -- 1. 商人交互
    if key == "z" and Game.nearMerchant then
        ShopUI.open(Game.nearMerchant)
        return
    end

    -- 2. 快捷栏使用 (1-9, 0)
    -- HUD.keypressed 会解析数字键并使用对应物品
    if HUD.keypressed(key) then
        return 
    end

    -- 3. 打开/关闭 菜单
    if key == "tab" or key == "e" then
        require("PauseMenu").activeTab = "item" -- 默认打开背包
        App.switchTo("menu")
        return
    end

    -- [修改] ESC 逻辑优化
    if key == "escape" then
        -- 1. 如果正在框选或有选中的画笔，先取消这些状态
        if CreativeManager.selection.active or CreativeManager.selectedTile then
            CreativeManager.selection.active = false
            CreativeManager.selectedTile = nil
                if Floats.add then Floats.add("操作已取消", Game.player.x, Game.player.y-60, {1,1,1}) end
        end
        -- 2. 如果当前是空闲状态，才打开系统菜单
        require("PauseMenu").activeTab = "system"
        App.switchTo("menu")
        return
    end
    
    -- 4. 其他调试键 (仅 Debug 开启且非创造模式)
    if App.flags.debug then
        -- 可以在这里加一些临时测试键，比如 K 键自杀测试死亡逻辑
        if key == "k" then
            local Player = require("player")
            Player.takeDamage(99999)
        end
    end
end

function Game.mousemoved(x, y)
    if App.scene == "player" then
        Player.mousemoved(x, y)
    end
end
-- 辅助函数：生成木材掉落
local function dropWood(gx, gy)
    local count = love.math.random(3, 5)
    local tileSize = Game.tileSize
    
    -- 树的中心坐标
    local centerX = gx * tileSize + 16
    local centerY = gy * tileSize + 16

    for i = 1, count do
        -- 直接从树中心生成，Pickup.create 内部会赋予它们向四周炸开的速度
        Pickup.create(centerX, centerY, "wood", 1)
    end
    print("砍树成功！")
end
function Game.mousepressed(x, y, button)
    HUD.mousepressed(x, y, button)
end

return Game
