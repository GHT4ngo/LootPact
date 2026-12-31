-- What people do to be ready: flasks, elixirs, other boosts, and the healing and
-- mana potions they drink. Buffs can be read on everyone between fights. Potions
-- can't be seen in a fight, so everyone's own addon counts what left their bags.

local _, ns = ...

-- Buffs from the original game, by spell number.
local KNOWN = {}
for kind, list in pairs({
    flask = { 17626, 17627, 17628, 17629 },
    elixir = { 17538, 11334, 11328, 11405, 11348, 11349, 3593, 11396, 17535, 17537, 11390, 17539, 11474, 7844, 26276, 21920,
        11406, 24363, 24361, 11371, 3164 },
    boost = {
        8115, 8116, 8117, 12174, 8118, 8119, 8120, 12179, 8096, 8097, 8098, 12176, 8112, 8113, 8114, 12177,     -- scrolls
        8099, 8100, 8101, 12178, 8091, 8094, 8095, 12175,
        16323, 16329, 16325, 16326, 16322, 16327, 24382, 24383, 24417,                                          -- juju, Zanza
        10667, 10669, 10668, 10692, 10693, 17038,                                                               -- Blasted Lands, firewater
        22888, 16609, 15366, 22817, 22818, 22820, 24425, 23735, 23736, 23737, 23738, 23766, 23767, 23768, 23769, -- world buffs
    },
}) do
    for _, id in ipairs(list) do KNOWN[id] = kind end
end

--- What a buff counts as: "flask", "elixir", "boost", or nil. Food isn't counted.
function ns.BuffKind(id, name)
    local learned = ns.db.consumables
    local kind = KNOWN[id] or learned and learned.spells and learned.spells[id]
    if kind then return kind end
    if name:find("Flask", 1, true) then return "flask" end
    if name:find("Elixir", 1, true) then return "elixir" end
end

--- Learning Forever's new ones ------------------------------------------------------
-- Forever has elixirs the original game didn't. The game knows which items are
-- elixirs, flasks and scrolls, so we ask it once and remember the answer.

local KIND = { [2] = "elixir", [3] = "flask", [4] = "boost" }   -- the game's own item types
local LAST_ITEM, STEP = 300000, 3000
local learning = false

function ns.LearnConsumables()
    local _, build = GetBuildInfo()
    if learning or (ns.db.consumables and ns.db.consumables.build == build) then return end
    learning = true
    local spells, items, from = {}, {}, 1
    local function Resolve()
        for id, kind in pairs(items) do
            local item = Item:CreateFromItemID(id)
            item:ContinueOnItemLoad(function()
                local _, spell = C_Item.GetItemSpell(id)
                if spell then spells[spell] = kind end
            end)
        end
        ns.db.consumables = { build = build, spells = spells }
        learning = false
    end
    -- OneForAll knows the recipes, if it's installed.
    if type(OneForAll_API) == "table" and type(OneForAll_API.GetRecipes) == "function" then
        local ok, recipes = pcall(OneForAll_API.GetRecipes, "Alchemy")
        for _, recipe in ipairs(ok and type(recipes) == "table" and recipes or {}) do
            local kind = recipe.category == "Elixirs" and "elixir" or recipe.category == "Flasks" and "flask"
            if kind and recipe.itemID then items[recipe.itemID] = kind end
        end
    end
    local function Look()
        for id = from, from + STEP - 1 do
            local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(id)
            if class == 0 and KIND[subclass] then items[id] = KIND[subclass] end
        end
        from = from + STEP
        if from <= LAST_ITEM then C_Timer.After(0.05, Look) else Resolve() end
    end
    Look()
end

--- Potions ----------------------------------------------------------------------------

local POTION = {}
for _, id in ipairs({ 118, 858, 929, 1710, 3928, 13446, 4596, 18839, 2455, 3385, 3827, 6149, 13443, 13444, 18841, 2456, 18253 }) do POTION[id] = true end
local DRINKS = { [439] = true, [440] = true, [441] = true, [2024] = true, [4042] = true, [17534] = true }
local WORDS = { "Healing Potion", "Mana Potion", "Rejuvenation Potion", "Mender's Potion" }

local function IsPotion(id)
    if POTION[id] == nil then
        local name = C_Item.GetItemInfo(id)
        if not name then return false end
        POTION[id] = false
        for _, words in ipairs(WORDS) do if name:find(words, 1, true) then POTION[id] = true end end
    end
    return POTION[id]
end

--- Is this spell a healing potion? For the meter, on people without the addon.
function ns.IsPotionSpell(id)
    if DRINKS[id] then return true end
    local name = C_Spell.GetSpellName(id)
    if not name then return false end
    for _, words in ipairs(WORDS) do if name:find(words, 1, true) then return true end end
    return name == C_Spell.GetSpellName(17534)
end

local carried = nil
local function CountBags()
    local list = {}
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local id = C_Container.GetContainerItemID(bag, slot)
            if ns.Known(id) and IsPotion(id) then list[id] = ns.Plain(C_Item.GetItemCount(id), 0) end
        end
    end
    return list
end

--- Potions someone drank in the latest boss fight. `exact` when their own addon
--- says so; otherwise the meter saw at least that many.
function ns.TakePotions(name, count, exact)
    local raid = ns.Store().raid
    local fight, member = raid and raid.fights and raid.fights[#raid.fights], raid and raid.members[name]
    if not fight or not member then return end
    count = math.max(0, math.min(10, count))
    fight.potions = fight.potions or {}
    local before = fight.potions[name]
    if before and (before.exact or not exact) then return end
    member.potions = (member.potions or 0) + count - (before and before.count or 0)
    fight.potions[name] = { count = count, exact = exact }
    if not exact and count > 0 then member.guessed = true elseif exact then member.guessed = nil end
    ns.Changed()
end

function ns.StartPrep()
    ns.On("ENCOUNTER_START", function() carried = CountBags() end)
    ns.On("ENCOUNTER_END", function()
        local before = carried
        carried = nil
        if not before then return end
        -- Give the bags a moment, and the raid leader's addon time to count the fight.
        C_Timer.After(1, function()
            local used = 0
            for id, count in pairs(before) do used = used + math.max(0, count - ns.Plain(C_Item.GetItemCount(id), count)) end
            if ns.testing then return end
            ns.TakePotions(ns.Me(), used, true)
            ns.Send("POTIONS", used)
        end)
    end)
    ns.Receive("POTIONS", function(sender, count) ns.TakePotions(sender, tonumber(count) or 0, true) end)
end
