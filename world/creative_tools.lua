-- world/creative_tools.lua
-- 创造模式的地图编辑工具：画笔 / 橡皮 / 吸管 / 框选导出蓝图。
-- 只在 App.flags.creative 打开时由 game.lua 调用。
local CreativeManager = require("CreativeManager")
local Map = require("map")
local Floats = require("ui.floats")

local CreativeTools = {}

-- ctx = { player, camera, tileSize, blocked, mouse }
-- mouse 可选：{ [1]=bool, [2]=bool, [3]=bool } 覆盖真实鼠标按键（供测试用）
function CreativeTools.update(ctx)
    if ctx.blocked then return end

    local function down(b)
        if ctx.mouse then return ctx.mouse[b] or false end
        return love.mouse.isDown(b)
    end

    local mx, my = love.mouse.getPosition()
    local gx, gy = ctx.camera.screenToTile(mx, my, ctx.tileSize)
    local wx, wy = ctx.camera.toWorld(mx, my)

    local CM = CreativeManager

    -- 1. Shift + 左键拖拽：框选
    if love.keyboard.isDown("lshift") then
        if down(1) then
            if not CM.selection.active then
                CM.selection.active = true
                CM.selection.startX, CM.selection.startY = wx, wy
            end
            CM.selection.endX, CM.selection.endY = wx, wy
        elseif CM.selection.active then
            local msg = CM.exportBlueprint()
            Floats.add(msg, ctx.player.x, ctx.player.y - 60, { 1, 1, 0 })
            CM.selection.active = false
        end
        return
    end

    -- 2. 左键：画当前选中的素材
    if down(1) and CM.selectedTile then
        Map.setTile(gx, gy, CM.selectedTile)
    end

    -- 3. 右键：还原成水（底层）
    if down(2) then
        Map.setTile(gx, gy, "water")
    end

    -- 4. 中键：吸管
    if down(3) then
        local t = Map.getTile(gx, gy)
        if t then CM.selectedTile = t end
    end
end

function CreativeTools.hasPendingState()
    return CreativeManager.selection.active or CreativeManager.selectedTile ~= nil
end

function CreativeTools.cancel()
    CreativeManager.selection.active = false
    CreativeManager.selectedTile = nil
end

function CreativeTools.draw(camera)
    local CM = CreativeManager
    if not CM.selection.active then return end

    local x1 = math.min(CM.selection.startX, CM.selection.endX)
    local y1 = math.min(CM.selection.startY, CM.selection.endY)
    local bw = math.abs(CM.selection.endX - CM.selection.startX)
    local bh = math.abs(CM.selection.endY - CM.selection.startY)
    local sx, sy = camera.toScreen(x1, y1)

    love.graphics.setColor(0, 1, 1, 0.3)
    love.graphics.rectangle("fill", sx, sy, bw, bh)
    love.graphics.setColor(0, 1, 1, 1)
    love.graphics.rectangle("line", sx, sy, bw, bh)
    love.graphics.setColor(1, 1, 1)
end

return CreativeTools
