-- world/props.lua
-- 世界里的「大件」：村庄房屋、木桥、天然传送水晶。
--
-- 这些东西不适合写进 1 格 1 格的 tiles 模板（房子有 72×92、桥要跨水），
-- 所以各自作为一个 prop 存在：自己画自己、自己提供碰撞格子。
--
-- 生成和地图一样是「按扇区、按种子」的：同一个坐标永远生成同一个村庄，
-- 玩家走到哪里就补哪块（Props.ensureAround），所以是无限延伸的。
local Map = require("map")
local Crystal = require("world.crystal")

local Props = {}

Props.sectorSize = 96     -- 一个扇区 96 格
Props.viewRadius = 2      -- 以玩家为中心补 2 个扇区（约 200 格）
Props.keepRadius = 3      -- 超过 3 个扇区就回收

Props.list = {}
Props.sectors = {}
Props.solidTiles = {}

local houseImage, houseQuads

local function ensureImages()
    if houseImage then return end
    houseImage = love.graphics.newImage("assets/Objects/House.png")
    houseImage:setFilter("nearest", "nearest")
    -- House.png 里有两栋完整的房子（按 alpha 包围盒量的，两栋高度不一样）
    houseQuads = {
        love.graphics.newQuad(4, 3, 72, 86, houseImage:getDimensions()),
        love.graphics.newQuad(148, 3, 72, 95, houseImage:getDimensions()),
    }
end

local function key(sx, sy)
    return sx .. "," .. sy
end

local function markSolid(gx, gy)
    Props.solidTiles[gx .. "," .. gy] = true
end

local function clearSolid()
    Props.solidTiles = {}
end

-- 整格阻挡只用于「别在这里刷怪 / 别把传送落点选进来」；
-- 真正挡住玩家走路的是每个 prop 自带的像素碰撞盒（见 Props.isBlocked），
-- 这样贴图多大、箱子就多大，不会出现「人卡在半空」或者「贴着墙走不动」。
function Props.isTileBlocked(gx, gy)
    return Props.solidTiles[gx .. "," .. gy] == true
end

function Props.isBlocked(x, y, w, h)
    for _, p in ipairs(Props.list) do
        local b = p.box
        if b and x < b.x + b.w and x + w > b.x and y < b.y + b.h and y + h > b.y then
            return true
        end
    end
    return false
end

function Props.clear()
    Props.list = {}
    Props.sectors = {}
    clearSolid()
end

------------------------------------------------------------------------
-- 村庄
------------------------------------------------------------------------
local VILLAGE_W, VILLAGE_H = 11, 11

local function areaIsLand(gx, gy, w, h)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            if Map.getTile(gx + x, gy + y) == "water" then return false end
        end
    end
    return true
end

local function addHouse(gx, gy, rng)
    -- 3×3 格占地（实心格用于「不刷怪」），房子贴图 72 宽，
    -- 所以横向要摆在 3 格块的中心（gx*32+48），否则整栋房子会偏左半格。
    for y = 0, 2 do
        for x = 0, 2 do
            Map.setTile(gx + x, gy + y, "grass")
            markSolid(gx + x, gy + y)
        end
    end
    local variant = rng and rng:random(1, 2) or 1
    local quad = houseQuads[variant]
    local heights = { 86, 95 }
    local w, h = 72, heights[variant]
    local cx = gx * 32 + 48      -- 3 格块中心，贴图左右对称压在格子上
    local base = (gy + 3) * 32   -- 底边贴齐格子下沿
    table.insert(Props.list, {
        kind = "house",
        x = cx,
        y = base,
        w = w,
        h = h,
        quad = quad,
        -- 碰撞盒 = 贴图实际占的矩形（屋顶也算），走不进房子，也走不到屋顶上
        box = { x = cx - w / 2, y = base - h, w = w, h = h },
    })
end

local function addCrystal(gx, gy)
    Map.setTile(gx, gy, "grass")
    markSolid(gx, gy)
    table.insert(Props.list, {
        kind = "crystal",
        gx = gx, gy = gy,
        x = gx * 32 + 16,
        y = gy * 32 + 30,
        size = 36,
        -- 晶体本体不大，只挡中间一小块，绕着走不会卡住
        box = { x = gx * 32 + 9, y = gy * 32 + 12, w = 14, h = 18 },
    })
end

local function makeVillage(sx, sy, rng)
    for _ = 1, 8 do
        local gx = sx * Props.sectorSize + rng:random(10, Props.sectorSize - VILLAGE_W - 10)
        local gy = sy * Props.sectorSize + rng:random(10, Props.sectorSize - VILLAGE_H - 10)
        if areaIsLand(gx, gy, VILLAGE_W, VILLAGE_H) then
            -- 1. 整平：村庄范围内铺草，边缘一圈铺路
            for y = 0, VILLAGE_H - 1 do
                for x = 0, VILLAGE_W - 1 do
                    local edge = (x == 0 or y == 0 or x == VILLAGE_W - 1 or y == VILLAGE_H - 1)
                    Map.setTile(gx + x, gy + y, edge and "road" or "grass")
                end
            end
            -- 2. 十字街
            for x = 1, VILLAGE_W - 2 do Map.setTile(gx + x, gy + 6, "road") end
            for y = 1, VILLAGE_H - 2 do Map.setTile(gx + 5, gy + y, "road") end

            -- 3. 上下各两栋房子，中间留出十字街和水晶
            addHouse(gx + 2, gy + 1, rng)
            addHouse(gx + 6, gy + 1, rng)
            addHouse(gx + 2, gy + 7, rng)
            addHouse(gx + 6, gy + 7, rng)

            -- 4. 村子中心放天然传送水晶
            addCrystal(gx + 5, gy + 5)

            -- 5. 草地里点几簇花，别让村子空得像工地
            for _ = 1, 8 do
                local fx = gx + rng:random(1, VILLAGE_W - 2)
                local fy = gy + rng:random(1, VILLAGE_H - 2)
                if Map.getTile(fx, fy) == "grass" then Map.setTile(fx, fy, "flower") end
            end

            return true
        end
    end
    return false
end

------------------------------------------------------------------------
-- 木桥：找一段跨得过去的窄水，架一条桥面
------------------------------------------------------------------------
local function addBridge(gx, gy, axis, length)
    local ts = 32
    local w, h
    if axis == "v" then
        w, h = ts, length * ts
    else
        w, h = length * ts, ts
    end
    table.insert(Props.list, {
        kind = "bridge",
        axis = axis,
        gx = gx, gy = gy,
        x = gx * ts, y = gy * ts,
        w = w, h = h,
        tiles = length,
    })

    -- 桥两端的陆地铺路，看起来像一条路从桥上穿过去
    if axis == "v" then
        Map.setTile(gx, gy - 1, "road")
        Map.setTile(gx, gy + length, "road")
    else
        Map.setTile(gx - 1, gy, "road")
        Map.setTile(gx + length, gy, "road")
    end
    return true
end

-- 桥要跨过一段水：噪音地形里的水往往又宽又碎，所以不要求"窄水"，
-- 而是采几个点、量出各自的水宽，挑最短的那条架桥（实在没有合适的就跳过）。
local MAX_BRIDGE = 30

local function makeBridge(sx, sy, rng)
    local size = Props.sectorSize
    local cands = {}
    for _ = 1, 40 do
        local gx = sx * size + rng:random(5, size - 5)
        local gy = sy * size + rng:random(5, size - 5)
        if Map.getTile(gx, gy) == "water" then
            -- 横向水宽
            local hx0, hx1 = gx, gx
            while Map.getTile(hx0 - 1, gy) == "water" and hx1 - hx0 < MAX_BRIDGE do hx0 = hx0 - 1 end
            while Map.getTile(hx1 + 1, gy) == "water" and hx1 - hx0 < MAX_BRIDGE do hx1 = hx1 + 1 end
            local hlen = hx1 - hx0 + 1
            if hlen >= 2 and hlen <= MAX_BRIDGE
                and Map.getTile(hx0 - 1, gy) ~= "water" and Map.getTile(hx1 + 1, gy) ~= "water" then
                cands[#cands + 1] = { axis = "h", gx = hx0, gy = gy, len = hlen }
            end

            -- 纵向水宽
            local vy0, vy1 = gy, gy
            while Map.getTile(gx, vy0 - 1) == "water" and vy1 - vy0 < MAX_BRIDGE do vy0 = vy0 - 1 end
            while Map.getTile(gx, vy1 + 1) == "water" and vy1 - vy0 < MAX_BRIDGE do vy1 = vy1 + 1 end
            local vlen = vy1 - vy0 + 1
            if vlen >= 2 and vlen <= MAX_BRIDGE
                and Map.getTile(gx, vy0 - 1) ~= "water" and Map.getTile(gx, vy1 + 1) ~= "water" then
                cands[#cands + 1] = { axis = "v", gx = gx, gy = vy0, len = vlen }
            end
        end
    end

    -- 按最短优先试（短桥好看，也最可能是真正的「小河/窄水」）
    table.sort(cands, function(a, b) return a.len < b.len end)
    for _, c in ipairs(cands) do
        if addBridge(c.gx, c.gy, c.axis, c.len) then return true end
    end
    return false
end

------------------------------------------------------------------------
-- 扇区生成
------------------------------------------------------------------------
local function generateSector(sx, sy)
    ensureImages()
    local seed = (Map.seedX or 0) * 31 + (Map.seedY or 0) * 17
        + sx * 7919 + sy * 104729 + 131
    local rng = love.math.newRandomGenerator(seed)

    if rng:random() < 0.55 then
        makeVillage(sx, sy, rng)
    end
    if rng:random() < 0.8 then
        makeBridge(sx, sy, rng)
    end

    return true
end

function Props.ensureAround(px, py)
    local ts = 32
    local size = Props.sectorSize
    local csx = math.floor(px / ts / size)
    local csy = math.floor(py / ts / size)

    for sy = csy - Props.viewRadius, csy + Props.viewRadius do
        for sx = csx - Props.viewRadius, csx + Props.viewRadius do
            local k = key(sx, sy)
            if not Props.sectors[k] then
                Props.sectors[k] = true
                generateSector(sx, sy)
            end
        end
    end

    -- 走远了就回收（再回来时按同一种子重新生成，所以看起来不变）
    local keepSq = (Props.keepRadius * size) ^ 2
    for i = #Props.list, 1, -1 do
        local p = Props.list[i]
        local gx = math.floor(p.x / ts)
        local gy = math.floor(p.y / ts)
        local dx = (gx - math.floor(px / ts))
        local dy = (gy - math.floor(py / ts))
        if dx * dx + dy * dy > keepSq then
            local pcsx = math.floor(gx / size)
            local pcsy = math.floor(gy / size)
            Props.sectors[key(pcsx, pcsy)] = nil
            table.remove(Props.list, i)
        end
    end
end

------------------------------------------------------------------------
-- 查询
------------------------------------------------------------------------
function Props.isOnBridge(x, y, w, h)
    for _, p in ipairs(Props.list) do
        if p.kind == "bridge" then
            if x < p.x + p.w + 2 and x + w > p.x - 2 and y < p.y + p.h + 2 and y + h > p.y - 2 then
                return true
            end
        end
    end
    return false
end

function Props.nearestCrystal(px, py, range)
    local best, bestD
    for _, p in ipairs(Props.list) do
        if p.kind == "crystal" then
            local d = math.sqrt((p.x - px) ^ 2 + (p.y - 20 - py) ^ 2)
            if (not range or d <= range) and (not bestD or d < bestD) then
                best, bestD = p, d
            end
        end
    end
    return best, bestD
end

-- 另一个离 (px,py) 最远/最近的天然水晶（水晶之间互传用）
function Props.otherCrystal(p, px, py)
    local best, bestD
    for _, q in ipairs(Props.list) do
        if q.kind == "crystal" and q ~= p then
            local d = math.sqrt((q.x - px) ^ 2 + (q.y - py) ^ 2)
            if not bestD or d < bestD then best, bestD = q, d end
        end
    end
    return best
end

function Props.crystals()
    local out = {}
    for _, p in ipairs(Props.list) do
        if p.kind == "crystal" then out[#out + 1] = p end
    end
    return out
end

function Props.houses()
    local out = {}
    for _, p in ipairs(Props.list) do
        if p.kind == "house" then out[#out + 1] = p end
    end
    return out
end

-- 传送落点：找水晶周围第一个能站人的格子（水晶本身是实心格，直接传进去会被推走）
function Props.landingNear(c)
    if not c then return nil end
    local ts = 32
    local Player = require("player")
    local Core = require("core")
    local w = (Player.data and Player.data.w) or 16
    local h = (Player.data and Player.data.h) or 20

    local gx, gy = math.floor(c.x / ts), math.floor(c.y / ts)
    local order = { { 0, 1 }, { 1, 0 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }
    for _, d in ipairs(order) do
        local tx, ty = gx + d[1], gy + d[2]
        local px, py = tx * ts + (ts - w) / 2, ty * ts + (ts - h) / 2
        if not Core.isSolidTile(tx, ty) and Core.isPositionSafe(px, py, w, h) then
            return px, py
        end
    end
    return nil
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
local RAIL = { 0.38, 0.25, 0.16 }
local POST = { 0.28, 0.18, 0.11 }
local DECK = { 0.62, 0.44, 0.27 }
local DECK_SEAM = { 0.45, 0.30, 0.18 }
local DECK_EDGE = { 0.72, 0.55, 0.36 }

-- 桥面：一整块木板底色 + 每 8px 一道缝（横向桥竖缝、纵向桥横缝），
-- 直接用 tiles.png 的木板瓦片会有透明缝、把水漏出来，所以干脆画出来。
local function drawDeck(x, y, axis)
    love.graphics.setColor(DECK)
    love.graphics.rectangle("fill", x, y, 32, 32)

    love.graphics.setColor(DECK_SEAM)
    if axis == "v" then
        for i = 1, 3 do
            love.graphics.rectangle("fill", x, y + i * 8 - 1, 32, 2)
        end
    else
        for i = 1, 3 do
            love.graphics.rectangle("fill", x + i * 8 - 1, y, 2, 32)
        end
    end

    -- 桥面两侧一点点亮边，板子看起来有厚度
    love.graphics.setColor(DECK_EDGE)
    if axis == "v" then
        love.graphics.rectangle("fill", x, y, 2, 32)
        love.graphics.rectangle("fill", x + 30, y, 2, 32)
    else
        love.graphics.rectangle("fill", x, y, 32, 2)
        love.graphics.rectangle("fill", x, y + 30, 32, 2)
    end
end

function Props.drawGround(camX, camY)
    ensureImages()
    local ts = 32
    for _, p in ipairs(Props.list) do
        if p.kind == "bridge" then
            if p.axis == "v" then
                for i = 0, p.tiles - 1 do
                    drawDeck(p.x - camX, p.y + i * ts - camY, "v")
                end
            else
                for i = 0, p.tiles - 1 do
                    drawDeck(p.x + i * ts - camX, p.y - camY, "h")
                end
            end

            -- 护栏：沿着桥的长边两条深色木条，两端各两根栏杆柱
            love.graphics.setColor(RAIL)
            if p.axis == "v" then
                love.graphics.rectangle("fill", p.x - camX - 3, p.y - camY, 3, p.tiles * ts)
                love.graphics.rectangle("fill", p.x + ts - camX, p.y - camY, 3, p.tiles * ts)
            else
                love.graphics.rectangle("fill", p.x - camX, p.y - camY - 3, p.tiles * ts, 3)
                love.graphics.rectangle("fill", p.x - camX, p.y + ts - camY, p.tiles * ts, 3)
            end

            love.graphics.setColor(POST)
            local ex, ey = p.x, p.y
            if p.axis == "v" then
                love.graphics.rectangle("fill", ex - camX - 4, ey - camY - 4, 6, 6)
                love.graphics.rectangle("fill", ex + ts - camX - 2, ey - camY - 4, 6, 6)
                love.graphics.rectangle("fill", ex - camX - 4, ey + p.tiles * ts - camY - 2, 6, 6)
                love.graphics.rectangle("fill", ex + ts - camX - 2, ey + p.tiles * ts - camY - 2, 6, 6)
            else
                love.graphics.rectangle("fill", ex - camX - 4, ey - camY - 4, 6, 6)
                love.graphics.rectangle("fill", ex - camX - 4, ey + ts - camY - 2, 6, 6)
                love.graphics.rectangle("fill", ex + p.tiles * ts - camX - 2, ey - camY - 4, 6, 6)
                love.graphics.rectangle("fill", ex + p.tiles * ts - camX - 2, ey + ts - camY - 2, 6, 6)
            end
            love.graphics.setColor(1, 1, 1, 1)
        end
    end
end

function Props.drawBuildings(camX, camY)
    ensureImages()
    for _, p in ipairs(Props.list) do
        if p.kind == "house" then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(houseImage, p.quad,
                p.x - p.w / 2 - camX, p.y - p.h - camY)
        end
    end
end

function Props.drawCrystals(camX, camY)
    for _, p in ipairs(Props.list) do
        if p.kind == "crystal" then
            Crystal.draw(p.x - camX, p.y - camY, p.size, { color = { 0.32, 0.92, 0.72 }, glow = 1.1 })
        end
    end
    love.graphics.setColor(1, 1, 1)
end

return Props
