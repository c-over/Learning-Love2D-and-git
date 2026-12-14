-- ui/coords.lua
-- 唯一坐标权威：虚拟分辨率 800x600，等比缩放到窗口并居中（多余部分留黑边）。
-- 旧 layout.lua 用 scaleX/scaleY 独立缩放，窗口非 4:3 时会被拉扁；
-- 这里统一成单尺度 + 偏移，坐标换算只有这一个来源。
local Coords = {
    virtualWidth = 800,
    virtualHeight = 600,

    scale = 1,
    offsetX = 0,   -- 留边偏移（屏幕像素）
    offsetY = 0,

    windowWidth = 800,
    windowHeight = 600,
}

function Coords.resize(w, h)
    w = math.max(w or 0, 1)
    h = math.max(h or 0, 1)
    Coords.windowWidth, Coords.windowHeight = w, h

    local s = math.min(w / Coords.virtualWidth, h / Coords.virtualHeight)
    Coords.scale = s
    Coords.offsetX = (w - Coords.virtualWidth * s) / 2
    Coords.offsetY = (h - Coords.virtualHeight * s) / 2
end

function Coords.toScreen(x, y)
    return x * Coords.scale + Coords.offsetX, y * Coords.scale + Coords.offsetY
end

function Coords.toVirtual(x, y)
    return (x - Coords.offsetX) / Coords.scale, (y - Coords.offsetY) / Coords.scale
end

-- 单个长度值的换算（用于宽高、边距）
function Coords.px(v)
    return v * Coords.scale
end

-- 当前鼠标的虚拟坐标
function Coords.mouse()
    return Coords.toVirtual(love.mouse.getPosition())
end

return Coords
