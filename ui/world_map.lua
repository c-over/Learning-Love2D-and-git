-- ui/world_map.lua
-- 世界地图界面（按 M / 用传送术 时的那个「传送地图」）。
--
-- 职责：只画地图、收点击；能不能传、扣多少蓝、锚点上限全在 systems/teleport.lua。
-- 可见区域来自 systems/exploration.lua（只显示走过的地块）；调试状态下全图可见并可点任意位置。
local App = require("core.app")
local Coords = require("ui.coords")
local Player = require("player")
local Teleport = require("systems.teleport")
local Exploration = require("systems.exploration")
local StoryManager = require("StoryManager")

local WorldMap = {}

WorldMap.open = false
WorldMap.message = nil
WorldMap.messageTimer = 0

-- 缩放档位：每格多少虚拟像素
local SCALES = { 4, 6, 8, 12, 16 }
WorldMap.scaleIndex = 3
WorldMap.scale = SCALES[WorldMap.scaleIndex]

-- 面板（虚拟坐标）
WorldMap.panel = { x = 44, y = 56, w = 712, h = 500 }
local function innerRect()
    local p = WorldMap.panel
    return { x = p.x + 12, y = p.y + 76, w = p.w - 24, h = p.h - 132 }
end

-- 视口左上角对应的格子坐标（浮点，滚动时更顺）
WorldMap.camTileX = 0
WorldMap.camTileY = 0

local dragging = false
local dragAnchorX, dragAnchorY = 0, 0      -- 按下时鼠标所在的格子坐标
local dragCamX, dragCamY = 0, 0            -- 按下时的镜头

------------------------------------------------------------------------
-- 文本
------------------------------------------------------------------------
local function txt(key, fallback)
    local s = StoryManager.getText("ui.map." .. key)
    if type(s) ~= "string" or s:find("^Missing Text") or s:find("^Invalid Text") then
        return fallback
    end
    return s
end

local function setMessage(msg)
    WorldMap.message = msg
    WorldMap.messageTimer = 3.0
end

------------------------------------------------------------------------
-- 换算
------------------------------------------------------------------------
local function panelContains(vx, vy)
    local p = WorldMap.panel
    return vx >= p.x and vx <= p.x + p.w and vy >= p.y and vy <= p.y + p.h
end

local function tileAt(vx, vy)
    local r = innerRect()
    local s = WorldMap.scale
    local gx = math.floor(WorldMap.camTileX + (vx - r.x) / s)
    local gy = math.floor(WorldMap.camTileY + (vy - r.y) / s)
    return gx, gy
end

local function screenOfTile(gx, gy)
    local r = innerRect()
    local s = WorldMap.scale
    return r.x + (gx - WorldMap.camTileX) * s, r.y + (gy - WorldMap.camTileY) * s
end
WorldMap.screenOfTile = screenOfTile   -- 标记绘制与测试共用同一套换算

------------------------------------------------------------------------
-- 开 / 关
------------------------------------------------------------------------
function WorldMap.start()
    local ts = require("map").tileSize or 32
    local px = Player.data.x or 0
    local py = Player.data.y or 0
    local gx = math.floor(px / ts)
    local gy = math.floor(py / ts)
    local r = innerRect()

    WorldMap.open = true
    WorldMap.message = nil
    WorldMap.messageTimer = 0
    WorldMap.scaleIndex = 3
    WorldMap.scale = SCALES[WorldMap.scaleIndex]

    -- 玩家放在视口中央，镜头对齐半格避免抖动
    WorldMap.camTileX = gx - math.floor(r.w / WorldMap.scale / 2)
    WorldMap.camTileY = gy - math.floor(r.h / WorldMap.scale / 2)

    Exploration.markPixel(px, py, ts)
end

function WorldMap.close()
    WorldMap.open = false
    dragging = false
end

------------------------------------------------------------------------
-- 每帧
------------------------------------------------------------------------
function WorldMap.update(dt)
    if WorldMap.messageTimer > 0 then
        WorldMap.messageTimer = WorldMap.messageTimer - dt
        if WorldMap.messageTimer <= 0 then WorldMap.message = nil end
    end
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
local TILE_COLOR = {
    water  = { 0.20, 0.42, 0.62 },
    sand   = { 0.85, 0.79, 0.58 },
    grass  = { 0.31, 0.55, 0.29 },
    road   = { 0.55, 0.48, 0.36 },
    tree   = { 0.16, 0.34, 0.18 },
    rock   = { 0.55, 0.55, 0.55 },
    flower = { 0.42, 0.64, 0.38 },
}

local function drawTiles(revealAll)
    local Map = require("map")
    local r = innerRect()
    local s = WorldMap.scale
    local ts = Map.tileSize or 32
    local S = Coords.scale

    local gx0 = math.floor(WorldMap.camTileX) - 1
    local gy0 = math.floor(WorldMap.camTileY) - 1
    local gx1 = gx0 + math.ceil(r.w / s) + 2
    local gy1 = gy0 + math.ceil(r.h / s) + 2

    local sx0, sy0 = Coords.toScreen(r.x, r.y)
    local sw, sh = Coords.toScreen(r.w, r.h)

    love.graphics.setScissor(sx0, sy0, sw, sh)
    love.graphics.setColor(0.06, 0.07, 0.09, 1)
    love.graphics.rectangle("fill", sx0, sy0, sw, sh)

    local px = s * S
    for gy = gy0, gy1 do
        for gx = gx0, gx1 do
            if revealAll or Exploration.isTileVisited(gx, gy) then
                local tile = Map.getTile(gx, gy)
                local c = TILE_COLOR[tile] or TILE_COLOR.grass
                local dx = sx0 + (gx - WorldMap.camTileX) * px
                local dy = sy0 + (gy - WorldMap.camTileY) * px
                love.graphics.setColor(c[1], c[2], c[3], 1)
                love.graphics.rectangle("fill", math.floor(dx), math.floor(dy),
                    math.ceil(px) + 1, math.ceil(px) + 1)
            end
        end
    end

    -- 探索块边界（和 systems/exploration.lua 的 CELL_TILES 对齐），让"没去过"的黑边看起来是网格而不是虚空
    local cell = Exploration.CELL_TILES
    local cellPx = cell * px
    local g0 = math.floor(WorldMap.camTileX / cell) * cell
    local g1 = (math.floor((WorldMap.camTileX + r.w / s) / cell) + 1) * cell
    love.graphics.setColor(1, 1, 1, 0.07)
    love.graphics.setLineWidth(1)
    for gx = g0, g1, cell do
        local vx = r.x + (gx - WorldMap.camTileX) * s
        local lx = Coords.toScreen(vx, r.y)
        love.graphics.line(lx, sy0, lx, sy0 + sh)
    end
    local g2 = math.floor(WorldMap.camTileY / cell) * cell
    local g3 = (math.floor((WorldMap.camTileY + r.h / s) / cell) + 1) * cell
    for gy = g2, g3, cell do
        local vy = r.y + (gy - WorldMap.camTileY) * s
        local ly = select(2, Coords.toScreen(r.x, vy))
        love.graphics.line(sx0, ly, sx0 + sw, ly)
    end

    love.graphics.setScissor()
end

local function drawMarker(vx, vy, size, color)
    local S = Coords.scale
    local cx, cy = Coords.toScreen(vx, vy)
    local r = size * S
    love.graphics.setColor(color)
    love.graphics.polygon("fill", cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy)
    love.graphics.setColor(1, 1, 1, 0.85)
    love.graphics.setLineWidth(1)
    love.graphics.polygon("line", cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy)
end

local function drawMarkers()
    local Map = require("map")
    local ts = Map.tileSize or 32
    local r = innerRect()

    local function inside(gx, gy)
        local x, y = screenOfTile(gx, gy)
        return x >= r.x - WorldMap.scale and x <= r.x + r.w and y >= r.y - WorldMap.scale and y <= r.y + r.h
    end

    local function markerFor(wx, wy)
        local gx, gy = math.floor(wx / ts), math.floor(wy / ts)
        if not inside(gx, gy) then return nil end
        return screenOfTile(gx, gy)
    end

    local S = Coords.scale

    -- 出生点
    local spawnX, spawnY = Teleport.spawn()
    local sx, sy = markerFor(spawnX, spawnY)
    if sx then
        drawMarker(sx + WorldMap.scale / 2, sy + WorldMap.scale / 2, 5, { 0.3, 1, 0.4 })
        love.graphics.setColor(0.6, 1, 0.6)
        love.graphics.print(txt("spawn", "出生点"), Coords.toScreen(sx + 8, sy - 4))
    end

    -- 锚点（水晶）
    for i, a in ipairs(Teleport.anchors()) do
        local ax, ay = markerFor(a.x, a.y)
        if ax then
            drawMarker(ax + WorldMap.scale / 2, ay + WorldMap.scale / 2, 6, { 0.35, 0.85, 1 })
            love.graphics.setColor(0.6, 0.9, 1)
            love.graphics.print(("%d"):format(i), Coords.toScreen(ax + 9, ay - 5))
        end
    end

    -- 村子里的天然传送水晶 + 房屋（只画去过的区域，和地形遮挡规则一致）
    local Props = require("world.props")
    local Exploration = require("systems.exploration")
    for _, p in ipairs(Props.houses()) do
        local hx, hy = markerFor(p.x, p.y)
        local gx, gy = math.floor(p.x / ts), math.floor(p.y / ts)
        if hx and Exploration.isTileVisited(gx, gy) then
            local S2 = Coords.scale
            local hc = Coords.toScreen(hx + WorldMap.scale / 2, hy + WorldMap.scale / 2)
            love.graphics.setColor(0.85, 0.62, 0.35, 0.9)
            love.graphics.rectangle("fill", hc - 3 * S2, hc - 3 * S2, 6 * S2, 6 * S2, 1 * S2)
        end
    end
    for _, c in ipairs(Props.crystals()) do
        local cx2, cy2 = markerFor(c.x, c.y)
        local gx, gy = math.floor(c.x / ts), math.floor(c.y / ts)
        if cx2 and Exploration.isTileVisited(gx, gy) then
            drawMarker(cx2 + WorldMap.scale / 2, cy2 + WorldMap.scale / 2, 5, { 0.35, 1, 0.9 })
        end
    end

    -- 玩家
    local px, py = Player.data.x or 0, Player.data.y or 0
    local gx, gy = markerFor(px, py)
    if gx then
        local cx, cy = Coords.toScreen(gx + WorldMap.scale / 2, gy + WorldMap.scale / 2)
        love.graphics.setColor(1, 1, 1)
        love.graphics.circle("fill", cx, cy, 3.5 * S)
        love.graphics.setColor(1, 1, 1, 0.5)
        love.graphics.circle("line", cx, cy, 6 * S)
    end
end

function WorldMap.draw()
    local revealAll = App.flags.debug
    local p = WorldMap.panel
    local S = Coords.scale

    -- 背景压暗
    love.graphics.setColor(0, 0, 0, 0.82)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())

    -- 面板
    local px, py = Coords.toScreen(p.x, p.y)
    local pw, ph = Coords.toScreen(p.w, p.h)
    love.graphics.setColor(0.09, 0.10, 0.12, 1)
    love.graphics.rectangle("fill", px, py, pw, ph, 6)
    love.graphics.setColor(0.35, 0.38, 0.42, 1)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", px, py, pw, ph, 6)

    -- 标题行
    love.graphics.setFont(App.fonts.large)
    love.graphics.setColor(1, 0.85, 0.35)
    love.graphics.print(txt("title", "世界地图"), Coords.toScreen(p.x + 14, p.y + 10))

    love.graphics.setFont(App.fonts.normal)
    love.graphics.setColor(0.75, 0.85, 1)
    local anchors = Teleport.count()
    local maxAnchors = Teleport.maxAnchors()
    love.graphics.print(
        txt("anchorCount", "锚点 %d/%d（每 %d 级 +1）"):format(
            anchors, maxAnchors, Teleport.LEVEL_PER_ANCHOR, Teleport.MAX_ANCHORS),
        Coords.toScreen(p.x + 150, p.y + 18))

    love.graphics.setColor(0.55, 0.75, 1)
    love.graphics.print(("MP %d / %d"):format(Player.data.mp or 0, Player.data.maxMp or 0),
        Coords.toScreen(p.x + p.w - 120, p.y + 18))

    -- 地图本体
    local r = innerRect()
    local rx, ry = Coords.toScreen(r.x, r.y)
    local rw, rh = Coords.toScreen(r.w, r.h)
    love.graphics.setColor(0.03, 0.04, 0.05, 1)
    love.graphics.rectangle("fill", rx, ry, rw, rh)
    drawTiles(revealAll)
    love.graphics.setColor(0.35, 0.38, 0.42, 1)
    love.graphics.rectangle("line", rx, ry, rw, rh)

    -- 标记必须裁在视口里，否则会画到面板外面
    love.graphics.setScissor(rx, ry, rw, rh)
    drawMarkers()
    love.graphics.setScissor()

    -- 底部提示 / 消息
    love.graphics.setFont(App.fonts.small)
    love.graphics.setColor(0.75, 0.75, 0.75)
    love.graphics.print(txt("hint", "左键 传送 · 右键拖拽 平移 · 滚轮 缩放 · M/ESC 关闭"),
        Coords.toScreen(p.x + 14, p.y + p.h - 42))

    if revealAll then
        love.graphics.setColor(1, 0.7, 0.3)
        love.graphics.print(txt("debugHint", "调试：可点击任意位置传送（不耗法力）"),
            Coords.toScreen(p.x + 14, p.y + p.h - 24))
    end

    if WorldMap.message then
        love.graphics.setColor(1, 0.9, 0.5)
        love.graphics.print(WorldMap.message, Coords.toScreen(p.x + 220, p.y + p.h - 42))
    end

    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 输入
------------------------------------------------------------------------
local function tryTeleportTo(wx, wy, free, label)
    local ok, msg = Teleport.teleportTo(wx, wy, { free = free })
    if not ok then
        setMessage(msg)
        return false
    end
    setMessage(label and (txt("teleported", "已传送") .. " · " .. label) or msg)
    WorldMap.close()
    App.switchTo("game")
    return true
end

-- 把一次点击翻译成「要传到哪里」：锚点 > 出生点 > 调试任意点 > 不行
-- 返回 kind, wx, wy, label（kind = "anchor"/"spawn"/"free"/"blocked"）
function WorldMap.resolveClick(vx, vy)
    local r = innerRect()
    if not (vx >= r.x and vx <= r.x + r.w and vy >= r.y and vy <= r.y + r.h) then
        return nil
    end

    local Map = require("map")
    local ts = Map.tileSize or 32
    local gx, gy = tileAt(vx, vy)
    local hitRadius = 10

    for i, a in ipairs(Teleport.anchors()) do
        local ax, ay = screenOfTile(math.floor(a.x / ts), math.floor(a.y / ts))
        if math.abs(vx - (ax + WorldMap.scale / 2)) <= hitRadius
            and math.abs(vy - (ay + WorldMap.scale / 2)) <= hitRadius then
            return "anchor", a.x, a.y, txt("anchor", "锚点 ") .. i
        end
    end

    local spawnX, spawnY = Teleport.spawn()
    local spx, spy = screenOfTile(math.floor(spawnX / ts), math.floor(spawnY / ts))
    if math.abs(vx - (spx + WorldMap.scale / 2)) <= hitRadius
        and math.abs(vy - (spy + WorldMap.scale / 2)) <= hitRadius then
        return "spawn", spawnX, spawnY, txt("spawn", "出生点")
    end

    if App.flags.debug then
        return "free", gx * ts + ts / 2, gy * ts + ts / 2, ("%d, %d"):format(gx, gy)
    end

    return "blocked"
end

function WorldMap.mousepressed(x, y, button)
    local vx, vy = Coords.toVirtual(x, y)
    if not panelContains(vx, vy) then return end

    if button == 3 or button == 2 then
        dragging = true
        dragAnchorX, dragAnchorY = tileAt(vx, vy)
        dragCamX, dragCamY = WorldMap.camTileX, WorldMap.camTileY
        return
    end

    if button ~= 1 then return end

    local kind, wx, wy, label = WorldMap.resolveClick(vx, vy)
    if not kind then return end

    if kind == "anchor" or kind == "spawn" then
        return tryTeleportTo(wx, wy, App.flags.debug, label)
    elseif kind == "free" then
        return tryTeleportTo(wx, wy, true, label)
    end

    -- blocked：普通玩法只能点锚点/出生点
    local cost = Teleport.cost()
    if (Player.data.mp or 0) < cost then
        setMessage(txt("noMana", "法力不足：传送需要 %d MP"):format(cost))
    else
        setMessage(txt("notVisited", "只能传送到出生点或锚点"))
    end
end

function WorldMap.mousemoved(x, y)
    if not dragging then return end
    local vx, vy = Coords.toVirtual(x, y)
    local gx, gy = tileAt(vx, vy)
    WorldMap.camTileX = dragCamX - (gx - dragAnchorX)
    WorldMap.camTileY = dragCamY - (gy - dragAnchorY)
end

function WorldMap.mousereleased(x, y, button)
    if button == 2 or button == 3 then dragging = false end
end

function WorldMap.wheelmoved(_, y)
    local before = WorldMap.scaleIndex
    WorldMap.scaleIndex = math.max(1, math.min(#SCALES, WorldMap.scaleIndex + (y > 0 and 1 or -1)))
    if before == WorldMap.scaleIndex then return end

    -- 以视口中心为锚点缩放，别让地图突然跳走
    local r = innerRect()
    local centerGX = WorldMap.camTileX + r.w / WorldMap.scale / 2
    local centerGY = WorldMap.camTileY + r.h / WorldMap.scale / 2
    WorldMap.scale = SCALES[WorldMap.scaleIndex]
    WorldMap.camTileX = centerGX - r.w / WorldMap.scale / 2
    WorldMap.camTileY = centerGY - r.h / WorldMap.scale / 2
end

function WorldMap.keypressed(key)
    if key == "m" or key == "escape" then
        WorldMap.close()
        App.switchTo("game")
        return true
    end
    return false
end

return WorldMap
