-- scenes/battle.lua
-- 战斗画面：底图仍是 Game，上层是 BattleMenu 与特效。
-- 注意：旧 main 把按键转给 Battle.keypressed（该函数并不存在），这里改走 BattleMenu。
local Game = require("game")
local Battle = require("battle")
local BattleMenu = require("BattleMenu")
local EffectManager = require("EffectManager")
local Scene = require("core.scene")

return Scene.new("battle", {
    update = function(dt)
        Battle.update(dt)
    end,
    draw = function()
        Game.draw()
        BattleMenu.draw()
        EffectManager.draw(0, 0)
    end,
    keypressed = function(key)
        BattleMenu.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return BattleMenu.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        BattleMenu.mousemoved(x, y)
    end,
    wheelmoved = function(x, y)
        BattleMenu.wheelmoved(x, y)
    end,
})
