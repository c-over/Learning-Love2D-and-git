-- main.lua
-- 组合根：只做「装配 + 转发」，不持有业务状态，也不做场景分发。
-- 场景切换走 App.switchTo()，输入转发走 App.*，具体逻辑在各 scenes/ 里。

local App     = require("core.app")
local Assets  = require("core.assets")
local Coords = require("ui.coords")
local Config  = require("config")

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

local DebugOverlay  = require("dev.debug_overlay")

-- 场景清单：名字 -> 场景对象（名字沿用旧代号，避免改动散落各处的跳转）
local SCENES = {
    title          = require("scenes.title"),
    game           = require("scenes.game"),
    battle         = require("scenes.battle"),
    shop           = require("scenes.shop"),
    menu           = require("scenes.pause"),
    settings       = require("scenes.settings"),
    gameover       = require("scenes.gameover"),
    asset_viewer   = require("scenes.asset_viewer"),
    creative_menu  = require("scenes.creative"),
}

-- 开发用冒烟测试：`love . --smoke` 会逐个切换场景、跑若干帧并退出，
-- 适合重构后快速回归（正常游玩不受影响）。
-- 开发用截图：`love . --shots` 逐屏存 PNG 到存档目录的 shots/，用于肉眼核对 UI 坐标。
local function hasFlag(args, flag)
    for i = 1, #(args or {}) do
        if args[i] == flag then return true end
    end
    return false
end

local Shots = require("dev.shots")

function love.load(args)
    local smoke = hasFlag(args, "--smoke")
    local shots = hasFlag(args, "--shots")
    local savecheck = hasFlag(args, "--savecheck")
    if smoke or shots then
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
    ItemManager.preloadAll()
    require("CreativeManager").init()
    StoryManager.load()
    Settings.init(App.audio.music)

    -- 与场景无关、每帧都要跑的系统
    App.addGlobalUpdate(Floats.update)
    App.addGlobalUpdate(EffectManager.update)
    App.addGlobalUpdate(Player.updateBuffs)

    -- 场景之上的公共图层：调试面板 → 飘字（顺序与旧 main 一致）
    App.addDrawHook(DebugOverlay.draw)
    App.addDrawHook(Floats.draw)

    -- 调试工具需要拦截鼠标点击时先经过它
    App.mouseGuard = DebugOverlay.mousepressed

    App.switchTo("title")
    App.fadeIn(1.5)

    if smoke then
        require("dev.selftest").run()
    elseif shots then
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
    Shots.onUpdate()
end

function love.draw()
    App.draw()
    Shots.onDraw()
end

function love.resize(w, h)
    Coords.resize(w, h)
end

function love.keypressed(key)
    -- 开发快捷键先于场景处理
    if key == "f3" then
        print("Debug Mode: " .. tostring(App.toggleDebug()))
        return
    end
    if key == "f4" then
        local enabled = App.toggleCreative()
        if enabled then
            require("CreativeManager").init() -- 创造模式所需资源
            print(">>> 创造模式开启 <<<")
        else
            print(">>> 创造模式关闭 <<<")
        end
        return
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
