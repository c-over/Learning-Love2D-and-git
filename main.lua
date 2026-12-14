-- main.lua
-- 组合根：只做「装配 + 转发」，不持有业务状态，也不做场景分发。
-- 场景切换走 App.switchTo()，输入转发走 App.*，具体逻辑在各 scenes/ 里。

local App     = require("core.app")
local Assets  = require("core.assets")
local Coords = require("ui.coords")
local Config  = require("config")
local DevGate = require("core.dev_gate")

local Player        = require("player")
local Inventory     = require("inventory")
local ItemManager   = require("ItemManager")
local Game          = require("game")
local Floats  = require("ui.floats")
local GameOver      = require("gameover")
local PauseMenu     = require("PauseMenu")
local Crafting      = require("Crafting")
local EffectManager = require("EffectManager")
local StoryManager  = require("StoryManager")
local Settings      = require("settings")

-- 开发工具：发行包里 DevGate.enabled 为 false，下面这些全是 nil，一行都不会被 require
local DebugOverlay = DevGate.require("dev.debug_overlay")
local Shots        = DevGate.require("dev.shots")

-- 场景清单：名字 -> 场景对象（名字沿用旧代号，避免改动散落各处的跳转）
local SCENES = {
    title          = require("scenes.title"),
    game           = require("scenes.game"),
    battle         = require("scenes.battle"),
    shop           = require("scenes.shop"),
    menu           = require("scenes.pause"),
    settings       = require("scenes.settings"),
    gameover       = require("scenes.gameover"),
    map            = require("scenes.map"),
}
-- 素材查看器是纯开发工具，只在开发状态下挂进场景表
if DevGate.enabled then
    SCENES.asset_viewer = require("dev.scene_asset_viewer")
end

-- 开发用冒烟测试：`love . --smoke` 会逐个切换场景、跑若干帧并退出，
-- 适合重构后快速回归（正常游玩不受影响）。
-- 开发用截图：`love . --shots` 逐屏存 PNG 到存档目录的 shots/，用于肉眼核对 UI 坐标。
local function hasFlag(args, flag)
    for i = 1, #(args or {}) do
        if args[i] == flag then return true end
    end
    return false
end

function love.load(args)
    local smoke = hasFlag(args, "--smoke")
    local shots = hasFlag(args, "--shots")
    local savecheck = hasFlag(args, "--savecheck")
    local forceDev = hasFlag(args, "--dev")

    -- 打包后的发行版本里没有 dev/，DevGate 自动是关的；命令行开关只在有 dev 文件时生效
    if (smoke or shots or savecheck or forceDev) and not DevGate.enabled then
        DevGate.enable("命令行参数")
    end
    if not DevGate.enabled then
        -- 原来失败是"会崩"，现在明确说清楚并继续按发行版本跑
        local ignored = ""
        if smoke or shots or savecheck or forceDev then
            ignored = "（--smoke/--shots/--savecheck 已忽略）"
        end
        print("[DEV] 包内无开发工具，按发行版本启动" .. ignored)
    elseif smoke or shots then
        -- 测试模式不落盘：避免冒烟/截图改掉真实存档
        Config.saveEnabled = false
    end
    if smoke or shots or savecheck then
        -- 出错时把堆栈打到控制台并退出，而不是停在蓝屏
        love.errorhandler = function(msg)
            io.stderr:write("[DEV ERROR] " .. tostring(msg) .. "\n" .. debug.traceback("", 2) .. "\n")
            io.stderr:flush()
            return function() return 1 end
        end
    end

    love.keyboard.setTextInput(false)

    print("[版本] " .. require("core.version").display)

    -- 资源：字体 / 音效 / 音乐，统一由 core.assets 装载
    Assets.load()
    App.fonts = Assets.fonts
    App.audio = Assets.audio

    Coords.resize(love.graphics.getWidth(), love.graphics.getHeight())

    App.registerAll(SCENES)

    -- 各系统初始状态（顺序保持原样，稍后再交给各自的 init）
    Player.load()
    Inventory.load()
    Game.load()
    GameOver.load()
    PauseMenu.load()
    Crafting.load()
    EffectManager.load()
    require("ui.fx").load()
    ItemManager.preloadAll()
    StoryManager.load()
    require("systems.quests").load()
    Settings.init(App.audio.music)

    -- 与场景无关、每帧都要跑的系统
    App.addGlobalUpdate(Floats.update)
    App.addGlobalUpdate(EffectManager.update)
    App.addGlobalUpdate(require("ui.fx").update)
    App.addGlobalUpdate(Player.updateBuffs)

    -- 传送/放锚点的特效：规则层只发坐标，演成什么样由 ui/fx.lua 决定
    local Teleport = require("systems.teleport")
    local Fx = require("ui.fx")
    Teleport.onTeleport = function(fromX, fromY, toX, toY)
        Fx.play("teleport", fromX, fromY)
        Fx.play("teleport_in", toX, toY, nil, 1, nil, { delay = 0.18 })
    end
    Teleport.onPlaceAnchor = function(x, y)
        Fx.play("anchor_place", x, y)
    end

    -- 场景之上的公共图层：调试面板 → 飘字（顺序与旧 main 一致）
    if DebugOverlay then
        App.addDrawHook(DebugOverlay.draw)
        -- 调试工具需要拦截鼠标点击时先经过它
        App.mouseGuard = DebugOverlay.mousepressed
    end
    App.addDrawHook(Floats.draw)
    App.addDrawHook(Fx.drawOverlay) -- 传送/暴击的整屏闪光，压在所有 UI 之上

    App.switchTo("title")
    App.fadeIn(1.5)

    if smoke and DevGate.enabled then
        require("dev.selftest").run()
    elseif shots and DevGate.enabled then
        Shots.start()
    elseif savecheck then
        -- --savecheck：读真实存档 -> 按当前 schema 重写一遍 -> 退出（用于升级存档格式）
        Config.save()
        print("[DEV] save.json 已按当前 schema 重写")
        love.event.quit(0)
    end
end

function love.update(dt)
    App.update(dt)
    if Shots then Shots.onUpdate() end
end

function love.draw()
    App.draw()
    if Shots then Shots.onDraw() end
end

function love.resize(w, h)
    Coords.resize(w, h)
end

function love.keypressed(key)
    -- 开发快捷键只在开发状态下存在；发行版本按 F3/F4 不会有任何反应
    if DevGate.enabled then
        if key == "f3" then
            print("Debug Mode: " .. tostring(App.toggleDebug()))
            return
        end
        if key == "f4" then
            -- F4：直接打开资产管理器，落在「地图编辑」页（原游戏内创造模式的入口）
            local AssetViewer = DevGate.require("dev.asset_viewer")
            if AssetViewer then
                AssetViewer.load()
                AssetViewer.currentMode = "map"
                App.switchTo("asset_viewer")
                print(">>> 资产管理器 · 地图编辑 <<<")
            end
            return
        end
    end

    App.keypressed(key)
end

function love.mousepressed(x, y, button)
    App.mousepressed(x, y, button)
end

function love.mousemoved(x, y, dx, dy, istouch)
    App.mousemoved(x, y, dx, dy, istouch)
end

function love.mousereleased(x, y, button)
    App.mousereleased(x, y, button)
end

function love.wheelmoved(x, y)
    App.wheelmoved(x, y)
end

function love.quit()
    print("正在退出... 保存游戏数据")
    Config.save()
    return false
end
