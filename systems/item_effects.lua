-- systems/item_effects.lua
-- 物品「使用效果」的注册表。
--
-- 以前 items.json 里写 "onUse": "addHP:50"，ItemManager 会把它变成一个闭包，
-- 运行时再去 `target[action]` 动态找方法名。问题有三个：
--   1. 拼错方法名不会报错，只在控制台打一行 Error 然后「用了没反应」；
--   2. 闭包是懒生成的，第一次 get() 时才把 def.onUse 改掉，数据表被就地污染；
--   3. 加一个效果要改 Player，而战斗里用的是另一套 proxy 目标。
--
-- 现在：效果名在加载期就对着这张注册表校验，运行时只调用明确登记过的实现。
-- 每个实现都是「对使用目标的一次能力调用」：目标有这个接口就调，没有就给一句人话，
-- 这样同一个物品在地图上用 Player、在战斗里用 combat proxy 都能跑，且缺能力时不再静默失败。

local ItemEffects = {}
local handlers = {}

-- 登记一条效果。handler(target, amount) -> ok, message
function ItemEffects.register(name, handler)
    assert(type(name) == "string" and name ~= "", "效果名必须是非空字符串")
    assert(type(handler) == "function", "效果 " .. name .. " 缺少实现函数")
    handlers[name] = handler
end

function ItemEffects.has(name)
    return name ~= nil and handlers[name] ~= nil
end

-- 返回 ok, message
function ItemEffects.apply(effect, target)
    if type(effect) ~= "table" or not effect.name then
        return false, "效果格式不正确"
    end
    local handler = handlers[effect.name]
    if not handler then
        return false, "未知效果: " .. tostring(effect.name)
    end
    if not target then return false, "没有使用目标" end

    local ok, message = handler(target, effect.amount)
    if ok == false then
        return false, message or "当前无法使用"
    end
    return true, message
end

-- === 实现 ===

-- 对目标调用一个方法；目标没有这个方法时给出可读原因，而不是报 nil 错误
local function call(target, method, amount, missingMessage)
    local fn = target[method]
    if type(fn) ~= "function" then
        return false, missingMessage or ("使用目标不支持 " .. method)
    end
    local result = fn(amount)
    -- Player.addHP / addMP 满值时会返回 false，正好是「用不了」的语义
    if result == false then return false end
    return true
end

ItemEffects.register("addHP", function(target, amount)
    local ok = call(target, "addHP", amount, "生命值已满")
    if not ok then return false, "生命值已满" end
    return true
end)

ItemEffects.register("addMP", function(target, amount)
    local ok = call(target, "addMP", amount, "魔力值已满")
    if not ok then return false, "魔力值已满" end
    return true
end)

ItemEffects.register("addGold", function(target, amount)
    return call(target, "addGold", amount, "这里不能用金币")
end)

ItemEffects.register("addLevel", function(target, amount)
    return call(target, "addLevel", amount or 1, "这里不能升级")
end)

ItemEffects.register("gainExp", function(target, amount)
    return call(target, "gainExp", amount, "这里不能获得经验")
end)

-- 「锚」写的是 dealDamage:50：把锚当投掷物砸向对手。
-- 地图上的使用目标是 Player，它没有 dealDamage → 明确提示只能在战斗中用；
-- 战斗里用的是 combat 提供的 proxy，它把 dealDamage 实现成「对敌人扣血」。
ItemEffects.register("dealDamage", function(target, amount)
    return call(target, "dealDamage", amount, "此物品只能在战斗中使用")
end)

-- 「锚点水晶」：使用后在当前位置放一个传送锚点。
-- 这条不是"目标的能力调用"，而是世界动作，所以直接走 systems/teleport.lua 的规则
--（容量上限、坐标记录、存盘都在那里；目标表只用来取当前坐标）。
ItemEffects.register("placeAnchor", function(target)
    local Teleport = require("systems.teleport")
    local x = type(target) == "table" and target.x or nil
    local y = type(target) == "table" and target.y or nil
    return Teleport.placeAnchor(x, y)
end)

return ItemEffects
