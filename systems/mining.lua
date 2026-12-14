-- systems/mining.lua
-- 按住左键持续挖掘：只关心「这一下算不算在挖、挖了多久、什么时候挖穿」，
-- 掉落和改地形通过回调交给调用方（它才知道 Pickup / Map 怎么用）。
local Mining = {}

Mining.state = {
    active = false,
    timer = 0,
    maxTime = 1.5,      -- 基础挖掘时间（秒）
    targetGx = -1,
    targetGy = -1,
}

Mining.reachPx = 100       -- 玩家到目标格的最大距离
Mining.validTiles = { tree = true, rock = true }

-- 挖穿时调用：onMine(gx, gy, tileType)
Mining.onMine = nil

function Mining.reset()
    Mining.state.active = false
    Mining.state.timer = 0
end

function Mining.stop()
    Mining.reset()
    Mining.state.targetGx, Mining.state.targetGy = -1, -1
end

function Mining.isActive()
    return Mining.state.active
end

-- ctx = {
--   player, camera, tileSize, map,
--   toolEfficiency = function(tileType) -> number,
--   blocked = boolean,  -- 鼠标在 UI 上（HUD.isHovering）
--   mouseDown = boolean, -- 可选：测试时覆盖 love.mouse.isDown(1)
-- }
function Mining.update(dt, ctx)
    local st = Mining.state
    local pressed = ctx.mouseDown
    if pressed == nil then pressed = love.mouse.isDown(1) end

    if ctx.blocked or not pressed then
        Mining.reset()
        return
    end

    local mx, my = love.mouse.getPosition()
    local gx, gy, wx, wy = ctx.camera.screenToTile(mx, my, ctx.tileSize)
    local tile = ctx.map.getTile(gx, gy)

    local dx, dy = ctx.player.x - wx, ctx.player.y - wy
    local dist = math.sqrt(dx * dx + dy * dy)

    if dist >= Mining.reachPx or not Mining.validTiles[tile] then
        Mining.reset()
        return
    end

    -- 目标换了，计时重来
    if gx ~= st.targetGx or gy ~= st.targetGy then
        st.timer = 0
        st.targetGx, st.targetGy = gx, gy
    end

    st.active = true
    local speedMult = ctx.toolEfficiency and ctx.toolEfficiency(tile) or 1
    st.timer = st.timer + dt * speedMult

    if st.timer >= st.maxTime then
        if Mining.onMine then Mining.onMine(gx, gy, tile) end
        -- 恢复成这一格本来的地面（沙漠还是沙，草原才是草），不是一律 grass
        local ground = (ctx.map.groundTypeAt and ctx.map.groundTypeAt(gx, gy)) or "grass"
        ctx.map.setTile(gx, gy, ground)
        Mining.reset()
    end
end

-- 在目标格上方画一条进度条
function Mining.draw(camera, tileSize)
    local st = Mining.state
    if not st.active then return end

    local sx, sy = camera.toScreen(st.targetGx * tileSize, st.targetGy * tileSize)
    local progress = math.min(st.timer / st.maxTime, 1)

    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.rectangle("fill", sx + 4, sy - 10, 24, 6)
    love.graphics.setColor(1, 0.8, 0.2)
    love.graphics.rectangle("fill", sx + 5, sy - 9, 22 * progress, 4)
    love.graphics.setColor(1, 1, 1)
end

return Mining
