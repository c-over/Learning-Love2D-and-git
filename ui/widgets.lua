-- ui/widgets.lua
-- 通用小控件：按钮命中/点击、调试框、描边文字。
-- 这些原本散在 layout.lua 里，并夹着两个全局泄漏（offsetY、DrawOutlinedText）。
local App = require("core.app")
local Coords = require("ui.coords")

local Widgets = {}

-- 虚拟坐标 -> 按钮序号
function Widgets.buttonIndexAt(vx, vy, buttons)
    for i, btn in ipairs(buttons or {}) do
        if vx >= btn.x and vx <= btn.x + btn.w and
           vy >= btn.y and vy <= btn.y + btn.h then
            return i
        end
    end
    return nil
end

-- 屏幕坐标 -> 悬停按钮序号（鼠标移动回调直接用）
function Widgets.mousemoved(x, y, buttons)
    local vx, vy = Coords.toVirtual(x, y)
    return Widgets.buttonIndexAt(vx, vy, buttons)
end

-- 屏幕坐标 -> 点击按钮；命中则播放按钮音并执行 onClick
function Widgets.mousepressed(x, y, button, buttons)
    if button ~= 1 then return nil end

    local vx, vy = Coords.toVirtual(x, y)
    local index = Widgets.buttonIndexAt(vx, vy, buttons)
    if not index then return nil end

    local btn = buttons[index]
    if App.audio.playButton then App.audio.playButton() end
    if btn.onClick then return btn.onClick() end
    return index
end

-- 调试模式下可视化交互区域
function Widgets.drawDebugBox(x, y, w, h)
    if not App.flags.debug then return end

    local sx, sy = Coords.toScreen(x, y)
    local sw, sh = Coords.toScreen(w, h)

    love.graphics.push("all")
    love.graphics.setLineWidth(2)
    love.graphics.setColor(1, 0, 0, 0.8)
    love.graphics.rectangle("line", sx, sy, sw, sh)
    love.graphics.setColor(1, 0, 0, 0.3)
    love.graphics.line(sx, sy, sx + sw, sy + sh)
    love.graphics.line(sx, sy + sh, sx + sw, sy)
    love.graphics.pop()
end

-- 描边文字（原全局函数 DrawOutlinedText）
function Widgets.outlinedText(text, x, y, font, textColor, outlineColor)
    local oldFont = love.graphics.getFont()
    love.graphics.setFont(font or App.fonts.normal)

    love.graphics.setColor(outlineColor or { 0, 0, 0, 1 })
    for ox = -1, 1 do
        for oy = -1, 1 do
            if ox ~= 0 or oy ~= 0 then
                love.graphics.print(text, x + ox, y + oy)
            end
        end
    end

    love.graphics.setColor(textColor or { 1, 1, 1, 1 })
    love.graphics.print(text, x, y)
    love.graphics.setFont(oldFont)
end

return Widgets
