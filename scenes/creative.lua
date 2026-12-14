-- scenes/creative.lua
-- 创造模式素材库。旧 main 只画不接收输入，等于进得去出不来；这里补全输入转发。
local CreativeMenu = require("CreativeMenu")
local Game = require("game")
local Scene = require("core.scene")

return Scene.new("creative_menu", {
    enter = function(prev)
        CreativeMenu.load()
    end,
    draw = function()
        Game.draw()   -- 背景保留地图
        CreativeMenu.draw()
    end,
    keypressed = function(key)
        CreativeMenu.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        CreativeMenu.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        CreativeMenu.mousemoved(x, y)
    end,
    wheelmoved = function(x, y)
        CreativeMenu.wheelmoved(x, y)
    end,
})
