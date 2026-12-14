-- systems/exploration.lua
-- 「走过的地方」记录（地图传送的可见区域就靠它）。
--
-- 只按格子块记录，不逐格记：玩家每走过一个 CELL_TILES×CELL_TILES 的街区就写一条 "cx,cy"。
-- 这样存档里是一串短字符串，体量可控；地图界面按块判断该块里的格子是否可见。
-- 数据存在 Config.data.visited（systems/save.lua 里有对应 schema）。
local Config = require("config")

local Exploration = {}

Exploration.CELL_TILES = 8   -- 每个记录块覆盖 8×8 个格子（默认 32px → 256px）

local visited = {}           -- "cx,cy" -> true
local ready = false

local function keyOf(cx, cy)
    return cx .. "," .. cy
end

-- 从 Config.data.visited 重建索引（读档后、换档后都要调一次）
function Exploration.reset()
    visited = {}
    ready = true
    for _, k in ipairs(Config.data.visited or {}) do
        if type(k) == "string" then visited[k] = true end
    end
end

local function ensure()
    if not ready then Exploration.reset() end
end

function Exploration.cellAt(px, py, tileSize)
    local size = (tileSize or 32) * Exploration.CELL_TILES
    return math.floor((px or 0) / size), math.floor((py or 0) / size)
end

function Exploration.isCellVisited(cx, cy)
    ensure()
    return visited[keyOf(cx, cy)] == true
end

-- 格子坐标是否可见（地图界面按格子问，这里换算成块）
function Exploration.isTileVisited(gx, gy)
    local c = Exploration.CELL_TILES
    return Exploration.isCellVisited(math.floor(gx / c), math.floor(gy / c))
end

function Exploration.markCell(cx, cy)
    ensure()
    local k = keyOf(cx, cy)
    if visited[k] then return false end

    visited[k] = true
    Config.data.visited = Config.data.visited or {}
    table.insert(Config.data.visited, k)
    return true
end

-- 记录一条像素坐标所在地块；返回是否新开了一块（调用方可以据此决定要不要顺手存盘）
function Exploration.markPixel(px, py, tileSize)
    local cx, cy = Exploration.cellAt(px, py, tileSize)
    return Exploration.markCell(cx, cy)
end

-- 传送落地 / 首次进图时把周围一圈点亮，避免落在全黑区域里
function Exploration.revealAround(px, py, tileSize, radius)
    local cx, cy = Exploration.cellAt(px, py, tileSize)
    radius = radius or 1
    local changed = false
    for dy = -radius, radius do
        for dx = -radius, radius do
            changed = Exploration.markCell(cx + dx, cy + dy) or changed
        end
    end
    return changed
end

function Exploration.count()
    ensure()
    local n = 0
    for _ in pairs(visited) do n = n + 1 end
    return n
end

return Exploration
