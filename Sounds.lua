-- Small sounds for what happens. The game can't turn one addon's sounds up or
-- down, so every sound is there in three strengths, and 0 is silent.

local _, ns = ...

local LEVELS = { [0] = "Off", "Quiet", "Medium", "Loud" }
-- These only fill silence: they stay quiet right after something important.
local SMALL = { paper = true, keys = true, latch = true, shop = true }
local last = -10

function ns.SoundLevel() return LEVELS[ns.db.sound] and ns.db.sound or 1 end
function ns.SoundName() return LEVELS[ns.SoundLevel()] end

function ns.Sound(name)
    local level = ns.SoundLevel()
    if level == 0 or SMALL[name] and GetTime() - last < 0.7 then return end
    if not SMALL[name] then last = GetTime() end
    PlaySoundFile("Interface\\AddOns\\LootPact\\Sounds\\" .. name .. level .. ".ogg", "Master")
end

function ns.SetSound(level)
    ns.db.sound = level % 4
    last = -10
    ns.Sound("stamp")
    ns.Changed()
end
