-- PauseMenu.lua
-- 暂停菜单容器：只管标签页切换、导航栏、跨页的拖拽/滚动与 tooltip。
-- 每个标签页的内容与点击逻辑都在 ui/pause/<tab>.lua 里。
local App = require("core.app")
local Layout = require("layout")
local Inventory = require("inventory")
local ItemManager = require("ItemManager")
local UIGrid = require("UIGrid")
local Config = require("config")

local S = require("ui.pause.shared")
local Equip = require("ui.pause.equip")
local Item = require("ui.pause.item")
local Craft = require("ui.pause.craft")
local Skill = require("ui.pause.skill")
local Quest = require("ui.pause.quest")
local System = require("ui.pause.system")

local PauseMenu = {}

-- === 1. 状态 ===
PauseMenu.activeTab = "equip"
PauseMenu.itemSubTab = 1
PauseMenu.questScroll = 0
PauseMenu.craftScroll = 0
PauseMenu.skillScroll = 0
PauseMenu.hoveredSlotIndex = nil
PauseMenu.isDragging = false

local panels = {
    equip = Equip,
    item = Item,
    craft = Craft,
    skill = Skill,
    quest = Quest,
    system = System,
}

local function activePanel()
    return panels[PauseMenu.activeTab]
end

-- === 2. 初始化 ===
function PauseMenu.load()
    for _, panel in pairs(panels) do
        if panel.init then panel.init() end
    end
end

-- === 3. 绘制 ===
function PauseMenu.draw()
    S.drawPanelBase(PauseMenu)

    local panel = activePanel()
    if panel and panel.draw then panel.draw(PauseMenu) end

    S.drawTooltip(PauseMenu)
    UIGrid.drawOverlay(ItemManager)
    love.graphics.setColor(1, 1, 1)
end

-- === 4. 交互 ===
function PauseMenu.keypressed(key)
    if key == "escape" or key == "e" or key == "tab" then
        App.switchTo("game")
    end
end

function PauseMenu.mousepressed(x, y, button)
    local vx, vy = Layout.toVirtual(x, y)
    local isShift = love.keyboard.isDown("lshift", "rshift")

    -- 0. 已展开的右键菜单优先
    if UIGrid.actionMenu then
        if UIGrid.clickActionMenu(vx, vy) then return end
        UIGrid.hideActionMenu()
        return
    end

    -- 1. 左侧导航栏
    for i, btn in ipairs(S.navButtons) do
        local bx, by = 30, 40 + (i - 1) * 60
        if vx >= bx and vx <= bx + S.SIDEBAR_W - 20 and vy >= by and vy <= by + 40 then
            App.audio.playButton()
            if btn.key == "exit" then
                Config.save()
                App.switchTo("title")
                return
            end
            PauseMenu.activeTab = btn.key
            UIGrid.scrollOffset = 0
            UIGrid.hideActionMenu()
            PauseMenu.isDragging = false
            return
        end
    end

    -- 2. 交给当前标签页处理
    local panel = activePanel()
    if panel and panel.click and panel.click(PauseMenu, vx, vy, button, isShift) then
        return
    end
end

function PauseMenu.mousereleased(x, y, button)
    if button ~= 1 then return end

    UIGrid.releaseScrollbar()
    if PauseMenu.isDragging then
        local vx, vy = Layout.toVirtual(x, y)
        local currentItems = S.getCurrentList(PauseMenu)
        local res = UIGrid.endDrag(vx, vy, currentItems)
        if res then Inventory:swapItems(res.sourceItem, res.targetItem) end
        PauseMenu.isDragging = false
    end
end

function PauseMenu.mousemoved(x, y)
    local vx, vy = Layout.toVirtual(x, y)
    local panel = activePanel()
    if panel and panel.gridConfig then
        UIGrid.useConfig(panel.gridConfig)
    end

    if UIGrid.scrollbar.isDragging then
        UIGrid.updateScrollbarDrag(vx, vy, #S.getCurrentList(PauseMenu))
    else
        UIGrid.hoveredSlotIndex = UIGrid.getIndexAtPosition(vx, vy)
    end
end

function PauseMenu.wheelmoved(x, y)
    if PauseMenu.activeTab == "quest" then
        PauseMenu.questScroll = math.max(0, PauseMenu.questScroll - y * 30)
    elseif PauseMenu.activeTab == "skill" then
        PauseMenu.skillScroll = math.max(0, PauseMenu.skillScroll - y * 30)
    elseif PauseMenu.activeTab == "craft" then
        local mx, my = love.mouse.getPosition()
        local vx = Layout.toVirtual(mx, my)
        if vx > 400 then
            PauseMenu.craftScroll = math.max(0, PauseMenu.craftScroll - y * 30)
        else
            UIGrid.scroll(-y, #S.getCurrentList(PauseMenu))
        end
    else
        UIGrid.scroll(-y, #S.getCurrentList(PauseMenu))
    end
end

return PauseMenu
