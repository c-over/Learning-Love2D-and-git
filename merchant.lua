local Core = require("core")
local Anim = require("world.anim")
local json = require("dkjson")

local Merchant = {}

-- NPC 贴图：同样是 NinjaAdventure（CC0）的村民，16×16 帧放大 3 倍，和主角一个比例。
-- 没有单独的 idle 图，待机就用行走循环的第 1 帧（站姿）。
local NPC_ANIM = {
    path = "assets/actors/villager_walk.png",
    fw = 16, fh = 16, scale = 3,
    dirAxis = "col",
    dirIndex = { down = 0, up = 1, left = 2, right = 3 },
    clips = { idle = { 1 }, walk = { 1, 2, 3, 4 } },
    fps = { idle = 1, walk = 8 },
}

-- ===== 商店内容来自 data/shop.json =====
-- 之前商品 id / 价格 / 库存硬编码在这里，和 items.json 里的价格各说各话（同一个戒指
-- 可能两处价不一样）。现在这里只留「这个商人在哪个城镇、叫什么」，卖什么由数据决定。
local function loadShopData()
    local content = love.filesystem.read("data/shop.json")
    if not content then
        print("[Merchant] 缺少 data/shop.json，商店为空")
        return {}
    end
    local decoded, _, err = json.decode(content)
    if type(decoded) ~= "table" then
        print("[Merchant] data/shop.json 解析失败: " .. tostring(err))
        return {}
    end
    return decoded
end

local SHOP_DATA = loadShopData()

-- 商品表是运行态（买一次就减少库存），所以每次构造一份新表，不共享数据文件里的对象
local function buildItems(shopId)
    local list = {}
    local entry = SHOP_DATA[shopId] or {}
    for _, item in ipairs(entry.items or {}) do
        if item.id then
            table.insert(list, { id = item.id, price = item.price, stock = item.stock })
        end
    end
    return list
end

-- NPC 本身（名字/挂哪个任务/相对玩家的摆放偏移）也来自数据；
-- 真正的世界坐标在 Game.load 里按"玩家身边找空地"算出来
local function buildNpc(shopId)
    local entry = SHOP_DATA[shopId] or {}
    local npc = entry.npc or {}
    local offset = npc.offset or {}
    return {
        w = 32,
        h = 32,
        anim = Anim.new(NPC_ANIM),
        name = npc.name or "商人",
        nameKey = npc.nameKey,
        questId = npc.questId,
        spawnOffset = { x = offset.x or 64, y = offset.y or 0 },
        shopId = shopId,
        items = buildItems(shopId),
    }
end

Merchant.list = {
    buildNpc("default")
}

-- NPC 显示名：优先走剧情文本，加载顺序上 StoryManager 可能在 Merchant 之后才 load，
-- 所以每次绘制时才取文本，而不是在 require 时定死
function Merchant.displayName(npc)
    if not npc then return "" end
    if not npc.nameKey then return npc.name end
    local StoryManager = require("StoryManager")
    local text = StoryManager.getText(npc.nameKey)
    if type(text) == "string" and text:find("Missing Text", 1, true) == nil then
        return text
    end
    return npc.name
end

function Merchant.draw(camX, camY)
    for _, npc in ipairs(Merchant.list) do
        local cx = npc.x + npc.w / 2 - camX
        local feet = npc.y + npc.h - camY

        Anim.shadow(cx, feet, 12, 4, 0.18)
        if npc.anim then
            -- 站桩时轻轻上下浮动一点，别像纸片插在地上
            local breath = math.sin(love.timer.getTime() * 2.2) * 1
            Anim.draw(npc.anim, cx, feet, { offsetY = breath })
        else
            love.graphics.setColor(1, 1, 0)
            love.graphics.rectangle("fill", npc.x - camX, npc.y - camY, npc.w, npc.h)
            love.graphics.setColor(1, 1, 1)
        end

        love.graphics.setColor(1, 1, 1, 0.9)
        love.graphics.print(Merchant.displayName(npc), cx - 16, feet - 54)
        love.graphics.setColor(1, 1, 1)
    end
end

-- 判定距离 < 60 像素即可交互
function Merchant.checkCollision(player)
    for _, npc in ipairs(Merchant.list) do
        if npc.x and Core.getDistance(player, npc) < 60 then
            return npc
        end
    end
    return nil
end

return Merchant
