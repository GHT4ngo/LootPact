-- Everyone's record: how often they raid, what they have won, and what that is
-- worth on a roll. All of it is worked out from the guild book.

local _, ns = ...

ns.RECORD_DAYS = 28         -- how far back attendance and loot count
local ENOUGH = 3            -- raids before your history counts on rolls
local PER_ITEM = 5          -- what one item weighs against ten for full attendance

--- { [name] = record } for everyone who has been in a raid or won something.
--- A record has: held (raids since their first), been, bench, noShows, share
--- (0 to 1), items, score, mod (what it does to a roll) and new.
--- Also returns the guild's average number of items.
function ns.Records()
    local state, from, limit = ns.State(), ns.Now() - ns.RECORD_DAYS * 24 * 3600, ns.HistoryLimit()
    local recent, list = {}, {}
    for _, raid in pairs(state.raids) do
        if raid.at >= from then table.insert(recent, raid) end
    end
    local function Record(name)
        list[name] = list[name] or { held = 0, been = 0, bench = 0, noShows = 0, share = 0, items = 0, mod = 0, new = true }
        return list[name]
    end
    for name, wins in pairs(state.won) do
        for _, win in ipairs(wins) do
            if win.at >= from and win.tier < 3 then Record(name).items = Record(name).items + 1 end
        end
    end
    for name, since in pairs(state.since) do
        local record, sum = Record(name), 0
        for _, raid in ipairs(recent) do
            local here = raid.here[name]
            -- Raids before someone's first one aren't held against them.
            if raid.at >= since then
                record.held = record.held + 1
                if here == "n" then record.noShows = record.noShows + 1
                elseif here then
                    record.been = record.been + 1
                    if here == "b" then record.bench = record.bench + 1 end
                    sum = sum + (tonumber(here) or 100) / 100
                end
            end
        end
        record.share = record.held > 0 and sum / record.held or 0
        record.new = record.held < ENOUGH
        record.score = record.share * 10 - record.items * PER_ITEM
    end
    -- Compared with the guild's average, so a merc on 0 is right in the middle.
    local total, items, count = 0, 0, 0
    for name, record in pairs(list) do
        if not record.new and (ns.testing or ns.guild[name] or name == ns.Me()) then
            total, items, count = total + record.score, items + record.items, count + 1
        end
    end
    for _, record in pairs(list) do
        if not record.new then
            record.mod = math.max(-limit, math.min(limit, math.floor(record.score - total / count + 0.5)))
        end
    end
    return list, count > 0 and items / count or 0
end

local NOBODY = { held = 0, been = 0, bench = 0, noShows = 0, share = 0, items = 0, mod = 0, new = true }
function ns.RecordOf(records, name) return records[name] or NOBODY end

--- The most guild history can do to a roll. 0 turns it off.
function ns.HistoryLimit()
    if not ns.testing and not IsInGuild() then return 0 end
    return ns.Weights().history
end

--- Roll changes for the guild members in the group, leaving out zeroes.
function ns.HistoryForGroup()
    local list = {}
    if ns.HistoryLimit() == 0 then return list end
    local records = ns.Records()
    for _, person in ipairs(ns.Group()) do
        local mod = not person.merc and ns.RecordOf(records, person.name).mod or 0
        if mod ~= 0 then list[person.name] = mod end
    end
    return list
end

--- What someone has won, newest first: { item, price, tier, at }.
function ns.WonBy(name)
    local list = {}
    for _, win in ipairs(ns.State().won[name] or {}) do table.insert(list, 1, win) end
    return list
end

--- Everything that changed someone's DKP, newest first: { text, amount, at }.
function ns.PointsOf(name, most)
    local list, state = {}, ns.State()
    local function Add(entry, text, amount)
        if #list < most then table.insert(list, { text = text, amount = amount, at = entry.at }) end
    end
    for _, entry in ipairs(ns.Notes()) do
        local f = entry.fields
        if entry.kind == "E" then
            for index = 2, #f, 2 do
                if f[index] == name then Add(entry, "Raid points", tonumber(f[index + 1]) or 0) end
            end
        elseif entry.kind == "D" and f[1] == name then
            local id = tonumber((f[3] or ""):match("^Loot item:(%d+)"))
            local why = f[3] ~= "" and f[3] or nil
            Add(entry, id and ns.ItemName(id) or why or ("By " .. ns.First(entry.by)), tonumber(f[2]) or 0)
        elseif entry.kind == "B" or entry.kind == "C" or entry.kind == "X" then
            local order = state.orders[f[1]]
            if order and order.name == name then
                local what = order.amount .. " x " .. ns.ItemName(order.item)
                if entry.kind == "B" and order.state ~= "refused" then Add(entry, "Bought " .. what, -order.price)
                elseif entry.kind == "C" and order.kind == "sell" then Add(entry, "Sold " .. what, order.price)
                elseif entry.kind == "X" and order.kind == "buy" and order.state == "cancelled" then Add(entry, "Cancelled " .. what, order.price) end
            end
        end
    end
    return list
end
