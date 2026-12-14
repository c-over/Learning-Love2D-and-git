-- battle.lua
-- 战斗的对外门面 + 控制层：把规则（systems/combat）、界面（ui/battle_panel）、
-- 场景与音乐串起来。对外只暴露 start / enterBattle / resolveBattle / update。
local App = require("core.app")
local Combat = require("systems.combat")
local BattlePanel = require("ui.battle_panel")

local Battle = {}

------------------------------------------------------------------------
-- 开始 / 结束
------------------------------------------------------------------------
function Battle.start(enemyPayload, enemyIndex, onResolve)
    Combat.reset(enemyPayload, enemyIndex, onResolve)
    BattlePanel.reset()

    -- 规则层通过这个回调告知「打完了」，本层负责音乐与场景
    Combat.onEnd = function(result)
        if App.audio.boss and App.audio.boss:isPlaying() then
            App.audio.boss:stop()
            App.audio.music:play()
        end
        if Combat.state.onResolve then
            Combat.state.onResolve({ result = result }, Combat.state.enemyIndex)
        end

        if result == "lose" then
            App.switchTo("gameover")
        elseif App.scene == "battle" then
            App.switchTo("game")
        end
    end

    if App.audio.boss and Combat.state.enemy.isBoss then
        App.audio.music:pause()
        App.audio.boss:play()
    end

    App.switchTo("battle")
    Combat.notice("遭遇了 " .. Combat.state.enemy.name)
    BattlePanel.consumeEvents()
end

-- 兼容旧接口：外部（game.lua）只需要这一句
function Battle.enterBattle(enemyIndex, payload)
    if payload.cooldown and payload.cooldown > 0 then return end
    Battle.start(payload, enemyIndex, Combat.makeRewardHandler(payload))
end

function Battle.update(dt)
    Combat.update(dt)
    BattlePanel.update(dt)
end

-- 供调试/冒烟测试读状态
function Battle.state()
    return Combat.state
end

return Battle
