-- world/anchors.lua
-- 世界里「玩家自己放的锚点水晶」：显示 + 碰撞 + 供地图/传送查询。
--
-- 数据还是 Config.data.anchors（systems/save.lua 的 schema 里就是 {x=, y=}），
-- 但这里把它当成「格子左上角」来用：一放就对齐到格子，画在格子中心，
-- 碰撞也按格子算，这样存档两边都读得懂（老档里的像素坐标会被 floor 成格子）。
local Config = require("config")
local Crystal = require("world.crystal")

local Anchors = {}

Anchors.tileSize = 32

local function tileOf(a)
    local ts = Anchors.tileSize
    return math.floor((a.x or 0) / ts), math.floor((a.y or 0) / ts)
end

function Anchors.list()
    Config.data.anchors = Config.data.anchors or {}
    return Config.data.anchors
end

function Anchors.count()
    return #Anchors.list()
end

-- 晶体占的格子：底部一小块实心，其余是视觉
local function boxOf(gx, gy)
    local ts = Anchors.tileSize
    return { x = gx * ts + 9, y = gy * ts + 12, w = 14, h = 18 }
end

function Anchors.isTileBlocked(gx, gy)
    for _, a in ipairs(Anchors.list()) do
        local ax, ay = tileOf(a)
        if ax == gx and ay == gy then return true end
    end
    return false
end

function Anchors.isBlocked(x, y, w, h)
    for _, a in ipairs(Anchors.list()) do
        local ax, ay = tileOf(a)
        local b = boxOf(ax, ay)
        if x < b.x + b.w and x + w > b.x and y < b.y + b.h and y + h > b.y then
            return true
        end
    end
    return false
end

-- 离玩家最近的锚点（用于提示/交互预留）
function Anchors.nearest(px, py, range)
    local best, bestD
    for _, a in ipairs(Anchors.list()) do
        local ax, ay = tileOf(a)
        local cx, cy = ax * Anchors.tileSize + 16, ay * Anchors.tileSize + 22
        local d = math.sqrt((cx - px) ^ 2 + (cy - py) ^ 2)
        if (not range or d <= range) and (not bestD or d < bestD) then
            best, bestD = a, d
        end
    end
    return best, bestD
end

function Anchors.draw(camX, camY)
    for _, a in ipairs(Anchors.list()) do
        local ax, ay = tileOf(a)
        local wx = ax * Anchors.tileSize + 16 - (camX or 0)
        local wy = ay * Anchors.tileSize + 30 - (camY or 0)
        Crystal.draw(wx, wy, 30, { color = { 0.62, 0.8, 1 }, glow = 1 })
    end
    love.graphics.setColor(1, 1, 1)
end

return Anchors
