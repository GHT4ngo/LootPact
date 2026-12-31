-- What people wear now, next to what they are rolling for. Addon users send it
-- themselves; the leader's addon inspects everyone else.

local _, ns = ...

ns.EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_2HWEAPON = { 16, 17 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local inspecting, waiting = nil, {}

function ns.SlotsFor(link)
    return ns.EQUIP_SLOTS[select(4, C_Item.GetItemInfoInstant(link)) or ""]
end

--- What someone wears where this item would go: up to two links.
local function Worn(unit, link)
    local list = {}
    for _, slot in ipairs(ns.SlotsFor(link) or {}) do
        local worn = GetInventoryItemLink(unit, slot)
        if ns.Known(worn) then table.insert(list, worn) end
    end
    return list
end

function ns.MyGear(link) return Worn("player", link) end

--- Differences in stats between two items: { { name, amount }, ... }, biggest first.
function ns.CompareStats(new, old)
    local change = {}
    for stat, amount in pairs(C_Item.GetItemStats(new) or {}) do change[stat] = amount end
    for stat, amount in pairs(old and C_Item.GetItemStats(old) or {}) do change[stat] = (change[stat] or 0) - amount end
    local list = {}
    for stat, amount in pairs(change) do
        if math.abs(amount) >= 0.05 and _G[stat] then table.insert(list, { name = _G[stat], amount = amount }) end
    end
    table.sort(list, function(a, b)
        if math.abs(a.amount) ~= math.abs(b.amount) then return math.abs(a.amount) > math.abs(b.amount) end
        return a.name < b.name
    end)
    return list
end

local function InspectNext()
    if inspecting or InCombatLockdown() then return end
    local name = table.remove(waiting, 1)
    local member = name and ns.Member(name)
    if member and CanInspect(member.unit) then
        inspecting = { name = name, unit = member.unit, guid = UnitGUID(member.unit), time = GetTime() }
        NotifyInspect(member.unit)
    end
end

--- Somebody rolled. Find out what they wear, one way or the other.
function ns.WantGear(name)
    local round = ns.round
    if ns.testing then return end
    if name == ns.Me() then
        local worn = Worn("player", round.link)
        round.gear[name] = worn
        local items = {}
        for index, link in ipairs(worn) do items[index] = link:match("item[%-?%d:]+") end
        ns.Send("GEAR", round.id, unpack(items))
        local mine = ns.CompareWithMine(round.link)
        if mine and mine.gain then
            round.gain[name] = mine.gain
            ns.Send("GAIN", round.id, mine.gain)
        end
    elseif round.leader == ns.Me() and not ns.users[name] then
        table.insert(waiting, name)
    end
end

function ns.StartGear()
    ns.Receive("GEAR", function(sender, id, ...)
        if ns.round and ns.round.id == tonumber(id) then
            ns.round.gear[sender] = { ... }
            ns.Changed()
        end
    end)
    ns.On("INSPECT_READY", function(guid)
        if not inspecting or not ns.Known(guid) or guid ~= inspecting.guid then return end
        if ns.round then
            local worn = Worn(inspecting.unit, ns.round.link)
            ns.round.gear[inspecting.name] = worn
            ns.Changed()
        end
        inspecting = nil
    end)
    C_Timer.NewTicker(1.5, function()
        if inspecting and GetTime() - inspecting.time > 4 then inspecting = nil end
        InspectNext()
    end)
end
