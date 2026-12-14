local Map = {}

-- === 配置 ===
Map.chunkSize = 64
Map.tileSize = 32
Map.seedX = 0
Map.seedY = 0

-- 1. 加载素材
local tilesetImage = love.graphics.newImage("assets/tiles.png")
tilesetImage:setFilter("nearest", "nearest")
Map.tilesetImage = tilesetImage

-- 素材源大小 (16px) 和 间距 (1px)
Map.sourceSize = 16
Map.padding = 1
-- 绘制时的缩放比例 (16 -> 32)
Map.drawScale = Map.tileSize / Map.sourceSize

-- === 2. 瓦片定义 ===
local T = {
    -- 基础地面
    water = { x=3, y=1 },   -- 纯水面
    
    -- 装饰物
    tree  = { x=13, y=9 },   -- 树
    rock  = { x=56, y=21 },  -- 石头
    flower= { x=30, y=9 },   -- 花
    
    -- 道路
    road  = { x=6, y=1 },  -- 土路（原来的浅色地砖留给室内地板用
    plank = { x=10, y=1 }, -- 木板（木桥桥面用）
    
    -- === 沙地九宫格 ===
    sand_C  = { x=8, y=22 }, -- 中间
    sand_N  = { x=8, y=21 }, -- 上边
    sand_S  = { x=8, y=23 }, -- 下边
    sand_W  = { x=7, y=22 }, -- 左边
    sand_E  = { x=9, y=22 }, -- 右边
    sand_TL = { x=7, y=21 }, -- 左上
    sand_TR = { x=9, y=21 }, -- 右上
    sand_BL = { x=7, y=23 }, -- 左下
    sand_BR = { x=9, y=23 }, -- 右下

    -- === 草地九宫格 ===
    grass_C  = { x=3, y=16 },
    grass_N  = { x=3, y=15 }, 
    grass_S  = { x=3, y=17 }, 
    grass_W  = { x=2, y=16 }, 
    grass_E  = { x=4, y=16 }, 
    grass_TL = { x=2, y=15 }, 
    grass_TR = { x=4, y=15 }, 
    grass_BL = { x=2, y=17 }, 
    grass_BR = { x=4, y=17 }, 
    
    -- === 桥梁 (保留定义供 StructureManager 使用) ===
    bridge_V_L = { x=10, y=20 }, 
    bridge_V_M = { x=11, y=20 }, 
    bridge_V_R = { x=12, y=20 }, 
    
    bridge_H_T = { x=11, y=19 }, 
    bridge_H_M = { x=11, y=20 }, -- 注：这里复用了 V_M，如果是同一张图没问题
    bridge_H_B = { x=11, y=21 }, 
    bridge_center = { x=11, y=20 },
}
Map.T = T 
-- === 3. 生成 Quads ===
Map.quads = {}
local iw, ih = tilesetImage:getDimensions()

local function getQuad(def)
    if not def then return nil end
    local x = def.x * (Map.sourceSize + Map.padding)
    local y = def.y * (Map.sourceSize + Map.padding)
    return love.graphics.newQuad(x, y, Map.sourceSize, Map.sourceSize, iw, ih)
end

for name, def in pairs(T) do
    Map.quads[name] = getQuad(def)
end

-- 渲染层级
Map.layerOrder = { "water", "sand", "grass", "road", "flower", "rock", "tree" }

-- 直接画一块瓦片（给 props / 室内之类"不属于地形网格"的东西用）
function Map.drawTile(name, x, y, scale)
    local q = Map.quads[name]
    if not q then return end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(Map.tilesetImage, q, x, y, 0, scale or Map.drawScale, scale or Map.drawScale)
end

Map.data = {}

-- === 4. 碰撞逻辑 ===
function Map.isSolid(tile)
    if not tile then return false end
    
    -- 基础阻挡
    if tile == "tree" or tile == "rock" or tile == "water" then return true end
    
    -- 桥梁护栏阻挡
    if tile == "bridge_V_L" or tile == "bridge_V_R" then return true end
    if tile == "bridge_H_T" or tile == "bridge_H_B" then return true end
    
    return false
end

-- 获取精确碰撞盒 (用于 Core.lua)
function Map.getTileCollision(tile, gx, gy)
    if not tile then return nil end
    
    -- 全格阻挡
    if tile == "tree" or tile == "rock" or tile == "water" then
        return {x=0, y=0, w=32, h=32}
    end
    
    -- 桥梁半格阻挡 (32x32 映射)
    if tile == "bridge_V_L" then return {x=0, y=0, w=16, h=32} end
    if tile == "bridge_V_R" then return {x=16, y=0, w=16, h=32} end
    if tile == "bridge_H_T" then return {x=0, y=0, w=32, h=16} end
    if tile == "bridge_H_B" then return {x=0, y=16, w=32, h=16} end
    
    return nil
end

-- 辅助：判断是否为陆地 (用于 StructureManager)
function Map.isLand(gx, gy)
    local t = Map.getTile(gx, gy)
    return t ~= "water"
end

-- === 5. 地形生成 (生物群系) ===
function Map.getTile(gx, gy)
    local key = gx .. "," .. gy
    -- 1. 优先读取玩家修改/建筑覆盖
    if Map.data[key] then return Map.data[key] end

    local nx = gx + Map.seedX
    local ny = gy + Map.seedY

    -- 2. 宏观地形 (海拔 + 湿度)
    -- 降低频率到 0.005，让地形更广阔
    local elevation = love.math.noise(nx * 0.005, ny * 0.005) 
    local moisture  = love.math.noise(nx * 0.005 + 1000, ny * 0.005 + 1000)
    
    -- 海洋
    if elevation < 0.35 then 
        return "water" 
    end
    
    -- 陆地细节
    local detail = love.math.noise(nx * 0.1, ny * 0.1)

    -- 道路：低频噪声的窄带，形成一条条弯弯曲曲、无限延伸的土路。
    -- 只落在陆地上，沙漠和草原都有，宽度大约 1–2 格。
    local pathNoise = math.abs(love.math.noise(nx * 0.009 + 4200, ny * 0.009 + 4200) - 0.5)
    if pathNoise < 0.009 then
        return "road"
    end

    -- A. 沙漠 (干燥区)
    if moisture < 0.3 then
        if detail > 0.8 then return "rock" -- 沙漠岩石
        else return "sand" end
        
    -- B. 草原/森林 (湿润区)
    else
        -- 森林 (高湿 + 高细节)
        if moisture > 0.55 and detail < 0.4 then
            return "tree"
        end
        -- 花海
        if detail > 0.85 then return "flower" end
        
        return "grass"
    end
end

function Map.setTile(tx, ty, typeName)
    local key = tx .. "," .. ty
    Map.data[key] = typeName
end

-- === 6. 绘制函数 (自动图块逻辑) ===

-- 辅助：检查某格是否视为"水" (用于判断是否需要画边缘)
local function isWater(tile)
    return tile == "water" or tile == nil
end

-- 辅助：检查某格是否属于同类连接 (用于草地连草地，沙子连沙子)
-- 注意：树、石头、花底下也是草地，所以它们算作 grass 连接
local function checkConnect(tile, targetType)
    if targetType == "grass" then
        return tile == "grass" or tile == "tree" or tile == "rock" or tile == "flower" or tile == "road"
    elseif targetType == "sand" then
        return tile == "sand"
    end
    return tile == targetType
end

-- 该格子的「基础地面」：沙漠垫沙、湿润区垫草。
-- 挖掉石头/树以后要恢复成这个地面，而不是一律写 grass
--（这就是「沙地上的石头挖掉变草地」的根因）。
function Map.groundTypeAt(gx, gy)
    local nx, ny = gx + Map.seedX, gy + Map.seedY
    local moisture = love.math.noise(nx * 0.005 + 1000, ny * 0.005 + 1000)
    if moisture < 0.3 then return "sand" end
    return "grass"
end

-- 兼容旧调用：拿已经加过种子的噪声坐标
local function getGroundType(nx, ny)
    local moisture = love.math.noise(nx * 0.005 + 1000, ny * 0.005 + 1000)
    if moisture < 0.3 then return "sand"
    else return "grass" end
end

-- === 绘制函数 ===
function Map.draw(camX, camY)
    local w, h = love.graphics.getDimensions()
    local w, h = love.graphics.getDimensions()
    local tileSize = Map.tileSize
    
    local startX = math.floor(camX / tileSize) - 1
    local startY = math.floor(camY / tileSize) - 1
    local tilesX = math.ceil(w / tileSize) + 2
    local tilesY = math.ceil(h / tileSize) + 2

    if not Map.mainBatch then
        Map.mainBatch = love.graphics.newSpriteBatch(tilesetImage, 20000, "dynamic")
    end
    Map.mainBatch:clear()

    for j = 0, tilesY do
        for i = 0, tilesX do
            local gx = startX + i
            local gy = startY + j
            
            local tile = Map.getTile(gx, gy)
            
            -- 计算噪声坐标 (用于判断生物群系)
            local nx = gx + Map.seedX
            local ny = gy + Map.seedY
            
            local drawX = math.floor(gx * tileSize - camX)
            local drawY = math.floor(gy * tileSize - camY)

            local function add(quadName)
                if Map.quads[quadName] then
                    Map.mainBatch:add(Map.quads[quadName], drawX, drawY, 0, Map.drawScale, Map.drawScale)
                end
            end

            -- === 第一步：绘制地面层 (Ground Layer) ===
            -- 即使上面有树或石头，下面也得有地
            add("water") -- 最底层水

            local ground = nil
            
            -- 1. 如果本身就是地面
            if tile == "sand" then ground = "sand"
            elseif tile == "grass" then ground = "grass"
            
            -- 2. 如果是物体 (树、石、花、路)，根据群系决定地面
            elseif tile == "rock" or tile == "tree" or tile == "flower" or tile == "road" then
                ground = getGroundType(nx, ny)
            end

            -- 绘制九宫格地面
            if ground then
                local prefix = ground
                -- 简单的自动图块逻辑 (复制之前的逻辑，但 checkConnect 目标明确为 ground)
                local function check(t)
                    -- 如果是同种地面，或者该地面上的物体，都算连接
                    if t == ground then return true end
                    if (t == "tree" or t == "rock" or t == "flower" or t == "road") then
                        -- 检查物体下的地面是否匹配
                        -- 这里为了性能简化：假设物体下的地面与当前一致
                        -- (完美做法是递归调用 getGroundType，但这里假设邻接连贯性)
                        return true 
                    end
                    return false
                end
                
                local nN = check(Map.getTile(gx, gy-1)) and 1 or 0
                local nE = check(Map.getTile(gx+1, gy)) and 2 or 0
                local nS = check(Map.getTile(gx, gy+1)) and 4 or 0
                local nW = check(Map.getTile(gx-1, gy)) and 8 or 0
                
                -- 使用你定义的九宫格 (sand_set / grass_set)
                -- 假设 grass 也有九宫格，如果没有，直接画 grass_C
                if ground == "sand" and T.sand_set then
                    add(T.sand_set[nN + nE + nS + nW])
                elseif ground == "grass" and T.grass_set then
                    -- 如果你在 T 表里定义了 grass_set，用这个
                    add(T.grass_set[nN + nE + nS + nW])
                else
                    -- 默认草地
                    add(ground .. "_C") 
                end
            end

            -- === 第二步：绘制物体层 (Object Layer) ===
            if tile ~= "water" and tile ~= "sand" and tile ~= "grass" then
                add(tile)
            end
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(Map.mainBatch)
end
return Map