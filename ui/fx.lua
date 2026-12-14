-- ui/fx.lua
-- 特效编排层：把「一次动作」拆成 贴图动画（data/effects.json 的帧窗口）
-- + 程序化粒子 + 屏幕闪光，编排写在 data/fx.json 里。
--
-- 规则层（systems/combat.lua）只发「effect」事件和一个名字；这里决定这个名字
-- 到底演成什么样。没有编排的旧名字会自动退回单个贴图动画，所以 data 里的
-- effect 字段可以逐步升级，不会一下子全坏。
local EffectManager = require("EffectManager")
local dkjson = require("dkjson")

local Fx = {}

Fx.definitions = {}
Fx.queue = {}      -- 待生成的贴图动画（带延迟）
Fx.particles = {}
Fx.flashes = {}
Fx.audio = {}

------------------------------------------------------------------------
-- 加载
------------------------------------------------------------------------
function Fx.load()
    Fx.definitions = {}
    Fx.queue = {}
    Fx.particles = {}
    Fx.flashes = {}
    Fx.audio = {}

    local path = "data/fx.json"
    if not love.filesystem.getInfo(path) then return end
    local content = love.filesystem.read(path)
    local decoded, _, err = dkjson.decode(content)
    if decoded then
        Fx.definitions = decoded
    else
        print("[Fx] JSON Error: " .. tostring(err))
    end
end

function Fx.preset(name)
    return Fx.definitions[name]
end

function Fx.hasPreset(name)
    return Fx.definitions[name] ~= nil
end

------------------------------------------------------------------------
-- 播放
------------------------------------------------------------------------
local function mixColor(base, tint)
    if not tint then return base end
    if not base then return { tint[1], tint[2], tint[3] } end
    return { base[1] * tint[1], base[2] * tint[2], base[3] * tint[3] }
end

local function playSound(path, volume)
    if not path then return end
    if not Fx.audio[path] then
        if not love.filesystem.getInfo(path) then return end
        Fx.audio[path] = love.audio.newSource(path, "static")
    end
    local s = Fx.audio[path]
    s:stop()
    s:setVolume(volume or 1)
    s:play()
end

-- opts = { delay = 秒 }
function Fx.play(name, x, y, color, scale, angle, opts)
    if not name then return end
    local def = Fx.definitions[name]
    local o = opts or {}
    local delay = o.delay or 0

    -- 没有编排：退回单张动画（旧行为，测试与数据都兼容）
    if not def then
        if EffectManager then
            table.insert(Fx.queue, {
                t = delay, name = name, x = x or 0, y = y or 0,
                color = color, scale = scale or 1, angle = angle or 0,
            })
        end
        return
    end

    -- 编排里的 scale 是「相对一个 64px 格子的倍率」；调用方传进来的 scale 只在
    -- 没有编排的旧路径上生效，否则战斗里 effect(..., 2) 这种旧参数会把整套编排放大两倍。
    local baseScale = def.scale or 1

    for _, s in ipairs(def.sprites or {}) do
        local rot = s.angle or 0
        if s.angleRandom and not angle then
            rot = love.math.random() * math.pi * 2
        elseif angle then
            rot = angle + rot
        end
        local c = mixColor(s.color, color)
        if s.alpha then
            c = c or { 1, 1, 1 }
            c = { c[1], c[2], c[3], s.alpha }
        end
        table.insert(Fx.queue, {
            t = delay + (s.delay or 0),
            name = s.effect,
            x = (x or 0) + (s.dx or 0) * baseScale,
            y = (y or 0) + (s.dy or 0) * baseScale,
            color = c,
            scale = baseScale * (s.scale or 1),
            angle = rot,
        })
    end

    for _, p in ipairs(def.particles or {}) do
        table.insert(Fx.particles, { pending = delay, spec = p, x = x or 0, y = y or 0, scale = baseScale, color = color })
    end

    if def.flash then
        table.insert(Fx.flashes, {
            t = delay, time = def.flash.time or 0.2, alpha = def.flash.alpha or 0.4,
            color = def.flash.color or { 1, 1, 1 },
        })
    end

    if def.sound then playSound(def.sound, def.volume or 1) end
end

-- 纯粒子（没有贴图）也能用
function Fx.burst(x, y, spec, color)
    table.insert(Fx.particles, { pending = 0, spec = spec, x = x, y = y, scale = 1, color = color })
end

function Fx.flash(alpha, color, time)
    table.insert(Fx.flashes, { t = 0, time = time or 0.2, alpha = alpha or 0.4, color = color or { 1, 1, 1 } })
end

function Fx.clear()
    Fx.queue = {}
    Fx.particles = {}
    Fx.flashes = {}
end

------------------------------------------------------------------------
-- 更新
------------------------------------------------------------------------
local function spawnParticle(spec, x, y, scale, color)
    local count = spec.count or 8
    for _ = 1, count do
        local a = love.math.random() * math.pi * 2
        local r = love.math.random() * (spec.spread or 20) * scale
        local ox, oy = math.cos(a) * r, math.sin(a) * r * (spec.flatness or 0.6)
        local speed = love.math.random() * ((spec.speedMax or 80) - (spec.speedMin or 20)) + (spec.speedMin or 20)
        local dir = a + (spec.angleJitter and (love.math.random() - 0.5) * spec.angleJitter or 0)
        local life = love.math.random() * ((spec.lifeMax or 0.6) - (spec.lifeMin or 0.3)) + (spec.lifeMin or 0.3)
        local c = mixColor(spec.color, color) or { 1, 1, 1 }
        table.insert(Fx.particles, {
            x = x + ox, y = y + oy,
            vx = math.cos(dir) * speed, vy = math.sin(dir) * speed - (spec.lift or 0),
            life = life, maxLife = life,
            size = spec.size or 3,
            color = { c[1], c[2], c[3] },
            gravity = spec.gravity or 0,
            drag = spec.drag or 0.92,
            shape = spec.shape or "dot",
        })
    end
end

function Fx.update(dt)
    -- 1. 到点的贴图动画交给 EffectManager
    for i = #Fx.queue, 1, -1 do
        local q = Fx.queue[i]
        q.t = q.t - dt
        if q.t <= 0 then
            table.remove(Fx.queue, i)
            EffectManager.spawn(q.name, q.x, q.y, q.color, q.scale, q.angle)
        end
    end

    -- 2. 粒子：先落地待生成的，再走物理
    for i = #Fx.particles, 1, -1 do
        local p = Fx.particles[i]
        if p.pending then
            p.pending = p.pending - dt
            if p.pending <= 0 then
                spawnParticle(p.spec, p.x, p.y, p.scale, p.color)
                table.remove(Fx.particles, i)
            end
        else
            p.life = p.life - dt
            if p.life <= 0 then
                table.remove(Fx.particles, i)
            else
                p.vy = p.vy + (p.gravity or 0) * dt
                local d = (p.drag or 0.92) ^ (dt * 60)
                p.vx = p.vx * d
                p.vy = p.vy * d
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
            end
        end
    end

    -- 3. 屏幕闪光
    for i = #Fx.flashes, 1, -1 do
        local f = Fx.flashes[i]
        if f.t > 0 then f.t = f.t - dt
        else
            f.left = (f.left or f.time) - dt
            if f.left <= 0 then table.remove(Fx.flashes, i) end
        end
    end
end

------------------------------------------------------------------------
-- 绘制
------------------------------------------------------------------------
function Fx.draw(camX, camY)
    camX = camX or 0
    camY = camY or 0
    if #Fx.particles == 0 then return end

    local oldBlend = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add")

    for _, p in ipairs(Fx.particles) do
        if not p.pending and p.life > 0 then
            local k = math.min(1, p.life / p.maxLife)
            love.graphics.setColor(p.color[1], p.color[2], p.color[3], k)
            local sx, sy = p.x - camX, p.y - camY
            if p.shape == "spark" then
                love.graphics.setLineWidth(p.size)
                love.graphics.line(sx, sy, sx - p.vx * 0.03, sy - p.vy * 0.03)
                love.graphics.setLineWidth(1)
            else
                love.graphics.circle("fill", sx, sy, p.size * (0.5 + k * 0.5), 8)
            end
        end
    end

    love.graphics.setBlendMode(oldBlend)
    love.graphics.setColor(1, 1, 1)
end

-- 屏幕级叠加（闪光）：放在所有场景与 UI 之上，所以坐标用屏幕像素
function Fx.drawOverlay()
    for _, f in ipairs(Fx.flashes) do
        if not f.t or f.t <= 0 then
            local left = f.left or f.time
            local a = f.alpha * math.max(0, left / f.time)
            love.graphics.setColor(f.color[1], f.color[2], f.color[3], a)
            love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
        end
    end
    love.graphics.setColor(1, 1, 1)
end

return Fx
