-- scenes/map.lua
-- 世界地图（传送）场景适配器：只转发输入与绘制，状态在 ui/world_map.lua。
local WorldMap = require("ui.world_map")
local Scene = require("core.scene")

return Scene.new("map", {
    enter = function()
        WorldMap.start()
    end,
    update = function(dt)
        WorldMap.update(dt)
    end,
    draw = function()
        WorldMap.draw()
    end,
    keypressed = function(key)
        WorldMap.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        WorldMap.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        WorldMap.mousemoved(x, y)
    end,
    mousereleased = function(x, y, button)
        WorldMap.mousereleased(x, y, button)
    end,
    wheelmoved = function(x, y)
        WorldMap.wheelmoved(x, y)
    end,
})
