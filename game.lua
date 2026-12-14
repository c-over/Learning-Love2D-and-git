-- game.lua
-- 大地图控制层：把「世界（map/player/monsters/pickups）」「摄像机」「挖掘」「创造工具」串起来，
-- 再交给 HUD 画最后一层。具体规则都在各自模块里，这里只做装配与分发。
local App = require("core.app")
local Core = require("core")
local Map = require("map")
local Camera = require("world.camera")
local CreativeTools = require("world.creative_tools")
local Mining = require("systems.mining")
local Floats = require("ui.floats")
local HUD = require("ui.hud")
local Player = require("player")
local PlayerAnimation = require("PlayerAnimation")
local Monster = require("monster")
local Merchant = require("merchant")
local ShopUI = require("shop_ui")
local Pickup = require("pickup")
local Battle = require("battle")

local Game = {}

Game.tileSize = 32
Game.player = nil
Game.nearMerchant = nil
Game.isMoving = false

-- ===== 掉落 =====
local DROP_TABLE = {
    tree = { item = "wood",  min = 3, max = 5 },
    rock = { item = "stone", min = 1, max = 3 },
}

local function dropFromTile(gx, gy, tileType)
    local drop = DROP_TABLE[tileType]
    if not drop then return end

    -- 掉落物生成在格子中心，Pickup.create 内部会给它们向四周炸开的速度
    local cx = gx * Game.tileSize + Game.tileSize / 2
    local cy = gy * Game.tileSize + Game.tileSize / 2
    for _ = 1, love.math.random(drop.min, drop.max) do
        Pickup.create(cx, cy, drop.item, 1)
    end
end

Mining.onMine = dropFromTile

-- ===== 进入世界 =====
function Game.load()
    Core.init() -- 确保 Core 加载了 Map

    if not Player.data then Player.data = {} end

    -- 地图种子：没有就随机一个并立刻写档，保证下次还是同一张图
    if not Player.data.seedX or not Player.data.seedY then
        Player.data.seedX = love.math.random(1000, 999999)
        Player.data.seedY = love.math.random(1000, 999999)
        print("生成新地图种子:", Player.data.seedX, Player.data.seedY)
        require("config").updatePlayer(Player.data)
    else
        print("读取地图种子:", Player.data.seedX, Player.data.seedY)
    end

    Map.seedX = Player.data.seedX or 0
    Map.seedY = Player.data.seedY or 0
    Map.data = {} -- 清空覆盖层，重新生成建筑

    -- 生成建筑（填充 Map.data），范围 200 格
    require("StructureManager").generateWorldPoints(0, 0, 200)

    -- 出生点：读档坐标或原点，再找最近的安全空地
    local targetX, targetY = 0, 0
    if Player.data.x and Player.data.x ~= 0 then
        targetX, targetY = Player.data.x, Player.data.y
    end
    local safeX, safeY = Core.findSpawnPoint(targetX, targetY, 100)
    Player.data.x, Player.data.y = safeX, safeY

    -- 运行时字段（不进存档）
    Player.data.w = Player.data.w or 16
    Player.data.h = Player.data.h or 20
    Player.data.speed = Player.data.speed or 240
    -- 存档不存 image/quad userdata，必须重建动画
    Player.data.anim = PlayerAnimation.load("assets/Character/Idle.png", "assets/Character/Walk.png", 32, 32)

    HUD.load()

    -- 商人摆在玩家身边，具体偏移量来自 data/shop.json
    for _, npc in ipairs(Merchant.list) do
        local offset = npc.spawnOffset or { x = 64, y = 0 }
        npc.x, npc.y = Core.findSpawnPoint(Player.data.x + offset.x, Player.data.y + offset.y, 20)
    end

    Game.player = Player.data

    Player.recalcStats() -- 应用装备加成

    -- 讨伐任务进行中就保证 BOSS 存在（任务状态与坐标都来自 data/quests.json）
    local Quests = require("systems.quests")
    if Quests.isActive("kill_boss") then
        local hasBoss = false
        for _, m in ipairs(Monster.list) do
            if m.isBoss then hasBoss = true break end
        end
        if not hasBoss then
            local spawn = Quests.bossSpawn("kill_boss") or { x = 0, y = -3200 }
            Monster.spawnBoss(spawn.x, spawn.y)
        end
    end

    Camera.follow(Game.player)
end

-- ===== 每帧 =====
function Game.update(dt)
    Camera.follow(Game.player)

    Game.isMoving = Core.updatePlayerMovement(Game.player, dt, Game.tileSize)
    PlayerAnimation.update(Game.player.anim, dt, Game.isMoving, { "down", "up", "right", "left" })

    Monster.update(dt, Game.player, Game.tileSize, Core)
    Pickup.update(dt, Game.player, Game.tileSize, Core, App.audio.coin)

    local i, monster = Monster.checkCollision(Game.player, Core.aabbOverlap)
    if i then Battle.enterBattle(i, monster) end

    if App.flags.creative then
        -- 创造模式：左键画、右键擦、中键吸管、Shift+拖拽框选
        CreativeTools.update({
            player = Game.player,
            camera = Camera,
            tileSize = Game.tileSize,
            blocked = HUD.isHovering,
        })
    else
        -- 生存模式：按住左键持续挖掘
        Mining.update(dt, {
            player = Game.player,
            camera = Camera,
            tileSize = Game.tileSize,
            map = Map,
            blocked = HUD.isHovering,
            toolEfficiency = Player.getToolEfficiency,
        })
    end

    Game.nearMerchant = Merchant.checkCollision(Game.player)
end

-- ===== 绘制 =====
function Game.draw()
    Camera.follow(Game.player)

    -- 1. 地图
    Map.draw(Camera.x, Camera.y)

    -- 2. 玩家
    local spriteOffset = (32 - Game.player.w) / 2
    love.graphics.setColor(1, 1, 1)
    PlayerAnimation.draw(Game.player.anim,
        Game.player.x - spriteOffset - Camera.x,
        Game.player.y - (32 - Game.player.h) - Camera.y,
        Game.isMoving)

    -- 3. 实体（怪物、商人、掉落物），必须在 UI 之前
    Monster.draw(Camera.x, Camera.y)
    Merchant.draw(Camera.x, Camera.y)
    Pickup.draw(Camera.x, Camera.y)

    if Game.nearMerchant then
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("按 Z 键与 " .. Merchant.displayName(Game.nearMerchant) .. " 交谈", 200, 50)
    end

    -- 4. 工具层：框选预览 / 挖掘进度
    if App.flags.creative then
        CreativeTools.draw(Camera)
    else
        Mining.draw(Camera, Game.tileSize)
    end

    -- 5. 最顶层 UI（状态栏 + 任务箭头 + 快捷栏）
    HUD.draw()
end

-- ===== 输入 =====
function Game.keypressed(key)
    -- === 分支 A：创造模式 ===
    if App.flags.creative then
        local CreativeManager = require("CreativeManager")

        -- Tab / E：打开素材库（充当创造模式背包）
        if key == "tab" or key == "e" then
            local AssetViewer = require("dev.asset_viewer")
            AssetViewer.load()
            AssetViewer.currentMode = "tiles"
            App.switchTo("asset_viewer")
            return
        end

        -- Ctrl+C：导出蓝图
        if key == "c" and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")) then
            Floats.add(CreativeManager.exportBlueprint(), Game.player.x, Game.player.y - 60, { 1, 1, 0 })
            return
        end

        -- 数字键：创造模式快捷栏（HUD 内部按 App.flags.creative 走另一套素材）
        if HUD.keypressed(key) then return end

        if key == "escape" then
            require("PauseMenu").activeTab = "system"
            App.switchTo("menu")
        end
        return -- 创造模式不执行生存逻辑
    end

    -- === 分支 B：生存模式 ===

    -- 1. 商人交互
    if key == "z" and Game.nearMerchant then
        ShopUI.open(Game.nearMerchant)
        return
    end

    -- 2. 快捷栏（数字键）
    if HUD.keypressed(key) then return end

    -- 3. 背包
    if key == "tab" or key == "e" then
        require("PauseMenu").activeTab = "item"
        App.switchTo("menu")
        return
    end

    -- 4. ESC：先清掉残留的创造工具状态，再进系统菜单
    if key == "escape" then
        if CreativeTools.hasPendingState() then
            CreativeTools.cancel()
            Floats.add("操作已取消", Game.player.x, Game.player.y - 60, { 1, 1, 1 })
        end
        require("PauseMenu").activeTab = "system"
        App.switchTo("menu")
        return
    end

    -- 5. 调试键
    if App.flags.debug and key == "k" then
        Player.takeDamage(99999)
    end
end

function Game.mousepressed(x, y, button)
    HUD.mousepressed(x, y, button)
end

return Game
