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

    local failed = 0
    for _, r in ipairs(results) do
        if not r.ok then failed = failed + 1 end
    end

    print(("==== SMOKE TEST END: %d/%d passed ===="):format(#results - failed, #results))

    io.stdout:flush()
    love.event.quit(failed == 0 and 0 or 1)
end

return SelfTest
