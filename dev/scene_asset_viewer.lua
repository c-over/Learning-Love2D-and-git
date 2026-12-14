-- dev/scene_asset_viewer.lua
-- 开发用素材查看器的场景适配器（跟着 dev/ 一起不进发行包）。
-- 数据装载仍由调用方（title / game）负责，此处只做输入与绘制转发。
local AssetViewer = require("dev.asset_viewer")
local Scene = require("core.scene")

return Scene.new("asset_viewer", {
    update = function(dt)
        AssetViewer.update(dt)
    end,
    draw = function()
        AssetViewer.draw()
    end,
    keypressed = function(key)
        AssetViewer.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        AssetViewer.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y, dx, dy)
        AssetViewer.mousemoved(x, y, dx, dy)
    end,
    mousereleased = function(x, y, button)
        AssetViewer.mousereleased(x, y, button)
    end,
    wheelmoved = function(x, y)
        AssetViewer.wheelmoved(x, y)
    end,
})
