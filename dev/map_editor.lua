-- dev/map_editor.lua
-- 地图编辑画布（开发工具）：原来是游戏内「创造模式」那套画笔/橡皮/吸管/框选导出，
-- 现在从游戏中整体摘出来，只挂在资产管理器（dev/asset_viewer）的「地图编辑」页里。
--
-- 坐标约定：本模块只用窗口像素（与 asset_viewer 的「地图素材」页一致），
-- originX 是画布左边界（sidebarWidth），所以所有格子换算都从 originX 起算。
--
-- 操作：WASD/方向键平移 · 空格+拖拽也平移 · 左键画 · 右键擦成水 · 中键吸管
--       Shift+拖拽框选 · Ctrl+C 把框选导出成蓝图 · E/Tab 回素材库换画笔
local Map = require("map")
local App = require("core.app")

local MapEditor = {}

-- 只认这几种能画进世界的地形类型（地图素材页里的九宫格切片要先归一成基础类型）
local VALID_BRUSH = {
    water = true, grass = true, sand = true,
    road = true, tree = true, rock = true, flower = true,
}

MapEditor.originX = 140          -- 画布左边界（asset_viewer 的 sidebarWidth）
MapEditor.tileSize = Map.tileSize

MapEditor.camX = 0               -- 视口左上角对应的世界像素
MapEditor.camY = 0
MapEditor.brush = "grass"
MapEditor.hover = {}             -- { gx, gy }
MapEditor.selection = nil        -- { gx1, gy1, gx2, gy2 }（格子坐标，已排序）
MapEditor.lastExport = ""        -- 最近一次导出的文件名（界面提示用）

local painting = false
local selecting = false
local selectStart = nil          -- { gx, gy }
local panning = false
local panStart = nil             -- { mx, my, camX, camY }

------------------------------------------------------------------------
-- 基础换算
------------------------------------------------------------------------
local function viewportWidth()
    return math.max(1, love.graphics.getWidth() - MapEditor.originX)
end

-- 屏幕像素 -> 格子坐标
function MapEditor.gridAt(mx, my)
    local ts = MapEditor.tileSize
    local wx = mx - MapEditor.originX + MapEditor.camX
    local wy = my + MapEditor.camY
    return math.floor(wx / ts), math.floor(wy / ts)
end

-- 格子坐标 -> 屏幕像素
function MapEditor.screenOf(gx, gy)
    local ts = MapEditor.tileSize
    return gx * ts - MapEditor.camX + MapEditor.originX, gy * ts - MapEditor.camY
end

-- 素材页拿到的切片名（sand_C / grass_TL / sand_set）归一成地形类型
function MapEditor.normalizeTileName(name)
    if type(name) ~= "string" then return nil end
    local base = name:gsub("_set$", "")
    base = base:gsub("_C$", ""):gsub("_N$", ""):gsub("_S$", ""):gsub("_E$", ""):gsub("_W$", "")
    base = base:gsub("_TL$", ""):gsub("_TR$", ""):gsub("_BL$", ""):gsub("_BR$", "")
    return base
end

------------------------------------------------------------------------
-- 状态
------------------------------------------------------------------------
function MapEditor.init(originX, centerX, centerY)
    if originX then MapEditor.originX = originX end
    MapEditor.selection = nil
    selecting, painting, panning = false, false, false
    if centerX and centerY then MapEditor.centerOn(centerX, centerY) end
end

function MapEditor.centerOn(worldX, worldY)
    MapEditor.camX = worldX - viewportWidth() / 2
    MapEditor.camY = worldY - love.graphics.getHeight() / 2
end

function MapEditor.setBrush(name)
    local base = MapEditor.normalizeTileName(name)
    if not base or not VALID_BRUSH[base] then return false, base end
    MapEditor.brush = base
    return true, base
end

function MapEditor.getTileAt(gx, gy)
    return Map.getTile(gx, gy)
end

function MapEditor.paint(gx, gy)
    if not MapEditor.brush then return false end
    Map.setTile(gx, gy, MapEditor.brush)
    return true
end

function MapEditor.erase(gx, gy)
    Map.setTile(gx, gy, "water")
end

function MapEditor.pick(gx, gy)
    local t = Map.getTile(gx, gy)
    if t then MapEditor.brush = t end
    return t
end

------------------------------------------------------------------------
-- 框选 + 蓝图导出
------------------------------------------------------------------------
function MapEditor.region()
    local s = MapEditor.selection
    if not s then return nil end
    return s.gx1, s.gy1, s.gx2, s.gy2
end

function MapEditor.setRegion(gx1, gy1, gx2, gy2)
    MapEditor.selection = {
        gx1 = math.min(gx1, gx2), gy1 = math.min(gy1, gy2),
        gx2 = math.max(gx1, gx2), gy2 = math.max(gy1, gy2),
    }
end

-- 生成蓝图文本（纯字符串，不碰剪贴板/文件，方便测试）
function MapEditor.buildBlueprint(gx1, gy1, gx2, gy2)
    local rows = {}
    for gy = gy1, gy2 do
        local row = {}
        for gx = gx1, gx2 do
            row[#row + 1] = '"' .. (MapEditor.getTileAt(gx, gy) or "water") .. '"'
        end
        rows[#rows + 1] = "        { " .. table.concat(row, ", ") .. " },"
    end

    local w, h = gx2 - gx1 + 1, gy2 - gy1 + 1
    return table.concat({
        ("-- 地图蓝图 %dx%d，原点 (%d, %d)"):format(w, h, gx1, gy1),
        "return {",
        ("    origin = { x = %d, y = %d },"):format(gx1, gy1),
        ("    width = %d, height = %d,"):format(w, h),
        "    tiles = {",
        table.concat(rows, "\n"),
        "    },",
        "}",
    }, "\n")
end

-- 导出框选：写文件 + 复制到剪贴板，返回提示文案
function MapEditor.exportRegion(gx1, gy1, gx2, gy2, opts)
    opts = opts or {}
    local text = MapEditor.buildBlueprint(gx1, gy1, gx2, gy2)

    local name = ("blueprint_%dx%d_%d.lua"):format(gx2 - gx1 + 1, gy2 - gy1 + 1, os.time())
    local ok = pcall(function()
        love.filesystem.createDirectory("blueprints")
        assert(love.filesystem.write("blueprints/" .. name, text))
    end)

    if not opts.silent then
        pcall(love.system.setClipboardText, text)
    end

    MapEditor.lastExport = ok and name or ""
    local size = ("%dx%d"):format(gx2 - gx1 + 1, gy2 - gy1 + 1)
    if ok then
        return ("蓝图 %s 已导出（blueprints/%s，同时已复制到剪贴板）"):format(size, name)
    end
    return ("蓝图 %s 已复制到剪贴板（blueprints 写入失败）"):format(size)
end

function MapEditor.exportSelection(opts)
    local gx1, gy1, gx2, gy2 = MapEditor.region()
    if not gx1 then return nil, "还没有框选区域" end
    return MapEditor.exportRegion(gx1, gy1, gx2, gy2, opts)
end

------------------------------------------------------------------------
-- 每帧
------------------------------------------------------------------------
local function panSpeed()
    return love.keyboard.isDown("lshift") and 800 or 320
end

function MapEditor.update(dt)
    local speed = panSpeed()
    if love.keyboard.isDown("a", "left") then MapEditor.camX = MapEditor.camX - speed * dt end
    if love.keyboard.isDown("d", "right") then MapEditor.camX = MapEditor.camX + speed * dt end
    if love.keyboard.isDown("w", "up") then MapEditor.camY = MapEditor.camY - speed * dt end
    if love.keyboard.isDown("s", "down") then MapEditor.camY = MapEditor.camY + speed * dt end

    local mx, my = love.mouse.getPosition()
    local inside = mx >= MapEditor.originX
    MapEditor.hover.gx, MapEditor.hover.gy = nil, nil
    if inside then
        MapEditor.hover.gx, MapEditor.hover.gy = MapEditor.gridAt(mx, my)
    end

    -- 空格拖拽平移（按住空格 + 左键）
    if panning then
        local dx, dy = mx - panStart.mx, my - panStart.my
        MapEditor.camX = panStart.camX - dx
        MapEditor.camY = panStart.camY - dy
    end

    if not inside then return end

    -- 框选拖拽中
    if selecting then
        if love.mouse.isDown(1) and selectStart then
            MapEditor.setRegion(selectStart.gx, selectStart.gy, MapEditor.hover.gx, MapEditor.hover.gy)
        else
            selecting = false
            selectStart = nil
        end
        return
    end

    -- 按住左键连续画（点一下也画，拖动也画）
    if painting and love.mouse.isDown(1) and not love.keyboard.isDown("space") then
        if MapEditor.hover.gx then MapEditor.paint(MapEditor.hover.gx, MapEditor.hover.gy) end
    elseif painting then
        painting = false
    end
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
local function drawGridOverlay()
    local ts = MapEditor.tileSize
    local w, h = viewportWidth(), love.graphics.getHeight()
    local gx0 = math.floor(MapEditor.camX / ts)
    local gy0 = math.floor(MapEditor.camY / ts)
    local gx1 = gx0 + math.ceil(w / ts) + 1
    local gy1 = gy0 + math.ceil(h / ts) + 1

    love.graphics.setColor(1, 1, 1, 0.22)
    love.graphics.setLineWidth(1)
    for gx = gx0, gx1 do
        local sx = gx * ts - MapEditor.camX + MapEditor.originX
        love.graphics.line(sx, 0, sx, h)
    end
    for gy = gy0, gy1 do
        local sy = gy * ts - MapEditor.camY
        love.graphics.line(MapEditor.originX, sy, w + MapEditor.originX, sy)
    end
end

local function drawSelection()
    local gx1, gy1, gx2, gy2 = MapEditor.region()
    if not gx1 then return end
    local ts = MapEditor.tileSize
    local sx, sy = MapEditor.screenOf(gx1, gy1)
    local w, h = (gx2 - gx1 + 1) * ts, (gy2 - gy1 + 1) * ts

    love.graphics.setColor(0, 1, 1, 0.25)
    love.graphics.rectangle("fill", sx, sy, w, h)
    love.graphics.setColor(0, 1, 1, 1)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", sx, sy, w, h)
end

local function drawCursor()
    local gx, gy = MapEditor.hover.gx, MapEditor.hover.gy
    if not gx then return end
    local ts = MapEditor.tileSize
    local sx, sy = MapEditor.screenOf(gx, gy)

    love.graphics.setColor(1, 1, 1, 0.15)
    love.graphics.rectangle("fill", sx, sy, ts, ts)
    love.graphics.setColor(1, 1, 0, 0.9)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", sx, sy, ts, ts)
end

local function drawHeader()
    local ts = MapEditor.tileSize
    local gx, gy = MapEditor.gridAt(MapEditor.originX + 1, 1)
    local w = viewportWidth()

    love.graphics.setColor(0, 0, 0, 0.85)
    love.graphics.rectangle("fill", MapEditor.originX, 0, w, 66)

    -- 第一行：标题 + 画笔 + 格子 + 框选（按实际字宽往后排，避免互相压字）
    local x = MapEditor.originX + 10
    love.graphics.setFont(App.fonts.medium)
    love.graphics.setColor(1, 0.8, 0.2)
    love.graphics.print("地图编辑", x, 2)
    x = x + love.graphics.getFont():getWidth("地图编辑") + 14

    love.graphics.setFont(App.fonts.small)
    love.graphics.setColor(1, 1, 1)
    local brushText = "画笔 " .. tostring(MapEditor.brush)
    love.graphics.print(brushText, x, 6)
    x = x + love.graphics.getFont():getWidth(brushText) + 16

    love.graphics.setColor(0.7, 0.9, 0.7)
    local posText = ("格子 %d,%d"):format(gx, gy)
    love.graphics.print(posText, x, 6)
    x = x + love.graphics.getFont():getWidth(posText) + 16

    local gx1, gy1, gx2, gy2 = MapEditor.region()
    if gx1 then
        love.graphics.setColor(0.5, 0.9, 1)
        love.graphics.print(("框选 %dx%d"):format(gx2 - gx1 + 1, gy2 - gy1 + 1), x, 6)
    end

    -- 第二行：工具提示（分两段，避免一行排不下）
    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.print("左键画 · 右键擦 · 中键吸管 · Shift+拖拽框选 · Ctrl+C 导出",
        MapEditor.originX + 10, 26)
    love.graphics.print("WASD/空格拖拽 平移 · 滚轮 上下 · E 回素材库换画笔",
        MapEditor.originX + 10, 44)

    -- 画笔预览（右上角，压在标题栏里）
    local quad = Map.quads[MapEditor.brush]
    if not quad then quad = Map.quads[MapEditor.brush .. "_C"] end
    if quad then
        local tex = Map.mainBatch and Map.mainBatch:getTexture()
        if tex then
            local _, _, qw = quad:getViewport()
            local box = ts * 1.6
            local bx = MapEditor.originX + w - box - 10
            love.graphics.setColor(1, 1, 1, 0.25)
            love.graphics.rectangle("fill", bx - 2, 6, box + 4, box + 4)
            love.graphics.setColor(1, 1, 1)
            love.graphics.rectangle("line", bx - 2, 6, box + 4, box + 4)
            love.graphics.draw(tex, quad, bx, 8, 0, box / qw, box / qw)
        end
    end
end

function MapEditor.draw()
    love.graphics.setColor(1, 1, 1)
    love.graphics.push()
    love.graphics.translate(MapEditor.originX, 0)
    -- Map.draw 自己按 camX/camY 做偏移，所以这里只需把原点挪到画布左边界
    Map.draw(MapEditor.camX, MapEditor.camY)
    love.graphics.pop()

    drawGridOverlay()
    drawSelection()
    drawCursor()
    drawHeader()

    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 输入
------------------------------------------------------------------------
function MapEditor.mousepressed(x, y, button)
    if x < MapEditor.originX then return end

    local gx, gy = MapEditor.gridAt(x, y)

    if button == 1 then
        if love.keyboard.isDown("space") then
            panning = true
            panStart = { mx = x, my = y, camX = MapEditor.camX, camY = MapEditor.camY }
            return
        end
        if love.keyboard.isDown("lshift", "rshift") then
            selecting = true
            selectStart = { gx = gx, gy = gy }
            MapEditor.setRegion(gx, gy, gx, gy)
            return
        end
        painting = true
        MapEditor.paint(gx, gy)
    elseif button == 2 then
        MapEditor.erase(gx, gy)
    elseif button == 3 then
        MapEditor.pick(gx, gy)
    end
end

function MapEditor.mousemoved(x, y)
    if x < MapEditor.originX then return end
    if panning and panStart then
        MapEditor.camX = panStart.camX - (x - panStart.mx)
        MapEditor.camY = panStart.camY - (y - panStart.my)
    end
end

function MapEditor.mousereleased(x, y, button)
    if button == 1 then
        painting = false
        if selecting then
            selecting = false
            selectStart = nil
        end
        panning = false
    end
end

function MapEditor.wheelmoved(y)
    MapEditor.camY = MapEditor.camY - y * 60
end

function MapEditor.keypressed(key)
    if key == "c" and (love.keyboard.isDown("lctrl", "rctrl")) then
        local msg = MapEditor.exportSelection()
        MapEditor.lastMessage = msg
        return msg ~= nil
    end
    return false
end

return MapEditor
