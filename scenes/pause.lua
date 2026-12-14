-- scenes/pause.lua
-- 暂停菜单。场景名沿用旧代号 "menu"，避免改动散落在 game.lua / PauseMenu.lua 里的跳转。
local PauseMenu = require("PauseMenu")
local Scene = require("core.scene")

return Scene.new("menu", {
    draw = function()
        PauseMenu.draw()
    end,
    keypressed = function(key)
        PauseMenu.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        PauseMenu.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        PauseMenu.mousemoved(x, y)
    end,
    mousereleased = function(x, y, button)
        PauseMenu.mousereleased(x, y, button)
    end,
    wheelmoved = function(x, y)
        PauseMenu.wheelmoved(x, y)
    end,
})
