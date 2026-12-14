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

    -- 走一遍「标题按钮 → 游戏」的真实点击路径，验证按钮回调里的场景切换
    checkAction("title->game", function()
        App.switchTo("title")
        require("title").buttons[1].onClick()
        step(6)
        if App.scene ~= "game" then
            error("点击开始游戏后场景应为 game，实际 " .. tostring(App.scene))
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
