local App = require("core.app")
local EntitySpawner = require("EntitySpawner")
local Player = require("player")
local Core = require("core")
local Anim = require("world.anim")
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

-- 贴图定义 -> Anim 需要的 def（每个怪物一份，运行时各自 new 一份动画状态，
-- 否则同类型的怪会共用一个帧计数器，看起来像同步踏步）
local function animDef(def)
    local v = def.visual
    if type(v) ~= "table" or not v.texture then return nil end
    local dirAxis = v.dirAxis or "col"
    -- dirAxis = "row" 表示整张图只有一种朝向（帧排在列上），此时所有方向都取第 0 行
    local dirIndex = v.dirIndex
        or (dirAxis == "row" and { down = 0, up = 0, left = 0, right = 0 } or nil)
    return {
        path = v.texture,
        fw = v.fw or 16,
        fh = v.fh or 16,
        scale = v.scale or 2,
        ax = v.ax,
        ay = v.ay,
        dirAxis = dirAxis,
        dirIndex = dirIndex,
        mirror = v.mirror,
        clips = v.clips or { idle = { 1 }, walk = { 1, 2, 3, 4 } },
        fps = v.fps or 8,
    }
end

-- === 2. 怪物模板（从数据文件构造） ===
local monsterTypes = {}
for _, def in ipairs(MONSTER_DATA.types or {}) do
    local v = def.visual or {}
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
        fly = def.fly,
        offsetY = def.offsetY or 0,
        animDef = animDef(def),
        w = v.boxW or 26,
        h = v.boxH or 20,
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
        
        -- 贴图动画（每个怪一份状态）
        anim = mType.animDef and Anim.new(mType.animDef) or nil,
        fly = mType.fly,
        bob = love.math.random() * math.pi * 2,
        visualState = "idle",
        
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
        
        -- 更新动画：朝向跟着速度走，追人时走循环、发呆时待机帧
        if monster.anim then
            monster.bob = (monster.bob or 0) + dt * 4
            local dir = Anim.dirFromVelocity(monster.vx, monster.vy, monster.anim.dir)
            local animKey = isMoving and "walk" or "idle"
            monster.visualState = animKey
            Anim.tick(monster.anim, dt, dir, animKey)
        end
    end,

    drawFunc = function(monster, camX, camY)
        -- 以「脚下中心」为锚点画：碰撞盒(monster.w/h)在脚下，贴图往上长
        local cx = monster.x + (monster.w or 26) / 2 - camX
        local feet = monster.y + (monster.h or 20) - camY
        local flyOffset = 0
        if monster.fly then flyOffset = math.sin(monster.bob or 0) * 4 - 6 end

        Anim.shadow(cx, feet, (monster.w or 26) * 0.42, 4, monster.fly and 0.12 or 0.18)

        if monster.anim then
            local alpha = (monster.state == "cooldown") and 0.55 or 1
            Anim.draw(monster.anim, cx, feet + flyOffset, { alpha = alpha })
        else
            if monster.state == "chase" then love.graphics.setColor(1, 0, 0)
            elseif monster.state == "cooldown" then love.graphics.setColor(monster.color[1], monster.color[2], monster.color[3], 0.3)
            else love.graphics.setColor(monster.color or { 1, 0, 1 }) end
            love.graphics.rectangle("fill", monster.x - camX, monster.y - camY, monster.w, monster.h)
            love.graphics.setColor(1, 1, 1)
        end

        -- 名字挂在头顶：用贴图帧高算，换素材也不会压到脸上
        local headY = feet - 48 + flyOffset
        if monster.anim then
            headY = feet - monster.anim.fh * (monster.anim.scale or 2) + flyOffset - 4
        end
        love.graphics.setColor(1, 1, 1, 0.85)
        love.graphics.print(monster.name, cx - 16, headY)
        if monster.state == "chase" then
            love.graphics.setColor(1, 0.85, 0.2)
            love.graphics.print("!", cx + 8, headY - 14)
        end
        love.graphics.setColor(1, 1, 1)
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
    
    local bv = bossTemplate.visual or {}
    local boss = {
        x = safeX,
        y = safeY,
        w = bv.boxW or bossTemplate.width or 56,
        h = bv.boxH or bossTemplate.height or 34,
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

        anim = animDef(bossTemplate) and Anim.new(animDef(bossTemplate)) or nil,
        bob = 0,
        visualState = "idle",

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