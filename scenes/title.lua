-- scenes/title.lua
local Title = require("title")
local Scene = require("core.scene")

return Scene.new("title", {
    enter = function(prev)
        Title.load()
    end,
    update = function(dt)
        Title.update(dt)
    end,
    draw = function()
        Title.draw()
    end,
    keypressed = function(key)
        Title.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return Title.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        Title.mousemoved(x, y)
    end,
})
