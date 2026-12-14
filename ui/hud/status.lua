-- ui/hud/status.lua
-- 右上角状态栏：HP / MP / EXP 三条 + 生效中的 Buff 列表。
local App = require("core.app")
local Coords = require("ui.coords")
local Player = require("player")
local MagicManager = require("MagicManager")

local Status = {}

local STATUS_MARGIN = 15
local BAR_W = 240
local BAR_H = 26

local COLORS = {
    hp = { 0.9, 0.3, 0.3, 1 },
    mp = { 0.3, 0.5, 0.9, 1 },
    exp = { 0.4, 0.8, 0.4, 1 },
    bgBar = { 0.2, 0.2, 0.2, 0.8 },
    text = { 1, 1, 1, 1 },
    shadow = { 0, 0, 0, 0.8 },
}

-- Buff 名称 -> 法术图标 id
local BUFF_ICON_MAP = {
    invisible = 3,
    poison = 5,
}

local BUFF_LABELS = {
    invisible = "隐身",
    poison = "中毒",
}

local function drawBar(label, cur, max, color, index, sX, sY, sW, sH, sGap)
    local drawY = sY + (index - 1) * (sH + sGap)

    love.graphics.setColor(COLORS.bgBar)
    love.graphics.rectangle("fill", sX, drawY, sW, sH, 6, 6)

    local ratio = math.max(0, math.min(cur / max, 1))
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", sX, drawY, sW * ratio, sH, 6, 6)

    love.graphics.setColor(1, 1, 1, 0.2)
    love.graphics.rectangle("fill", sX, drawY, sW * ratio, sH * 0.4, 6, 6)

    local font = App.fonts.medium or love.graphics.getFont()
    love.graphics.setFont(font)

    local text
    if label == "EXP" then
        text = string.format("%.1f%%", (cur / max) * 100)
    else
        text = string.format("%d / %d", math.floor(cur), math.floor(max))
    end

    local tx = sX + 10
    local ty = drawY + (sH - font:getHeight()) / 2 - 2

    love.graphics.setColor(COLORS.shadow)
    love.graphics.print(label, tx + 1, ty + 1)
    love.graphics.printf(text, sX, ty + 1, sW - 10, "right")

    love.graphics.setColor(COLORS.text)
    love.graphics.print(label, tx, ty)
    love.graphics.printf(text, sX, ty, sW - 10, "right")
end

local function drawBuffs(sX, sW, sBSize, sGap, containerH)
    if not Player.data.buffs then return end

    local buffStartY = STATUS_MARGIN + containerH + 5
    local buffH = 24
    local buffGap = 4
    local count = 0

    for id, buff in pairs(Player.data.buffs) do
        if buff.timer > 0 then
            local currentY = buffStartY + count * (buffH + buffGap)

            local bsx, bsy = Coords.toScreen(Coords.virtualWidth - BAR_W - STATUS_MARGIN, currentY)
            local bsw, bsh = Coords.toScreen(BAR_W, buffH)

            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.rectangle("fill", bsx, bsy, bsw, bsh, 4)

            local magicId = BUFF_ICON_MAP[id]
            local iconDrawn = false

            if magicId then
                local img, quad = MagicManager.getIcon(magicId)
                if img then
                    love.graphics.setColor(1, 1, 1)
                    local targetSize = bsh - 4
                    local iw, ih
                    if quad then _, _, iw, ih = quad:getViewport() else iw, ih = img:getWidth(), img:getHeight() end
                    local scale = targetSize / ih
                    if quad then love.graphics.draw(img, quad, bsx + 2, bsy + 2, 0, scale, scale)
                    else love.graphics.draw(img, bsx + 2, bsy + 2, 0, scale, scale) end
                    iconDrawn = true
                end
            end

            if not iconDrawn then
                local c = (id == "poison") and { 0.8, 0.2, 0.8 } or { 0.5, 0.5, 0.5 }
                love.graphics.setColor(c)
                love.graphics.rectangle("fill", bsx + 4, bsy + 4, bsh - 8, bsh - 8, 2)
            end

            love.graphics.setColor(1, 1, 1)
            love.graphics.setFont(App.fonts.small or love.graphics.getFont())
            love.graphics.print(BUFF_LABELS[id] or id, bsx + bsh + 5, bsy + 5)
            love.graphics.printf(string.format("%.1fs", buff.timer), bsx, bsy + 5, bsw - 5, "right")

            count = count + 1
        end
    end
end

function Status.draw()
    local vX = Coords.virtualWidth - BAR_W - STATUS_MARGIN
    local vY = STATUS_MARGIN
    local containerH = BAR_H * 3 + 8 * 2 + 10

    local sX, sY = Coords.toScreen(vX, vY)
    local sW, sH = Coords.toScreen(BAR_W, BAR_H)
    local sContainerH = select(2, Coords.toScreen(0, containerH))
    local _, sGap = Coords.toScreen(0, 8)
    local _, sPad = Coords.toScreen(0, 5)

    love.graphics.setColor(0, 0, 0, 0.4)
    love.graphics.rectangle("fill", sX - sPad, sY - sPad, sW + sPad * 2, sContainerH, 10, 10)

    drawBar("HP", Player.data.hp, Player.data.maxHp, COLORS.hp, 1, sX, sY, sW, sH, sGap)
    drawBar("MP", Player.data.mp, Player.data.maxMp, COLORS.mp, 2, sX, sY, sW, sH, sGap)
    -- 升级所需经验先按「等级 × 100」估算
    drawBar("EXP", Player.data.exp, Player.data.level * 100, COLORS.exp, 3, sX, sY, sW, sH, sGap)

    drawBuffs(sX, sW, sH, sGap, containerH)

    love.graphics.setColor(1, 1, 1)
end

return Status
