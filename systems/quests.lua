-- systems/quests.lua
-- 任务规则层：把「一步接一步的剧情流程」从 UI 代码里挪到 data/quests.json。
--
-- 以前这套流程散在三处：
--   ui/shop/dialogue.lua  写死 step 0/1/2/3、按钮文案、奖励物品 id、BOSS 坐标；
--   systems/combat.lua    打死 BOSS 时自己拼一段任务日志文案，而且**没把 step 推到 2**；
--   game.lua             用 questStatus 决定要不要补生成 BOSS。
-- 结果就是「打完 BOSS 回去找商人，对话框还停在"任务进行中"，交不了任务」。
--
-- 现在这里只做规则：读 def、读/写 step 变量、产出一句话文案 key。
-- 生成 BOSS / 发奖励物品这类"世界里的动作"仍然由调用方执行（返回给调用方去做），
-- 这样规则层不依赖 monster / inventory。

local Quests = {}
local json = require("dkjson")
local StoryManager = require("StoryManager")
local Player = require("player")

Quests.defs = {}
local loaded = false

function Quests.load()
    local path = "data/quests.json"
    local content = love.filesystem.read(path)
    if not content then
        print("[Quests] 缺少 " .. path)
        Quests.defs = {}
        loaded = true
        return
    end
    local decoded, _, err = json.decode(content)
    if type(decoded) ~= "table" then
        print("[Quests] 解析失败: " .. tostring(err))
        Quests.defs = {}
    else
        Quests.defs = decoded
    end
    loaded = true
end

function Quests.get(id)
    if not loaded then Quests.load() end
    return Quests.defs[id]
end

function Quests.ids()
    if not loaded then Quests.load() end
    local list = {}
    for id in pairs(Quests.defs) do table.insert(list, id) end
    table.sort(list)
    return list
end

-- === 进度读写 ===

function Quests.step(id)
    local def = Quests.get(id)
    if not def then return 0 end
    return StoryManager.getVar(def.stepVar)
end

function Quests.setStep(id, value)
    local def = Quests.get(id)
    if not def then return end
    StoryManager.setVar(def.stepVar, value)
end

-- 返回 "notStarted" / "active" / "killed" / "done"
function Quests.state(id)
    local def = Quests.get(id)
    if not def then return "notStarted" end
    local steps = def.steps or {}
    local step = Quests.step(id)
    if step >= (steps.done or 3) then return "done" end
    if step >= (steps.killed or 2) then return "killed" end
    if step >= (steps.active or 1) then return "active" end
    return "notStarted"
end

function Quests.isActive(id)
    return Quests.state(id) == "active"
end

function Quests.canAccept(id)
    return Quests.state(id) == "notStarted"
end

function Quests.canTurnIn(id)
    return Quests.state(id) == "killed"
end

-- === 文案 ===

local function text(key, fallback)
    if not key then return fallback end
    return StoryManager.getText(key)
end

function Quests.title(id)
    local def = Quests.get(id)
    return text(def and def.titleKey, id)
end

-- 商人当前该说哪句（按 step 取）
function Quests.greetText(id)
    local def = Quests.get(id)
    if not def then return nil end
    local keys = def.greetKeys or {}
    return text(keys[tostring(Quests.step(id))], nil)
end

-- which = "accept" / "turnIn"
function Quests.buttonText(id, which)
    local def = Quests.get(id)
    if not def then return nil end
    local keys = def.buttonKeys or {}
    return text(keys[which], nil)
end

function Quests.toastText(id, which)
    local def = Quests.get(id)
    if not def then return nil end
    local keys = def.toastKeys or {}
    return text(keys[which], nil)
end

-- === 流程动作 ===

local function logQuest(id, descKey)
    local def = Quests.get(id)
    if not def then return end
    Player.addOrUpdateQuest(id, Quests.title(id), text(descKey, ""))
end

-- 接任务。返回需要调用方执行的「世界动作」：{ spawnBoss = {x=..., y=...} } 或 nil
function Quests.accept(id)
    local def = Quests.get(id)
    if not def or not Quests.canAccept(id) then return nil end
    local accept = def.accept or {}

    Quests.setStep(id, accept.step or 1)
    if accept.status then Player.data.questStatus = accept.status end
    logQuest(id, (def.descKeys or {}).start)

    return { spawnBoss = accept.spawnBoss }
end

-- BOSS 被打死：把 step 推到 onKill.step（这一步以前缺失，导致任务永远交不掉）
function Quests.onBossKilled(id)
    local def = Quests.get(id)
    if not def then return false end
    if Quests.state(id) ~= "active" then return false end
    local onKill = def.onKill or {}

    Quests.setStep(id, onKill.step or 2)
    if onKill.status then Player.data.questStatus = onKill.status end
    logQuest(id, (def.descKeys or {}).killed)
    return true
end

-- 交任务。返回奖励列表 {{id=..., count=...}}，物品发放交给调用方
function Quests.turnIn(id)
    local def = Quests.get(id)
    if not def or not Quests.canTurnIn(id) then return nil end
    local turnIn = def.turnIn or {}

    Quests.setStep(id, turnIn.step or 3)
    if turnIn.status then Player.data.questStatus = turnIn.status end
    logQuest(id, (def.descKeys or {}).done)
    return turnIn.reward or {}
end

-- BOSS 该在哪：任务进行中如果 BOSS 不在场，控制层用这个坐标补生成
function Quests.bossSpawn(id)
    local def = Quests.get(id)
    if not def then return nil end
    return (def.accept and def.accept.spawnBoss) or def.bossSpawn
end

return Quests
