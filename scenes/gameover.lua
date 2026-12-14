-- scenes/gameover.lua
local GameOver = require("gameover")
local Scene = require("core.scene")

return Scene.new("gameover", {
    draw = function()
        GameOver.draw()
    end,
    mousepressed = function(x, y, button)
        return GameOver.mousepressed(x, y, button)
    end,
})
