-- ui/pause/skill.lua
-- 「魔法技能」页：技能列表 + 菜单内可用技能。
local App = require("core.app")
local Coords = require("ui.coords")
local Widgets = require("ui.widgets")
local Player = require("player")
local MagicManager = require("MagicManager")
local Floats = require("ui.floats")
local S = require("ui.pause.shared")

local Skill = {}

function Skill.draw(pm)
    local spells = MagicManager.getPlayerSpells()
    local L = S.getSkillLayout()

    local sx, sy = Coords.toScreen(L.x, L.y)
    local sw, sh = Coords.toScreen(L.w, L.h)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(App.fonts.large)
    love.graphics.print("魔法技能 (Lv." .. Player.data.level .. ")", sx, sy)

    local _, sHeaderH = Coords.toScreen(0, L.headerH - 10)
    love.graphics.setScissor(sx, sy + sHeaderH, sw, sh - sHeaderH)

    local startY = L.y + L.headerH - pm.skillScroll
    for i, spell in ipairs(spells) do
        local dy = startY + (i - 1) * (L.itemH + L.gap)
        if dy + L.itemH > L.y and dy < L.y + L.h then
            Widgets.drawDebugBox(L.x, dy, L.w, L.itemH)

            local mx, my = love.mouse.getPosition()
            local dsx, dsy = Coords.toScreen(L.x, dy)
            local dsw, dsh = Coords.toScreen(L.w, L.itemH)
            local isHover = (mx >= dsx and mx <= dsx + dsw and my >= dsy and my <= dsy + dsh)

            if isHover then love.graphics.setColor(1, 1, 1, 0.15) else love.graphics.setColor(0, 0, 0, 0.3) end
            love.graphics.rectangle("fill", dsx, dsy, dsw, dsh, 5)
            love.graphics.setColor(1, 1, 1, 0.2)
            love.graphics.rectangle("line", dsx, dsy, dsw, dsh, 5)

            love.graphics.setColor(1, 1, 1, 1)
            local img, quad = MagicManager.getIcon(spell.id)
            local iconSize = select(2, Coords.toScreen(0, 48))
            if img then
                local s = iconSize / (quad and select(3, quad:getViewport()) or img:getWidth())
                if quad then love.graphics.draw(img, quad, dsx + 10, dsy + 10, 0, s, s)
                else love.graphics.draw(img, dsx + 10, dsy + 10, 0, s, s) end
            end

            love.graphics.setFont(App.fonts.medium)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(spell.name, dsx + 70, dsy + 5)

            love.graphics.setFont(App.fonts.small)
            love.graphics.setColor(0.4, 0.6, 1)
            love.graphics.print("MP: " .. spell.mp, dsx + 70, dsy + 35)

            love.graphics.setColor(0.7, 0.7, 0.7)
            love.graphics.printf(spell.description, dsx + 160, dsy + 12, dsw - 260, "left")

            if spell.type == "teleport" then
                love.graphics.setFont(App.fonts.normal)
                love.graphics.setColor(isHover and { 0.4, 1, 1 } or { 0.3, 0.8, 0.9 })
                love.graphics.print("[打开地图]", dsx + dsw - 100, dsy + 25)
            elseif spell.menuUsable then
                love.graphics.setFont(App.fonts.normal)
                love.graphics.setColor(isHover and { 0, 1, 0 } or { 0, 0.7, 0 })
                love.graphics.print("[点击使用]", dsx + dsw - 100, dsy + 25)
            else
                love.graphics.setFont(App.fonts.small)
                love.graphics.setColor(0.5, 0.5, 0.5)
                love.graphics.print("[战斗限定]", dsx + dsw - 100, dsy + 25)
            end
        end
    end
    love.graphics.setScissor()
end

function Skill.click(pm, vx, vy)
    local L = S.getSkillLayout()
    if not (vx > L.x and vx < L.x + L.w and vy > L.y + L.headerH and vy < L.y + L.h) then
        return false
    end

    local spells = MagicManager.getPlayerSpells()
    local startY = L.y + L.headerH - pm.skillScroll
    local unitH = L.itemH + L.gap
    local index = math.floor((vy - startY) / unitH) + 1
    if index <= 0 or index > #spells then return false end

    App.audio.playButton()
    local spell = spells[index]

    -- 传送术：不在这里结算，交给地图界面选点（扣蓝发生在真正跳转时）
    if spell.type == "teleport" then
        App.switchTo("map")
        return true
    end

    if spell.menuUsable then
        local ok, msg = MagicManager.cast(spell.id, Player.data)
        if ok then
            if Floats.add then
                Floats.add(msg, Player.data.x, Player.data.y - 40, { 0, 1, 0 })
            end
            App.switchTo("game")
        else
            if Floats.add then
                Floats.add(msg, vx, vy, { 1, 0, 0 })
            end
        end
    else
        if Floats.add then
            Floats.add("仅战斗可用", vx, vy, { 0.6, 0.6, 0.6 })
        end
    end
    return true
end

return Skill
