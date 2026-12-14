-- systems/item_effects.lua
-- 物品「使用效果」的注册表。
--
-- 以前 items.json 里写 "onUse": "addHP:50"，ItemManager 会把它变成一个闭包，
-- 运行时再去 `target[action]` 动态找方法名。问题有三个：
--   1. 拼错方法名不会报错，只在控制台打一行 Error 然后「用了没反应」；
--   2. 闭包是懒生成的，第一次 get() 时才把 def.onUse 改掉，数据表被就地污染；
--   3. 效果能不能生效完全取决于 Player 有没有同名函数，加一个效果就要改 Player。
--
-- 现在：效果名在加载期就对着这张注册表校验，运行时只调用明确登记过的实现。
-- 想加效果只要在这里 register 一条，数据里写 "效果名:数值" 即可。

local ItemEffects = {}
local handlers = {}
local implemented = {}

-- 登记一条效果。handler(player, amount) -> ok, message
-- 返回 nil 视为成功（与旧行为一致：Player.addGold 之类本来就不返回值）
function ItemEffects.register(name, handler, opts)
    assert(type(name) == "string" and name ~= "", "效果名必须是非空字符串")
    assert(type(handler) == "function", "效果 " .. name .. " 缺少实现函数")
    handlers[name] = handler
    implemented[name] = not (opts and opts.unimplemented)
end

function ItemEffects.has(name)
    return name ~= nil and handlers[name] ~= nil
end

function ItemEffects.isImplemented(name)
    return name ~= nil and implemented[name] == true
end

-- 返回 ok, message
function ItemEffects.apply(effect, player)
    if type(effect) ~= "table" or not effect.name then
        return false, "效果格式不正确"
    end
    local handler = handlers[effect.name]
    if not handler then
        return false, "未知效果: " .. tostring(effect.name)
    end
    if not player then return false, "没有使用目标" end

    local ok, message = handler(player, effect.amount)
    if ok == false then
        return false, message or "当前无法使用"
    end
    return true, message
end

-- === 已实现的效果 ===

ItemEffects.register("addHP", function(player, amount)
    -- Player.addHP 满血时返回 false，这正是「用不了」该有的语义
    return player.addHP(amount)
end)

ItemEffects.register("addMP", function(player, amount)
    return player.addMP(amount)
end)

ItemEffects.register("addGold", function(player, amount)
    player.addGold(amount)
    return true
end)

ItemEffects.register("addLevel", function(player, amount)
    player.addLevel(amount or 1)
    return true
end)

ItemEffects.register("gainExp", function(player, amount)
    player.gainExp(amount)
    return true
end)

-- === 登记了但还没做的效果 ===

-- items.json 里「锚」写的是 "dealDamage:50"，本意应该是把锚当投掷物砸给别人，
-- 但 Player 上从来没有 dealDamage 这个方法，旧代码只会静默失败。
-- 这里显式登记成「未实现」，用的时候会明确告诉玩家，而不是毫无反应。
ItemEffects.register("dealDamage", function()
    return false, "「dealDamage」效果还没实现（需要指定目标）"
end, { unimplemented = true })

return ItemEffects
