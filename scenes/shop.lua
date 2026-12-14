-- scenes/shop.lua
local ShopUI = require("shop_ui")
local Scene = require("core.scene")

return Scene.new("shop", {
    draw = function()
        ShopUI.draw()
    end,
    keypressed = function(key)
        ShopUI.keypressed(key)
    end,
    mousepressed = function(x, y, button)
        return ShopUI.mousepressed(x, y, button)
    end,
    mousemoved = function(x, y)
        ShopUI.mousemoved(x, y)
    end,
    wheelmoved = function(x, y)
        ShopUI.wheelmoved(x, y)
    end,
})
