-- scenes/game.lua
local Game = require("game")
local Scene = require("core.scene")

-- 注意：HUD 由 Game.draw 的最后一层统一绘制，飘字由 main 注册的全局 draw hook 统一绘制，
-- 这里不再重复画（原来创造模式下会多画一遍 HUD 和飘字）。
return Scene.new("game", {
    update = function(dt)
        Game.update(dt)
    end,
    draw = function()
        Game.draw()
    end,
    keypressed = function(key)
        Game.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return Game.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        Game.mousemoved(x, y)
    end,
})
