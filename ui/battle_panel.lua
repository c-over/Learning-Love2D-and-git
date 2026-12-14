-- ui/battle_panel.lua
-- 战斗界面层（原 BattleMenu）：绘制、输入、把 combat 的事件变成看得见的东西。
-- 依赖方向：本文件 -> systems/combat（读状态、发指令）；combat 绝不反向依赖这里。
local App = require("core.app")
local Coords = require("ui.coords")
local Grid = require("ui.grid")
local Player = require("player")
local Config = require("config")
local ItemManager = require("ItemManager")
local MagicManager = require("MagicManager")
local EffectManager = require("EffectManager")
local Combat = require("systems.combat")

local BattlePanel = {}

-- === 布局常量 ===
local PANEL_H = 160
local LOG_PANEL_W = 240
local SLOT_SIZE = 40
local GRID_COLS = 6
local GRID_ROWS = 2

local MAIN_PANEL_W = Coords.virtualWidth - LOG_PANEL_W - 10
local POS_CMD_X = 20
local POS_GRID_X = 120
local POS_EQUIP_X = MAIN_PANEL_W - (40 * 3 + 20)
local EQUIP_GRID_MAP = {
    [1] = "head",       [2] = "body",       [3] = "legs",
    [4] = "main_hand",  [5] = nil,          [6] = "off_hand",
    [7] = "accessory1", [8] = "accessory3", [9] = "accessory2",
}

-- === 界面状态（纯表现，规则不读这里） ===
BattlePanel.activeTab = "item"      -- item / skill / equip
BattlePanel.log = {}                -- { text, time }
BattlePanel.floatTexts = {}
BattlePanel.shake = 0
BattlePanel.tooltip = nil
BattlePanel.visual = {
    state = "idle",     -- idle / hurt / attack / die
    animFrame = 1,
    animTimer = 0,
    animResetTimer = 0,
    flashTimer = 0,
}

local flashShaderCode = [[
    extern number intensity;
    vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords) {
        vec4 texcolor = Texel(texture, texture_coords);
        return mix(texcolor, vec4(1,1,1,texcolor.a), intensity) * color;
    }
]]
local flashShader

-- 特效/飘字锚点：虚拟坐标
local function anchorPos(at)
    local w, h = Coords.virtualWidth, Coords.virtualHeight
    if at == "player" then
        return 100, h - 150
    elseif at == "enemy" then
        return w / 2, (h - PANEL_H) / 2
    end
    return w / 2, h / 2
end

------------------------------------------------------------------------
-- 生命周期
------------------------------------------------------------------------
function BattlePanel.reset()
    BattlePanel.activeTab = "item"
    BattlePanel.log = {}
    BattlePanel.floatTexts = {}
    BattlePanel.shake = 0
    BattlePanel.tooltip = nil

    local v = BattlePanel.visual
    v.state = "idle"
    v.animFrame = 1
    v.animTimer = 0
    v.animResetTimer = 0
    v.flashTimer = 0

    Grid.config("battle_grid", {
        cols = GRID_COLS, rows = GRID_ROWS,
        slotSize = SLOT_SIZE, margin = 5,
        startX = POS_GRID_X,
        startY = Coords.virtualHeight - PANEL_H + 40,
    })
end

function BattlePanel.currentList()
    if BattlePanel.activeTab == "skill" then return Combat.lists.spells end
    if BattlePanel.activeTab == "equip" then return Combat.lists.equips end
    return Combat.lists.items
end

------------------------------------------------------------------------
-- 事件消费：把 combat 的抽象事件变成具体表现
------------------------------------------------------------------------
function BattlePanel.consumeEvents()
    for _, ev in ipairs(Combat.drainEvents()) do
        if ev.kind == "log" then
            table.insert(BattlePanel.log, { text = ev.text, time = love.timer.getTime() })

        elseif ev.kind == "float" then
            local x, y
            if ev.at == "enemy" then
                local w, h = Coords.virtualWidth, Coords.virtualHeight
                x, y = w / 2, h / 2 - 80
            else
                x, y = anchorPos("player")
            end
            table.insert(BattlePanel.floatTexts, { text = ev.text, x = x, y = y, color = ev.color, life = 1.5, oy = 0 })

        elseif ev.kind == "shake" then
            BattlePanel.shake = math.max(BattlePanel.shake, ev.amount or 0)

        elseif ev.kind == "effect" then
            local x, y = anchorPos(ev.at)
            EffectManager.spawn(ev.name, x, y, ev.color, ev.scale, ev.angle)

        elseif ev.kind == "flash" then
            BattlePanel.visual.flashTimer = ev.time or 0.15

        elseif ev.kind == "anim" then
            local v = BattlePanel.visual
            v.state = ev.state
            v.animFrame = 1
            v.animResetTimer = ev.hold or 0
        end
    end
end

function BattlePanel.update(dt)
    BattlePanel.consumeEvents()

    local v = BattlePanel.visual
    local enemy = Combat.state.enemy

    if v.flashTimer > 0 then v.flashTimer = math.max(0, v.flashTimer - dt) end

    if v.animResetTimer > 0 then
        v.animResetTimer = v.animResetTimer - dt
        if v.animResetTimer <= 0 and enemy and enemy.hp > 0 then v.state = "idle" end
    end

    if enemy and enemy.texture then
        local frames = (enemy.animConfig and enemy.animConfig[v.state]) or { 1 }
        v.animTimer = v.animTimer + dt
        if v.animTimer > 0.15 then
            v.animTimer = 0
            v.animFrame = v.animFrame + 1
            if v.animFrame > #frames then
                v.animFrame = (v.state == "die") and #frames or 1
            end
        end
    end

    if BattlePanel.shake > 0 then
        BattlePanel.shake = math.max(0, BattlePanel.shake - dt * 20)
    end

    for i = #BattlePanel.floatTexts, 1, -1 do
        local f = BattlePanel.floatTexts[i]
        f.life = f.life - dt
        f.oy = f.oy - dt * 40
        if f.life <= 0 then table.remove(BattlePanel.floatTexts, i) end
    end
end

function BattlePanel.addLog(text)
    table.insert(BattlePanel.log, { text = text, time = love.timer.getTime() })
end

------------------------------------------------------------------------
-- 绘制辅助
------------------------------------------------------------------------
local function drawIconButton(x, y, id, count, isEquipped, mpCost)
    local sx, sy = Coords.toScreen(x, y)
    local _, ss = Coords.toScreen(0, SLOT_SIZE)

    local vx, vy = Coords.mouse()
    local isHover = vx >= x and vx <= x + SLOT_SIZE and vy >= y and vy <= y + SLOT_SIZE

    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", sx, sy, ss, ss, 4)
    if isHover then
        love.graphics.setColor(1, 1, 1, 0.3)
        love.graphics.rectangle("fill", sx, sy, ss, ss, 4)
    end
    love.graphics.setColor(0.5, 0.5, 0.5)
    love.graphics.rectangle("line", sx, sy, ss, ss, 4)

    love.graphics.setColor(1, 1, 1)
    local img, quad
    if mpCost then img, quad = MagicManager.getIcon(id)
    else img, quad = ItemManager.getIcon(id) end

    if img then
        local iw = quad and select(3, quad:getViewport()) or img:getWidth()
        local s = (ss * 0.8) / iw
        if quad then love.graphics.draw(img, quad, sx + ss * 0.1, sy + ss * 0.1, 0, s, s)
        else love.graphics.draw(img, sx + ss * 0.1, sy + ss * 0.1, 0, s, s) end
    end

    if isEquipped then love.graphics.setColor(0, 1, 0); love.graphics.print("E", sx + 2, sy + 2) end
    if count and count > 1 then
        love.graphics.setColor(1, 1, 1)
        love.graphics.setFont(App.fonts.small)
        love.graphics.print(count, sx + ss - 15, sy + ss - 15)
    end
    if mpCost then
        love.graphics.setColor(0.4, 0.6, 1)
        love.graphics.setFont(App.fonts.small)
        love.graphics.print(mpCost, sx + 2, sy + ss - 14)
    end

    return isHover
end

-- type: "hp" / "mp"；isFixed=true 用于玩家固定宽度，false 用于怪物按上限撑开
local function drawDynamicBar(entity, x, y, type, isFixed)
    local cur, max, color
    if type == "mp" then
        cur = entity.mp or 0
        max = entity.maxMp or 1
        color = { 0.2, 0.4, 0.9 }
    else
        cur = entity.hp or 0
        max = entity.maxHp or 1
        color = { 0.9, 0.2, 0.2 }
    end

    local barW
    if isFixed then
        barW = 200
    else
        local minW, maxW = 80, Coords.virtualWidth - 100
        barW = math.max(minW, math.min(max * 1.5, maxW))
    end
    local barH = 16

    if not isFixed then x = (Coords.virtualWidth - barW) / 2 end

    love.graphics.setColor(0.2, 0.2, 0.2, 0.8)
    love.graphics.rectangle("fill", x, y, barW, barH)

    love.graphics.setColor(unpack(color))
    local ratio = math.max(0, math.min(cur / max, 1))
    love.graphics.rectangle("fill", x, y, barW * ratio, barH)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", x, y, barW, barH)

    local text
    if isFixed then
        text = (type == "hp") and string.format("HP: %d/%d", entity.hp, entity.maxHp)
                            or string.format("MP: %d/%d", entity.mp, entity.maxMp)
    else
        text = (type == "hp") and string.format("%s Lv.%d: %d", entity.name, entity.level, math.floor(cur))
                            or string.format("MP: %d", math.floor(cur))
    end

    love.graphics.setFont(App.fonts.small or love.graphics.getFont())

    local textLayoutW = 600
    local textX = x + (barW - textLayoutW) / 2

    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.printf(text, textX + 1, y + barH + 5 + 1, textLayoutW, "center")
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf(text, textX, y + barH + 5, textLayoutW, "center")
end

------------------------------------------------------------------------
-- 主绘制
------------------------------------------------------------------------
function BattlePanel.draw()
    local state = Combat.state
    local visual = BattlePanel.visual
    local w, h = Coords.virtualWidth, Coords.virtualHeight

    -- 1. 场景遮罩
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())

    -- 2. 怪物 + 震动
    local isShaking = BattlePanel.shake > 0
    if isShaking then
        local dx = math.random(-BattlePanel.shake, BattlePanel.shake)
        local dy = math.random(-BattlePanel.shake, BattlePanel.shake)
        love.graphics.push()
        love.graphics.translate(dx, dy)
    end

    local enemy = state.enemy
    if enemy then
        local cx, cy = w / 2, (h - PANEL_H) / 2

        if visual.flashTimer > 0 then
            if not flashShader then flashShader = love.graphics.newShader(flashShaderCode) end
            love.graphics.setShader(flashShader)
            flashShader:send("intensity", 0.8)
        end

        love.graphics.setColor(1, 1, 1)
        if enemy.texture then
            if enemy.quads and enemy.animConfig then
                local frames = enemy.animConfig[visual.state] or { 1 }
                local frameIdx = frames[visual.animFrame] or 1
                local q = enemy.quads[frameIdx]
                if q then
                    local _, _, qw, qh = q:getViewport()
                    love.graphics.draw(enemy.texture, q, cx, cy, 0, 3, 3, qw / 2, qh / 2)
                else
                    love.graphics.draw(enemy.texture, cx, cy, 0, 3, 3,
                        enemy.texture:getWidth() / 2, enemy.texture:getHeight() / 2)
                end
            else
                local iw, ih = enemy.texture:getDimensions()
                love.graphics.draw(enemy.texture, cx, cy, 0, 3, 3, iw / 2, ih / 2)
            end
        else
            love.graphics.setColor(1, 0, 0)
            love.graphics.rectangle("fill", cx - 32, cy - 32, 64, 64)
        end
        love.graphics.setShader()

        drawDynamicBar(enemy, 0, cy + 80, "hp", false)
    end

    if isShaking then love.graphics.pop() end

    -- 3. UI 面板
    local panelY = h - PANEL_H
    local sx, sy = Coords.toScreen(0, panelY)
    local sw, sh = Coords.toScreen(w, PANEL_H)
    love.graphics.setColor(0.1, 0.1, 0.12, 0.95)
    love.graphics.rectangle("fill", sx, sy, sw, sh)
    love.graphics.setColor(0.5, 0.5, 0.5)
    love.graphics.line(sx, sy, sx + sw, sy)

    -- A. 玩家状态
    local pX, pY = 20, panelY + 30
    drawDynamicBar(Player.data, pX, pY, "hp", true)
    drawDynamicBar(Player.data, pX, pY + 45, "mp", true)

    -- B. 指令按钮
    local cmdY = panelY + 25
    local btnW, btnH, gap = 80, 35, 10
    local cmds = { "攻击", "防御", "逃跑" }
    local vx, vy = Coords.mouse()

    for i, label in ipairs(cmds) do
        local by = cmdY + (i - 1) * (btnH + gap)
        local bsx, bsy = Coords.toScreen(POS_CMD_X, by)
        local bsw, bsh = Coords.toScreen(btnW, btnH)
        local isHover = vx >= POS_CMD_X and vx <= POS_CMD_X + btnW and vy >= by and vy <= by + btnH
        love.graphics.setColor(isHover and { 0.3, 0.3, 0.3 } or { 0.2, 0.2, 0.2 })
        love.graphics.rectangle("fill", bsx, bsy, bsw, bsh, 4)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("line", bsx, bsy, bsw, bsh, 4)
        love.graphics.printf(label, bsx, bsy + (bsh - 16) / 2, bsw, "center")
    end

    -- C. 物品/魔法/装备网格
    Grid.useConfig("battle_grid")
    local list = BattlePanel.currentList()
    BattlePanel.tooltip = nil

    local tabs = { { k = "item", t = "物品" }, { k = "skill", t = "魔法" }, { k = "equip", t = "装备" } }
    local tabW = 50
    for i, t in ipairs(tabs) do
        local tx = POS_GRID_X + (i - 1) * (tabW + 10)
        local tsx, tsy = Coords.toScreen(tx, panelY + 10)
        local tsw, tsh = Coords.toScreen(tabW, 20)
        if BattlePanel.activeTab == t.k then love.graphics.setColor(0.2, 0.6, 1)
        else love.graphics.setColor(0.3, 0.3, 0.3) end
        love.graphics.rectangle("fill", tsx, tsy, tsw, tsh, 3)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(t.t, tsx, tsy + 3, tsw, "center")
    end

    local function render(idx, x, y, ww, hh, slotState)
        local item = list[idx]
        if not item then return end

        if slotState.hovered then
            love.graphics.setColor(1, 1, 1, 0.2)
            love.graphics.rectangle("fill", x, y, ww, hh)
            BattlePanel.tooltip = (BattlePanel.activeTab == "skill") and item or ItemManager.get(item.id)
        end

        love.graphics.setColor(0.4, 0.4, 0.4)
        love.graphics.rectangle("line", x, y, ww, hh)

        local img, quad
        if BattlePanel.activeTab == "skill" then img, quad = MagicManager.getIcon(item.id)
        else img, quad = ItemManager.getIcon(item.id) end

        love.graphics.setColor(1, 1, 1)
        if img then
            local iw = quad and select(3, quad:getViewport()) or img:getWidth()
            local s = (ww * 0.8) / iw
            if quad then love.graphics.draw(img, quad, x + ww * 0.1, y + hh * 0.1, 0, s, s)
            else love.graphics.draw(img, x + ww * 0.1, y + hh * 0.1, 0, s, s) end
        end
        if item.count and item.count > 1 then love.graphics.print(item.count, x + ww - 15, y + hh - 15) end
        if item.mp then
            love.graphics.setColor(0.4, 0.6, 1)
            love.graphics.print(item.mp, x + 2, y + hh - 14)
        end
        if item.equipSlot then
            love.graphics.setColor(0, 1, 0)
            love.graphics.print("E", x + 2, y + 2)
        end
    end

    Grid.drawAll(render, list, Grid.hoveredSlotIndex)
    Grid.drawScrollbar(#list)

    -- D. 右侧装备 3x3
    local eqY = panelY + 25
    love.graphics.setColor(1, 1, 0.6)
    love.graphics.print("装备", Coords.toScreen(POS_EQUIP_X, eqY - 20))

    for i = 1, 9 do
        local col = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        local dx = POS_EQUIP_X + col * (SLOT_SIZE + 5)
        local dy = eqY + row * (SLOT_SIZE + 5)

        local slotKey = EQUIP_GRID_MAP[i]
        local def = slotKey and Player.data.equipment[slotKey] or nil

        if def then
            if drawIconButton(dx, dy, def.id, nil, true, nil) then BattlePanel.tooltip = def end
        else
            local esx, esy = Coords.toScreen(dx, dy)
            local _, ess = Coords.toScreen(0, SLOT_SIZE)
            love.graphics.setColor(1, 1, 1, 0.1)
            love.graphics.rectangle("line", esx, esy, ess, ess, 4)
        end
    end

    -- E. 日志面板
    local logX, logY = MAIN_PANEL_W + 5, panelY
    local slx, sly = Coords.toScreen(logX, logY)
    local slw, slh = Coords.toScreen(LOG_PANEL_W, PANEL_H)

    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.rectangle("fill", slx, sly, slw, slh)
    love.graphics.setColor(0.6, 0.6, 0.6)
    love.graphics.rectangle("line", slx, sly, slw, slh)

    love.graphics.setColor(1, 0.8, 0.2)
    love.graphics.setFont(App.fonts.medium)
    love.graphics.print("战斗记录", Coords.toScreen(logX + 10, logY + 10))

    local logContentY = logY + 35
    love.graphics.setScissor(slx, sly + 30, slw, slh - 35)

    local count = 0
    for i = #BattlePanel.log, 1, -1 do
        if count >= 6 then break end
        local entry = BattlePanel.log[i]

        love.graphics.setColor(1, 1, 1)
        if string.find(entry.text, "伤害") then love.graphics.setColor(1, 0.6, 0.6) end
        if string.find(entry.text, "恢复") then love.graphics.setColor(0.6, 1, 0.6) end

        love.graphics.setFont(App.fonts.small)
        love.graphics.print(">" .. entry.text, Coords.toScreen(logX + 10, logContentY + count * 20))
        count = count + 1
    end
    love.graphics.setScissor()

    -- F. Tooltip
    if BattlePanel.tooltip then
        local def = BattlePanel.tooltip
        Grid.drawTooltip((def.name or "???") .. "\n" .. (def.description or ""))
    end

    -- G. 飘字
    love.graphics.setFont(App.fonts.large)
    for _, f in ipairs(BattlePanel.floatTexts) do
        local fsx, fsy = Coords.toScreen(f.x, f.y + f.oy)
        love.graphics.setColor(f.color[1], f.color[2], f.color[3], f.life)
        love.graphics.print(f.text, fsx, fsy)
    end
    love.graphics.setColor(1, 1, 1)
end

------------------------------------------------------------------------
-- 输入
------------------------------------------------------------------------
function BattlePanel.mousepressed(x, y, button)
    if button ~= 1 then return end

    local state = Combat.state
    if state.turn ~= "player" or state.phase ~= "idle" then return end

    local vx, vy = Coords.toVirtual(x, y)
    local panelY = Coords.virtualHeight - PANEL_H

    -- 1. 指令按钮
    local cmdY = panelY + 25
    local btnW, btnH, gap = 80, 35, 10
    if vx >= POS_CMD_X and vx <= POS_CMD_X + btnW and vy > panelY then
        if vy < cmdY + btnH + gap then Combat.attack()
        elseif vy < cmdY + (btnH + gap) * 2 then Combat.defend()
        else Combat.escape() end
        return
    end

    -- 2. 标签页
    local tabY = panelY + 10
    if vy >= tabY and vy <= tabY + 25 then
        if vx >= POS_GRID_X and vx <= POS_GRID_X + 60 then
            BattlePanel.activeTab = "item"; Grid.scrollOffset = 0; return
        end
        if vx >= POS_GRID_X + 70 and vx <= POS_GRID_X + 130 then
            BattlePanel.activeTab = "skill"; Grid.scrollOffset = 0; return
        end
        if vx >= POS_GRID_X + 140 and vx <= POS_GRID_X + 200 then
            BattlePanel.activeTab = "equip"; Grid.scrollOffset = 0; return
        end
    end

    -- 3. 网格
    local list = BattlePanel.currentList()
    if Grid.checkScrollbarPress(vx, vy, #list) then return end

    local idx = Grid.getIndexAtPosition(vx, vy)
    if idx then
        local target = list[math.floor(Grid.scrollOffset) + idx]
        if target then
            if BattlePanel.activeTab == "item" then Combat.useItem(target)
            elseif BattlePanel.activeTab == "equip" then Combat.toggleEquip(target)
            elseif BattlePanel.activeTab == "skill" then Combat.useSkill(target) end
            Combat.refreshLists()
        end
        return
    end

    -- 4. 装备槽（卸下）
    local eqY = panelY + 25
    local total = 3 * (SLOT_SIZE + 5)
    if vx >= POS_EQUIP_X and vx <= POS_EQUIP_X + total and
       vy >= eqY and vy <= eqY + total then
        local col = math.floor((vx - POS_EQUIP_X) / (SLOT_SIZE + 5))
        local row = math.floor((vy - eqY) / (SLOT_SIZE + 5))
        if col >= 0 and col < 3 and row >= 0 and row < 3 then
            local slotKey = EQUIP_GRID_MAP[row * 3 + col + 1]
            if slotKey then
                for _, item in ipairs(Config.data.inventory) do
                    if item.equipSlot == slotKey then
                        Combat.toggleEquip(item)
                        Combat.refreshLists()
                        break
                    end
                end
            end
        end
    end
end

function BattlePanel.mousemoved(x, y)
    local vx, vy = Coords.toVirtual(x, y)
    if Grid.scrollbar.isDragging then
        Grid.updateScrollbarDrag(vx, vy, #BattlePanel.currentList())
    else
        Grid.hoveredSlotIndex = Grid.getIndexAtPosition(vx, vy)
    end
end

function BattlePanel.wheelmoved(x, y)
    Grid.scroll(-y, #BattlePanel.currentList())
end

function BattlePanel.keypressed(_key) end

return BattlePanel
