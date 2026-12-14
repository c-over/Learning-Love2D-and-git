local StructureManager = {}
local Structures = require("data.structures")
local Map = require("map")

-- [新增] 记录已生成的建筑列表 {name, gx, gy}
-- 用于 Debug 查找真实存在的建筑
StructureManager.history = {}

-- 尝试在指定位置生成建筑
function StructureManager.place(name, gx, gy)
    local template = Structures[name]
    if not template then return end
    
    local height = #template
    local width = #template[1]
    
    -- 1. 检查区域是否合法 (必须全在陆地上)
    -- 检查四个角
    if not Map.isLand(gx, gy) or 
       not Map.isLand(gx + width - 1, gy) or 
       not Map.isLand(gx, gy + height - 1) or 
       not Map.isLand(gx + width - 1, gy + height - 1) then
        return false -- 地形不合适，取消生成
    end
    
    -- 2. 写入 Map.data
    for r = 1, height do
        for c = 1, width do
            local tile = template[r][c]
            if tile then
                Map.setTile(gx + c - 1, gy + r - 1, tile)
            end
        end
    end
    
    -- [关键修复] 只有生成成功才记录到历史
    table.insert(StructureManager.history, {
        name = name,
        gx = gx,
        gy = gy,
        w = width,
        h = height
    })
    
    -- print("生成建筑成功: " .. name .. " @ " .. gx .. "," .. gy)
    return true
end

-- 全局生成器
function StructureManager.generateWorldPoints(centerX, centerY, radius)
    StructureManager.history = {}
    
    local sectorSize = 100
    local startSecX = math.floor((centerX - radius) / sectorSize)
    local endSecX   = math.floor((centerX + radius) / sectorSize)
    local startSecY = math.floor((centerY - radius) / sectorSize)
    local endSecY   = math.floor((centerY + radius) / sectorSize)
    
    print("=== 开始生成世界建筑 ===")
    local totalCount = 0
    
    -- [新增] 统计表
    local stats = {
        well = 0,
        small_house = 0,
        ruins = 0
        -- 如果有新建筑类型，会自动统计
    }
    
    for sy = startSecY, endSecY do
        for sx = startSecX, endSecX do
            local seed = Map.seedX + sx * 12345 + sy * 67890
            local rng = love.math.newRandomGenerator(seed)
            
            if rng:random() < 0.8 then
                local types = {"well", "small_house", "ruins"}
                local type = types[rng:random(#types)]
                
                local tx = sx * sectorSize + rng:random(10, sectorSize - 10)
                local ty = sy * sectorSize + rng:random(10, sectorSize - 10)
                
                if StructureManager.place(type, tx, ty) then
                    totalCount = totalCount + 1
                    -- 记录统计
                    stats[type] = (stats[type] or 0) + 1
                end
            end
        end
    end
    
    print("世界生成完毕，总计: " .. totalCount)
    -- 打印详细统计
    for type, count in pairs(stats) do
        print(string.format("   - %s: %d 个", type, count))
    end
    print("=========================")
end

-- [修改] 支持按类型筛选 (targetName 可选)
function StructureManager.findNearest(centerX, centerY, targetName)
    local nearestDist = math.huge
    local target = nil
    
    for _, struct in ipairs(StructureManager.history) do
        -- [新增] 如果指定了类型，必须匹配
        if targetName == nil or struct.name == targetName then
            local dx = struct.gx - centerX
            local dy = struct.gy - centerY
            local dist = dx*dx + dy*dy
            
            if dist < nearestDist then
                nearestDist = dist
                target = struct
            end
        end
    end
    
    return target -- 直接返回结构体对象
end

return StructureManager