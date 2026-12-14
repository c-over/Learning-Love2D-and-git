-- scenes/game.lua
local App = require("core.app")
local Game = require("game")
local GameUI = require("game_ui")
local Scene = require("core.scene")

return Scene.new("game", {
    update = function(dt)
        Game.update(dt)
    end,
    draw = function()
        Game.draw()
        -- 创造模式下 GameUI 画的是创造快捷栏，且会自己补一次飘字
        if App.flags.creative then
            GameUI.draw()
            GameUI.drawFloatTexts()
        end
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
