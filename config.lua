-- config.lua
-- 运行态的持有者（Player.data / 背包 / 设置都在这里），存档格式本身在 systems/save.lua。
-- 这样「加一个字段」不会再顺手改掉存档格式：Config 只管内存，Save 只管 schema。
local Config = {}
local Save = require("systems.save")

local function defaultData()
    return {
        settings = { volume = 100, language = "en" },
        player = {
            name = "Hero", level = 1, hp = 100, maxHp = 100, mp = 50, maxMp = 50,
            exp = 0, attack = 10, defense = 5, speed = 240, gold = 100,
            x = 0, y = 0, deathCount = 0,
            progress = {}, quests = {}, equipment = {}, buffs = {},
        },
        inventory = {},
        anchors = {},   -- 传送锚点 {x,y}（systems/teleport.lua 管）
        visited = {},   -- 已探索地块 "cx,cy"（systems/exploration.lua 管）
    }
end

Config.data = defaultData()

-- 开发模式（--smoke / --shots）下关掉写盘，避免测试把真实存档改掉。
Config.saveEnabled = true

-- 只从磁盘读一次：以前 Settings.init 每次进设置页都会重新 Config.load()，
-- 会把内存里还没落盘的进度用旧档覆盖掉。
Config.loaded = false

function Config.save()
    if not Config.saveEnabled then return end
    Save.write(Save.collect({
        player = Config.data.player,
        inventory = Config.data.inventory,
        settings = Config.data.settings,
        anchors = Config.data.anchors,
        visited = Config.data.visited,
    }))
end

function Config.load()
    if Config.loaded then return end
    Config.loaded = true

    local data = Save.read()
    if not data then return end

    print("[Config] Save loaded successfully.")
    Save.apply(data, Config.data)
    Config.data.inventory = Config.data.inventory or {}
    Config.data.anchors = Config.data.anchors or {}
    Config.data.visited = Config.data.visited or {}
end

-- ===== 接口 =====
function Config.updateSettings(key, value)
    if not Config.data.settings then Config.data.settings = {} end
    Config.data.settings[key] = value
    Config.save()
end

function Config.get()
    return Config.data
end

function Config.updatePlayer(info)
    for k, v in pairs(info) do Config.data.player[k] = v end
    Config.save()
end

function Config.setRespawn(x, y)
    Config.data.player.respawnX = x
    Config.data.player.respawnY = y
    Config.save()
end

function Config.getRespawn()
    if Config.data.player then
        return Config.data.player.respawnX, Config.data.player.respawnY
    end
    return nil, nil
end

function Config.updateInventory(newInventory)
    Config.data.inventory = newInventory
    Config.save()
end

return Config
