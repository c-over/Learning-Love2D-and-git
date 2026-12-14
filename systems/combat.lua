-- systems/combat.lua
-- 战斗规则层：回合状态机、伤害结算、敌人 AI 执行、奖励结算。
-- 约束：这里不许出现 love.graphics / EffectManager / Coords / 任何 UI 模块。
-- 需要「让玩家看到什么」，一律 emit 事件，由 ui/battle_panel.lua 消费后变成飘字、日志、屏幕震动和特效。
--
-- 事件类型（Combat.drainEvents() 一次取走全部）：
--   { kind = "log",    text }
--   { kind = "float",  text, at = "enemy"|"player", color }
--   { kind = "shake",  amount }
--   { kind = "effect", name, at, color, scale, angle }
--   { kind = "anim",   at = "enemy", state = "idle"|"hurt"|"attack"|"die", hold }
local Player = require("player")
local Config = require("config")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local MagicManager = require("MagicManager")
local MonsterAI = require("MonsterAI")

local Combat = {}

Combat.state = {
    phase = "idle",          -- idle / acting / victory / defeat
    turn = "player",
    enemy = nil,
    enemyIndex = nil,
    timer = 0,
    nextTurn = "player",
    isDefending = false,
    onResolve = nil,
    ended = false,
}

-- 列表缓存（数据层：战斗中可用的物品/法术/装备）
Combat.lists = { items = {}, spells = {}, equips = {} }

-- 事件队列
Combat.events = {}

Combat.onEnd = nil   -- 由控制层（battle.lua）注入：function(result)

local function emit(ev)
    table.insert(Combat.events, ev)
end

local function log(text)
    emit({ kind = "log", text = text })
end

local function floatText(text, at, color)
    emit({ kind = "float", text = text, at = at, color = color })
end

local function effect(name, at, color, scale, angle)
    emit({ kind = "effect", name = name, at = at, color = color, scale = scale, angle = angle })
end

local function anim(state, hold)
    emit({ kind = "anim", at = "enemy", state = state, hold = hold })
end

function Combat.drainEvents()
    local list = Combat.events
    Combat.events = {}
    return list
end

function Combat.notice(text)
    log(text)
end

------------------------------------------------------------------------
-- 初始化
------------------------------------------------------------------------
function Combat.reset(payload, enemyIndex, onResolve)
    local state = Combat.state
    state.phase = "idle"
    state.turn = "player"
    state.nextTurn = "player"
    state.timer = 0
    state.isDefending = false
    state.ended = false
    state.onResolve = onResolve
    state.enemyIndex = enemyIndex

    state.enemy = {
        name = payload.name,
        level = payload.level or 1,
        hp = payload.hp or 50,
        maxHp = payload.maxHp or 50,
        attack = payload.attack,
        isBoss = payload.isBoss,
        aiType = payload.aiType,
        escapeChance = (payload.isBoss and 0) or (payload.escapeChance or 0.5),

        -- 表现素材（只读引用，交给 UI 用）
        texture = payload.texture,
        quads = payload.quads,
        animConfig = payload.animConfig,
        w = payload.w or 32, h = payload.h or 32,
    }

    Combat.events = {}
    Combat.refreshLists()
end

function Combat.refreshLists()
    local inventory = Config.data.inventory

    Combat.lists.items = {}
    for _, item in ipairs(inventory) do
        local def = ItemManager.get(item.id)
        if def and (def.usable or def.category == "weapon") and def.category ~= "equipment" then
            table.insert(Combat.lists.items, item)
        end
    end

    Combat.lists.equips = {}
    for _, item in ipairs(inventory) do
        local def = ItemManager.get(item.id)
        if def and (def.category == "equipment" or def.category == "weapon") then
            table.insert(Combat.lists.equips, item)
        end
    end

    Combat.lists.spells = {}
    for _, spell in ipairs(MagicManager.getPlayerSpells()) do
        if spell.type == "damage" or spell.type == "heal" or spell.type == "buff" then
            table.insert(Combat.lists.spells, spell)
        end
    end
end

local function canAct()
    local state = Combat.state
    return state.phase == "idle" and state.turn == "player" and not state.ended
end

------------------------------------------------------------------------
-- 玩家行动
------------------------------------------------------------------------
function Combat.attack()
    local state = Combat.state
    if not canAct() then return false end
    state.phase = "acting"

    local enemy = state.enemy
    local baseDmg = Player.data.attack or 10
    local dmg = math.floor(baseDmg * (math.random(90, 110) / 100))
    local isCrit = math.random() < 0.15
    if isCrit then dmg = math.floor(dmg * 1.5) end

    enemy.hp = math.max(enemy.hp - dmg, 0)

    emit({ kind = "shake", amount = isCrit and 8 or 3 })
    log("你攻击了 " .. enemy.name)
    floatText(isCrit and ("暴击 " .. dmg) or tostring(dmg), "enemy", isCrit and { 1, 1, 0.4 } or { 1, 1, 1 })
    -- 暴击换一套更重的编排（刀光更大、多一圈光环、整屏闪一下）
    effect(isCrit and "critical" or "sword", "enemy",
        isCrit and { 1, 0.95, 0.6 } or { 1, 1, 1 },
        isCrit and 2.6 or 2, math.random() * math.pi * 2)
    emit({ kind = "flash", time = 0.15 })
    anim("hurt", 0.5)

    state.timer = 1.0
    state.nextTurn = "enemy"
    return true
end

function Combat.defend()
    local state = Combat.state
    if not canAct() then return false end

    log("防御姿态！")
    state.isDefending = true
    state.phase = "acting"
    state.timer = 0.5
    state.nextTurn = "enemy"
    return true
end

function Combat.escape()
    local state = Combat.state
    if not canAct() then return false end

    if math.random() < state.enemy.escapeChance then
        log("逃跑成功！")
        Combat.finish("escape")
        return true
    end

    log("逃跑失败！")
    state.phase = "acting"
    state.timer = 1.0
    state.nextTurn = "enemy"
    return false
end

-- 返回 true=成功；false,msg=为什么没生效
function Combat.useSkill(target)
    local state = Combat.state
    if not canAct() then return false, "现在不能行动" end

    if Player.data.mp < (target.mp or 0) then
        log("法力不足")
        return false, "法力不足"
    end

    if target.type == "damage" then
        Player.data.mp = Player.data.mp - target.mp
        local dmg = target.power + math.floor((Player.data.attack or 0) * 0.5)
        state.enemy.hp = math.max(state.enemy.hp - dmg, 0)

        emit({ kind = "shake", amount = 8 })
        floatText(tostring(dmg), "enemy", { 0.4, 0.6, 1 })
        log("使用了 " .. target.name)
        effect(target.effect or "explosion", "enemy", target.effectColor or { 1, 1, 1 }, 2)
        if state.enemy.texture then
            emit({ kind = "flash", time = 0.15 })
            anim("hurt", 0.5)
        end

        state.phase = "acting"
        state.timer = 1.0
        state.nextTurn = "enemy"
        return true
    end

    if target.type == "heal" then
        local healAmount = target.power + math.floor((Player.data.level or 1) * 5)
        local success = Player.addHP(healAmount)
        if not success then return false, "生命值已满" end

        Player.data.mp = Player.data.mp - target.mp
        floatText("+" .. healAmount, "player", { 0, 1, 0 })
        log("使用了 " .. target.name)
        effect(target.effect or "heal", "player", target.effectColor or { 1, 1, 1 }, 2)

        state.phase = "acting"
        state.timer = 1.0
        state.nextTurn = "enemy"
        return true
    end

    return false, "该法术无法在战斗中使用"
end

function Combat.useItem(target)
    local state = Combat.state
    if not canAct() then return false, "现在不能行动" end

    -- 战斗里的「使用目标」：物品效果只认它暴露的方法。
    -- 药水/经验药水/金币在战斗里也要能用，所以把 Player 的对应接口都转发出去；
    -- dealDamage 则指向敌人，供投掷类物品使用。
    local proxy = {
        hp = Player.data.hp, maxHp = Player.data.maxHp, mp = Player.data.mp, maxMp = Player.data.maxMp,
        addHP = function(v) return Player.addHP(v) end,
        addMP = function(v) return Player.addMP(v) end,
        addGold = function(v) Player.addGold(v); return true end,
        addLevel = function(v) Player.addLevel(v or 1); return true end,
        gainExp = function(v) Player.gainExp(v); return true end,
        dealDamage = function(v)
            local d = tonumber(v) or 0
            state.enemy.hp = math.max(state.enemy.hp - d, 0)
            floatText("-" .. d, "enemy", { 1, 0, 0 })
            if state.enemy.texture then anim("hurt", 0.5) end
            return true
        end,
    }

    local ok, msg = ItemManager.use(target.id, proxy)
    if not ok then
        log(msg or "无法使用")
        return false, msg
    end

    Inventory:removeItem(target.id, 1)
    Combat.refreshLists()
    log(msg or "使用了物品")
    effect("potion_use", "player", { 1, 1, 1 }, 1)

    state.phase = "acting"
    state.timer = 1.0
    state.nextTurn = "enemy"
    return true
end

-- 换装不消耗回合
function Combat.toggleEquip(target)
    if not canAct() then return false end

    local def = ItemManager.get(target.id)
    if target.equipSlot then
        Player.unequipItem(target)
        log("卸下 " .. (def and def.name or target.id))
    else
        Player.equipItem(target)
        log("装备 " .. (def and def.name or target.id))
    end
    return true
end

------------------------------------------------------------------------
-- 敌人回合
------------------------------------------------------------------------
local function tickPlayerBuffs()
    -- 战斗回合结束：buff 回合数递减 + 中毒结算（原 Player.handleBattleTurnBuffs）
    local died = false
    for id, buff in pairs(Player.data.buffs) do
        if buff.turns then
            buff.turns = buff.turns - 1

            if id == "poison" then
                local dmg = Player.takeDamage(buff.val)
                floatText("中毒 -" .. dmg, "player", { 0.6, 0, 0.8 })
                if Player.data.hp <= 0 then died = true end
            end

            if buff.turns <= 0 then Player.removeBuff(id) end
        end
    end
    return died
end

function Combat.processEnemyTurn()
    local state = Combat.state
    if state.enemy.hp <= 0 or state.ended then return end

    anim("attack", 0.5)

    local enemy = state.enemy
    local action = MonsterAI.decide(enemy)

    if action.type == "debuff" then
        -- 带毒/削弱类攻击以前用 level*8 的公式，现在优先读数据里的 attackDebuff，
        -- 保证普通攻击与技能伤害可以分别配
        local baseDmg = enemy.attackDebuff or enemy.attack or (enemy.level * 8)
        local rawDmg = math.floor(baseDmg * action.damageMult)
        if state.isDefending then rawDmg = math.floor(rawDmg * 0.5) end

        Player.takeDamage(rawDmg)
        Player.addBuff(action.buffId, action.duration, action.turns, action.value)

        emit({ kind = "shake", amount = 5 })
        log(enemy.name .. " 使用 " .. action.name .. "！你中毒了！")
        floatText("中毒", "player", { 0.6, 0, 0.8 })
        effect(action.effect, "player", action.color, 2)

    elseif action.type == "heal" then
        enemy.hp = math.min(enemy.hp + action.amount, enemy.maxHp)
        log(enemy.name .. " 使用了 " .. action.name)
        floatText("+" .. action.amount, "enemy", { 0, 1, 0 })
        effect(action.effect, "enemy", action.color, 3)

    else -- attack
        local baseDmg = enemy.attack or (enemy.level * 10)
        local rawDmg = math.floor(baseDmg * action.damageMult * math.random(90, 110) / 100)

        if state.isDefending then
            rawDmg = math.floor(rawDmg * 0.5)
            log("防御生效！伤害减半。")
        end

        -- takeDamage 内部已扣防御，返回实际伤害
        local actualDmg = Player.takeDamage(rawDmg)

        emit({ kind = "shake", amount = action.damageMult > 1.2 and 10 or 5 })
        log(enemy.name .. " 施放 " .. action.name .. " 造成 " .. actualDmg .. " 伤害")
        floatText("-" .. actualDmg, "player", { 1, 0.2, 0.2 })
        effect(action.effect, "player", action.color, 2)
    end

    if tickPlayerBuffs() then
        state.phase = "defeat"
        state.timer = 2.0
    else
        state.isDefending = false
        state.timer = 1.0
        state.nextTurn = "player"
    end
end

------------------------------------------------------------------------
-- 结束
------------------------------------------------------------------------
function Combat.finish(result)
    local state = Combat.state
    if state.ended then return end
    state.ended = true

    if Combat.onEnd then Combat.onEnd(result) end
end

------------------------------------------------------------------------
-- 更新
------------------------------------------------------------------------
function Combat.update(dt)
    local state = Combat.state
    if state.ended then return end

    if state.timer > 0 then
        state.timer = state.timer - dt
        if state.timer <= 0 then
            if state.phase == "acting" then
                state.phase = "idle"
                state.turn = state.nextTurn

                if state.enemy.hp <= 0 then
                    state.phase = "victory"
                    state.timer = 1.5
                    anim("die")
                elseif Player.data.hp <= 0 then
                    state.phase = "defeat"
                    state.timer = 2.0
                elseif state.turn == "enemy" then
                    state.phase = "acting"
                    Combat.processEnemyTurn()
                end

            elseif state.phase == "victory" then
                Combat.finish("win")
            elseif state.phase == "defeat" then
                Player.data.deathCount = (Player.data.deathCount or 0) + 1
                Combat.finish("lose")
            end
        end
    end
end

------------------------------------------------------------------------
-- 奖励结算（供控制层挂到 onResolve 上）
------------------------------------------------------------------------
function Combat.makeRewardHandler(payload)
    return function(res, idx)
        if res.result == "win" then
            local Monster = require("monster")
            if Monster.list[idx] == payload then table.remove(Monster.list, idx) end

            -- 奖励优先读怪物数据（data/monsters.json 的 reward），
            -- 没配的（例如测试/剧情临时敌人）退回按等级的旧公式
            local reward = payload.reward or {}

            if payload.isBoss then
                -- 任务推进与文案都在 systems/quests.lua + data/quests.json 里，
                -- 这里只负责"BOSS 死了"这个事实（以前这段还漏了把 step 推到 2）
                local Quests = require("systems.quests")
                Quests.onBossKilled(payload.questId or "kill_boss")
                require("pickup").create(payload.x, payload.y, "coin", reward.coin or 5000)
            else
                local exp = reward.exp or (payload.level * 20)
                local gold = reward.gold or (payload.level * 5)
                if exp > 0 then Player.gainExp(exp) end
                if gold > 0 then Player.addGold(gold) end
            end

        elseif res.result == "escape" then
            payload.cooldown = 5
        end
    end
end

return Combat
