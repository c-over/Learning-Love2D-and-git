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
        require("AssetViewer").load()
    end)

    check("creative_menu")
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

    -- 创造模式的 HUD 走的是另一套快捷栏（地图素材），单独跑一遍
    checkAction("creative hud", function()
        local App = require("core.app")
        App.flags.creative = true
        require("CreativeManager").init()
        App.switchTo("game")
        for _ = 1, 4 do App.update(1 / 60) end
        App.draw()
        App.flags.creative = false
        App.draw()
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

    -- 世界层：创造模式画笔 / 吸管 / 橡皮
    checkAction("creative paint", function()
        local App = require("core.app")
        local Game = require("game")
        local Map = require("map")
        local Camera = require("world.camera")
        local CM = require("CreativeManager")
        local CT = require("world.creative_tools")

        local ts = Game.tileSize
        local gx = math.floor(Game.player.x / ts) + 2
        local gy = math.floor(Game.player.y / ts) + 3
        Map.setTile(gx, gy, "grass")

        local sx, sy = Camera.toScreen(gx * ts + ts / 2, gy * ts + ts / 2)
        love.mouse.setPosition(sx, sy)

        App.flags.creative = true
        CM.selectedTile = "tree"

        local ctx = { player = Game.player, camera = Camera, tileSize = ts }
        ctx.mouse = { [1] = true }
        CT.update(ctx)
        if Map.getTile(gx, gy) ~= "tree" then error("画笔没把格子画成 tree") end

        CM.selectedTile = nil
        ctx.mouse = { [3] = true }
        CT.update(ctx)
        if CM.selectedTile ~= "tree" then error("吸管没吸到 tree") end

        ctx.mouse = { [2] = true }
        CT.update(ctx)
        if Map.getTile(gx, gy) ~= "water" then error("橡皮没把格子擦成 water") end

        Map.setTile(gx, gy, "grass")
        love.mouse.setPosition(0, 0)
        App.flags.creative = false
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
