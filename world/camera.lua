-- world/camera.lua
-- 世界摄像机：玩家永远在窗口正中，世界坐标 - 摄像机 = 屏幕坐标。
-- 注意：世界层用真实窗口像素，不是 UI 的虚拟 800x600；UI 层由 ui/coords 负责换算。
local Camera = {}

Camera.x, Camera.y = 0, 0
Camera.w, Camera.h = 0, 0

-- 让摄像机跟随玩家（每帧调用一次足够，绘制/命中都用缓存值）
function Camera.follow(player)
    if not player then return end
    local w, h = love.graphics.getDimensions()
    Camera.w, Camera.h = w, h
    Camera.x = player.x - w / 2
    Camera.y = player.y - h / 2
end

-- 给「只画不更新」的调用方（飘字、调试层）用：没初始化时按当前 Game.player 补算一次
function Camera.current()
    if Camera.w == 0 then
        local Game = package.loaded["game"]
        if Game and Game.player then Camera.follow(Game.player) end
    end
    return Camera.x, Camera.y
end

function Camera.toWorld(sx, sy)
    return sx + Camera.x, sy + Camera.y
end

function Camera.toScreen(wx, wy)
    return wx - Camera.x, wy - Camera.y
end

-- 屏幕坐标 -> 格子坐标
function Camera.screenToTile(sx, sy, tileSize)
    local wx, wy = Camera.toWorld(sx, sy)
    return math.floor(wx / tileSize), math.floor(wy / tileSize), wx, wy
end

return Camera
