-- StructureManager.lua
-- 建筑模板来自 data/structures.json（"." 表示空格子），这里只负责「挑位置 + 写进 Map.data」。
local StructureManager = {}
local Map = require("map")
local json = require("dkjson")

local function loadStructureData()
    local content = love.filesystem.read("data/structures.json")
    if not content then
        print("[StructureManager] 缺少 data/structures.json，不会生成建筑")
        return { sector = {}, types = {} }
    end
    local decoded, _, err = json.decode(content)
    if type(decoded) ~= "table" then
        print("[StructureManager] data/structures.json 解析失败: " .. tostring(err))
        return { sector = {}, types = {} }
    end
    return decoded
end

local STRUCTURE_DATA = loadStructureData()

-- 数据 -> 模板表；"." 变成 nil（空格子不写地形）
local Structures = {}
local typeList = {}
for _, entry in ipairs(STRUCTURE_DATA.types or {}) do
    if entry.name and type(entry.template) == "table" then
        local rows = {}
        for r, row in ipairs(entry.template) do
            rows[r] = {}
            for c, tile in ipairs(row) do
                rows[r][c] = (tile ~= ".") and tile or nil
            end
        end
        Structures[entry.name] = rows
        -- placeInWorld = false 的模板只供手工放置（例如路牌），不参与随机生成，
        -- 这样世界分布与旧版完全一致
        if entry.placeInWorld ~= false then
            table.insert(typeList, entry.name)
        end
    end
end

-- [新增] 记录已生成的建筑列表 {name, gx, gy}
-- 用于 Debug 查找真实存在的建筑
StructureManager.history = {}
StructureManager.data = STRUCTURE_DATA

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

    local sector = STRUCTURE_DATA.sector or {}
    local sectorSize = sector.size or 100
    local margin = sector.margin or 10
    local spawnChance = sector.spawnChance or 0.8

    local startSecX = math.floor((centerX - radius) / sectorSize)
    local endSecX   = math.floor((centerX + radius) / sectorSize)
    local startSecY = math.floor((centerY - radius) / sectorSize)
    local endSecY   = math.floor((centerY + radius) / sectorSize)
    
    print("=== 开始生成世界建筑 ===")
    if #typeList == 0 then
        print("[StructureManager] 数据里没有任何建筑类型，跳过生成")
        return
    end

    local totalCount = 0
    local stats = {}
    for _, name in ipairs(typeList) do stats[name] = 0 end

    for sy = startSecY, endSecY do
        for sx = startSecX, endSecX do
            local seed = Map.seedX + sx * 12345 + sy * 67890
            local rng = love.math.newRandomGenerator(seed)
            
            if rng:random() < spawnChance then
                -- 只从数据里声明的类型里挑（顺序即数据顺序，保证同一个种子生成同一张图）
                local typeName = typeList[rng:random(#typeList)]

                local tx = sx * sectorSize + rng:random(margin, sectorSize - margin)
                local ty = sy * sectorSize + rng:random(margin, sectorSize - margin)
                
                if StructureManager.place(typeName, tx, ty) then
                    totalCount = totalCount + 1
                    -- 记录统计
                    stats[typeName] = (stats[typeName] or 0) + 1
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