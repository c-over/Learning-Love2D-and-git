-- scenes/settings.lua
local Settings = require("settings")
local Scene = require("core.scene")

return Scene.new("settings", {
    draw = function()
        Settings.draw()
    end,
    keypressed = function(key)
        Settings.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return Settings.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        Settings.mousemoved(x, y)
    end,
})
