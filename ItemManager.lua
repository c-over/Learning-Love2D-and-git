local ItemManager = {}
local json = require("dkjson")
local ItemEffects = require("systems.item_effects")

-- 1. [核心优化] 全局纹理缓存池
-- 避免同一张图片被重复加载几百次
local textureCache = {}

-- 加载 JSON
local function loadJSON(path)
    local file = love.filesystem.read(path)
    assert(file, "无法读取文件: " .. path)
    return json.decode(file)
end

local raw = loadJSON("data/items.json")

ItemManager.definitions = {}
ItemManager.ids = {}

for sid, def in pairs(raw) do
    local id = tonumber(sid)
    if id then
        ItemManager.definitions[id] = def
        table.insert(ItemManager.ids, id)
    end
end
table.sort(ItemManager.ids)

-- 解析 onUse："addHP:50" / "addMP" / 多条用 | 分隔（"addHP:50|addMP:20"）
-- 解析结果是纯数据 {name=..., amount=...}，不再生成闭包，也不改动物品定义
local function parseEffects(raw)
    if type(raw) ~= "string" or raw == "" then return nil end

    local effects = {}
    for token in raw:gmatch("[^|]+") do
        token = token:match("^%s*(.-)%s*$")
        local name, amountStr = token:match("^([%a_][%w_]*):(%-?%d+%.?%d*)$")
        if not name then
            name = token:match("^([%a_][%w_]*)$")
            amountStr = nil
        end
        if not name then
            return nil, token -- 格式认不出来，交给调用方报错
        end
        table.insert(effects, { name = name, amount = amountStr and tonumber(amountStr) or nil })
    end
    if #effects == 0 then return nil, raw end
    return effects
end

-- 加载期就把效果名对着注册表校验一遍：拼错立刻在启动时看到，而不是用了没反应
local function validateEffects()
    for _, id in ipairs(ItemManager.ids) do
        local def = ItemManager.definitions[id]
        if def.onUse ~= nil then
            local effects, badToken = parseEffects(def.onUse)
            if not effects then
                print(string.format("[ItemManager] 物品 %d(%s) 的 onUse 格式无法识别: %q",
                    id, tostring(def.name), tostring(badToken)))
            else
                local allKnown = true
                for _, effect in ipairs(effects) do
                    if not ItemEffects.has(effect.name) then
                        allKnown = false
                        print(string.format("[ItemManager] 物品 %d(%s) 用了未注册的效果: %s",
                            id, tostring(def.name), effect.name))
                    elseif not ItemEffects.isImplemented(effect.name) then
                        print(string.format("[ItemManager] 物品 %d(%s) 的效果 %s 尚未实现（使用时会提示）",
                            id, tostring(def.name), effect.name))
                    end
                end
                -- 有未注册的效果就整条不生效，避免"一半有效一半静默失败"
                def.effects = allKnown and effects or nil
            end
        end
    end
end
validateEffects()

function ItemManager.get(id)
    return ItemManager.definitions[id]
end

function ItemManager.getAllIds() return ItemManager.ids end

-- 获取物品类别
function ItemManager.getCategory(id)
    local def = ItemManager.get(id)
    return (def and def.category) or "material"
end

-- 使用物品
-- 有多条效果时按顺序执行，只要有一条返回失败就停下，并把原因交回调用方
function ItemManager.use(id, player)
    local def = ItemManager.get(id)
    if not def then return false, "物品不存在" end

    local effects = def.effects
    if not effects then
        -- 数据里写了 onUse 但效果未注册/未实现，也要说清楚原因
        if type(def.onUse) == "string" and def.onUse ~= "" then
            return false, "此物品效果尚未实现"
        end
        return false, "不可使用"
    end

    for _, effect in ipairs(effects) do
        local ok, message = ItemEffects.apply(effect, player)
        if not ok then return false, message or "当前无法使用" end
    end
    return true, "使用了 " .. def.name
end

-- [核心优化] 获取图标
function ItemManager.getIcon(id)
    local def = ItemManager.get(id)
    if not def then return nil end

    -- 1. 如果已经缓存了 Quad 或 Image，直接返回 (极速路径)
    if def._cachedIcon then
        return def._cachedIcon.img, def._cachedIcon.quad, def._cachedIcon.scale
    end

    -- 2. 确定图片路径
    local path = def.iconSheet or def.icon
    if not path then return nil end

    -- 3. [关键] 从全局缓存池获取图片，如果没有才加载
    if not textureCache[path] then
        print("[ItemManager] Loading texture: " .. path)
        textureCache[path] = love.graphics.newImage(path)
    end
    local img = textureCache[path]

    -- 4. 计算 Quad
    local quad = nil
    local scale = 1
    local ICON_TARGET_SIZE = 64 -- 目标显示大小

    if def.iconSheet and def.iconIndex ~= nil then
        -- 假设 Spritesheet 是 32x32 的网格 (RPG Maker 标准)
        -- 你可以根据实际情况调整这个值，或者在 items.json 里配置 "gridSize": 32
        local CELL_SIZE = 64
        
        local sheetW, sheetH = img:getDimensions()
        local cols = math.floor(sheetW / CELL_SIZE)
        
        -- iconIndex 通常是 0-based (如果json里是 1905 这种 RPGMaker 索引)
        -- 你的 items.json 似乎是直接用索引的
        local index = def.iconIndex 
        
        local row = math.floor(index / cols)
        local col = index % cols
        
        quad = love.graphics.newQuad(col * CELL_SIZE, row * CELL_SIZE, CELL_SIZE, CELL_SIZE, sheetW, sheetH)
        
        -- 计算缩放比，使其接近 64px
        scale = ICON_TARGET_SIZE / CELL_SIZE
    else
        -- 单图
        scale = ICON_TARGET_SIZE / img:getWidth()
    end

    -- 5. 缓存结果到 def，下次直接用
    def._cachedIcon = {
        img = img,
        quad = quad,
        scale = scale
    }

    return img, quad, scale
end

-- [优化] 预加载所有资源
function ItemManager.preloadAll()
    print("[ItemManager] Optimizing Preload...")
    local start = love.timer.getTime()
    local count = 0
    
    -- 由于我们加了 textureCache，这里的循环现在非常快
    -- 它实际上只是在计算 Quad 数学坐标，不涉及 IO
    for _, id in ipairs(ItemManager.ids) do
        local img = ItemManager.getIcon(id)
        if img then count = count + 1 end
    end
    
    print(string.format("[ItemManager] Preload finished. Cached %d items in %.4fs", count, love.timer.getTime() - start))
end

return ItemManager