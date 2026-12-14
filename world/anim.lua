-- world/anim.lua
-- 通用「贴图帧动画」：玩家、NPC、怪物、Boss 共用一套。
--
-- 一张贴图 = 若干等大的帧；帧里有「方向」和「帧号」两个维度：
--   * NinjaAdventure 系列素材：方向排成列（dirAxis = "col"），帧号排成行
--   * 自己切的老素材（比如 slime）：方向只有一种，帧号排成列（dirAxis = "row"）
-- 每个状态（idle / walk / ...）用哪几帧、每秒几帧、用哪张贴图，全部由 def 描述，
-- 这里只负责「按 (方向, 状态) 找到 quad 并画到脚下」。
--
-- 绘制锚点：draw() 传入的是「脚底中心」的世界/屏幕坐标，
-- 帧内锚点 (ax, ay) 就是脚底在帧里的位置，这样换贴图、换缩放都不用改调用方。
local Anim = {}

local images = {}

local DEFAULT_DIR_INDEX = { down = 0, up = 1, left = 2, right = 3 }

function Anim.image(path)
    local img = images[path]
    if not img then
        img = love.graphics.newImage(path)
        img:setFilter("nearest", "nearest")
        images[path] = img
    end
    return img
end

local function quadOf(a, img, row, col)
    local k = tostring(img) .. "|" .. row .. ":" .. col
    local q = a.quads[k]
    if not q then
        q = love.graphics.newQuad(col * a.fw, row * a.fh, a.fw, a.fh, img:getDimensions())
        a.quads[k] = q
    end
    return q
end

local function clipOf(a, state)
    local clips = a.def.clips or {}
    return clips[state] or clips.idle or { 1 }
end

-- def = {
--   path, fw, fh, scale,
--   sheets = { idle = "另一张图.png" },   -- 可选：某个状态换一张贴图
--   dirAxis = "col" | "row",              -- 方向排成列还是行（默认 row）
--   dirIndex = { down = 0, up = 1, ... }, -- 方向 -> 索引（0 基）
--   mirror = { left = "right" },          -- 该方向借别的方向的帧水平翻转
--   clips = { idle = {1}, walk = {1,2,3,4} },
--   rowBase = { chop = 4 },               -- 该状态的帧号额外偏移
--   fps = 8 或 { walk = 9, idle = 2 },
--   ax, ay,                               -- 帧内锚点，默认 (fw/2, fh)
-- }
function Anim.new(def)
    assert(type(def) == "table" and def.path, "Anim.new 需要 def.path")
    return {
        def = def,
        fw = def.fw or 16,
        fh = def.fh or 16,
        scale = def.scale or 1,
        ax = def.ax or (def.fw or 16) / 2,
        ay = def.ay or (def.fh or 16),
        quads = {},
        state = def.state or "idle",
        dir = def.dir or "down",
        frame = 1,
        timer = 0,
    }
end

function Anim.imageFor(a, state)
    local d = a.def
    local path = (d.sheets and d.sheets[state]) or d.path
    return Anim.image(path)
end

function Anim.fps(a, state)
    local fps = a.def.fps
    if type(fps) == "table" then return fps[state] or fps.walk or 8 end
    return fps or 8
end

-- 解析出当前该画的 quad；返回值第二项表示是否需要水平翻转
function Anim.quadFor(a, dir, state, frame)
    local d = a.def
    local lookup, flip = dir, false

    if not (d.dirIndex and d.dirIndex[dir]) then
        local m = d.mirror and d.mirror[dir]
        if m then
            lookup, flip = m, true
        else
            lookup = "down"
        end
    end

    local di = (d.dirIndex or DEFAULT_DIR_INDEX)[lookup] or 0
    local frames = clipOf(a, state)
    local idx = frames[frame] or frames[1] or 1
    idx = idx + ((d.rowBase and d.rowBase[state]) or 0)

    local row, col
    if (d.dirAxis or "row") == "col" then
        row, col = idx - 1, di
    else
        row, col = di, idx - 1
    end

    return quadOf(a, Anim.imageFor(a, state), row, col), flip
end

-- 根据移动速度给出朝向（停住时保留上一帧朝向）
function Anim.dirFromVelocity(vx, vy, fallback)
    if vx and vy then
        if math.abs(vx) > math.abs(vy) * 1.05 then
            return vx > 0 and "right" or "left"
        elseif math.abs(vy) > 0.001 then
            return vy > 0 and "down" or "up"
        end
    end
    return fallback or "down"
end

-- 推进动画：dir 换朝向，state 换状态（换状态会重置帧）
function Anim.tick(a, dt, dir, state)
    if dir and dir ~= a.dir then a.dir = dir end

    if state and state ~= a.state then
        a.state = state
        a.frame = 1
        a.timer = 0
    end

    local frames = clipOf(a, a.state)
    local count = #frames
    if count <= 1 then
        a.frame = 1
        return
    end

    a.timer = a.timer + dt
    local interval = 1 / math.max(Anim.fps(a, a.state), 0.01)
    while a.timer >= interval do
        a.timer = a.timer - interval
        a.frame = a.frame + 1
        if a.frame > count then a.frame = 1 end
    end
end

-- 画：x, y = 脚底中心；opts = { scale, alpha, tint = {r,g,b}, offsetX, offsetY }
function Anim.draw(a, x, y, opts)
    opts = opts or {}
    local quad, flip = Anim.quadFor(a, a.dir, a.state, a.frame)
    local img = Anim.imageFor(a, a.state)
    local s = opts.scale or a.scale

    local tint = opts.tint
    if tint then
        love.graphics.setColor(tint[1], tint[2], tint[3], opts.alpha or 1)
    else
        love.graphics.setColor(1, 1, 1, opts.alpha or 1)
    end

    local px = x + (opts.offsetX or 0)
    local py = y + (opts.offsetY or 0)

    if flip then
        love.graphics.draw(img, quad, px, py, 0, -s, s, a.fw - a.ax, a.ay)
    else
        love.graphics.draw(img, quad, px, py, 0, s, s, a.ax, a.ay)
    end

    love.graphics.setColor(1, 1, 1, 1)
end

-- 脚下一小片椭圆阴影，让角色不像悬浮在地上
function Anim.shadow(x, y, rx, ry, alpha)
    love.graphics.setColor(0, 0, 0, alpha or 0.18)
    love.graphics.ellipse("fill", x, y, rx or 10, ry or 4)
    love.graphics.setColor(1, 1, 1, 1)
end

-- 只读：给测试/调试用的当前帧信息
function Anim.debugInfo(a)
    return a.dir, a.state, a.frame
end

return Anim