-- systems/save.lua
-- 存档的唯一出入口。以前是「把运行态整个序列化，再把 userdata/函数/anim 抠掉」，
-- 结果是加一个新字段就可能悄悄改存档，读旧档还得靠运气。这里改成显式 schema：
-- 只列出来的字段会被写进存档，读档时同名同类型的才认，缺的一律用默认值补。
local json = require("dkjson")

local Save = {}

Save.VERSION = 3
Save.DEFAULT_FILE = "save.json"

-- ===== 存档字段表 =====
-- 每个字段都要能「用完就能从别的数据重建」，所以 attack/defense/maxHp/maxMp/speed/
-- equipment/anim/w/h 这些派生或运行态字段一个都不存（读档后由 Player.recalcStats 重建）。

-- 必须存在的数值/字符串字段
local PLAYER_FIELDS = {
    name = "string",
    level = "number",
    hp = "number",
    mp = "number",
    exp = "number",
    gold = "number",
    deathCount = "number",
    x = "number",
    y = "number",
    questStatus = "string",      -- handler 只用 "active"
}

-- 可以为空的可选字段（旧档没有就是 nil）
local PLAYER_OPTIONAL = {
    seedX = "number",
    seedY = "number",
    respawnX = "number",
    respawnY = "number",
}

-- 读旧档 / 新档都要有的兜底
local PLAYER_DEFAULTS = {
    name = "Hero",
    level = 1,
    hp = 100,
    mp = 50,
    exp = 0,
    gold = 100,
    deathCount = 0,
    x = 0,
    y = 0,
}

local SETTINGS_DEFAULTS = { volume = 100, language = "en" }

-- ===== 工具 =====
local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function pickNumber(src, key, default)
    local v = src and src[key]
    if isFiniteNumber(v) then return v end
    return default
end

local function pickString(src, key, default)
    local v = src and src[key]
    if type(v) == "string" then return v end
    return default
end

-- 只保留基本类型，避免把表里夹带的函数/对象写进 json；
-- 约定：下划线开头的键是临时缓存（_tmp 之类），一律不入档。
local function copyPlainTable(src, allowedKeys)
    local out = {}
    if type(src) ~= "table" then return out end
    for k, v in pairs(src) do
        local keyOk = type(k) == "string" and not k:find("^_")
        if keyOk and (allowedKeys == nil or allowedKeys[k] ~= nil) then
            if type(v) == "number" or type(v) == "string" or type(v) == "boolean" then
                out[k] = v
            end
        end
    end
    return out
end

-- ===== 收集：运行态 -> 存档 =====
-- runtime = { player = Player.data, inventory = Config.data.inventory, settings = Config.data.settings }
function Save.collect(runtime)
    local player = runtime.player or {}
    local settings = runtime.settings or {}

    local out = {
        version = Save.VERSION,
        settings = {
            volume = pickNumber(settings, "volume", SETTINGS_DEFAULTS.volume),
            language = pickString(settings, "language", SETTINGS_DEFAULTS.language),
        },
        player = {},
        inventory = {},
        anchors = {},
        visited = {},
    }

    for key, kind in pairs(PLAYER_FIELDS) do
        local fallback = PLAYER_DEFAULTS[key]
        if kind == "number" then
            out.player[key] = pickNumber(player, key, fallback or 0)
        else
            out.player[key] = pickString(player, key, fallback or "")
        end
    end
    for key, kind in pairs(PLAYER_OPTIONAL) do
        local v = player[key]
        if kind == "number" and isFiniteNumber(v) then
            out.player[key] = v
        end
    end

    -- 任务列表
    out.player.quests = {}
    if type(player.quests) == "table" then
        for _, q in ipairs(player.quests) do
            if type(q) == "table" and q.id then
                table.insert(out.player.quests, {
                    id = q.id,
                    name = q.name,
                    description = q.description,
                    status = q.status,
                })
            end
        end
    end

    -- 剧情变量（只留字符串/数字/布尔）
    out.player.progress = copyPlainTable(player.progress)

    -- 背包：只留 id / count / equipSlot
    if type(runtime.inventory) == "table" then
        for _, item in ipairs(runtime.inventory) do
            if type(item) == "table" and item.id then
                table.insert(out.inventory, {
                    id = item.id,
                    count = item.count or 1,
                    equipSlot = item.equipSlot,
                })
            end
        end
    end

    -- 传送锚点：只留坐标（名字之类是运行态）
    if type(runtime.anchors) == "table" then
        for _, a in ipairs(runtime.anchors) do
            if type(a) == "table" and isFiniteNumber(a.x) and isFiniteNumber(a.y) then
                table.insert(out.anchors, { x = a.x, y = a.y })
            end
        end
    end

    -- 已探索地块：一串 "cx,cy" 字符串
    if type(runtime.visited) == "table" then
        for _, k in ipairs(runtime.visited) do
            if type(k) == "string" then table.insert(out.visited, k) end
        end
    end

    return out
end

-- ===== 应用：存档 -> 运行态 =====
-- 就地改 store（Config.data），保证 Player.data 与 Config.data.player 仍是同一张表
function Save.apply(data, store)
    store.player = store.player or {}
    store.settings = store.settings or {}
    local p = store.player

    for key, kind in pairs(PLAYER_FIELDS) do
        local fallback = PLAYER_DEFAULTS[key]
        if kind == "number" then
            p[key] = pickNumber(data.player, key, fallback or 0)
        else
            p[key] = pickString(data.player, key, fallback or "")
        end
    end
    for key, kind in pairs(PLAYER_OPTIONAL) do
        local v = data.player and data.player[key]
        p[key] = (kind == "number" and isFiniteNumber(v)) and v or nil
    end

    -- 任务列表
    p.quests = {}
    if type(data.player) == "table" and type(data.player.quests) == "table" then
        for _, q in ipairs(data.player.quests) do
            if type(q) == "table" and q.id then
                table.insert(p.quests, {
                    id = q.id,
                    name = q.name,
                    description = q.description,
                    status = q.status,
                })
            end
        end
    end

    p.progress = copyPlainTable(data.player and data.player.progress)

    -- 设置
    local s = data.settings or {}
    store.settings.volume = pickNumber(s, "volume", SETTINGS_DEFAULTS.volume)
    store.settings.language = pickString(s, "language", SETTINGS_DEFAULTS.language)

    -- 背包
    local inventory = {}
    if type(data.inventory) == "table" then
        for _, item in ipairs(data.inventory) do
            if type(item) == "table" and item.id then
                table.insert(inventory, {
                    id = item.id,
                    count = pickNumber(item, "count", 1),
                    equipSlot = type(item.equipSlot) == "string" and item.equipSlot or nil,
                })
            end
        end
    end
    store.inventory = inventory

    -- 传送锚点
    local anchors = {}
    if type(data.anchors) == "table" then
        for _, a in ipairs(data.anchors) do
            if type(a) == "table" and isFiniteNumber(a.x) and isFiniteNumber(a.y) then
                table.insert(anchors, { x = a.x, y = a.y })
            end
        end
    end
    store.anchors = anchors

    -- 已探索地块
    local visited = {}
    if type(data.visited) == "table" then
        for _, k in ipairs(data.visited) do
            if type(k) == "string" then table.insert(visited, k) end
        end
    end
    store.visited = visited
end

-- ===== 文件读写 =====
-- 写入策略（LÖVE 11 没有 rename，所以用「临时档 + 备份 + 回读校验」凑出可恢复的写入）：
--   1. 序列化 -> 写 <file>.new
--   2. 回读 .new，字节长度不对就放弃，正式档一个字节都不动
--   3. 把现有正式档复制成 <file>.bak
--   4. 写入正式档，再回读校验；不一致就保留 .bak 供下次回退
local function readOne(filename)
    if not love.filesystem.getInfo(filename) then return nil end

    local content = love.filesystem.read(filename)
    if not content then return nil end

    local decoded, _, err = json.decode(content)
    if type(decoded) ~= "table" then
        print("[Save] 存档解析失败: " .. tostring(err) .. " (" .. filename .. ")")
        return nil
    end
    return decoded
end

function Save.read(filename)
    filename = filename or Save.DEFAULT_FILE

    local data = readOne(filename)
    if not data then
        local backup = readOne(filename .. ".bak")
        if backup then
            print("[Save] 主档不可用，已回退到 " .. filename .. ".bak")
            data = backup
        end
    end
    if not data then return nil end

    if data.version ~= Save.VERSION then
        print(string.format("[Save] 读到旧版存档 v%s，按当前 schema 迁移", tostring(data.version or 1)))
    end
    return data
end

function Save.write(data, filename)
    filename = filename or Save.DEFAULT_FILE

    local ok, encoded = pcall(json.encode, data, { indent = true })
    if not ok then
        print("[Save] 序列化失败: " .. tostring(encoded))
        return false
    end

    local tmp = filename .. ".new"
    if not love.filesystem.write(tmp, encoded) then
        print("[Save] 写临时档失败: " .. tmp)
        return false
    end

    -- 临时档自身校验：重新读出来必须和刚写的完全一致
    local check = love.filesystem.read(tmp)
    if check ~= encoded then
        print("[Save] 临时档校验失败，放弃本次写入（正式档未动）")
        love.filesystem.remove(tmp)
        return false
    end

    -- 旧的正式档留一份 .bak
    if love.filesystem.getInfo(filename) then
        local prev = love.filesystem.read(filename)
        if prev then love.filesystem.write(filename .. ".bak", prev) end
    end

    if not love.filesystem.write(filename, encoded) then
        print("[Save] 写正式档失败，回退备份仍在: " .. filename .. ".bak")
        love.filesystem.remove(tmp)
        return false
    end

    love.filesystem.remove(tmp)

    local back = love.filesystem.read(filename)
    if back ~= encoded then
        print("[Save] 正式档回读不一致，可用 " .. filename .. ".bak 回退")
        return false
    end
    return true
end

return Save
