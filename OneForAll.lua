-- The pre-raid and raid lists from wowtbc.gg, for those who have the addon
-- OneForAll installed. They are asked for through its official API while the
-- game runs. Nothing of it is stored, sent or shipped with LootPact.

local _, ns = ...

ns.OUTSIDE = { { key = "t1", name = "Raid" }, { key = "preraid", name = "Pre-raid" } }

-- What OneForAll calls our specs and slots, where the names differ.
local SPEC = { DRUID = { Cat = "Feral DPS", Bear = "Feral Tank" } }
local SLOT = {
    [1] = { "head" }, [2] = { "neck" }, [3] = { "shoulder" }, [15] = { "back" }, [5] = { "chest" }, [9] = { "wrist" },
    [10] = { "hands" }, [6] = { "waist" }, [7] = { "legs" }, [8] = { "feet" }, [11] = { "finger1", "finger2" },
    [13] = { "trinket1", "trinket2" }, [16] = { "weapon" }, [17] = { "offhand" }, [18] = { "ranged" },
}
local lists, ranks = {}, {}     -- answers we already have; they don't change while you play

local function Ask(name, ...)
    local api = OneForAll_API
    if type(api) ~= "table" or type(api[name]) ~= "function" then return nil end
    local ok, answer = pcall(api[name], ...)
    return ok and type(answer) == "table" and answer or nil
end

function ns.HasOneForAll()
    return type(OneForAll_API) == "table" and type(OneForAll_API.GetBisList) == "function"
end

--- One slot of a list, in the same form as the guild's own lists.
function ns.OutsideList(source, class, spec, place)
    local key = source .. class .. spec
    if lists[key] == nil then
        local name = ns.SPECS[class][spec]
        lists[key] = Ask("GetBisList", class, SPEC[class] and SPEC[class][name] or name, source) or false
    end
    local result, seen = { best = 0 }, {}
    if not lists[key] then return result end
    local function Add(id)
        if id and not seen[id] and #result < ns.LIST_LENGTH then
            seen[id] = true
            table.insert(result, id)
            return true
        end
    end
    -- The first one in each of its slots is the pick: two rings, two trinkets.
    for _, slot in ipairs(SLOT[place]) do
        if Add((lists[key][slot] or {})[1]) then result.best = result.best + 1 end
    end
    for index = 2, 10 do
        for _, slot in ipairs(SLOT[place]) do Add((lists[key][slot] or {})[index]) end
    end
    return result
end

--- The best place an item has for a class: rank, spec, which list.
--- Also returns whether there was a list to look in at all.
function ns.FindOutside(class, id, only)
    if not ns.HasOneForAll() or type(OneForAll_API.GetBisRank) ~= "function" then return nil end
    local wanted = only and ((SPEC[class] or {})[ns.SPECS[class][only]] or ns.SPECS[class][only])
    for _, source in ipairs(ns.OUTSIDE) do
        local key, best = source.key .. id, nil
        ranks[key] = ranks[key] or Ask("GetBisRank", id, source.key) or {}
        for _, entry in ipairs(ranks[key]) do
            if entry.class == class and (not only or entry.spec == wanted) and (not best or entry.rank < best.rank) then best = entry end
        end
        if best then
            local name = best.spec
            for ours, theirs in pairs(SPEC[class] or {}) do if theirs == name then name = ours end end
            return best.rank, name, source, true
        end
    end
    return nil, nil, nil, true
end
