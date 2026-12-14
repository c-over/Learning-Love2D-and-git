-- ui/floats.lua
-- 飘字系统：谁都能往里加一条，绘制/老化统一在一处。
-- 坐标含义随场景变化：game/battle 下是世界坐标（跟着摄像机），其余场景按虚拟屏幕坐标解释。
local App = require("core.app")
local Coords = require("ui.coords")

local Floats = {}

Floats.items = {}

function Floats.add(text, x, y, color)
    if text == nil then return end

    table.insert(Floats.items, {
        text = tostring(text),
        x = x, y = y,
        oy = 0,
        life = 1.5,
        color = color or { 1, 1, 1, 1 },
    })
end

function Floats.update(dt)
    for i = #Floats.items, 1, -1 do
        local f = Floats.items[i]
        f.life = f.life - dt
        f.oy = f.oy - dt * 40
        if f.life <= 0 then table.remove(Floats.items, i) end
    end
end

local function cameraOffset()
    local useCamera = (App.scene == "game" or App.scene == "battle")
    if not useCamera then return nil end

    local Game = package.loaded["game"]
    if not (Game and Game.player) then return nil end

    local w, h = love.graphics.getDimensions()
    return Game.player.x - w / 2, Game.player.y - h / 2
end

function Floats.draw()
    if #Floats.items == 0 then return end

    local font = App.fonts.medium or love.graphics.getFont()
    love.graphics.setFont(font)

    local camX, camY = cameraOffset()

    for _, f in ipairs(Floats.items) do
        local sx, sy
        if camX then
            sx, sy = f.x - camX, f.y - camY + f.oy
        else
            sx, sy = Coords.toScreen(f.x, f.y + f.oy)
        end

        love.graphics.setColor(0, 0, 0, f.life)
        love.graphics.print(f.text, sx + 2, sy + 2)

        love.graphics.setColor(f.color[1], f.color[2], f.color[3], f.life)
        love.graphics.print(f.text, sx, sy)
    end

    love.graphics.setColor(1, 1, 1)
end

function Floats.clear()
    Floats.items = {}
end

return Floats
