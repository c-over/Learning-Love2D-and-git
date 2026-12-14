-- data/structures.lua
local S = {}

-- 符号映射 (方便画图)
-- W=水, F=地板(路), T=树, R=石, P=木板/柱子
-- 这里的字符串必须对应 map.lua 中的 T 表或者素材名

S.well = {
    -- 一个被花朵包围的水井
    {"flower", "flower", "flower"},
    {"flower", "water",  "flower"}, -- 中间是水，模拟水井
    {"flower", "flower", "flower"}
}

S.small_house = {
    -- 简易的小屋 (用 road 模拟地板，tree 模拟墙/柱子)
    {"tree", "tree", "tree", "tree", "tree"},
    {"tree", "road", "road", "road", "tree"},
    {"tree", "road", "road", "road", "tree"},
    {"tree", "road", "road", "road", "tree"},
    {"tree", "tree", nil,    "tree", "tree"}, -- 留个门
    {nil,    nil,    "road", nil,    nil}     -- 门前路
}

S.ruins = {
    -- 石头废墟
    {"rock", nil,    "rock", "rock"},
    {nil,    "rock", nil,    nil},
    {"rock", "rock", nil,    "rock"}
}

S.road_sign = {
    -- 路牌 (用单个特殊的 rock 或者是特定的素材)
    {"rock"} 
}

-- 也可以定义更大的城镇结构...

return S