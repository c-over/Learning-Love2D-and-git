-- core/assets.lua
-- 资源装载的唯一入口：字体、音效、音乐。
-- 之前散在 main.lua 与 game.lua / pickup.lua 里的 newSource 调用统一收到这里。

local Assets = {
    fonts = {},
    audio = {},
}

function Assets.loadFonts()
    local fontPath = "assets/simhei.ttf"
    local f = Assets.fonts
    f.small  = love.graphics.newFont(fontPath, 14)
    f.normal = love.graphics.newFont(fontPath, 18)
    f.medium = love.graphics.newFont(fontPath, 20)
    f.large  = love.graphics.newFont(fontPath, 24)
    f.title  = love.graphics.newFont(fontPath, 32)
    love.graphics.setFont(f.large)
    return f
end

function Assets.loadAudio()
    local a = Assets.audio

    a.button = love.audio.newSource("assets/sounds/button.wav", "static")
    a.coin   = love.audio.newSource("assets/sounds/coin.wav", "static")

    a.music = love.audio.newSource("assets/sounds/title.mp3", "stream")
    a.music:setLooping(true)
    a.music:play()

    a.boss = love.audio.newSource("assets/sounds/FinalBattle.mp3", "stream")
    a.boss:setLooping(true)
    a.boss:setVolume(1.0)

    -- 按钮音效允许并发播放
    function a.playButton()
        if a.button then a.button:clone():play() end
    end

    return a
end

function Assets.load()
    Assets.loadFonts()
    Assets.loadAudio()
    return Assets
end

return Assets
