-- Is this item better than what you wear, and by how much? Every stat is worth
-- something to a spec; the item's worth is the sum. The numbers are our own round
-- ones, measured against one attack power or one spell power. They can't see
-- special effects like "chance on hit", and say so.

local _, ns = ...

-- Worth of one point, or of one percent for crit, hit and the like. dps is the
-- weapon's own damage per second.
local MELEE = { str = 2, agi = 1.5, ap = 1, crit = 28, hit = 28, haste = 18, exp = 20, sta = 0.2, armor = 0.01, dps = 14 }
local TANK = { sta = 1.5, str = 0.7, agi = 1, ap = 0.3, armor = 0.08, def = 1.2, dodge = 12, parry = 12, block = 4, blockvalue = 0.5, hit = 12, crit = 6, exp = 12, dps = 4 }
local CASTER = { sp = 1, crit = 8, hit = 11, haste = 8, int = 0.35, spi = 0.1, mp5 = 0.8, sta = 0.1 }
local HEALER = { heal = 1, sp = 1, int = 0.7, spi = 0.5, mp5 = 2.5, crit = 7, haste = 6, sta = 0.1 }
local HUNTER = { agi = 2.2, ap = 1, rap = 1, crit = 28, hit = 28, haste = 12, int = 0.3, sta = 0.2, rangeddps = 10 }

local function With(base, extra)
    local copy = {}
    for key, value in pairs(base) do copy[key] = value end
    for key, value in pairs(extra) do copy[key] = value end
    return copy
end

local ROGUE = With(MELEE, { str = 1, agi = 2, haste = 20 })
local WORTH = {
    WARRIOR = { MELEE, MELEE, TANK },
    PALADIN = { HEALER, With(TANK, { sp = 0.5, int = 0.3 }), With(MELEE, { sp = 0.3, int = 0.3 }), With(CASTER, { holy = 1, str = 0.3 }) },
    HUNTER = { HUNTER, HUNTER, HUNTER, With(MELEE, { str = 1, agi = 2, int = 0.3 }) },
    ROGUE = { ROGUE, ROGUE, ROGUE },
    PRIEST = { HEALER, HEALER, With(CASTER, { shadow = 1 }) },
    SHAMAN = { With(CASTER, { nature = 1, fire = 0.3 }), With(MELEE, { agi = 1.6, hit = 24, int = 0.3, sp = 0.3 }), HEALER },
    MAGE = { With(CASTER, { arcane = 1, int = 0.5 }), With(CASTER, { fire = 1 }), With(CASTER, { frost = 1 }) },
    WARLOCK = { With(CASTER, { shadow = 1 }), With(CASTER, { shadow = 1 }), With(CASTER, { shadow = 0.8, fire = 0.8 }) },
    DRUID = {
        With(CASTER, { nature = 0.6, arcane = 0.6 }), With(MELEE, { agi = 1.9, fap = 1, dps = 0 }),
        With(TANK, { sta = 1.6, agi = 1.5, str = 0.8, ap = 0.4, fap = 0.4, armor = 0.12, dodge = 14, parry = 0, block = 0, blockvalue = 0, dps = 0 }), HEALER,
    },
}

-- The game's stat names, and for ratings how many make one percent at level 60.
local STATS = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_ATTACK_POWER_SHORT = "ap",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "fap", ITEM_MOD_ATTACK_POWER_FERAL_SHORT = "fap",
    ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
    ITEM_MOD_SPELL_HEALING_DONE = "heal", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
    ITEM_MOD_ARMOR_SHORT = "armor", RESISTANCE0_NAME = "armor", ITEM_MOD_BLOCK_VALUE_SHORT = "blockvalue",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def",
    ITEM_MOD_CRIT_RATING_SHORT = { "crit", 14, "CR_CRIT_MELEE" }, ITEM_MOD_SPELL_CRIT_RATING_SHORT = { "crit", 14, "CR_CRIT_SPELL" },
    ITEM_MOD_HIT_RATING_SHORT = { "hit", 10, "CR_HIT_MELEE" }, ITEM_MOD_HIT_SPELL_RATING_SHORT = { "hit", 10, "CR_HIT_SPELL" },
    ITEM_MOD_HASTE_RATING_SHORT = { "haste", 10, "CR_HASTE_MELEE" }, ITEM_MOD_SPELL_HASTE_RATING_SHORT = { "haste", 10, "CR_HASTE_SPELL" },
    ITEM_MOD_EXPERTISE_RATING_SHORT = { "exp", 10, "CR_EXPERTISE" }, ITEM_MOD_DODGE_RATING_SHORT = { "dodge", 12, "CR_DODGE" },
    ITEM_MOD_PARRY_RATING_SHORT = { "parry", 15, "CR_PARRY" }, ITEM_MOD_BLOCK_RATING_SHORT = { "block", 5, "CR_BLOCK" },
}
for _, school in ipairs({ "Arcane", "Fire", "Frost", "Holy", "Nature", "Shadow" }) do
    STATS["ITEM_MOD_" .. school:upper() .. "_DAMAGE_DONE_SHORT"] = school:lower()
    STATS["ITEM_MOD_" .. school:upper() .. "_DAMAGE_SHORT"] = school:lower()
end

--- How many percent one point of a rating gives you, asked from the game.
local function Percent(info)
    local rating = _G[info[3]]
    if rating and GetCombatRatingBonusForCombatRatingValue then
        local ok, percent = pcall(GetCombatRatingBonusForCombatRatingValue, rating, 100)
        if ok and ns.Known(percent) and type(percent) == "number" and percent > 0 then return percent / 100 end
    end
    return 1 / info[2]
end

local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }

--- What an item is worth to a spec.
function ns.Worth(link, class, spec)
    local worth, total = WORTH[class] and WORTH[class][spec], 0
    if not worth then return 0 end
    local where = select(4, C_Item.GetItemInfoInstant(link)) or ""
    for stat, amount in pairs(C_Item.GetItemStats(link) or {}) do
        local info = STATS[stat]
        if stat == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then
            total = total + amount * (RANGED[where] and (worth.rangeddps or 0.4) or worth.dps or 0)
        elseif type(info) == "table" then
            total = total + amount * Percent(info) * (worth[info[1]] or 0)
        elseif info then
            total = total + amount * (worth[info] or 0)
        end
    end
    return total
end

--- Your spec -------------------------------------------------------------------------

--- Which talent tree has the most points: 1, 2 or 3. Nil if we can't tell.
local function Tree()
    local ok, tree = pcall(function()
        local config = C_ClassTalents.GetActiveConfigID()
        local trees = C_Traits.GetConfigInfo(config).treeIDs
        local spots, low, high = {}, nil, nil
        for index, id in ipairs(trees) do
            for _, node in ipairs(C_Traits.GetTreeNodes(id)) do
                local info = C_Traits.GetNodeInfo(config, node)
                if info and info.posX then
                    low, high = math.min(low or info.posX, info.posX), math.max(high or info.posX, info.posX)
                    if (info.ranksPurchased or 0) > 0 then table.insert(spots, { tree = index, x = info.posX, points = info.ranksPurchased }) end
                end
            end
        end
        local points = { 0, 0, 0 }
        for _, spot in ipairs(spots) do
            -- Either every tree is its own, or they stand side by side in one.
            local index = #trees >= 3 and spot.tree or math.min(3, math.floor((spot.x - low) / (high - low + 1) * 3) + 1)
            if points[index] then points[index] = points[index] + spot.points end
        end
        local best = points[1] >= points[2] and points[1] >= points[3] and 1 or points[2] >= points[3] and 2 or 3
        return points[best] > 0 and best or nil
    end)
    return ok and tree or nil
end

local detected
--- The spec the loot page compares for: the one you chose, else your talents.
function ns.MySpec()
    local class = select(2, UnitClass("player"))
    local specs = ns.SPECS[class]
    if not specs then return class, nil end
    local chosen = ns.db.mySpec[ns.Me()]
    if chosen and specs[chosen] then return class, chosen end
    detected = detected or Tree()
    local spec = detected
    if class == "DRUID" and spec == 3 then spec = 4 end
    return class, spec or specs[ns.db.spec[ns.Me()] or 0] and ns.db.spec[ns.Me()] or 1
end

function ns.NextSpec()
    local class, spec = ns.MySpec()
    if not spec then return end
    ns.db.mySpec[ns.Me()] = spec % #ns.SPECS[class] + 1
    ns.Changed()
end

--- Comparing -------------------------------------------------------------------------

local WEARS = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local TWO_WEAPONS = { WARRIOR = true, ROGUE = true, HUNTER = true, SHAMAN = true }

local function Special(link) return C_Item.GetItemSpell(link) ~= nil end

--- How an item compares with what you wear. Returns a table:
--- cant: why you can't wear it. gain: percent better or worse. empty: nothing
--- worn there. special: there are effects this doesn't count.
function ns.CompareWithMine(link)
    local class, spec = ns.MySpec()
    local _, _, kind, where, _, itemClass, subclass = C_Item.GetItemInfoInstant(link)
    local result = { class = class, spec = spec }
    if not spec or not ns.EQUIP_SLOTS[where or ""] then return nil end
    if itemClass == 4 and subclass and subclass >= 1 and subclass <= 4 and where ~= "INVTYPE_CLOAK" and subclass > (WEARS[class] or 4) then
        result.cant = kind
        return result
    end
    local function Wear(slot)
        local worn = GetInventoryItemLink("player", slot)
        return ns.Known(worn) and worn or nil
    end
    local new, old, any = ns.Worth(link, class, spec), 0, false
    result.special = Special(link)
    local function Count(worn)
        if not worn then return 0 end
        any = true
        result.special = result.special or Special(worn)
        return ns.Worth(worn, class, spec)
    end
    local main = Wear(16)
    local twoHanded = main and select(4, C_Item.GetItemInfoInstant(main)) == "INVTYPE_2HWEAPON"
    if where == "INVTYPE_2HWEAPON" then
        old = Count(main) + Count(Wear(17))           -- it replaces both hands
    elseif where == "INVTYPE_WEAPON" and Wear(17) and TWO_WEAPONS[class] then
        old = math.min(Count(main), Count(Wear(17)))
    elseif (where == "INVTYPE_WEAPON" or where == "INVTYPE_WEAPONMAINHAND" or ns.PlaceOf(link) == 17) and twoHanded then
        result.twoHanded = true                       -- half a set against a two-hander says nothing
        return result
    elseif where == "INVTYPE_WEAPON" then
        old = Count(main)
    else
        local lowest
        for _, slot in ipairs(ns.EQUIP_SLOTS[where]) do
            local worn = Count(Wear(slot))
            lowest = lowest and math.min(lowest, worn) or worn
        end
        old = lowest or 0
    end
    if new <= 0 and old <= 0 then return result end
    result.empty = not any
    if old > 0 then result.gain = math.floor((new - old) / old * 100 + 0.5) elseif new > 0 then result.gain, result.empty = nil, true end
    return result
end

--- For the loot page: a headline, a smaller line, and a tone: good, plain or bad.
function ns.Verdict(link)
    local result = ns.CompareWithMine(link)
    if not result then return nil end
    local class, spec = result.class, result.spec
    if result.cant then return "Not for you", ns.ClassName(class) .. "s don't wear " .. result.cant:lower(), "bad" end
    local gain = result.gain and (result.gain > 0 and "+" or "") .. result.gain .. "%"
    local than = result.gain and (result.gain > 0 and (gain .. " better than yours") or result.gain < 0 and -result.gain .. "% worse than yours" or "As good as yours")
        or result.empty and "You wear nothing there" or result.twoHanded and "You wear a two-hander now" or "Can't be measured in stats"
    if result.special and result.gain then than = than .. ", effects not counted" end
    local position, _, isBest = ns.FindOnLists(class, link, spec)
    if not isBest then
        local rank, name, source = ns.FindOutside(class, tonumber(link:match("item:(%d+)")), spec)
        if rank == 1 and source.key == "t1" then isBest = true end
    end
    if isBest then return "Best in slot", than, "good" end
    if result.gain and result.gain > 0 then return "Upgrade " .. gain, "Compared to what you wear" .. (result.special and ", effects not counted" or ""), "good" end
    if result.empty then return "Upgrade", than, "good" end
    if result.gain and result.gain < 0 then return "Not an upgrade", than, "bad" end
    return position and "On your list" or "Hard to say", than, "plain"
end

function ns.StartUpgrade()
    local function Forget() detected = nil end
    for _, event in ipairs({ "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED" }) do ns.On(event, Forget) end
    -- What someone's own addon says about the item they rolled for.
    ns.Receive("GAIN", function(sender, id, gain)
        if ns.round and ns.round.id == tonumber(id) then
            ns.round.gain[sender] = tonumber(gain)
            ns.Changed()
        end
    end)
end
