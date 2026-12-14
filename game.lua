-- game.lua
-- 大地图控制层：把「世界（map/player/monsters/pickups）」「摄像机」「挖掘」串起来，
-- 再交给 HUD 画最后一层。具体规则都在各自模块里，这里只做装配与分发。
-- （地图编辑/创造那套工具已经搬进资产管理器 dev/map_editor.lua，游戏里不再有。）
local App = require("core.app")
local Core = require("core")
local Map = require("map")
local Camera = require("world.camera")
local Mining = require("systems.mining")
local Exploration = require("systems.exploration")
local HUD = require("ui.hud")
local Player = require("player")
local Anim = require("world.anim")
local Monster = require("monster")
local Merchant = require("merchant")
local ShopUI = require("shop_ui")
local Pickup = require("pickup")
local Battle = require("battle")
local Props = require("world.props")
local Anchors = require("world.anchors")
local Crystal = require("world.crystal")

local Game = {}

Game.tileSize = 32
Game.player = nil
Game.nearMerchant = nil
Game.nearCrystal = nil
Game.isMoving = false

-- 主角贴图：NinjaAdventure（CC0）16×16 帧，绘制放大 3 倍 → 约 48px 高（1.5 格），
-- 比原来的 32px 小人明显大一圈；碰撞只取脚下一小块（20×14），不会被头挡住走位。
local HERO_ANIM = {
    path = "assets/actors/hero_walk.png",
    sheets = { idle = "assets/actors/hero_idle.png" },
    fw = 16, fh = 16, scale = 3,
    dirAxis = "col",
    dirIndex = { down = 0, up = 1, left = 2, right = 3 },
    clips = { idle = { 1 }, walk = { 1, 2, 3, 4 } },
    fps = { idle = 1, walk = 9 },
}

Game.playerW, Game.playerH = 20, 14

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

    -- 出生点：第一次进图时把落点记成"出生点"，地图传送/死亡重生都用它
    Exploration.reset()
    Exploration.revealAround(safeX, safeY, Game.tileSize, 2)
    if not Player.data.respawnX or not Player.data.respawnY then
        require("config").setRespawn(safeX, safeY)
    end

    -- 世界内容：村庄/木桥/天然水晶（按扇区生成，走到哪补到哪）
    Props.ensureAround(Player.data.x, Player.data.y)
    Crystal.reset()

    -- 运行时字段（不进存档）
    -- 碰撞盒在脚下：20×14，贴图 48px 高从脚底往上长，视觉和手感才对得上
    Player.data.w = Game.playerW
    Player.data.h = Game.playerH
    Player.data.speed = Player.data.speed or 240
    -- 存档不存 image/quad userdata，必须重建动画
    Player.data.anim = Anim.new(HERO_ANIM)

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
    -- 朝向由 Core 写进 anim.dir（按键方向），这里只推进帧
    Anim.tick(Game.player.anim, dt, Game.player.anim.dir, Game.isMoving and "walk" or "idle")

    -- 走过的地块记进「已探索」，地图界面只显示这些区域
    Exploration.markPixel(Game.player.x, Game.player.y, Game.tileSize)

    Monster.update(dt, Game.player, Game.tileSize, Core)
    Pickup.update(dt, Game.player, Game.tileSize, Core, App.audio.coin)

    local i, monster = Monster.checkCollision(Game.player, Core.aabbOverlap)
    if i then Battle.enterBattle(i, monster) end

    -- 按住左键持续挖掘
    Mining.update(dt, {
        player = Game.player,
        camera = Camera,
        tileSize = Game.tileSize,
        map = Map,
        blocked = HUD.isHovering,
        toolEfficiency = Player.getToolEfficiency,
    })

    Game.nearMerchant = Merchant.checkCollision(Game.player)

    Props.ensureAround(Game.player.x, Game.player.y)
    Crystal.update(dt)
    Game.nearCrystal = Props.nearestCrystal(Game.player.x, Game.player.y, 64)
end

-- ===== 绘制 =====
function Game.draw()
    Camera.follow(Game.player)

    -- 1. 地图（水面、地面、树石）
    Map.draw(Camera.x, Camera.y)

    -- 1.1 调试网格（App.flags.grid）：检查房屋/道路有没有压在格子上
    if App.flags.grid then
        love.graphics.setColor(1, 1, 1, 0.16)
        local ts = Game.tileSize
        local w, h = love.graphics.getDimensions()
        local x0 = -Camera.x % ts
        local y0 = -Camera.y % ts
        for x = x0, w, ts do love.graphics.line(x, 0, x, h) end
        for y = y0, h, ts do love.graphics.line(0, y, w, y) end
        love.graphics.setColor(1, 1, 1)
    end

    -- 1.5 桥面与房屋（桥压在水上、房子压在草地上）
    Props.drawGround(Camera.x, Camera.y)
    Props.drawBuildings(Camera.x, Camera.y)

    -- 2. 玩家：贴图以「脚下中心」为锚点，挖掘时给一点左右抖动当挥砍动作
    local p = Game.player
    local feetX = p.x + p.w / 2 - Camera.x
    local feetY = p.y + p.h - Camera.y
    local swingX = 0
    if Mining.isActive() then
        swingX = math.sin(love.timer.getTime() * 26) * 2
    end

    Anim.shadow(feetX, feetY, 12, 4, 0.2)
    Anim.draw(p.anim, feetX, feetY, { offsetX = swingX })

    -- 3. 实体（怪物、商人、掉落物），必须在 UI 之前
    Monster.draw(Camera.x, Camera.y)
    Merchant.draw(Camera.x, Camera.y)
    Pickup.draw(Camera.x, Camera.y)

    if Game.nearMerchant then
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("按 Z 键与 " .. Merchant.displayName(Game.nearMerchant) .. " 交谈", 200, 50)
    elseif Game.nearCrystal then
        love.graphics.setColor(0.55, 1, 0.9)
        love.graphics.print("按 Z 使用传送水晶（不耗魔力）", 200, 76)
        love.graphics.setColor(1, 1, 1)
    end

    -- 4. 工具层：挖掘进度
    Mining.draw(Camera, Game.tileSize)

    -- 4.2 水晶（天然水晶 + 玩家锚点）盖在角色之上，避免人被晶体挡住
    Props.drawCrystals(Camera.x, Camera.y)
    Anchors.draw(Camera.x, Camera.y)

    -- 4.5 特效层（贴图动画 + 粒子）：压在世界与实体之上、HUD 之下
    require("EffectManager").draw(Camera.x, Camera.y)
    require("ui.fx").draw(Camera.x, Camera.y)

    -- 5. 最顶层 UI（状态栏 + 任务箭头 + 快捷栏）
    HUD.draw()
end

-- ===== 输入 =====
function Game.keypressed(key)
    -- 1. 商人交互
    if key == "z" and Game.nearMerchant then
        ShopUI.open(Game.nearMerchant)
        return
    end

    -- 天然传送水晶：不耗魔力，传到「另一座水晶」；只有这一座时就回出生点
    if key == "z" and Game.nearCrystal then
        local Teleport = require("systems.teleport")
        local target = Props.otherCrystal(Game.nearCrystal, Game.player.x, Game.player.y)
        local tx, ty
        if target then
            tx, ty = Props.landingNear(target)
            if not tx then tx, ty = target.x, target.y end
        else
            tx, ty = Teleport.spawn()
        end
        local ok, msg = Teleport.teleportTo(tx, ty, { free = true, noSave = true })
        if not ok then
            require("ui.floats").add(msg, Game.player.x, Game.player.y - 40, { 1, 0.5, 0.5 })
        end
        return
    end

    -- 2. 快捷栏（数字键）
    if HUD.keypressed(key) then return end

    -- 2.5 世界地图（传送）：M 打开，地图里选点
    if key == "m" then
        App.switchTo("map")
        return
    end

    -- 3. 背包
    if key == "tab" or key == "e" then
        require("PauseMenu").activeTab = "item"
        App.switchTo("menu")
        return
    end

    -- 4. ESC：进系统菜单
    if key == "escape" then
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
