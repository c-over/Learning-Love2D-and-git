-- systems/teleport.lua
-- 传送规则层：锚点容量、放置、落点安全化、扣蓝。
--
-- 界面（ui/world_map.lua）只负责「显示地图 + 收集点击」，真正的判定都在这里，
-- 所以调试、物品使用、魔法三种入口走的是同一套规则。
--
-- 数据：Config.data.anchors = { {x=, y=}, ... }（像素坐标，systems/save.lua 有 schema）
--       data/magic.json 的 "6" = 传送术（mp 就是单次传送的消耗）
local Config = require("config")
local Player = require("player")
local Exploration = require("systems.exploration")

local Teleport = {}

Teleport.SPELL_ID = 6          -- data/magic.json 里的传送术
Teleport.BASE_ANCHORS = 1      -- 1 级时能放几个锚点
Teleport.LEVEL_PER_ANCHOR = 3  -- 之后每 3 级 +1
Teleport.MAX_ANCHORS = 8       -- 再高也封顶

-- 表现层钩子：规则不认识特效，由 main.lua 把它们接到 ui/fx.lua。
-- 留成 nil 时规则照常工作（冒烟测试里可以不装特效）。
Teleport.onTeleport = nil      -- (fromX, fromY, toX, toY)
Teleport.onPlaceAnchor = nil   -- (x, y)

-- 魔法定义（从 MagicManager 拿，避免两处写死 mp）
function Teleport.spell()
    local MagicManager = require("MagicManager")
    return MagicManager.get(Teleport.SPELL_ID)
end

function Teleport.cost()
    local def = Teleport.spell()
    return (def and def.mp) or 0
end

------------------------------------------------------------------------
-- 锚点
------------------------------------------------------------------------
function Teleport.maxAnchors(level)
    level = level or (Player.data.level or 1)
    local n = Teleport.BASE_ANCHORS + math.floor(math.max(0, level - 1) / Teleport.LEVEL_PER_ANCHOR)
    return math.min(n, Teleport.MAX_ANCHORS)
end

function Teleport.anchors()
    Config.data.anchors = Config.data.anchors or {}
    return Config.data.anchors
end

function Teleport.count()
    return #Teleport.anchors()
end

-- 还能不能放：满了就给一句带数字的原因
function Teleport.canPlace()
    local have, max = Teleport.count(), Teleport.maxAnchors()
    if have >= max then
        return false, ("锚点已满（%d/%d），升到 %d 级可再解锁一个"):format(have, max, Teleport.nextAnchorLevel())
    end
    return true
end

-- 下一个锚点要靠多少级
function Teleport.nextAnchorLevel()
    local level = Player.data.level or 1
    if Teleport.maxAnchors(level) >= Teleport.MAX_ANCHORS then return level end
    for lv = level + 1, 999 do
        if Teleport.maxAnchors(lv) > Teleport.maxAnchors(level) then return lv end
    end
    return level
end

-- 锚点水晶现在是真的摆在世界里的，所以不能放在玩家脚下（会把人卡住）。
-- 规则：朝玩家面朝的方向让出一格，对齐到格子坐标；那一格必须能站人。
function Teleport.anchorCell()
    local Core = require("core")
    local ts = 32
    local px, py = Player.data.x or 0, Player.data.y or 0
    local pw, ph = Player.data.w or 16, Player.data.h or 20
    local dir = (Player.data.anim and Player.data.anim.dir) or "down"

    local fx, fy = 0, 1
    if dir == "up" then fx, fy = 0, -1
    elseif dir == "left" then fx, fy = -1, 0
    elseif dir == "right" then fx, fy = 1, 0 end

    local pgx, pgy = math.floor(px / ts), math.floor(py / ts)

    -- 先看正前方一格，再看左右、后面；都不行就往外扩一圈（身边围满东西时也能放）
    local candidates = {}
    for r = 1, 2 do
        for dx = -r, r do
            for dy = -r, r do
                if math.max(math.abs(dx), math.abs(dy)) == r then
                    candidates[#candidates + 1] = { dx = dx, dy = dy,
                        score = (dx * fx + dy * fy) * 2 - r * 0.5 }
                end
            end
        end
    end
    table.sort(candidates, function(a, b) return a.score > b.score end)

    for _, c in ipairs(candidates) do
        local gx, gy = pgx + c.dx, pgy + c.dy
        local box = { x = gx * ts + 9, y = gy * ts + 12, w = 14, h = 18 }
        local overlapsPlayer = px < box.x + box.w and px + pw > box.x
            and py < box.y + box.h and py + ph > box.y
        if not Core.isSolidTile(gx, gy) and not overlapsPlayer then
            return gx * ts, gy * ts
        end
    end
    return nil, nil
end

function Teleport.placeAnchor(x, y)
    local ok, msg = Teleport.canPlace()
    if not ok then return false, msg end

    local anchors = Teleport.anchors()
    local ax, ay = x, y
    if not ax or not ay then ax, ay = Teleport.anchorCell() end
    if not ax or not ay then return false, "附近没有能放锚点的空地" end
    table.insert(anchors, { x = ax, y = ay })
    Config.save()

    if Teleport.onPlaceAnchor then Teleport.onPlaceAnchor(ax, ay) end

    return true, ("锚点已放置（%d/%d）"):format(#anchors, Teleport.maxAnchors())
end

function Teleport.removeAnchor(index)
    local anchors = Teleport.anchors()
    if not anchors[index] then return false, "没有这个锚点" end
    table.remove(anchors, index)
    Config.save()
    return true, ("锚点已移除（%d/%d）"):format(#anchors, Teleport.maxAnchors())
end

------------------------------------------------------------------------
-- 出生点
------------------------------------------------------------------------
function Teleport.spawn()
    local sx, sy = Config.getRespawn()
    if sx and sy then return sx, sy end
    return 0, 0
end

------------------------------------------------------------------------
-- 传送
------------------------------------------------------------------------
-- opts.free      不扣蓝、不限可见区域（调试用）
-- opts.noSave    不写档（测试用）
function Teleport.teleportTo(x, y, opts)
    opts = opts or {}
    if not x or not y then return false, "没有目标坐标" end

    local cost = Teleport.cost()
    if not opts.free then
        if (Player.data.mp or 0) < cost then
            return false, ("法力不足：传送需要 %d MP（当前 %d）"):format(cost, Player.data.mp or 0)
        end
    end

    -- 落点安全化：目标可能在树、水里，往里推一格找空地
    local Core = require("core")
    local Game = require("game")
    local tileSize = (Game and Game.tileSize) or 32
    local safeX, safeY = Core.findSpawnPoint(x, y, 24)

    if not opts.free and cost > 0 then
        Player.data.mp = math.max(0, (Player.data.mp or 0) - cost)
    end

    local fromX, fromY = Player.data.x, Player.data.y
    Player.data.x, Player.data.y = safeX, safeY
    Exploration.revealAround(safeX, safeY, tileSize, 2)

    if not opts.noSave then Config.save() end

    if Teleport.onTeleport then Teleport.onTeleport(fromX, fromY, safeX, safeY) end

    return true, ("已传送（%d, %d）"):format(math.floor(safeX), math.floor(safeY)), safeX, safeY
end

return Teleport
