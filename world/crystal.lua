-- world/crystal.lua
-- 水晶的绘制：世界里的锚点水晶、村庄里的天然传送水晶共用这一套画法
--（没有现成素材，所以用多边形现画：外发光 + 晶体主体 + 内部高光 + 悬浮碎光）。
local Crystal = {}

Crystal.time = 0

function Crystal.update(dt)
    Crystal.time = Crystal.time + dt
end

function Crystal.reset()
    Crystal.time = 0
end

-- x, y 是「晶体底部中心」的世界坐标；size 大概是晶体高度
-- opts = { color = {r,g,b}, glow = 0..1, anchor = true }
function Crystal.draw(x, y, size, opts)
    opts = opts or {}
    local h = size or 30
    local w = h * 0.52
    local color = opts.color or { 0.45, 0.92, 1 }
    local t = Crystal.time

    local pulse = 0.55 + 0.45 * math.sin(t * 2.4 + x * 0.01)
    local glow = (opts.glow or 1) * pulse

    -- 地面阴影
    love.graphics.setColor(0, 0, 0, 0.28)
    love.graphics.ellipse("fill", x, y - 1, w * 0.9, h * 0.16)

    -- 外发光（加色，不写死在颜色里，调用方不用管 blend）
    local oldBlend = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add")
    love.graphics.setColor(color[1], color[2], color[3], 0.16 * glow)
    love.graphics.circle("fill", x, y - h * 0.5, h * 0.55, 24)
    love.graphics.setColor(color[1], color[2], color[3], 0.10 * glow)
    love.graphics.circle("fill", x, y - h * 0.5, h * 0.85, 24)
    love.graphics.setBlendMode(oldBlend)

    -- 晶体主体：上尖下收的多面体
    local pts = {
        x,            y - h,
        x + w * 0.62, y - h * 0.58,
        x + w * 0.42, y - h * 0.06,
        x,            y,
        x - w * 0.42, y - h * 0.06,
        x - w * 0.62, y - h * 0.58,
    }
    love.graphics.setColor(color[1] * 0.55, color[2] * 0.6, color[3] * 0.7, 0.95)
    love.graphics.polygon("fill", pts)

    -- 左右两个面，靠明度差做出体积
    love.graphics.setColor(color[1] * 0.85, color[2] * 0.95, color[3], 0.9)
    love.graphics.polygon("fill", x, y - h, x + w * 0.62, y - h * 0.58, x + w * 0.42, y - h * 0.06, x, y)
    love.graphics.setColor(color[1] * 1.0, color[2] * 1.0, color[3], 0.55 + 0.45 * pulse)
    love.graphics.polygon("fill", x, y - h, x - w * 0.62, y - h * 0.58, x - w * 0.42, y - h * 0.06, x, y)

    -- 内部高光
    love.graphics.setColor(1, 1, 1, 0.75)
    love.graphics.polygon("fill", x, y - h * 0.92, x + w * 0.16, y - h * 0.6, x + w * 0.1, y - h * 0.42, x, y - h * 0.5)

    -- 轮廓
    love.graphics.setColor(1, 1, 1, 0.5)
    love.graphics.setLineWidth(1)
    love.graphics.polygon("line", pts)

    -- 悬浮碎光（锚点是白色，天然水晶偏青）
    love.graphics.setBlendMode("add")
    for i = 1, 3 do
        local a = t * 1.6 + i * 2.1
        local rx = math.cos(a) * (w * 1.1)
        local ry = math.sin(a * 1.3) * (h * 0.25)
        love.graphics.setColor(color[1], color[2], color[3], 0.5 + 0.5 * math.sin(a * 2))
        love.graphics.circle("fill", x + rx, y - h * 0.62 + ry, 1.6, 6)
    end
    love.graphics.setBlendMode(oldBlend)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setLineWidth(1)
end

return Crystal
