local App = require("core.app")
local EntitySpawner = require("EntitySpawner")
local Player = require("player")
local Core = require("core")
local json = require("dkjson")

-- === 1. 怪物数据（data/monsters.json） ===
-- 血量/攻击/速度/侦测范围/逃跑率、以及生成密度都在数据文件里，这里只负责把
-- 「数据」变成「运行态对象」（贴图、quad、动画帧）。
local function loadMonsterData()
    local content = love.filesystem.read("data/monsters.json")
    if not content then
        print("[Monster] 缺少 data/monsters.json，将没有任何怪物")
        return { spawn = {}, types = {}, boss = {} }
    end
    local decoded, _, err = json.decode(content)
    if type(decoded) ~= "table" then
        print("[Monster] data/monsters.json 解析失败: " .. tostring(err))
        return { spawn = {}, types = {}, boss = {} }
    end
    return decoded
end

local MONSTER_DATA = loadMonsterData()

local textureCache = {}

local function createQuads(image, cols, rows)
    local quads = {}
    local iw, ih = image:getDimensions()
    local w = iw / cols
    local h = ih / rows
    for i = 0, cols * rows - 1 do
        table.insert(quads, love.graphics.newQuad(
            (i % cols) * w, math.floor(i / cols) * h,
            w, h, iw, ih
        ))
    end
    return quads, w, h
end

local function buildVisual(def)
    if not def.texture then return nil end
    local image = textureCache[def.texture]
    if not image then
        image = love.graphics.newImage(def.texture)
        textureCache[def.texture] = image
    end
    local anim = def.anim or {}
    local quads, w, h = createQuads(image, anim.cols or 1, anim.rows or 1)
    return { texture = image, quads = quads, w = w, h = h, animData = anim.frames or {} }
end

-- === 2. 怪物模板（从数据文件构造） ===
local monsterTypes = {}
for _, def in ipairs(MONSTER_DATA.types or {}) do
    local visual = buildVisual(def)
    table.insert(monsterTypes, {
        key = def.key,
        name = def.name,
        level = def.level or 1,
        hp = def.hp or 10,
        attack = def.attack,
        debuffAttack = def.debuffAttack,
        speed = def.speed or 30,
        range = def.range or 100,
        escapeChance = def.escapeChance or 0,
        aiType = def.aiType,
        color = def.color,
        reward = def.reward,
        offsetY = def.offsetY or 0,
        w = visual and visual.w,
        h = visual and visual.h,
        texture = visual and visual.texture,
        quads = visual and visual.quads,
        animData = visual and visual.animData,
    })
end

local bossTemplate = MONSTER_DATA.boss or {}

-- 辅助函数：随机游荡逻辑
local function updateIdleMovement(monster, dt, Core)
    monster.stateTimer = monster.stateTimer - dt
    if monster.stateTimer <= 0 then
        monster.stateTimer = love.math.random(1, 3)
        if love.math.random() > 0.5 then
            monster.wanderDir = love.math.random() * math.pi * 2
        else
            monster.wanderDir = nil
        end
    end

    if monster.wanderDir then
        local dx = math.cos(monster.wanderDir) * monster.speed * 0.5 * dt
        local dy = math.sin(monster.wanderDir) * monster.speed * 0.5 * dt
        
        local tx = math.floor((monster.x + dx + 16)/32)
        local ty = math.floor((monster.y + dy + 16)/32)
        if not Core.isSolidTile(tx, ty) then
            monster.x = monster.x + dx
            monster.y = monster.y + dy
        else
            monster.wanderDir = monster.wanderDir + math.pi 
        end
    end
end

-- 生成普通怪物对象
local function makeMonster(mType, gx, gy, tileSize)
    local monster = {
        x = gx * tileSize,
        y = gy * tileSize,
        w = mType.w or 32, 
        h = mType.h or 32,
        color = mType.color,
        name  = mType.name,
        level = mType.level,
        hp    = mType.hp,
        maxHp = mType.hp, -- 确保有 maxHp
        attack = mType.attack,
        attackDebuff = mType.debuffAttack,
        speed = mType.speed,
        state = "idle",
        detectionRange = mType.range,
        cooldown = 0,
        cooldownDuration = 5.0,
        stateTimer = 0,
        wanderDir = nil,
        
        -- 动画与AI状态
        texture = mType.texture,
        quads = mType.quads,
        animConfig = mType.animData,
        animFrame = 1,
        animTimer = 0,
        visualState = "idle", 
        offsetY = mType.offsetY or 0,
        
        escapeChance = mType.escapeChance,
        aiType = mType.aiType or "default",
        reward = mType.reward,
    }
    
    -- 读取死亡次数增加难度
    if package.loaded["player"] then
        local Player = require("player")
        local deathCount = Player.data.deathCount or 0
        local scale = 1 + (deathCount * 0.1)
        monster.hp = math.floor(monster.hp * scale)
        monster.maxHp = math.floor(monster.maxHp * scale)
    end
    
    return monster
end

local function spawnMonster(tx, ty, tileSize)
    local mType = monsterTypes[love.math.random(#monsterTypes)]
    return makeMonster(mType, tx, ty, tileSize)
end

-- === 3. 配置生成器（生成密度来自数据文件） ===
local spawnCfg = MONSTER_DATA.spawn or {}
local Monster = EntitySpawner.new({
    radius = spawnCfg.radius or 30,
    noSpawnRange = spawnCfg.noSpawnRange or 450,
    density = spawnCfg.density or 0.12,
    spawnInterval = spawnCfg.spawnInterval or 0.1,
    maxNearby = spawnCfg.maxNearby or 10,
    maxDistance = spawnCfg.maxDistance or 45,
    isSolid = function(tx, ty) return Core.isSolidTile(tx, ty) end,
    spawnFunc = spawnMonster,

    updateFunc = function(monster, dt, player, tileSize, Core)
        local target = player.data or player
        local distSq = (monster.x - target.x)^2 + (monster.y - target.y)^2
        local dist = math.sqrt(distSq)
        local isMoving = false -- 以前这里是全局，会漏到别的模块

        -- [修改] 隐身逻辑 (包含 Debug 模式)
        local effectiveRange = monster.detectionRange
        if Player.hasBuff("invisible") or App.flags.debug then
            effectiveRange = 0 -- 彻底无视
        end

        if monster.state == "cooldown" then
            monster.cooldown = monster.cooldown - dt
            if monster.cooldown <= 0 then monster.state = "idle" end
        elseif monster.state == "chase" then
            if dist > effectiveRange * 1.5 then
                monster.state = "idle"
            else
                Core.updateMonsterMovement(monster, dt, tileSize, player)
                isMoving = true
            end
        elseif monster.state == "idle" then
            if dist < effectiveRange then
                monster.state = "chase"
            else
                updateIdleMovement(monster, dt, Core)
                if monster.wanderDir then isMoving = true end
            end
        end
        
        -- 更新动画帧
        if monster.texture then
            local animKey = isMoving and "walk" or "idle"
            
            if monster.visualState ~= animKey then
                monster.visualState = animKey
                monster.animFrame = 1
                monster.animTimer = 0
            end
            
            local frames = monster.animConfig[animKey]
            monster.animTimer = monster.animTimer + dt
            if monster.animTimer > 0.2 then 
                monster.animTimer = 0
                monster.animFrame = monster.animFrame + 1
                if monster.animFrame > #frames then monster.animFrame = 1 end
            end
        end
    end,

    drawFunc = function(monster, camX, camY)
        local x = monster.x - camX
        local y = monster.y - camY
        
        if monster.texture and monster.quads then
            love.graphics.setColor(1, 1, 1)
            if monster.state == "cooldown" then love.graphics.setColor(1, 1, 1, 0.5) end
            
            local frames = monster.animConfig[monster.visualState]
            local frameIdx = frames[monster.animFrame] or 1
            local quad = monster.quads[frameIdx]
            
            love.graphics.draw(monster.texture, quad, x, y + monster.offsetY)
        else
            if monster.state == "chase" then love.graphics.setColor(1, 0, 0)
            elseif monster.state == "cooldown" then love.graphics.setColor(monster.color[1], monster.color[2], monster.color[3], 0.3)
            else love.graphics.setColor(monster.color) end
            love.graphics.rectangle("fill", x, y, monster.w, monster.h)
        end
        
        love.graphics.setColor(1,1,1)
        love.graphics.print(monster.name, x, y - 20)
        if monster.state == "chase" then love.graphics.print("!", x + 10, y - 35) end
    end
})

-- 按类型在指定格生成一只（测试 / 编辑器 / 剧情脚本用）
function Monster.spawnAt(typeKey, gx, gy, tileSize)
    for _, t in ipairs(monsterTypes) do
        if t.key == typeKey then
            local m = makeMonster(t, gx, gy, tileSize or 32)
            table.insert(Monster.list, m)
            return m
        end
    end
    print("[Monster] 未知类型: " .. tostring(typeKey))
    return nil
end

-- 暴露给外部手动生成 BOSS 的接口
function Monster.spawnBoss(targetX, targetY)
    -- 使用 Core 寻找最近的合法落脚点
    -- 搜索半径设为 100 格 (3200像素)，确保能找到陆地
    local safeX, safeY = Core.findSpawnPoint(targetX, targetY, 100)
    
    local boss = {
        x = safeX,
        y = safeY,
        w = bossTemplate.width or 64, h = bossTemplate.height or 64,
        color = bossTemplate.color or { 0.8, 0, 0 },
        name = bossTemplate.name or "魔王",
        level = bossTemplate.level or 10,
        hp = bossTemplate.hp or 500,
        maxHp = bossTemplate.hp or 500,
        speed = bossTemplate.speed or 40,
        state = "idle",
        detectionRange = bossTemplate.range or 300,
        attack = bossTemplate.attack,
        isBoss = true,
        escapeChance = bossTemplate.escapeChance or 0,
        aiType = bossTemplate.aiType,
        reward = bossTemplate.reward,

        stateTimer = 0,
        wanderDir = nil,
    }
    
    -- 难度动态调整
    if package.loaded["player"] then
        local Player = require("player")
        local deathCount = Player.data.deathCount or 0
        local scale = 1 + (deathCount * 0.1)
        boss.hp = math.floor(boss.hp * scale)
        boss.maxHp = math.floor(boss.maxHp * scale)
    end
    
    table.insert(Monster.list, boss)
    print("BOSS 生成于: " .. safeX .. ", " .. safeY .. " (目标: " .. targetX .. "," .. targetY .. ")")
    return boss
end

-- 只读视图：给测试/编辑器确认数据确实生效
Monster.types = monsterTypes
Monster.boss = bossTemplate
Monster.data = MONSTER_DATA

return Monster