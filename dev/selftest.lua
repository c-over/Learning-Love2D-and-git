-- dev/selftest.lua
-- 冒烟测试：逐个场景切换 + 跑若干帧 + 画一帧，出错只记录不中断。
-- 用法：love . --smoke
local App = require("core.app")

local SelfTest = {}
local results = {}

local function step(frames)
    for _ = 1, frames or 8 do
        App.update(1 / 60)
    end
    App.draw()
end

local function report(name, ok, err)
    table.insert(results, { name = name, ok = ok, err = err })
    local tag = ok and "OK  " or "FAIL"
    local detail = ok and "" or (" -> " .. tostring(err))
    print(("[%s] %s%s"):format(tag, name, detail))
end

-- 切到某个场景并跑几帧
local function check(name, setup)
    local ok, err = pcall(function()
        if setup then setup() end
        if name and App.scene ~= name then App.switchTo(name) end
        step(12)
    end)
    report(name, ok, err)
end

-- 只跑一段动作，不切场景
local function checkAction(label, fn)
    local ok, err = pcall(fn)
    report(label, ok, err)
end

function SelfTest.run()
    print("==== SMOKE TEST START ====")

    check("title")
    check("settings")
    check("game")
    check("menu")

    check("shop", function()
        local Merchant = require("merchant")
        require("shop_ui").open(Merchant.list[1])
    end)

    check("battle", function()
        require("battle").enterBattle(1, {
            name = "史莱姆", hp = 20, maxHp = 20, attack = 3, defense = 1,
            escapeChance = 0.5, isBoss = false,
        })
    end)

    check("asset_viewer", function()
        require("dev.asset_viewer").load()
    end)

    check("gameover")

    -- 暂停菜单六个标签页逐个绘制（拆分面板后的回归）
    checkAction("menu tabs", function()
        local PauseMenu = require("PauseMenu")
        App.switchTo("menu")
        for _, tab in ipairs({ "equip", "item", "craft", "skill", "quest", "system" }) do
            PauseMenu.activeTab = tab
            App.update(1 / 60)
            App.draw()
        end
    end)

    -- 导航栏点击（验证容器 -> 面板的点击分发）
    checkAction("menu nav click", function()
        local PauseMenu = require("PauseMenu")
        local Coords = require("ui.coords")
        App.switchTo("menu")
        PauseMenu.activeTab = "equip"
        local x, y = Coords.toScreen(80, 120) -- 第二个导航项：物品背包
        App.mousepressed(x, y, 1)
        if PauseMenu.activeTab ~= "item" then
            error("导航点击未切到 item，实际 " .. tostring(PauseMenu.activeTab))
        end
    end)

    -- 走一遍「标题按钮 → 游戏」的真实点击路径，验证按钮回调里的场景切换
    checkAction("title->game", function()
        App.switchTo("title")
        require("title").buttons[1].onClick()
        step(6)
        if App.scene ~= "game" then
            error("点击开始游戏后场景应为 game，实际 " .. tostring(App.scene))
        end
    end)

    -- 坐标层：不同窗口尺寸下 toScreen/toVirtual 必须严格互逆，且等比居中
    checkAction("coords round-trip", function()
        local Coords = require("ui.coords")
        local sizes = { { 800, 600 }, { 1024, 768 }, { 1280, 720 }, { 1920, 1080 }, { 800, 1200 } }
        for _, sz in ipairs(sizes) do
            Coords.resize(sz[1], sz[2])
            for _, pt in ipairs({ { 0, 0 }, { 400, 300 }, { 799, 599 }, { 12, 37 } }) do
                local sx, sy = Coords.toScreen(pt[1], pt[2])
                local vx, vy = Coords.toVirtual(sx, sy)
                if math.abs(vx - pt[1]) > 0.01 or math.abs(vy - pt[2]) > 0.01 then
                    error(("坐标往返失真 @%dx%d: %s,%s"):format(sz[1], sz[2], vx, vy))
                end
                -- 虚拟画面必须完整落在窗口内
                if sx < -0.01 or sy < -0.01 or sx > sz[1] + 0.01 or sy > sz[2] + 0.01 then
                    error(("虚拟坐标越出窗口 @%dx%d"):format(sz[1], sz[2]))
                end
            end
            -- 等比：横纵缩放系数必须一致（比较单位长度在屏幕上的增量）
            local x0, y0 = Coords.toScreen(0, 0)
            local x1 = Coords.toScreen(1, 0)
            local _, y1 = Coords.toScreen(0, 1)
            if math.abs((x1 - x0) - (y1 - y0)) > 0.0001 then
                error(("非等比缩放 @%dx%d: %.4f vs %.4f"):format(sz[1], sz[2], x1 - x0, y1 - y0))
            end
        end
        Coords.resize(love.graphics.getWidth(), love.graphics.getHeight())
    end)

    -- 网格：格子几何与命中互逆，滚动永远不越过 maxOffset
    checkAction("grid geometry", function()
        local Grid = require("ui.grid")
        local prev = Grid.activeConfig
        Grid.config("selftest", { cols = 5, rows = 4, slotSize = 64, margin = 10, startX = 100, startY = 100 })
        Grid.useConfig("selftest")
        local mx, my = Grid.getSlotRect(1)
        if Grid.getIndexAtPosition(mx + 2, my + 2) ~= 1 then
            error("首格命中失败")
        end
        local last = Grid.itemsPerPage
        local lx, ly = Grid.getSlotRect(last)
        if Grid.getIndexAtPosition(lx + 2, ly + 2) ~= last then
            error("末格命中失败")
        end

        local count = last * 4
        local maxOffset = Grid.getMaxOffset(count)
        Grid.scrollOffset = 0
        for _ = 1, 20 do Grid.scroll(1, count) end
        if Grid.scrollOffset ~= maxOffset then
            error(("向上滚动越界: %s / %s"):format(Grid.scrollOffset, maxOffset))
        end
        for _ = 1, 20 do Grid.scroll(-1, count) end
        if Grid.scrollOffset ~= 0 then
            error(("向下滚动越界: %s"):format(Grid.scrollOffset))
        end
        -- 恢复测试前的配置，避免影响后续绘制
        if prev then
            Grid.activeConfig = prev
            Grid.itemsPerPage = prev.cols * prev.rows
            Grid.scrollOffset = 0
            Grid.hideActionMenu()
        end
    end)

    -- 战斗规则层：不画图、只跑数据
    checkAction("combat rules", function()
        local Combat = require("systems.combat")
        local Player = require("player")

        local saved = {
            hp = Player.data.hp, maxHp = Player.data.maxHp,
            defense = Player.data.defense, mp = Player.data.mp,
        }

        local ok, err = pcall(function()
            -- 1) 普攻：扣血 + 全套表现事件
            Combat.reset({ name = "测试怪", hp = 100, maxHp = 100, attack = 5, escapeChance = 0 }, 1, nil)
            Combat.onEnd = nil
            if not Combat.attack() then error("普攻被拒绝") end
            if Combat.state.enemy.hp >= 100 then error("普攻没有扣血") end

            local kinds = {}
            for _, ev in ipairs(Combat.drainEvents()) do kinds[ev.kind] = true end
            for _, k in ipairs({ "log", "float", "shake", "effect", "anim", "flash" }) do
                if not kinds[k] then error("普攻缺少事件: " .. k) end
            end

            -- 2) 胜利流程：伤害致死 -> acting -> victory -> onEnd("win")
            Combat.reset({ name = "脆皮", hp = 1, maxHp = 1, attack = 1, escapeChance = 0 }, 1, nil)
            local ended
            Combat.onEnd = function(r) ended = r end
            Combat.attack()
            for _ = 1, 240 do Combat.update(1 / 60) end
            if ended ~= "win" then error("胜利未结算，onEnd=" .. tostring(ended)) end

            -- 3) 防御减半（敌人 attack=100，减半后应落在 45±10）
            Player.data.maxHp, Player.data.hp, Player.data.defense = 9999, 9999, 0
            Combat.reset({ name = "大力", hp = 100, maxHp = 100, attack = 100, escapeChance = 0 }, 1, nil)
            Combat.onEnd = nil
            Combat.state.isDefending = true
            Combat.processEnemyTurn()
            local dmg = 9999 - Player.data.hp
            if dmg < 35 or dmg > 60 then error("防御减伤不对，实际扣血 " .. dmg) end

            -- 4) 逃跑：escapeChance=1 直接结束
            Combat.reset({ name = "胆小鬼", hp = 10, maxHp = 10, attack = 1, escapeChance = 1 }, 1, nil)
            local escaped
            Combat.onEnd = function(r) escaped = r end
            Combat.escape()
            if escaped ~= "escape" then error("逃跑未结算，onEnd=" .. tostring(escaped)) end
        end)

        Combat.onEnd = nil
        Player.data.hp, Player.data.maxHp = saved.hp, saved.maxHp
        Player.data.defense, Player.data.mp = saved.defense, saved.mp
        if not ok then error(err) end
    end)

    -- 架构约束：规则层不许碰 UI，静态检查防止以后又粘回去
    checkAction("layering guard", function()
        local function src(path)
            local content = love.filesystem.read(path)
            if not content then error("读不到 " .. path) end
            return content
        end

        local banned = { "love.graphics", "EffectManager", "ui.c" .. "oords", "ui.battle_panel", "game_ui" }
        local function stripComments(text)
            local kept = {}
            for line in text:gmatch("[^\n]+") do
                if not line:match("^%s*%-%-") then table.insert(kept, line) end
            end
            return table.concat(kept, "\n")
        end

        for _, layer in ipairs({ "systems/combat.lua", "MonsterAI.lua" }) do
            local body = stripComments(src(layer))
            for _, word in ipairs(banned) do
                if body:find(word, 1, true) then
                    error(layer .. " 里出现了 UI 依赖: " .. word)
                end
            end
        end

        -- 控制层（battle.lua）不该自己算伤害
        if stripComments(src("battle.lua")):find("dmg", 1, true) then
            error("battle.lua 里还有伤害计算，应该留在 systems/combat")
        end
    end)

    -- 端到端：从「点攻击按钮」到「打赢回地图」，走一遍真实输入链路
    checkAction("battle playthrough", function()
        local App = require("core.app")
        local Coords = require("ui.coords")
        local Battle = require("battle")

        local Player = require("player")
        local hpBefore = Player.data.hp

        Battle.enterBattle(999, {
            name = "纸片怪", hp = 5, maxHp = 5, attack = 1, level = 1,
            escapeChance = 0, isBoss = false,
        })

        for _ = 1, 6 do App.update(1 / 60) end
        if App.scene ~= "battle" then error("没进入战斗场景") end

        -- 点「攻击」：按钮在 (POS_CMD_X, panelY+25)，虚拟坐标 (60, 482)
        local x, y = Coords.toScreen(60, 482)
        App.mousepressed(x, y, 1)

        local frames = 0
        while App.scene == "battle" and frames < 400 do
            App.update(1 / 60)
            App.draw()
            frames = frames + 1
        end

        if App.scene ~= "game" then
            error("战斗结束后没有回到地图，当前 " .. tostring(App.scene) .. " / " .. tostring(Battle.state().phase))
        end
        if frames >= 400 then error("战斗超时未结束") end

        Player.data.hp = hpBefore
    end)

    -- 战斗里用物品：走真实的 Combat.useItem → 战斗给的 proxy 目标
    -- （真机曾在这里崩：经验药水的 addLevel 在 proxy 上不存在）
    checkAction("battle item use", function()
        local App = require("core.app")
        local Battle = require("battle")
        local Combat = require("systems.combat")
        local Inventory = require("inventory")
        local Player = require("player")

        local hpBefore = Player.data.hp
        local levelBefore = Player.data.level
        local goldBefore = Player.data.gold

        Battle.enterBattle(998, {
            name = "木桩", hp = 40, maxHp = 40, attack = 1, level = 1,
            escapeChance = 0, isBoss = false,
        })
        for _ = 1, 6 do App.update(1 / 60) end
        if App.scene ~= "battle" then error("没进入战斗场景") end

        -- 三瓶药各用一次：回血 / 升级 / 加钱，三条都要在战斗里生效
        Inventory:addItem(1, 1, "potion")
        Inventory:addItem(3, 1, "potion")
        Inventory:addItem(5, 1, "material")

        -- 一次行动会用掉回合，测之前把回合状态摆回"玩家可行动"
        local function resetTurn()
            local st = Combat.state
            st.phase, st.turn, st.ended = "idle", "player", false
        end

        resetTurn()
        Player.data.hp = math.max(1, Player.data.maxHp - 60)
        local ok, msg = Combat.useItem({ id = 1 })
        if not ok then error("战斗中用治疗药水失败: " .. tostring(msg)) end
        if Player.data.hp <= hpBefore - 60 then error("战斗中药水没回血") end

        resetTurn()
        ok, msg = Combat.useItem({ id = 3 })
        if not ok then error("战斗中用经验药水失败: " .. tostring(msg)) end
        if Player.data.level ~= levelBefore + 1 then error("战斗中没有升级") end

        resetTurn()
        ok, msg = Combat.useItem({ id = 5 })
        if not ok then error("战斗中用金币失败: " .. tostring(msg)) end
        if Player.data.gold ~= goldBefore + 10 then error("战斗中没有加钱") end

        -- 收尾：退出战斗，还原数值
        Combat.state.enemy.hp = 0
        for _ = 1, 200 do
            App.update(1 / 60)
            if App.scene ~= "battle" then break end
        end
        Player.data.level = levelBefore
        Player.data.gold = goldBefore
        Player.data.hp = hpBefore
        Player.recalcStats()
        if App.scene == "battle" then App.switchTo("game") end
    end)

    -- 商店：点第一个货位应该扣钱、扣库存（画的格子与点的格子必须同一套几何）
    checkAction("shop buy flow", function()
        local App = require("core.app")
        local Coords = require("ui.coords")
        local ShopUI = require("shop_ui")
        local Merchant = require("merchant")
        local Player = require("player")
        local S = require("ui.shop.shared")

        local merchant = Merchant.list[1]
        ShopUI.open(merchant)
        ShopUI.keypressed("2")   -- 切到「买入」页
        for _ = 1, 8 do
            App.update(1 / 60)
            App.draw()   -- 必须先画一帧，网格配置（shop_buy）才生效
        end
        if App.scene ~= "shop" then error("没进入商店场景") end
        if ShopUI.activeTab ~= 2 then error("页签没切到买入") end

        local listing = merchant.items and merchant.items[1]
        if not listing then error("商人没有货") end

        local gold0 = Player.data.gold
        local stock0 = listing.stock
        local price = listing.price or 9999

        local x, y = Coords.toScreen(S.GRID.startX + 32, S.GRID.startY + 32)
        App.mousepressed(x, y, 1)

        if gold0 >= price then
            local spent = gold0 - Player.data.gold
            if spent ~= price then
                error(("买入扣钱不对：花掉 %d，单价 %d"):format(spent, price))
            end
            if stock0 and listing.stock ~= stock0 - 1 then
                error("买入没有扣库存")
            end
        end

        -- 还原，避免影响后续画面
        Player.data.gold = gold0
        listing.stock = stock0
    end)

    -- 商店 tooltip：原代码算完 desc 却从来没画出来，现在必须能取到文本
    checkAction("shop tooltip", function()
        local App = require("core.app")
        local Grid = require("ui.grid")
        local ShopUI = require("shop_ui")
        local Merchant = require("merchant")

        ShopUI.open(Merchant.list[1])
        ShopUI.keypressed("2")
        App.update(1 / 60)
        App.draw()

        Grid.hoveredSlotIndex = 1
        App.draw()

        if not ShopUI.tooltip then error("悬停货位没有生成 tooltip") end
        Grid.hoveredSlotIndex = nil
    end)

    -- HUD 快捷栏：数字键与鼠标点击必须落到同一格
    checkAction("hotbar input", function()
        local App = require("core.app")
        local Coords = require("ui.coords")
        local HUD = require("ui.hud")
        local Hotbar = require("ui.hud.hotbar")

        App.switchTo("game")
        for _ = 1, 4 do App.update(1 / 60) end
        App.draw()

        if not HUD.keypressed("1") then error('数字键 1 没被快捷栏接收') end

        local totalW = Hotbar.SLOTS * (Hotbar.SLOT_SIZE + Hotbar.SLOT_MARGIN)
        local startX = (Coords.virtualWidth - totalW) / 2
        local startY = Coords.virtualHeight - Hotbar.SLOT_SIZE - 10
        local x, y = Coords.toScreen(startX + Hotbar.SLOT_SIZE / 2, startY + Hotbar.SLOT_SIZE / 2)

        if not HUD.mousepressed(x, y, 1) then error("点第 1 格没有命中快捷栏") end

        -- 鼠标停在格子上时 isHovering 必须为真（game.lua 靠它避免误挖矿）
        local sx, sy = Coords.toScreen(startX + 2, startY + 2)
        love.mouse.setPosition(sx, sy)
        App.draw()
        if not HUD.isHovering then error("悬停快捷栏时 isHovering 为 false") end
        love.mouse.setPosition(0, 0)
        App.draw()
        if HUD.isHovering then error("鼠标移开快捷栏后 isHovering 仍为 true") end
    end)

    -- 资产管理器的「地图编辑」页：侧栏能切过去，画布能跑帧不掉
    checkAction("asset viewer map mode", function()
        local App = require("core.app")
        local AssetViewer = require("dev.asset_viewer")
        AssetViewer.load()
        App.switchTo("asset_viewer")

        -- 点侧栏第 4 个按钮（图标图集 / 已定义物品 / 地图素材 / 地图编辑）
        AssetViewer.mousepressed(60, 60 + 3 * 50 + 20, 1)
        if AssetViewer.currentMode ~= "map" then
            error("点「地图编辑」按钮没有切到 map 模式，当前是 " .. tostring(AssetViewer.currentMode))
        end

        for _ = 1, 4 do App.update(1 / 60) end
        App.draw()
    end)

    -- F4 的入口：必须能把人送进资产管理器的「地图编辑」页
    checkAction("f4 opens map editor", function()
        local App = require("core.app")
        local AssetViewer = require("dev.asset_viewer")
        App.switchTo("title")
        love.keypressed("f4")
        if App.scene ~= "asset_viewer" then
            error("按 F4 没有切到 asset_viewer，当前是 " .. tostring(App.scene))
        end
        if AssetViewer.currentMode ~= "map" then
            error("F4 进去没有落在地图编辑页，当前是 " .. tostring(AssetViewer.currentMode))
        end
        for _ = 1, 3 do App.update(1 / 60) end
        App.draw()
    end)

    -- 世界层：地图编辑画布（原创造模式的画笔 / 吸管 / 橡皮 / 蓝图导出）
    checkAction("map editor tools", function()
        local App = require("core.app")
        local Map = require("map")
        local AssetViewer = require("dev.asset_viewer")
        local MapEditor = require("dev.map_editor")

        App.switchTo("asset_viewer")
        AssetViewer.load()
        AssetViewer.currentMode = "map"
        MapEditor.camX, MapEditor.camY = 0, 0

        local ts = MapEditor.tileSize
        local function cx(gx) return MapEditor.originX + gx * ts + ts / 2 end
        local function cy(gy) return gy * ts + ts / 2 end

        -- 1. 切片名归一：sand_C 能当画笔，桥梁切片不行
        if not MapEditor.setBrush("sand_C") then error("sand_C 应当归一成可画的地形") end
        if MapEditor.brush ~= "sand" then error("画笔应当是 sand，实际是 " .. tostring(MapEditor.brush)) end
        if MapEditor.setBrush("bridge_V_L") then error("桥梁切片不该被当成地形画笔") end

        -- 2. 左键画
        Map.setTile(4, 6, "grass")
        MapEditor.mousepressed(cx(4), cy(6), 1)
        MapEditor.mousereleased(cx(4), cy(6), 1)
        if Map.getTile(4, 6) ~= "sand" then
            error("画笔没把格子画成 sand，实际是 " .. tostring(Map.getTile(4, 6)))
        end

        -- 3. 中键吸管
        MapEditor.brush = nil
        MapEditor.mousepressed(cx(4), cy(6), 3)
        if MapEditor.brush ~= "sand" then error("吸管没吸到 sand") end

        -- 4. 右键擦成水
        MapEditor.mousepressed(cx(5), cy(6), 2)
        if Map.getTile(5, 6) ~= "water" then error("橡皮没把格子擦成 water") end

        -- 5. 框选导出：文本带原点和地形，文件真的落到 blueprints/
        MapEditor.setRegion(3, 5, 6, 8)
        local gx1, gy1, gx2, gy2 = MapEditor.region()
        if gx1 ~= 3 or gy1 ~= 5 or gx2 ~= 6 or gy2 ~= 8 then error("框选区域没有按格子归一") end

        local text = MapEditor.buildBlueprint(gx1, gy1, gx2, gy2)
        if not text:find("origin = { x = 3, y = 5 }", 1, true) then error("蓝图缺少原点信息") end
        if not text:find('"sand"', 1, true) then error("蓝图里没有画上去的 sand") end

        local msg = MapEditor.exportSelection({ silent = true })
        if not msg then error("导出没有返回提示") end
        if MapEditor.lastExport == "" then error("蓝图没有写进 blueprints/") end
        if not love.filesystem.getInfo("blueprints/" .. MapEditor.lastExport) then
            error("蓝图文件不存在: " .. tostring(MapEditor.lastExport))
        end

        -- 复位，别把测试画的地形留给后面的用例
        Map.setTile(4, 6, "grass")
        Map.setTile(5, 6, "grass")
        MapEditor.selection = nil
    end)

    -- 世界层：摄像机往返 + 挖掘链路（真实掉落 + 改地形）
    checkAction("world camera + mining", function()
        local App = require("core.app")
        local Game = require("game")
        local Map = require("map")
        local Camera = require("world.camera")
        local Mining = require("systems.mining")
        local Pickup = require("pickup")

        App.switchTo("game")
        for _ = 1, 4 do App.update(1 / 60) end
        App.draw()

        Camera.follow(Game.player)
        local w, h = love.graphics.getDimensions()
        local wx, wy = Camera.toWorld(w / 2, h / 2)
        if math.abs(wx - Game.player.x) > 0.5 or math.abs(wy - Game.player.y) > 0.5 then
            error("摄像机屏幕中心没有落回玩家身上")
        end

        local ts = Game.tileSize
        local gx = math.floor(Game.player.x / ts) + 2
        local gy = math.floor(Game.player.y / ts)
        Map.setTile(gx, gy, "tree")

        local sx, sy = Camera.toScreen(gx * ts + ts / 2, gy * ts + ts / 2)
        love.mouse.setPosition(sx, sy)

        local beforePickups = #Pickup.list
        Mining.update(3.0, {
            player = Game.player, camera = Camera, tileSize = ts, map = Map,
            toolEfficiency = function() return 1 end, mouseDown = true,
        })
        love.mouse.setPosition(0, 0)

        if Map.getTile(gx, gy) ~= "grass" then error("挖穿后格子没有变成草地") end
        if #Pickup.list <= beforePickups then error("挖树没有产出掉落物") end
    end)

    -- 世界层的挖掘用例在上面已经覆盖；创造模式那套工具已搬进 asset viewer，见 "map editor tools"

    -- 传送锚点：容量随等级、满了要拒绝并给出原因
    checkAction("teleport anchors", function()
        local Player = require("player")
        local Teleport = require("systems.teleport")
        local Config = require("config")

        Config.data.anchors = {}
        Player.data.level = 1
        if Teleport.maxAnchors() ~= 1 then error("1 级上限应为 1，实际 " .. Teleport.maxAnchors()) end
        Player.data.level = 4
        if Teleport.maxAnchors() ~= 2 then error("4 级上限应为 2，实际 " .. Teleport.maxAnchors()) end
        Player.data.level = 99
        if Teleport.maxAnchors() ~= Teleport.MAX_ANCHORS then error("高等级没有封顶") end

        Player.data.level = 1
        Config.data.anchors = {}
        local ok, msg = Teleport.placeAnchor(100, -100)
        if not ok then error("第一个锚点应当能放: " .. tostring(msg)) end
        local ok2, msg2 = Teleport.placeAnchor(200, -100)
        if ok2 then error("1 级第二个锚点不该能放") end
        if not msg2 or not msg2:find("满") then error("上限提示不对: " .. tostring(msg2)) end
        if #Teleport.anchors() ~= 1 then error("锚点数量不对") end

        -- 升级后能再放一个，且坐标被保留
        Player.data.level = 4
        local ok3 = Teleport.placeAnchor(200, -100)
        if not ok3 then error("升级后应当能放第二个锚点") end
        local anchors = Teleport.anchors()
        if anchors[1].x ~= 100 or anchors[2].x ~= 200 then error("锚点坐标没存对") end
        Config.data.anchors = {}
    end)

    -- 传送：扣蓝、失败不移动、落点算已探索
    checkAction("teleport mp", function()
        local Player = require("player")
        local Teleport = require("systems.teleport")
        local Exploration = require("systems.exploration")
        local Config = require("config")

        Config.data.anchors = {}
        local cost = Teleport.cost()
        if cost <= 0 then error("传送术应当有 MP 消耗") end

        local x0, y0 = Player.data.x, Player.data.y
        Player.data.mp = 0
        local ok, msg = Teleport.teleportTo(0, -3200, { noSave = true })
        if ok then error("0 MP 竟然传送成功") end
        if not msg or not msg:find("法力") then error("法力不足提示不对: " .. tostring(msg)) end
        if Player.data.x ~= x0 or Player.data.y ~= y0 then error("失败时不该移动玩家") end

        Player.data.mp = cost + 5
        local ok2 = Teleport.teleportTo(0, -3200, { noSave = true })
        if not ok2 then error("蓝够却传送失败") end
        if Player.data.mp ~= 5 then error("MP 没按传送术成本扣") end

        local ts = require("map").tileSize
        local gx, gy = math.floor(Player.data.x / ts), math.floor(Player.data.y / ts)
        if not Exploration.isTileVisited(gx, gy) then error("传送落点没标记为已探索") end

        Player.data.x, Player.data.y = 0, 0
        Player.data.mp = Player.data.maxMp
    end)

    -- 探索记录：只记走过的块，重复走不重复记
    checkAction("exploration fog", function()
        local Exploration = require("systems.exploration")
        local Config = require("config")

        Config.data.visited = {}
        Exploration.reset()
        if Exploration.count() ~= 0 then error("清空后不该还有记录") end

        Exploration.markPixel(0, 0, 32)
        if not Exploration.isTileVisited(0, 0) then error("走过后该格应可见") end
        if Exploration.isTileVisited(0, 80) then error("没走过的块不该可见") end
        Exploration.markPixel(0, 0, 32)
        if Exploration.count() ~= 1 then error("同一块被记了两次") end
    end)

    -- 世界地图：M 打开、能画帧、点出生点真的回城并扣蓝、调试能点任意处
    checkAction("world map teleport", function()
        local App = require("core.app")
        local Coords = require("ui.coords")
        local WorldMap = require("ui.world_map")
        local Teleport = require("systems.teleport")
        local Player = require("player")
        local Config = require("config")

        Config.data.anchors = {}
        Player.data.level = 2
        Player.data.mp = Teleport.cost() + 20

        local spawnX, spawnY = Teleport.spawn()
        Player.data.x, Player.data.y = spawnX + 120, spawnY + 80

        App.switchTo("game")
        love.keypressed("m")
        if App.scene ~= "map" then error("按 M 没打开世界地图，当前场景 " .. tostring(App.scene)) end
        for _ = 1, 3 do App.update(1 / 60) end
        App.draw()

        WorldMap.wheelmoved(0, 1)
        App.draw()
        WorldMap.wheelmoved(0, -1)   -- 缩回去，否则出生点会移出视口，点不到
        App.draw()

        -- 点出生点标记（用界面自己的换算，保证和画出来的一致）
        local ts = require("map").tileSize
        local gx, gy = math.floor(spawnX / ts), math.floor(spawnY / ts)
        local vx, vy = WorldMap.screenOfTile(gx, gy)
        vx, vy = vx + WorldMap.scale / 2, vy + WorldMap.scale / 2
        local sx, sy = Coords.toScreen(vx, vy)

        local mpBefore = Player.data.mp
        WorldMap.mousepressed(sx, sy, 1)
        if App.scene ~= "game" then error("点出生点没有关掉地图并传送") end
        if math.abs(Player.data.x - spawnX) > 80 or math.abs(Player.data.y - spawnY) > 80 then
            error("没有回到出生点附近")
        end
        if Player.data.mp ~= mpBefore - Teleport.cost() then error("传送没扣蓝") end

        -- 调试模式：点任意位置都能去，且不扣法力
        App.flags.debug = true
        Player.data.mp = 0
        App.switchTo("game")
        love.keypressed("m")
        for _ = 1, 3 do App.update(1 / 60) end
        App.draw()

        local p = WorldMap.panel
        local tx, ty = Coords.toScreen(p.x + 120, p.y + 220)
        WorldMap.mousepressed(tx, ty, 1)
        if App.scene ~= "game" then error("调试模式点击没有传送") end
        if Player.data.mp ~= 0 then error("调试传送不该扣蓝") end

        App.flags.debug = false
        Player.data.x, Player.data.y = spawnX, spawnY
        Player.data.mp = Player.data.maxMp
    end)

    -- 特效编排：data/fx.json 能读、一次动作能拆成贴图+粒子+闪光、旧名字能退回单张动画
    checkAction("fx presets", function()
        local App = require("core.app")
        local Fx = require("ui.fx")
        local Teleport = require("systems.teleport")
        local Player = require("player")

        if not Fx.hasPreset("teleport") then error("data/fx.json 没加载到 teleport 编排") end
        if not Fx.hasPreset("critical") then error("缺少 critical 编排") end

        Fx.clear()
        Fx.play("teleport", 0, 0)
        if #Fx.queue == 0 then error("teleport 没排进贴图动画") end
        if #Fx.flashes == 0 then error("teleport 没有整屏闪光") end

        for _ = 1, 16 do Fx.update(1 / 60) end
        if #Fx.particles == 0 then error("teleport 没生成粒子") end
        App.draw()

        -- data 里还没编排的名字（drop）要退回原来的单张动画
        Fx.clear()
        Fx.play("drop", 0, 0)
        if #Fx.queue == 0 then error("旧名字没有退回单张动画") end

        -- 传送 → 规则层发坐标 → 表现层播放（两个钩子各一次）
        local prevOut, prevIn = Teleport.onTeleport, Teleport.onPlaceAnchor
        local calls = {}
        Teleport.onTeleport = function(fx, fy, tx, ty) calls[#calls + 1] = { fx, fy, tx, ty } end
        Teleport.onPlaceAnchor = function() calls[#calls + 1] = "anchor" end
        Teleport.teleportTo(Player.data.x + 64, Player.data.y, { free = true, noSave = true })
        if #calls ~= 1 or calls[1][3] == nil then error("传送没有触发 onTeleport 钩子") end
        Teleport.placeAnchor(Player.data.x, Player.data.y)
        if calls[#calls] ~= "anchor" then error("放锚点没有触发 onPlaceAnchor 钩子") end
        Teleport.onTeleport, Teleport.onPlaceAnchor = prevOut, prevIn

        Fx.play("critical", 0, 0)
        for _ = 1, 10 do App.update(1 / 60) end
        App.draw()
    end)

    -- 存档 schema：只写显式字段、派生字段一律不落盘、旧档能迁移
    checkAction("save schema", function()
        local Save = require("systems.save")

        local runtime = {
            player = {
                name = "Tester", level = 3, hp = 150, mp = 20, exp = 42, gold = 999,
                attack = 99, defense = 77, maxHp = 300, maxMp = 100, speed = 500,
                x = 100, y = -200, seedX = 123, deathCount = 2, questStatus = "active",
                anim = { image = "stub" }, equipment = { head = { id = 6 } },
                buffs = { poison = { turns = 2 } },
                quests = { { id = "q1", name = "讨伐", description = "杀掉魔王" }, { id = "q2" }, 42 },
                progress = { boss_quest_step = 1, killed = 2, bad = function() end, _tmp = 1 },
            },
            inventory = {
                { id = 1, count = 3, equipSlot = nil, _cache = {} },
                { id = 4, count = 1, equipSlot = "main_hand" },
                { no_id = true },
            },
            settings = { volume = 40, language = "en", junk = true },
            anchors = { { x = 10, y = -20 }, { x = "bad" } },
            visited = { "0,0", "1,2", 5 },
        }

        local data = Save.collect(runtime)
        for _, k in ipairs({ "attack", "defense", "maxHp", "maxMp", "speed", "anim", "equipment", "buffs" }) do
            if data.player[k] ~= nil then error("派生/运行态字段被写进存档: " .. k) end
        end
        if data.player.progress.bad ~= nil or data.player.progress._tmp ~= nil then
            error("progress 里混进了非基本类型")
        end
        if data.player.progress.boss_quest_step ~= 1 then error("progress 丢了") end
        if #data.player.quests ~= 2 then error("任务列表过滤不对") end
        if #data.inventory ~= 2 then error("背包列表过滤不对") end
        if data.inventory[1]._cache ~= nil then error("背包带了临时字段") end
        if data.inventory[2].equipSlot ~= "main_hand" then error("equipSlot 没保留") end
        if data.settings.volume ~= 40 then error("设置没保留") end
        if #data.anchors ~= 1 then error("锚点过滤不对") end
        if #data.visited ~= 2 then error("探索记录过滤不对") end

        -- 旧档（无 version、缺字段）迁移
        local store = { player = {}, settings = {}, inventory = {} }
        Save.apply({
            player = {
                level = 3, hp = 150, mp = 20, exp = 42, gold = 999, x = 100, y = -200, seedX = 123,
                questStatus = "active",
                quests = { { id = "q1", name = "讨伐", description = "杀掉魔王" } },
                progress = { boss_quest_step = 1 },
            },
            inventory = { { id = 1, count = 3 } },
            settings = { volume = 40, language = "en" },
            anchors = { { x = 5, y = 6 } },
            visited = { "3,4" },
        }, store)

        if store.player.level ~= 3 or store.player.hp ~= 150 then error("apply 没读回数值") end
        if store.player.name ~= "Hero" then error("缺失字段没有用默认值补") end
        if store.player.attack ~= nil then error("apply 不该凭空造派生字段") end
        if #store.player.quests ~= 1 then error("任务没恢复") end
        if store.player.progress.boss_quest_step ~= 1 then error("剧情变量没恢复") end
        if #store.inventory ~= 1 or store.inventory[1].count ~= 3 then error("背包没恢复") end
        if store.inventory[1].equipSlot ~= nil then error("equipSlot 被写成了非 nil 值") end
        if #store.anchors ~= 1 or store.anchors[1].x ~= 5 then error("锚点没恢复") end
        if #store.visited ~= 1 or store.visited[1] ~= "3,4" then error("探索记录没恢复") end
    end)

    -- 真实文件往返（写临时档，读完删掉，不碰正式存档）
    checkAction("save roundtrip", function()
        local Save = require("systems.save")
        local file = "save_test.json"
        local data = {
            version = Save.VERSION,
            settings = { volume = 5, language = "zh" },
            player = { level = 2, hp = 110, mp = 30, exp = 7, gold = 5, x = 1, y = 2,
                quests = { { id = "q", name = "n" } }, progress = { a = 1 } },
            inventory = { { id = 4, count = 1, equipSlot = "main_hand" } },
        }
        if not Save.write(data, file) then error("写测试档失败") end
        local back = Save.read(file)
        love.filesystem.remove(file)

        if type(back) ~= "table" then error("读回测试档失败") end
        if back.version ~= Save.VERSION then error("版本号没写进去") end
        if back.player.exp ~= 7 then error("往返丢了玩家字段") end
        if back.inventory[1].equipSlot ~= "main_hand" then error("往返丢了装备槽") end
    end)

    -- 真实存档迁移保真度 + 生成 v2 预览（不碰真实档）
    checkAction("real save migration", function()
        local Save = require("systems.save")
        local raw = Save.read() -- 真实 save.json（可能不存在）
        if not raw then return end

        local store = { player = {}, settings = {}, inventory = {} }
        Save.apply(raw, store)

        local rawP = raw.player or {}
        if store.player.level ~= rawP.level then error("level 迁移后变了") end
        if store.player.name ~= rawP.name then error("name 迁移后变了") end
        if store.player.gold ~= rawP.gold then error("gold 迁移后变了") end
        if rawP.seedX and store.player.seedX ~= rawP.seedX then error("seedX 迁移后变了") end
        if store.settings.volume ~= (raw.settings or {}).volume then error("volume 迁移后变了") end
        if type(raw.inventory) == "table" and #store.inventory ~= #raw.inventory then
            error("背包条目数迁移后变了")
        end

        -- 迁移结果按 v2 schema 再序列化一次，确认能编码（不写任何正式档）
        local ok, encoded = pcall(require("dkjson").encode, Save.collect({
            player = store.player, inventory = store.inventory, settings = store.settings,
        }), { indent = true })
        if not ok or type(encoded) ~= "string" then error("迁移结果无法编码") end

        print(string.format("  [migration] v%s -> lv%d exp%d gold%d 背包%d",
            tostring(raw.version or 1), store.player.level, store.player.exp, store.player.gold, #store.inventory))
    end)

    -- 写入可恢复：临时档校验 + 旧档留 .bak + 主档损坏时能回退
    checkAction("save atomic", function()
        local Save = require("systems.save")
        local f = "save_atomic_test.json"

        local first = Save.write({ version = Save.VERSION, player = { level = 1, x = 0 } }, f)
        if not first then error("首次写入失败") end
        if love.filesystem.getInfo(f .. ".new") then error("临时档没有被清理") end

        -- 第二版：上一版应留成 .bak
        Save.write({ version = Save.VERSION, player = { level = 5, x = 1 } }, f)
        if not love.filesystem.getInfo(f .. ".bak") then error("旧正式档没有备份成 .bak") end

        -- 打坏主档，读取必须回退到 .bak（内容是第一版）
        love.filesystem.write(f, "{ this is broken json")
        local back = Save.read(f)
        if type(back) ~= "table" then error("主档损坏后没有回退") end
        if back.player.level ~= 1 then error("回退拿到的不是上一版）") end

        love.filesystem.remove(f)
        love.filesystem.remove(f .. ".bak")
    end)

    -- 商店内容必须完全来自 data/shop.json，且每个 id 都能在 items.json 里找到
    checkAction("shop data", function()
        local Merchant = require("merchant")
        local ItemManager = require("ItemManager")
        local json = require("dkjson")

        local content = love.filesystem.read("data/shop.json")
        if not content then error("缺 data/shop.json") end
        local raw = json.decode(content)
        local shopData = raw and raw.default
        if type(shopData) ~= "table" then error("data/shop.json 里没有 default 商店") end
        local entries = shopData.items
        if type(entries) ~= "table" then error("default 商店没有 items 列表") end

        local shop = Merchant.list[1]
        if not shop or not shop.items then error("商人没有商品表") end
        if #shop.items ~= #entries then error("运行时商品表与数据文件条数不一致") end

        -- NPC 的名字/任务/摆放偏移也要来数据
        local npc = shopData.npc or {}
        if shop.questId ~= npc.questId then error("商人的 questId 没从数据里读出来") end
        local offset = npc.offset or {}
        if shop.spawnOffset.x ~= offset.x or shop.spawnOffset.y ~= offset.y then
            error(string.format("商人摆放偏移没从数据里读出来: %s,%s",
                tostring(shop.spawnOffset.x), tostring(shop.spawnOffset.y)))
        end

        for i, item in ipairs(shop.items) do
            if not ItemManager.get(item.id) then error("商品 id 在 items.json 里不存在: " .. tostring(item.id)) end
            if type(item.price) ~= "number" or item.price <= 0 then
                error("商品价格非法: " .. tostring(item.id))
            end
            if item.stock ~= nil and (type(item.stock) ~= "number" or item.stock < 1) then
                error("商品库存非法: " .. tostring(item.id))
            end
            if item.id ~= entries[i].id then error("商品顺序与数据文件不一致") end
        end

        -- 抽查一个有限库存商品（锚 id=4 库存 5）
        local anchor
        for _, item in ipairs(shop.items) do
            if item.id == 4 then anchor = item end
        end
        if not anchor or anchor.stock ~= 5 then error("锚的库存没有按数据加载") end
    end)

    -- 怪物模板必须来自 data/monsters.json，且数值/贴图/动画都能用
    checkAction("monster data", function()
        local Monster = require("monster")
        local json = require("dkjson")

        local content = love.filesystem.read("data/monsters.json")
        if not content then error("缺 data/monsters.json") end
        local raw = json.decode(content)
        if type(raw) ~= "table" or type(raw.types) ~= "table" then error("monsters.json 结构不对") end

        if #Monster.types ~= #raw.types then error("运行时怪物种类数与数据文件不一致") end

        for i, t in ipairs(Monster.types) do
            if t.name ~= raw.types[i].name then error("怪物顺序与数据文件不一致") end
            if type(t.hp) ~= "number" or t.hp <= 0 then error("怪物血量非法: " .. tostring(t.name)) end
            if type(t.speed) ~= "number" or t.speed <= 0 then error("怪物速度非法: " .. tostring(t.name)) end
            if type(t.range) ~= "number" or t.range <= 0 then error("怪物侦测范围非法: " .. tostring(t.name)) end
            if type(t.level) ~= "number" or t.level < 1 then error("怪物等级非法: " .. tostring(t.name)) end
            if t.attack ~= raw.types[i].attack then error("怪物攻击力没按数据加载: " .. tostring(t.name)) end
            if t.debuffAttack ~= raw.types[i].debuffAttack then error("怪物技能攻击力没按数据加载: " .. tostring(t.name)) end
            if type(t.reward) ~= "table" or t.reward.exp ~= raw.types[i].reward.exp then
                error("怪物奖励没按数据加载: " .. tostring(t.name))
            end
        end

        -- 三种怪都必须有贴图动画（贴图 + 帧定义 + 碰撞盒），不能退化成色块
        for _, key in ipairs({ "slime", "goblin", "bat" }) do
            local t
            for _, mt in ipairs(Monster.types) do
                if mt.key == key then t = mt end
            end
            if not t then error("数据里没有 " .. key) end
            if not t.animDef then error(key .. " 缺贴图定义") end
            if type(t.animDef.clips) ~= "table" or type(t.animDef.clips.walk) ~= "table" then
                error(key .. " 缺 walk 帧序列")
            end
            if #t.animDef.clips.walk < 2 then error(key .. " 行走帧太少") end
            if type(t.w) ~= "number" or t.w <= 0 or type(t.h) ~= "number" or t.h <= 0 then
                error(key .. " 碰撞盒非法")
            end
            if not love.filesystem.getInfo(t.animDef.path) then
                error(key .. " 贴图文件不存在: " .. tostring(t.animDef.path))
            end
        end

        -- 实例各自持有动画状态（同类型怪不会同步踏步）
        Monster.list = {}
        local a = Monster.spawnAt("goblin", 0, 0, 32)
        local b = Monster.spawnAt("goblin", 4, 0, 32)
        if not a or not b or not a.anim or not b.anim then error("怪物没建出动画实例") end
        if a.anim == b.anim then error("同类型怪共用了一个动画对象") end
        local Anim = require("world.anim")
        Anim.tick(a.anim, 0.5, "right", "walk")
        if a.anim.dir ~= "right" or a.anim.state ~= "walk" then error("怪物动画没有跟着朝向/状态走") end
        Monster.list = {}

        -- BOSS：数据里的 hp/attack 必须落到对象上（deathCount=0，不被难度放大）
        Monster.list = {}
        local boss = Monster.spawnBoss(0, -3200)
        if not boss or not boss.isBoss then error("BOSS 没生成") end
        if boss.maxHp ~= Monster.boss.hp then error("BOSS 血量没按数据加载") end
        if boss.attack ~= Monster.boss.attack then error("BOSS 攻击力没按数据加载") end
        if boss.aiType ~= Monster.boss.aiType then error("BOSS AI 类型没按数据加载") end
        Monster.list = {}
    end)

    -- 战斗奖励：配了 reward 的怪按数据发，没配的仍按等级公式发
    checkAction("reward from data", function()
        local Monster = require("monster")
        local Combat = require("systems.combat")
        local Player = require("player")

        local slimeType
        for _, t in ipairs(Monster.types) do
            if t.key == "slime" then slimeType = t end
        end
        if not slimeType or not slimeType.reward then error("史莱姆没有 reward 数据") end

        Player.data.exp, Player.data.level = 0, 1
        Player.data.gold = 100

        -- 1) 数据驱动的奖励
        Monster.list = {}
        local enemy = Monster.spawnAt("slime", 0, 0, 32)
        if not enemy then error("生成测试怪失败") end
        local expBefore, goldBefore = Player.data.exp, Player.data.gold
        Combat.makeRewardHandler(enemy)({ result = "win" }, #Monster.list)
        if Player.data.exp - expBefore ~= slimeType.reward.exp then
            error(string.format("经验奖励与数据不一致: +%d", Player.data.exp - expBefore))
        end
        if Player.data.gold - goldBefore ~= slimeType.reward.gold then
            error(string.format("金币奖励与数据不一致: +%d", Player.data.gold - goldBefore))
        end
        if #Monster.list ~= 0 then error("击杀后没从怪物列表移除") end

        -- 2) 没配 reward 的临时敌人走旧公式（level*20 / level*5）
        local tmp = { name = "测试怪", level = 2, x = 0, y = 0 }
        table.insert(Monster.list, tmp)
        local exp2, gold2 = Player.data.exp, Player.data.gold
        Combat.makeRewardHandler(tmp)({ result = "win" }, #Monster.list)
        if Player.data.exp - exp2 ~= 40 then error("临时敌人没有回退到 level*20") end
        if Player.data.gold - gold2 ~= 10 then error("临时敌人没有回退到 level*5") end
    end)

    -- 建筑模板来自 data/structures.json，"." 是空格子，能真的写进 Map
    checkAction("structures data", function()
        local StructureManager = require("StructureManager")
        local Map = require("map")
        local json = require("dkjson")

        local content = love.filesystem.read("data/structures.json")
        if not content then error("缺 data/structures.json") end
        local raw = json.decode(content)
        if type(raw) ~= "table" or type(raw.types) ~= "table" then error("structures.json 结构不对") end

        -- 每个模板必须是矩形
        for _, entry in ipairs(raw.types) do
            local width = #entry.template[1]
            for _, row in ipairs(entry.template) do
                if #row ~= width then error("建筑模板不是矩形: " .. tostring(entry.name)) end
            end
        end

        -- 找一块平地，放一个水井：中间必须是 water，四角是 flower
        local gx, gy = 500, 500
        for x = gx - 2, gx + 5 do
            for y = gy - 2, gy + 5 do Map.setTile(x, y, "grass") end
        end

        local ok = StructureManager.place("well", gx, gy)
        if not ok then error("水井没放下（地形判定失败）") end
        if Map.getTile(gx + 1, gy + 1) ~= "water" then error("水井中心没写进 Map") end
        if Map.getTile(gx, gy) ~= "flower" then error("水井四角没写进 Map") end

        -- 空格子（"."）不该被写地形
        local gx2, gy2 = 520, 520
        for x = gx2 - 2, gx2 + 6 do
            for y = gy2 - 2, gy2 + 6 do Map.setTile(x, y, "grass") end
        end
        if not StructureManager.place("small_house", gx2, gy2) then error("小屋没放下") end
        -- 小屋第 5 行第 3 列是 "."，应该保持原来的草
        if Map.getTile(gx2 + 2, gy2 + 4) ~= "grass" then error('"." 空格子被写成了别的 tile') end
    end)

    -- 物品使用效果走注册表：解析是数据、失败原因要能说出来
    -- 世界内容：村庄/木桥/天然水晶按扇区生成，同一个扇区重生成必须一模一样
    checkAction("props generation", function()
        local Props = require("world.props")

        Props.clear()
        Props.ensureAround(0, 0)
        local n = #Props.list
        if n == 0 then error("出生点附近既没有村庄也没有桥") end

        local snapshot = {}
        for i, p in ipairs(Props.list) do
            snapshot[i] = string.format("%s@%d,%d", p.kind, math.floor(p.x), math.floor(p.y))
        end

        Props.clear()
        Props.ensureAround(0, 0)
        if #Props.list ~= n then error("同一扇区重新生成后数量变了") end
        for i = 1, n do
            local p = Props.list[i]
            local again = string.format("%s@%d,%d", p.kind, math.floor(p.x), math.floor(p.y))
            if again ~= snapshot[i] then error("同一扇区重新生成后位置变了: " .. snapshot[i] .. " -> " .. again) end
        end

        local Props2 = require("world.props")
        local crystals = Props2.crystals()
        if #crystals > 0 then
            local c = crystals[1]
            local gx, gy = math.floor(c.x / 32), math.floor(c.y / 32)
            if not Props2.isTileBlocked(gx, gy) then error("天然水晶没有碰撞格") end
        end
    end)

    -- 房屋：贴图必须压在 3 格块中心（不再整栋左偏半格），碰撞盒和贴图一样大
    checkAction("house grid align", function()
        local Props = require("world.props")

        Props.clear()
        Props.ensureAround(0, 0)
        local houses = Props.houses()
        if #houses == 0 then error("附近没有房子，无法验证对齐") end

        for _, h in ipairs(houses) do
            -- 底部中点应该落在格子中心（x = n*32 + 16）
            local off = (h.x - 16) % 32
            if off ~= 0 then
                error(string.format("房子没对齐网格: x=%s 偏移 %s", tostring(h.x), tostring(off)))
            end
            local b = h.box
            if not b then error("房子没有碰撞盒") end
            if math.abs((b.x + b.w / 2) - h.x) > 0.01 then error("碰撞盒没和贴图居中对齐") end
            if math.abs((b.y + b.h) - h.y) > 0.01 then error("碰撞盒底边没和贴图底边对齐") end
            if b.w ~= h.w or b.h ~= h.h then error("碰撞盒尺寸和贴图不一致") end
        end
    end)

    -- 房子的像素碰撞：屋顶区域挡住玩家，门前一格还能站人
    checkAction("house pixel collision", function()
        local Props = require("world.props")
        local Core = require("core")

        Props.clear()
        Props.ensureAround(0, 0)
        local h = Props.houses()[1]
        if not h then error("附近没有房子") end

        if Core.isPositionSafe(h.x - 10, h.y - h.h + 10, 20, 14) ~= false then
            error("屋顶区域没有挡住玩家")
        end
        if Props.isBlocked(h.x - 10, h.y + 2, 20, 14) then
            error("房子底边往外也挡住了，人会贴着房子走不动")
        end
    end)

    -- 角色贴图：主角/NPC 的帧、方向、尺寸都对得上
    checkAction("actor sprites", function()
        local Anim = require("world.anim")
        for _, path in ipairs({
            "assets/actors/hero_walk.png",
            "assets/actors/hero_idle.png",
            "assets/actors/villager_walk.png",
        }) do
            if not love.filesystem.getInfo(path) then error("角色贴图缺失: " .. path) end
        end

        local hero = Anim.new({
            path = "assets/actors/hero_walk.png",
            sheets = { idle = "assets/actors/hero_idle.png" },
            fw = 16, fh = 16, scale = 3,
            dirAxis = "col",
            dirIndex = { down = 0, up = 1, left = 2, right = 3 },
            clips = { idle = { 1 }, walk = { 1, 2, 3, 4 } },
            fps = { idle = 1, walk = 9 },
        })
        if hero.fh * hero.scale <= 32 then error("主角还是太小（不到一格半）") end

        for _, d in ipairs({ "down", "up", "left", "right" }) do
            local q = Anim.quadFor(hero, d, "walk", 1)
            if not q then error("主角缺方向: " .. d) end
        end

        local f0 = hero.frame
        Anim.tick(hero, 0.2, "down", "walk")
        if hero.frame == f0 then error("主角行走动画没有推进") end
        if hero.dir ~= "down" or hero.state ~= "walk" then error("主角动画状态没跟上") end
    end)

    -- 玩家自己放的锚点：朝面向让出一格、不压在玩家身上、而且真的挡人
    checkAction("anchor collision", function()
        local Player = require("player")
        local Config = require("config")
        local Teleport = require("systems.teleport")
        local Anchors = require("world.anchors")
        local Core = require("core")

        Config.data.anchors = {}
        Player.data.level = 1
        Player.data.anim = Player.data.anim or {}
        Player.data.anim.dir = "down"

        -- 找一个四周都空的位置当测试点（世界是程序生成的，不能假设某个坐标是空地）
        local spot
        for r = 0, 40 do
            for gx0 = -r, r do
                for gy0 = -r, r do
                    if math.max(math.abs(gx0), math.abs(gy0)) == r then
                        if not Core.isSolidTile(gx0, gy0) and not Core.isSolidTile(gx0, gy0 + 1)
                            and not Core.isSolidTile(gx0 + 1, gy0) and not Core.isSolidTile(gx0 - 1, gy0) then
                            spot = { gx0, gy0 }
                            break
                        end
                    end
                end
                if spot then break end
            end
            if spot then break end
        end
        if not spot then error("附近找不到空地做锚点测试") end
        Player.data.x, Player.data.y = spot[1] * 32 + 8, spot[2] * 32 + 8

        local ax, ay = Teleport.anchorCell()
        if not ax or not ay then error("锚点找不到放得下的格子") end
        local gx, gy = math.floor(ax / 32), math.floor(ay / 32)
        if gx == math.floor(Player.data.x / 32) and gy == math.floor(Player.data.y / 32) then
            error("锚点放在玩家自己脚下")
        end
        local ok = Teleport.placeAnchor(ax, ay)
        if not ok then error("锚点放置失败") end
        if Anchors.count() ~= 1 then error("锚点数量不对") end
        if not Core.isSolidTile(gx, gy) then error("放好的锚点格子不挡人（怪物/落点会踩进来）") end

        local w, h = Player.data.w or 16, Player.data.h or 20
        if Anchors.isBlocked(Player.data.x, Player.data.y, w, h) then
            error("锚点碰撞盒压在玩家身上")
        end
        if not Core.isPositionSafe(Player.data.x, Player.data.y, w, h) then
            error("站在自己放的锚点旁边反而不能站")
        end

        Config.data.anchors = {}
        Player.data.x, Player.data.y = 0, 0
        Player.data.anim.dir = "down"
    end)

    -- 沙地上挖穿石头，底下必须还是沙地（以前会被写回 grass）
    checkAction("sand ground restored", function()
        local App = require("core.app")
        local Game = require("game")
        local Map = require("map")
        local Camera = require("world.camera")
        local Mining = require("systems.mining")
        local Pickup = require("pickup")

        App.switchTo("game")
        for _ = 1, 4 do App.update(1 / 60) end

        Camera.follow(Game.player)
        local ts = Game.tileSize
        local pgx = math.floor(Game.player.x / ts)
        local pgy = math.floor(Game.player.y / ts)

        -- 挖掘距离只有 100px，所以只在脚下几个格子里找（找不到沙就临时装成沙地，
        -- 反正这一条要验证的是「挖穿后按 groundTypeAt 还原」这条线）
        local target
        for r = 1, 2 do
            for dx = -r, r do
                for _, dy in ipairs({ -r, r }) do
                    local gx, gy = pgx + dx, pgy + dy
                    if Map.getTile(gx, gy) ~= "water"
                        and Map.groundTypeAt and Map.groundTypeAt(gx, gy) == "sand" then
                        target = { gx = gx, gy = gy }
                        break
                    end
                end
                if target then break end
            end
            if target then break end
        end

        local restoreGround = nil
        if not target then
            target = { gx = pgx + 1, gy = pgy }
            Map.setTile(target.gx, target.gy, "grass")
            if Map.groundTypeAt(target.gx, target.gy) ~= "sand" then
                restoreGround = Map.groundTypeAt
                Map.groundTypeAt = function() return "sand" end
            end
        end

        Map.setTile(target.gx, target.gy, "rock")
        local sx, sy = Camera.toScreen(target.gx * ts + ts / 2, target.gy * ts + ts / 2)
        love.mouse.setPosition(sx, sy)
        Mining.update(3.0, {
            player = Game.player, camera = Camera, tileSize = ts, map = Map,
            toolEfficiency = function() return 1 end, mouseDown = true,
        })
        love.mouse.setPosition(0, 0)

        local after = Map.getTile(target.gx, target.gy)
        if restoreGround then Map.groundTypeAt = restoreGround end
        if after ~= "sand" then
            error("沙地上的石头挖完后变成了 " .. tostring(after))
        end
        Map.setTile(target.gx, target.gy, "grass")
    end)

    -- 天然水晶：不耗魔力，传到另一座水晶，落点必须能站人
    checkAction("crystal free teleport", function()
        local Props = require("world.props")
        local Player = require("player")
        local Teleport = require("systems.teleport")
        local Core = require("core")

        Props.ensureAround(Player.data.x, Player.data.y)
        local c = Props.crystals()[1]
        if c then
            Player.data.mp = 0
            local lx, ly = Props.landingNear(c)
            if not lx then error("水晶旁边没有能站人的格子") end
            local ok = Teleport.teleportTo(lx, ly, { free = true, noSave = true })
            if not ok then error("水晶免费传送失败") end
            if Player.data.mp ~= 0 then error("免费传送扣了蓝") end
            local w, h = Player.data.w or 16, Player.data.h or 20
            if not Core.isPositionSafe(Player.data.x, Player.data.y, w, h) then
                error("水晶落点不能站人")
            end
            local d = math.abs(Player.data.x - c.x) + math.abs(Player.data.y - c.y)
            if d > 64 then error("落点离水晶太远: " .. d) end
        else
            print("[SKIP] 附近没有天然水晶，跳过水晶传送用例")
        end
    end)

    checkAction("item effects", function()
        local ItemManager = require("ItemManager")
        local ItemEffects = require("systems.item_effects")
        local Player = require("player")

        -- 1. 解析：治疗药水就是一条 addHP:50
        local potion = ItemManager.get(1)
        if type(potion.effects) ~= "table" or #potion.effects ~= 1 then error("治疗药水应有 1 条效果") end
        if potion.effects[1].name ~= "addHP" or potion.effects[1].amount ~= 50 then error("治疗药水效果解析不对") end
        -- get() 不该再改动数据表（旧实现会把 onUse 换成闭包）
        if type(potion.onUse) ~= "string" then error("get() 污染了 onUse 字段") end

        -- 2. 满血喝药水必须失败
        Player.data.hp = Player.data.maxHp
        local ok = ItemManager.use(1, Player)
        if ok then error("满血喝药水竟然成功") end

        -- 3. 掉血后成功，回 50 且不超过上限
        Player.data.hp = Player.data.maxHp - 80
        local before = Player.data.hp
        ok = ItemManager.use(1, Player)
        if not ok then error("掉血后喝药水失败") end
        if Player.data.hp ~= math.min(before + 50, Player.data.maxHp) then error("回血数值不对") end

        -- 4. 没有返回值的效果（addGold）也要算成功
        local gold = Player.data.gold
        ok = ItemManager.use(5, Player)
        if not ok then error("金币使用失败") end
        if Player.data.gold ~= gold + 10 then error("金币没加对") end

        -- 5. 缺能力时要说人话：地图上的 Player 没有 dealDamage，用锚只能提示"去战斗里用"
        ok, msg = ItemManager.use(4, Player)
        if ok then error("地图上用锚不该成功") end
        if not tostring(msg):find("战斗") then error("缺门路提示不对: " .. tostring(msg)) end

        -- 6. 换个有 dealDamage 的目标（战斗里的 proxy 就是这种），同一个物品必须生效
        local enemyHp = 100
        local battleProxy = {
            addHP = function(v) return Player.addHP(v) end,
            addMP = function(v) return Player.addMP(v) end,
            addGold = function(v) Player.addGold(v); return true end,
            addLevel = function(v) Player.addLevel(v or 1); return true end,
            dealDamage = function(v)
                enemyHp = enemyHp - (tonumber(v) or 0)
                return true
            end,
        }
        ok = ItemManager.use(4, battleProxy)
        if not ok then error("战斗 proxy 上用锚应当成功") end
        if enemyHp ~= 50 then error("锚的伤害不是 50: " .. tostring(enemyHp)) end

        -- 7. 经验药水（addLevel）在两种目标上都应工作——这就是刚才真机崩的那条
        local levelBefore = Player.data.level
        ok = ItemManager.use(3, battleProxy)
        if not ok then error("战斗中用经验药水失败") end
        if Player.data.level ~= levelBefore + 1 then error("经验药水没升级") end
        Player.data.level = levelBefore
        Player.recalcStats()

        -- 8. 未注册的效果名一律不认
        if ItemEffects.has("no_such_effect") then error("未注册效果不该存在") end

        Player.data.hp = Player.data.maxHp
        Player.data.gold = gold
    end)

    -- 开发开关：源码目录下为开；关掉时不得 require 任何 dev.* 模块（模拟发行包）
    checkAction("dev gate", function()
        local DevGate = require("core.dev_gate")
        if not DevGate.enabled then error("源码目录下 dev 开关应当是开着的") end
        if not DevGate.require("dev.asset_viewer") then error("开着的时候应当能 require") end

        local oldAvailable, oldEnabled = DevGate.available, DevGate.enabled
        DevGate.available, DevGate.enabled = false, false
        local ok = pcall(function()
            if DevGate.require("dev.asset_viewer") ~= nil then error("关闭时不该 require dev 模块") end
            local enabledOk = DevGate.enable("test")
            if enabledOk then error("包内无 dev 文件时不该能打开开关") end
        end)
        DevGate.available, DevGate.enabled = oldAvailable, oldEnabled
        if not ok then error("关闭状态下的 gate 行为不对") end
        if not DevGate.require("dev.asset_viewer") then error("恢复后应当又能 require") end
    end)

    -- 任务链：接 → 击杀推进 step → 交付拿奖励，全部走 data/quests.json
    checkAction("quest chain", function()
        local Quests = require("systems.quests")
        local StoryManager = require("StoryManager")
        local Player = require("player")

        local backupProgress = Player.data.progress
        local backupQuests = Player.data.quests
        local backupStatus = Player.data.questStatus
        Player.data.progress = {}
        Player.data.quests = {}
        Player.data.questStatus = ""

        local ok, err = pcall(function()
            if Quests.state("kill_boss") ~= "notStarted" then error("初始状态不对") end
            if not Quests.canAccept("kill_boss") then error("初始应当可接") end

            local effects = Quests.accept("kill_boss")
            if not effects or not effects.spawnBoss then error("接任务没返回 BOSS 坐标") end
            if Quests.state("kill_boss") ~= "active" then error("接了之后应为 active") end
            if Quests.canTurnIn("kill_boss") then error("刚接就能交？") end

            local q = Player.data.quests[1]
            if not q or q.id ~= "kill_boss" then error("任务没进日志") end
            if q.name ~= StoryManager.getText("quest.boss_title") then error("任务名不是数据里的") end

            -- 打死 BOSS：step 必须推进到 2（旧代码只改 questStatus，导致永远交不掉）
            if not Quests.onBossKilled("kill_boss") then error("onBossKilled 没生效") end
            if Quests.step("kill_boss") ~= 2 then error("击杀后 step 不是 2: " .. tostring(Quests.step("kill_boss"))) end
            if Quests.state("kill_boss") ~= "killed" then error("击杀后状态不对") end
            if not Quests.canTurnIn("kill_boss") then error("击杀后应当可交付") end

            local reward = Quests.turnIn("kill_boss")
            if not reward or #reward ~= 1 or reward[1].id ~= 20 then error("奖励清单不对") end
            if Quests.state("kill_boss") ~= "done" then error("交付后应为 done") end
            if Quests.greetText("kill_boss") ~= StoryManager.getText("merchant.greet_quest_done") then
                error("交付后台词不对")
            end
        end)

        Player.data.progress = backupProgress
        Player.data.quests = backupQuests
        Player.data.questStatus = backupStatus
        if not ok then error(err) end
    end)

    -- 商店对话页真的能点到"接受任务"（几何与点击共用同一份坐标）
    checkAction("shop quest click", function()
        local Merchant = require("merchant")
        local ShopUI = require("shop_ui")
        local Dialogue = require("ui.shop.dialogue")
        local Quests = require("systems.quests")
        local Player = require("player")
        local S = require("ui.shop.shared")

        local backupProgress = Player.data.progress
        local backupQuests = Player.data.quests
        local backupStatus = Player.data.questStatus
        Player.data.progress = {}
        Player.data.quests = {}
        Player.data.questStatus = ""

        local ok, err = pcall(function()
            ShopUI.open(Merchant.list[1])
            local bx, by, bw, bh = S.WIN.x + 60, S.WIN.y + 260, 120, 40
            local clicked = Dialogue.click(ShopUI, bx + bw / 2, by + bh / 2, 1)
            if not clicked then error("对话页的接任务按钮点不到") end
            if Quests.state("kill_boss") ~= "active" then error("点完没进入进行中") end
        end)

        Player.data.progress = backupProgress
        Player.data.quests = backupQuests
        Player.data.questStatus = backupStatus
        App.switchTo("title")
        if not ok then error(err) end
    end)

    local failed = 0
    for _, r in ipairs(results) do
        if not r.ok then failed = failed + 1 end
    end

    print(("==== SMOKE TEST END: %d/%d passed ===="):format(#results - failed, #results))

    io.stdout:flush()
    love.event.quit(failed == 0 and 0 or 1)
end

return SelfTest
