local Core = require("core")
local json = require("dkjson")

local Merchant = {}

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
    for _, entry in ipairs(SHOP_DATA[shopId] or {}) do
        if entry.id then
            table.insert(list, { id = entry.id, price = entry.price, stock = entry.stock })
        end
    end
    return list
end

Merchant.list = {
    {
        x = 64, y = 32, w = 32, h = 32,
        name = "商人",
        shopId = "default",
        items = buildItems("default"),
    }
}

function Merchant.draw(camX, camY)
    for _, npc in ipairs(Merchant.list) do
        love.graphics.setColor(1, 1, 0)
        love.graphics.rectangle("fill", npc.x - camX, npc.y - camY, npc.w, npc.h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(npc.name, npc.x - camX, npc.y - camY - 20)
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
