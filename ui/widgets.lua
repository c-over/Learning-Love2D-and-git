-- ui/widgets.lua
-- 通用小控件：按钮命中/点击、调试框、描边文字。
-- 这些原本散在 layout.lua 里，并夹着两个全局泄漏（offsetY、DrawOutlinedText）。
local App = require("core.app")
local Coords = require("ui.coords")
local ItemManager = require("ItemManager")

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

local function setColor(c)
    love.graphics.setColor(c[1], c[2], c[3], c[4] or 1)
end

-- 道具格子（背包 / 商店共用）。屏幕坐标入参，调用前已换算好。
-- opts 全部可选，不同界面按需要打开：
--   background, round                     底色与圆角
--   hovered + hoverFill/hoverLine         悬停
--   selected + selectedFill/selectedLine  选中
--   equipped                              已装备：绿色内框 + E 角标
--   iconId, iconScale, iconOffsetY        图标（默认 0.85 居中）
--   count, countPos("bl"|"tr"), countShadow  数量角标
--   cornerText, cornerColor               左上角文字（商店库存）
--   footerText, footerColor, footerY      底部居中文字（价格）
function Widgets.drawSlot(x, y, w, h, opts)
    if not opts then return end
    local round = opts.round or 0

    if opts.background then
        setColor(opts.background)
        love.graphics.rectangle("fill", x, y, w, h, round)
    end

    if opts.hovered then
        if opts.hoverFill then setColor(opts.hoverFill); love.graphics.rectangle("fill", x, y, w, h, round) end
        if opts.hoverLine then setColor(opts.hoverLine); love.graphics.rectangle("line", x, y, w, h, round) end
    end

    if opts.selected then
        if opts.selectedFill then setColor(opts.selectedFill); love.graphics.rectangle("fill", x, y, w, h, round) end
        if opts.selectedLine then setColor(opts.selectedLine); love.graphics.rectangle("line", x, y, w, h, round) end
    end

    if opts.equipped then
        love.graphics.setColor(0, 0.6, 0, 0.3)
        love.graphics.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
        love.graphics.setColor(0, 1, 0, 0.5)
        love.graphics.rectangle("line", x + 2, y + 2, w - 4, h - 4)
    end

    if opts.iconId then
        local img, quad = ItemManager.getIcon(opts.iconId)
        love.graphics.setColor(1, 1, 1, 1)
        if img then
            local iw, ih
            if quad then _, _, iw, ih = quad:getViewport() else iw, ih = img:getWidth(), img:getHeight() end
            local s = math.min(w / iw, h / ih) * (opts.iconScale or 0.85)
            local dx = x + (w - iw * s) / 2
            local dy = y + (h - ih * s) / 2 + (opts.iconOffsetY or 0)
            if quad then love.graphics.draw(img, quad, dx, dy, 0, s, s)
            else love.graphics.draw(img, dx, dy, 0, s, s) end
        end
    end

    if opts.count and opts.count > 1 then
        love.graphics.setFont(opts.countFont or App.fonts.normal)
        local cx, cy
        if opts.countPos == "tr" then
            cx, cy = x + w - 20, y + 2
        else
            cx, cy = x + w - 20, y + h - 20
        end
        if opts.countShadow then
            love.graphics.setColor(0, 0, 0)
            love.graphics.print(opts.count, cx + 1, cy + 1)
        end
        if opts.countColor then setColor(opts.countColor) else love.graphics.setColor(1, 1, 1) end
        love.graphics.print(opts.count, cx, cy)
    end

    if opts.cornerText then
        love.graphics.setFont(App.fonts.small)
        if opts.cornerColor then setColor(opts.cornerColor) else love.graphics.setColor(1, 1, 1) end
        love.graphics.print(opts.cornerText, x + 2, y + 2)
    end

    if opts.equipped then
        love.graphics.setFont(App.fonts.small)
        love.graphics.setColor(1, 1, 0)
        love.graphics.print("E", x + 3, y + 1)
    end

    if opts.footerText then
        love.graphics.setFont(opts.footerFont or App.fonts.normal)
        if opts.footerColor then setColor(opts.footerColor) else love.graphics.setColor(1, 1, 1) end
        love.graphics.printf(opts.footerText, x, y + h - 18, w, "center")
    end

    love.graphics.setColor(1, 1, 1)
end

return Widgets
