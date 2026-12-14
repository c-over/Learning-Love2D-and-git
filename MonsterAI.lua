-- MonsterAI.lua
-- 敌人决策层：只回答「这个回合做什么」，不执行伤害、不碰 UI、不产生特效。
-- 执行在 systems/combat.lua，表现（飘字/特效/震动）由它发事件给 ui/battle_panel.lua。
local MonsterAI = {}

local Behaviors = {}

Behaviors["default"] = function(enemy) -- luacheck: ignore enemy
    return {
        type = "attack",
        name = "普通攻击",
        damageMult = 1.0,
        effect = "hit_physical",
        color = { 1, 1, 1 },
    }
end

Behaviors["bat"] = function(enemy) -- luacheck: ignore enemy
    if love.math.random() < 0.3 then
        return {
            type = "debuff",
            name = "剧毒之牙",
            damageMult = 0.8,
            buffId = "poison",
            turns = 3,
            duration = 15,
            value = 5,
            effect = "hit_physical",
            color = { 0.4, 0, 0.8 },
        }
    end

    return {
        type = "attack",
        name = "超声波",
        damageMult = 1.0,
        effect = "hit_physical",
        color = { 0.8, 0.8, 1 },
    }
end

Behaviors["demon_king"] = function(enemy)
    local hpPct = enemy.hp / enemy.maxHp

    -- 阶段 3：< 30%
    if hpPct < 0.3 then
        local roll = love.math.random()
        if roll < 0.3 then
            return {
                type = "heal",
                name = "暗影治愈",
                amount = math.floor(enemy.maxHp * 0.15),
                effect = "heal",
                color = { 0.5, 0, 0.5 },
            }
        elseif roll < 0.6 then
            return {
                type = "attack",
                name = "深渊爆裂",
                damageMult = 2.5,
                effect = "explosion",
                color = { 0.6, 0, 0.8 },
            }
        end
    end

    -- 阶段 2：< 70%
    if hpPct < 0.7 then
        if love.math.random() < 0.4 then
            return {
                type = "attack",
                name = "毁灭重击",
                damageMult = 1.5,
                effect = "explosion",
                color = { 1, 0.5, 0 },
            }
        end
    end

    -- 阶段 1
    return {
        type = "attack",
        name = "暗黑之触",
        damageMult = 1.0,
        effect = "hit_physical",
        color = { 0.8, 0, 0 },
    }
end

-- 决策入口：返回一个纯数据行动描述
function MonsterAI.decide(enemy)
    local aiFunc = Behaviors[enemy.aiType or "default"] or Behaviors["default"]
    return aiFunc(enemy)
end

-- 供外部查看有哪些 AI（调试/素材检查用）
function MonsterAI.listBehaviors()
    local names = {}
    for name in pairs(Behaviors) do table.insert(names, name) end
    table.sort(names)
    return names
end

return MonsterAI
