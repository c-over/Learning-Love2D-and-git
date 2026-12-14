local CreativeManager = {}
local Map = require("map")
local Coords = require("ui.coords")

-- === 状态 ===
CreativeManager.selectedTile = "grass" -- 当前画笔
CreativeManager.hotbar = {}          -- 快捷栏 (1-9)
CreativeManager.allTiles = {}        -- 素材库列表

-- 框选状态
CreativeManager.selection = {
    active = false,
    startX = 0, startY = 0,
    endX = 0, endY = 0
}

function CreativeManager.init()
    -- 1. 提取所有 Tile Key
    CreativeManager.allTiles = {}
    -- 假设 Map.quads 存储了所有 key
    for k, v in pairs(Map.quads) do
        -- 排除 sand_set 这种 table 类型的集合，只取字符串 key 的单图
        -- 或者如果是 table，取其代表（比如 sand_C）
        if type(v) ~= "table" then
            table.insert(CreativeManager.allTiles, k)
        elseif k == "sand_set" then -- 特殊处理集合
            table.insert(CreativeManager.allTiles, "sand_center") -- 假设你有这个key
        end
    end
    table.sort(CreativeManager.allTiles)
    
    -- 2. 填充快捷栏默认值
    for i = 1, 10 do
        if CreativeManager.allTiles[i] then
            CreativeManager.hotbar[i] = CreativeManager.allTiles[i]
        end
    end
end

-- 导出蓝图
function CreativeManager.exportBlueprint()
    local s = CreativeManager.selection
    
    -- 转换为格子坐标
    local minX = math.min(s.startX, s.endX)
    local maxX = math.max(s.startX, s.endX)
    local minY = math.min(s.startY, s.endY)
    local maxY = math.max(s.startY, s.endY)
    
    local gx1 = math.floor(minX / Map.tileSize)
    local gy1 = math.floor(minY / Map.tileSize)
    local gx2 = math.floor(maxX / Map.tileSize)
    local gy2 = math.floor(maxY / Map.tileSize)
    
    -- 生成 Lua 代码字符串
    local lines = {}
    table.insert(lines, "S.custom_blueprint = {")
    
    for y = gy1, gy2 do
        local rowStr = "    {"
        for x = gx1, gx2 do
            local tile = Map.getTile(x, y)
            if tile and tile ~= "water" then
                rowStr = rowStr .. '"' .. tile .. '", '
            else
                rowStr = rowStr .. "nil, "
            end
        end
        rowStr = rowStr .. "},"
        table.insert(lines, rowStr)
    end
    table.insert(lines, "}")
    
    local finalCode = table.concat(lines, "\n")
    love.system.setClipboardText(finalCode)
    return "蓝图已复制 ("..(gx2-gx1+1).."x"..(gy2-gy1+1)..")"
end

return CreativeManager