-- core/app.lua
-- 应用外壳：场景注册与切换、全局服务、输入分发、转场。
--
-- 约定（替代旧 main.lua 里的全局变量）：
--   App.scene    当前场景名（字符串），语义等同旧全局 currentScene
--   App.current  当前场景对象
--   App.fonts    字体表（Assets 填充）
--   App.audio    音频表（Assets 填充）
--   App.flags    运行开关：debug / creative
-- 所有场景切换一律通过 App.switchTo(name)，不允许再直接改全局变量。

local App = {
    scene = nil,
    current = nil,
    scenes = {},

    fonts = {},
    audio = {},

    flags = { debug = false, creative = false },

    globalUpdates = {},   -- 与场景无关、每帧都要跑的系统
    drawHooks = {},       -- 场景绘制之后的公共图层（调试面板、飘字等）
    mouseGuard = nil,     -- 开发工具抢鼠标时的拦截函数
}

------------------------------------------------------------------------
-- 转场（原 main.lua 内联的 Transition 挪到这里统一管理）
------------------------------------------------------------------------
local Transition = {
    alpha = 1,
    state = "active",
    mode = "fade_in",
    duration = 1.5,
    timer = 0,
}

local function setFade(mode, duration)
    Transition.mode = mode
    Transition.state = "active"
    Transition.timer = 0
    Transition.duration = duration or 1.0
    Transition.alpha = (mode == "fade_in") and 1 or 0
end

function App.fadeIn(duration) setFade("fade_in", duration) end
function App.fadeOut(duration) setFade("fade_out", duration) end

local function updateTransition(dt)
    if Transition.state == "idle" then return end
    Transition.timer = Transition.timer + dt
    local progress = math.min(Transition.timer / Transition.duration, 1)
    if Transition.mode == "fade_in" then
        Transition.alpha = 1 - progress
    else
        Transition.alpha = progress
    end
    if progress >= 1 then
        Transition.state = "idle"
        Transition.alpha = (Transition.mode == "fade_in") and 0 or 1
    end
end

local function drawTransition()
    if Transition.alpha <= 0 then return end
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, Transition.alpha)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(1, 1, 1, 1)
end

------------------------------------------------------------------------
-- 场景管理
------------------------------------------------------------------------
function App.register(name, scene)
    assert(type(name) == "string", "场景名必须是字符串")
    assert(type(scene) == "table", "场景必须是 table")
    App.scenes[name] = scene
end

function App.registerAll(list)
    for name, scene in pairs(list) do
        App.register(name, scene)
    end
end

-- 切换场景；同名时直接返回 false，避免 enter 递归
function App.switchTo(name)
    if type(name) ~= "string" then return false end
    if App.scene == name then return false end

    local nextScene = App.scenes[name]
    if not nextScene then
        print(("[App] 未注册的场景: %s"):format(tostring(name)))
        return false
    end

    local prevName = App.scene
    local prevScene = App.current
    if prevScene and prevScene.leave then prevScene.leave(name) end

    App.scene, App.current = name, nextScene
    if nextScene.enter then nextScene.enter(prevName) end
    return true
end

------------------------------------------------------------------------
-- 每帧流程
------------------------------------------------------------------------
function App.addGlobalUpdate(fn)
    table.insert(App.globalUpdates, fn)
end

function App.addDrawHook(fn)
    table.insert(App.drawHooks, fn)
end

function App.update(dt)
    updateTransition(dt)
    for i = 1, #App.globalUpdates do
        App.globalUpdates[i](dt)
    end
    if App.current and App.current.update then
        App.current.update(dt)
    end
end

function App.draw()
    if App.current and App.current.draw then
        App.current.draw()
    end
    for i = 1, #App.drawHooks do
        App.drawHooks[i]()
    end
    drawTransition()
end

------------------------------------------------------------------------
-- 输入分发
------------------------------------------------------------------------
function App.keypressed(key)
    local s = App.current
    if s and s.keypressed then s.keypressed(key) end
end

function App.mousepressed(x, y, button)
    if App.mouseGuard and App.mouseGuard(x, y, button) then return end
    local s = App.current
    if s and s.mousepressed then
        local result = s.mousepressed(x, y, button)
        -- 兼容旧写法：场景可以直接返回一个场景名来跳转
        if type(result) == "string" then App.switchTo(result) end
    end
end

function App.mousemoved(x, y, dx, dy, istouch)
    local s = App.current
    if s and s.mousemoved then s.mousemoved(x, y, dx, dy, istouch) end
end

function App.mousereleased(x, y, button)
    local s = App.current
    if s and s.mousereleased then s.mousereleased(x, y, button) end
end

function App.wheelmoved(x, y)
    local s = App.current
    if s and s.wheelmoved then s.wheelmoved(x, y) end
end

------------------------------------------------------------------------
-- 运行开关
------------------------------------------------------------------------
function App.isDebug() return App.flags.debug end
function App.isCreative() return App.flags.creative end

function App.toggleDebug()
    App.flags.debug = not App.flags.debug
    return App.flags.debug
end

function App.toggleCreative()
    App.flags.creative = not App.flags.creative
    return App.flags.creative
end

return App
