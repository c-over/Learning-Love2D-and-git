-- scenes/battle.lua
-- 战斗画面：底图仍是 Game，上层是战斗面板与特效。
local Game = require("game")
local Battle = require("battle")
local BattlePanel = require("ui.battle_panel")
local EffectManager = require("EffectManager")
local Fx = require("ui.fx")
local Scene = require("core.scene")

return Scene.new("battle", {
    update = function(dt)
        Battle.update(dt)
    end,
    draw = function()
        Game.draw()
        BattlePanel.draw()
        EffectManager.draw(0, 0)
        Fx.draw(0, 0) -- 战斗里的粒子也走 800×600 虚拟坐标
    end,
    keypressed = function(key)
        BattlePanel.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return BattlePanel.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        BattlePanel.mousemoved(x, y)
    end,
    wheelmoved = function(x, y)
        BattlePanel.wheelmoved(x, y)
    end,
})
