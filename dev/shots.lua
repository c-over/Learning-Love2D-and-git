-- dev/shots.lua
-- 截图工具：`love . --shots` 依次切到各场景、等转场结束后存 PNG。
-- 图片落在存档目录的 shots/ 下（%APPDATA%\LOVE\firstgame2\shots\）。
-- 用途：重构 UI 后逐屏肉眼核对，弥补冒烟测试「只验证不崩、不验证坐标」的缺口。
local App = require("core.app")

local Shots = {}

Shots.active = false
Shots.queue = {}
Shots.index = 0
Shots.framesLeft = 0
Shots.shotPending = false

local function gotoEntry(entry)
    -- 每张图默认关掉调试开关，避免上一张（世界地图调试）的红框/面板漏到后面几屏
    local App = require("core.app")
    App.flags.debug = false

    if entry.setup then
        local ok, err = pcall(entry.setup)
        if not ok then print("[SHOT] setup 失败 " .. entry.file .. ": " .. tostring(err)) end
    end
    if App.scene ~= entry.scene then App.switchTo(entry.scene) end
    Shots.framesLeft = entry.frames or 45   -- 默认 45 帧 ≈ 0.75s，足够走完淡入
    Shots.shotPending = false
end

function Shots.next()
    Shots.index = Shots.index + 1
    local entry = Shots.queue[Shots.index]
    if not entry then
        print("==== SHOTS END ====")
        io.stdout:flush()
        Shots.active = false
        love.event.quit(0)
        return
    end
    gotoEntry(entry)
end

function Shots.start()
    love.filesystem.createDirectory("shots")
    Shots.active = true
    Shots.index = 0

    local PauseMenu = require("PauseMenu")
    local Merchant = require("merchant")
    local Battle = require("battle")

    Shots.queue = {
        { scene = "title", file = "01_title.png" },
        {
            scene = "game", file = "02_game_hud.png",
            setup = function() require("title").buttons[1].onClick() end,
        },
        {
            scene = "game", file = "02b_game_float.png",
            setup = function()
                local Game = require("game")
                local Floats = require("ui.floats")
                if Game.player then
                    Floats.add("飘字测试 +20", Game.player.x, Game.player.y - 40, { 1, 1, 0 })
                end
            end,
        },
        {
            scene = "game", file = "02c_game_mining.png",
            setup = function() require("ui.floats").clear() end, -- 清掉上一屏残留的飘字
            -- 挖掘逻辑在鼠标没按下时会自己复位，所以每帧 update 后再摆一次姿势
            pose = function()
                local Game = require("game")
                local Mining = require("systems.mining")
                if Game.player then
                    local ts = Game.tileSize
                    Mining.state.active = true
                    Mining.state.timer = 0.9
                    Mining.state.targetGx = math.floor(Game.player.x / ts)
                    Mining.state.targetGy = math.floor(Game.player.y / ts) - 2
                end
            end,
        },
        {
            scene = "game", file = "02d_game_monsters.png",
            setup = function()
                local Game = require("game")
                local Monster = require("monster")
                if Game.player then
                    local ts = Game.tileSize
                    local gx = math.floor(Game.player.x / ts)
                    local gy = math.floor(Game.player.y / ts)
                    Monster.spawnAt("slime", gx - 4, gy - 2, ts)
                    Monster.spawnAt("goblin", gx + 3, gy - 3, ts)
                    Monster.spawnAt("bat", gx + 4, gy + 2, ts)
                end
            end,
            pose = function()
                -- 别让它们真追过来，截一张静止的对比图
                local Monster = require("monster")
                for _, m in ipairs(Monster.list) do
                    m.state = "idle"
                    m.detectionRange = 0
                end
            end,
        },
        {
            scene = "menu", file = "03_menu_equip.png",
            setup = function() PauseMenu.activeTab = "equip" end,
        },
        {
            scene = "menu", file = "04_menu_item.png",
            setup = function() PauseMenu.activeTab = "item" end,
        },
        {
            scene = "menu", file = "05_menu_craft.png",
            setup = function() PauseMenu.activeTab = "craft" end,
        },
        {
            scene = "menu", file = "06_menu_skill.png",
            setup = function() PauseMenu.activeTab = "skill" end,
        },
        {
            scene = "menu", file = "07_menu_quest.png",
            setup = function() PauseMenu.activeTab = "quest" end,
        },
        {
            scene = "menu", file = "08_menu_system.png",
            setup = function() PauseMenu.activeTab = "system" end,
        },
        {
            scene = "shop", file = "09_shop.png",
            setup = function() require("shop_ui").open(Merchant.list[1]) end,
        },
        {
            scene = "shop", file = "09b_shop_buy.png",
            setup = function()
                local ShopUI = require("shop_ui")
                ShopUI.open(Merchant.list[1])
                ShopUI.activeTab = 2
            end,
        },
        {
            scene = "shop", file = "09c_shop_sell.png",
            setup = function()
                local ShopUI = require("shop_ui")
                ShopUI.open(Merchant.list[1])
                ShopUI.activeTab = 3
            end,
        },
        {
            scene = "shop", file = "09d_shop_tooltip.png",
            setup = function()
                local ShopUI = require("shop_ui")
                local Coords = require("ui.coords")
                local S = require("ui.shop.shared")
                ShopUI.open(Merchant.list[1])
                ShopUI.activeTab = 2
                -- 把真实鼠标挪到第一格，tooltip 才会画在窗口里
                local sx, sy = Coords.toScreen(S.GRID.startX + 32, S.GRID.startY + 32)
                love.mouse.setPosition(sx, sy)
                require("ui.grid").hoveredSlotIndex = 1
            end,
        },
        {
            scene = "battle", file = "10_battle.png",
            setup = function()
                Battle.enterBattle(1, {
                    name = "史莱姆", hp = 20, maxHp = 20, attack = 3, defense = 1,
                    escapeChance = 0.5, isBoss = false,
                })
            end,
        },
        {
            scene = "battle", file = "10b_battle_attack.png",
            setup = function()
                local Coords = require("ui.coords")
                Battle.enterBattle(1, {
                    name = "史莱姆", hp = 60, maxHp = 60, attack = 3, level = 2,
                    escapeChance = 0.5, isBoss = false,
                })
                -- 点「攻击」触发一次结算：日志、飘字、震动都会出现
                local x, y = Coords.toScreen(60, 482)
                require("core.app").mousepressed(x, y, 1)
            end,
        },
        { scene = "settings", file = "11_settings.png" },
        {
            -- 资产管理器·地图素材页（原「创造模式背包」）
            scene = "asset_viewer", file = "12_asset_tiles.png",
            setup = function()
                local AssetViewer = require("dev.asset_viewer")
                AssetViewer.load()
                AssetViewer.currentMode = "tiles"
            end,
        },
        {
            -- 资产管理器·地图编辑页（原游戏内创造模式，已搬到这里）
            scene = "asset_viewer", file = "12b_map_editor.png",
            setup = function()
                local AssetViewer = require("dev.asset_viewer")
                local MapEditor = require("dev.map_editor")
                AssetViewer.load()
                AssetViewer.currentMode = "map"
                MapEditor.setBrush("sand")
                -- 摆一个框选 + 把鼠标停在画布里，截图里能看到选框和光标格
                local ts = MapEditor.tileSize
                local gx = math.floor(MapEditor.camX / ts) + 3
                local gy = math.floor(MapEditor.camY / ts) + 3
                MapEditor.setRegion(gx, gy, gx + 3, gy + 2)
                love.mouse.setPosition(MapEditor.originX + (gx + 1) * ts, (gy + 1) * ts)
            end,
            pose = function()
                -- 鼠标位置在 update 里会刷新 hover，镜头也每帧跟着 WASD 走，这里钉住
                local MapEditor = require("dev.map_editor")
                local ts = MapEditor.tileSize
                -- 镜头对齐到格子边界，鼠标才能稳稳落在某一格中间（截图里看得到黄色光标框）
                MapEditor.camX = math.floor(MapEditor.camX / ts) * ts
                MapEditor.camY = math.floor(MapEditor.camY / ts) * ts
                local gx = math.floor(MapEditor.camX / ts) + 3
                local gy = math.floor(MapEditor.camY / ts) + 3
                MapEditor.setRegion(gx, gy, gx + 3, gy + 2)
                local sx, sy = MapEditor.screenOf(gx + 1, gy + 1)
                love.mouse.setPosition(sx + ts / 2, sy + ts / 2)
            end,
        },
        {
            -- 世界地图（传送）：出生点 + 锚点水晶，只显示走过的区域
            scene = "map", file = "13_map_teleport.png",
            setup = function()
                local Teleport = require("systems.teleport")
                local Exploration = require("systems.exploration")
                local Player = require("player")
                Player.data.level = 7
                -- 沿一条"走过的路"点亮几块，地图才有东西可看（等价于真走了这段）
                for i = 0, 40 do
                    local t = i / 40
                    Exploration.markPixel(Player.data.x + 280 * t, Player.data.y - 180 * t, 32)
                end
                Teleport.placeAnchor(Player.data.x + 280, Player.data.y - 180)
            end,
        },
        {
            -- 世界地图（调试）：全图可见，可点任意位置（截图里关掉调试面板免得挡地图）
            scene = "map", file = "13b_map_debug.png",
            setup = function()
                local App = require("core.app")
                local Debug = require("dev.debug_panel")
                App.flags.debug = true
                Debug.showUI = false
            end,
        },
        {
            -- 传送特效：落地瞬间的旋涡 + 光环 + 粒子 + 整屏闪光
            scene = "game", file = "14_teleport_fx.png", frames = 24,
            setup = function()
                local Teleport = require("systems.teleport")
                local Player = require("player")
                Player.data.mp = Player.data.maxMp
                Teleport.teleportTo(Player.data.x + 96, Player.data.y - 32, { free = true, noSave = true })
            end,
        },
        {
            -- 战斗普通攻击：刀光 + 冲击 + 火星
            scene = "battle", file = "14b_battle_slash.png", frames = 14,
            setup = function()
                local Battle = require("battle")
                Battle.enterBattle(1, {
                    name = "史莱姆", hp = 80, maxHp = 80, attack = 3, level = 2,
                    escapeChance = 0.5, isBoss = false,
                })
                require("systems.combat").attack()
            end,
        },
        {
            -- 战斗魔法：火球连击（爆炸 + 火苗 + 烟 + 地面冲击）
            scene = "battle", file = "14c_battle_fireball.png", frames = 12,
            setup = function()
                local Battle = require("battle")
                local Combat = require("systems.combat")
                local MagicManager = require("MagicManager")
                local Player = require("player")
                Battle.enterBattle(1, {
                    name = "史莱姆", hp = 120, maxHp = 120, attack = 3, level = 2,
                    escapeChance = 0.5, isBoss = false,
                })
                Player.data.mp = Player.data.maxMp
                Combat.useSkill(MagicManager.get(2))
            end,
        },
        {
            -- 村庄：房屋 + 天然传送水晶（传过去站旁边拍）
            scene = "game", file = "15_village.png", frames = 40,
            setup = function()
                local Game = require("game")
                local Player = require("player")
                local Props = require("world.props")
                Props.ensureAround(Player.data.x, Player.data.y)
                local c = Props.crystals()[1]
                if c then
                    local lx, ly = Props.landingNear(c)
                    Player.data.x, Player.data.y = lx or c.x, ly or (c.y + 40)
                end
            end,
        },
        {
            -- 木桥：站到桥中间，能看到水面上的桥面和护栏
            scene = "game", file = "15b_bridge.png", frames = 40,
            setup = function()
                local Player = require("player")
                local Props = require("world.props")
                local br
                local Map = require("map")
                local ts = 32
                -- 先随手找几个水点（世界是噪音生成的，水可能离出生点很远），
                -- 再到水边补扇区，看这片水有没有被架上桥
                local tries = 0
                while not br and tries < 10 do
                    tries = tries + 1
                    local wx, wy
                    for _ = 1, 1200 do
                        local gx = love.math.random(-120, 120)
                        local gy = love.math.random(-120, 120)
                        if Map.getTile(gx, gy) == "water" then
                            wx, wy = gx * ts, gy * ts
                            break
                        end
                    end
                    if wx then
                        Props.ensureAround(wx, wy)
                        for _, p in ipairs(Props.list) do
                            if p.kind == "bridge" then br = p break end
                        end
                    end
                end
                if br then
                    Player.data.x = br.x + br.w / 2
                    Player.data.y = br.y + br.h / 2
                else
                    print("[SHOT] 没找到木桥，15b 会退回当前场景")
                end
            end,
        },
        {
            -- 世界里玩家自己放的锚点水晶：看得见、挡人
            scene = "game", file = "16_anchor_world.png", frames = 60,
            setup = function()
                local Player = require("player")
                local Config = require("config")
                local Props = require("world.props")
                local Teleport = require("systems.teleport")
                Props.ensureAround(0, 0)
                -- 回村子里放锚点，画面比站在桥上好看，也顺便验证锚点不和水晶抢位置
                local c = Props.crystals()[1]
                if c then
                    local lx, ly = Props.landingNear(c)
                    Player.data.x, Player.data.y = lx or c.x, ly or (c.y + 32)
                end
                Config.data.anchors = {}
                Player.data.level = 99
                Player.data.anim = Player.data.anim or {}
                Player.data.anim.dir = "down"
                Teleport.placeAnchor(Teleport.anchorCell())
            end,
        },
        {
            -- 角色总览：主角 + 商人 + 三种怪，检查新贴图的尺寸/风格/影子
            scene = "game", file = "17_actors.png", frames = 50,
            setup = function()
                local Player = require("player")
                local Props = require("world.props")
                local Monster = require("monster")
                Props.ensureAround(0, 0)
                local c = Props.crystals()[1]
                if c then
                    local lx, ly = Props.landingNear(c)
                    Player.data.x, Player.data.y = lx or c.x, ly or (c.y + 32)
                end
                Player.data.anim.dir = "down"
                local gx = math.floor(Player.data.x / 32)
                local gy = math.floor(Player.data.y / 32)
                Monster.list = {}
                Monster.spawnAt("slime", gx + 3, gy + 1, 32)
                Monster.spawnAt("goblin", gx + 5, gy - 1, 32)
                Monster.spawnAt("bat", gx + 2, gy - 2, 32)
            end,
        },
        {
            -- 房屋压网格：打开调试网格，站在房子正下方看对齐
            scene = "game", file = "18_house_grid.png", frames = 40,
            setup = function()
                local App = require("core.app")
                local Player = require("player")
                local Props = require("world.props")
                local Core = require("core")
                Props.ensureAround(0, 0)
                local h = Props.houses()[1]
                if h then
                    local px, py = Core.findSpawnPoint(h.x - 10, h.y + 6, 12)
                    Player.data.x, Player.data.y = px, py
                end
                Player.data.anim.dir = "down"
                App.flags.grid = true
            end,
        },
    }

    print("==== SHOTS START ====")
    Shots.next()
end

-- 每帧（love.draw 内）调用：等帧数跑满后再请求截图
function Shots.onDraw()
    if not Shots.active or Shots.shotPending then return end
    if Shots.framesLeft > 0 then
        Shots.framesLeft = Shots.framesLeft - 1
        return
    end

    local entry = Shots.queue[Shots.index]
    if not entry then return end

    love.graphics.captureScreenshot(function(imageData)
        imageData:encode("png", "shots/" .. entry.file)
        print("[SHOT] " .. entry.file)
    end)
    Shots.shotPending = true
end

-- 每帧（love.update 内）调用：先让当前这一屏「摆姿势」，再判断是否该推进
function Shots.onUpdate()
    if not Shots.active then return end

    local entry = Shots.queue[Shots.index]
    -- pose：在 update 之后、draw 之前强行摆出某个状态（例如挖掘进度条，
    -- 真实逻辑会因为鼠标没按下而立刻复位，截图里就看不到）
    if entry and entry.pose then entry.pose() end

    if not Shots.shotPending then return end
    Shots.shotPending = false
    Shots.next()
end

return Shots
