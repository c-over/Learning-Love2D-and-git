-- core/scene.lua
-- 场景工厂：给每个场景补齐统一接口，避免各模块签名不一致导致 nil 调用。
local Scene = {}

local function noop() end

local defaults = {
    enter = noop,
    leave = noop,
    update = noop,
    draw = noop,
    keypressed = noop,
    mousepressed = noop,
    mousemoved = noop,
    mousereleased = noop,
    wheelmoved = noop,
}

function Scene.new(name, spec)
    assert(type(name) == "string", "场景名必须是字符串")
    local scene = { name = name }
    for k, v in pairs(defaults) do scene[k] = v end
    for k, v in pairs(spec or {}) do scene[k] = v end
    return scene
end

return Scene
