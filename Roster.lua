-- Everyone's record: how often they raid, what they have won, and what that is
-- worth on a roll. All of it is worked out from the guild book.

local _, ns = ...

local EVENING = 6 * 3600    -- raids that start closer than this are the same evening
local TONIGHT = 10 * 3600   -- newer loot already counts as "won tonight" on rolls

--- How much of a raid someone was there for, 0 to 1. The bench counts as much as
--- the guild has decided.
local function Presence(here, points)
    if not here or here == "n" then return 0 end
    if here == "b" then return points.histBench / 100 end
    return (tonumber(here) or 100) / 100
end

--- Every raid in the book, oldest first.
local function AllRaids()
    local list = {}
    for _, raid in pairs(ns.State().raids) do table.insert(list, raid) end
    table.sort(list, function(a, b) return a.at < b.at end)
    return list
end

--- The raids that count for someone, oldest first, as { at, here }, and the raid
--- group they belong to now. Everyone is expected at a raid for everyone, and at
--- the raids of their own group: the one they were with most of their last three
--- times. Helping another group counts, missing it doesn't. Of raids on the same
--- evening you can only be in one, so the others never count as missed.
--- `tonight` is when a raid they are in right now started.
local function RaidsOf(name, raids, tonight)
    local list, went, last, missed, home = {}, { tonight }, {}, nil, nil
    local since = ns.State().since[name]
    if not since then return list end
    for _, raid in ipairs(raids) do
        local here = raid.here[name]
        if here and here ~= "n" then table.insert(went, raid.at) end
    end
    for _, raid in ipairs(raids) do
        local here = raid.here[name]
        if raid.at < since then
            -- Raids before someone's first one aren't held against them.
        elseif here then
            table.insert(list, { at = raid.at, here = here })
            if raid.group and here ~= "n" then
                table.insert(last, 1, raid.group)
                last[4] = nil
                home = (last[2] and last[2] == last[3]) and last[2] or last[1]
            end
        elseif not raid.group or raid.group == home then
            local excused = missed and raid.at - missed < EVENING
            for _, at in ipairs(went) do excused = excused or math.abs(raid.at - at) < EVENING end
            if not excused then
                missed = raid.at
                table.insert(list, { at = raid.at })
            end
        end
    end
    return list, home
end

--- The raids before tonight: { held, share, row }. `row` is how many someone has
--- been to in a row, however long ago it started.
function ns.PastOf(name, points, tonight)
    local past, sum = { held = 0, share = 0, row = 0 }, 0
    local from, list = ns.Now() - points.histWeeks * 7 * 24 * 3600, RaidsOf(ns.Full(name), AllRaids(), tonight)
    local unbroken = true
    for index = #list, 1, -1 do
        local at, here = list[index].at, list[index].here
        if at >= from then past.held, sum = past.held + 1, sum + Presence(here, points) end
        -- Being ready on the bench never breaks a row.
        unbroken = unbroken and (here == "b" or here ~= nil and here ~= "n" and Presence(here, points) * 100 >= points.herePart)
        if unbroken then past.row = past.row + 1 end
    end
    past.share = past.held > 0 and sum / past.held or 0
    return past
end

--- { [name] = record } for everyone who has been in a raid or won something.
--- A record has: held (raids since their first), been, bench, noShows, share
--- (0 to 1), items, score, mod (what it does to a roll) and new.
--- Also returns the guild's average number of items.
function ns.Records()
    local state, points, limit = ns.State(), ns.Weights(), ns.HistoryLimit()
    local from = ns.Now() - points.histWeeks * 7 * 24 * 3600
    local raids, list = AllRaids(), {}
    local function Record(name)
        list[name] = list[name] or { held = 0, been = 0, bench = 0, noShows = 0, share = 0, items = 0, mod = 0, new = true }
        return list[name]
    end
    for name, wins in pairs(state.won) do
        for _, win in ipairs(wins) do
            if win.at >= from and win.tier < 3 then
                local record = Record(name)
                record.items = record.items + 1
                if win.at > ns.Now() - TONIGHT then record.tonight = (record.tonight or 0) + 1 end
            end
        end
    end
    for name in pairs(state.since) do
        local record, sum = Record(name), 0
        local mine, home = RaidsOf(name, raids)
        record.group = home
        for _, raid in ipairs(mine) do
            local here = raid.here
            if raid.at >= from then
                record.held = record.held + 1
                if here == "n" then record.noShows = record.noShows + 1
                elseif here then
                    record.been = record.been + 1
                    if here == "b" then record.bench = record.bench + 1 end
                    sum = sum + Presence(here, points)
                end
            end
        end
        record.share = record.held > 0 and sum / record.held or 0
        record.new = record.held < points.histRaids
        record.score = record.share * points.histFull - (record.items - (record.tonight or 0)) * points.histItem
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

--- "week", "4 weeks": how far back attendance and loot count.
function ns.WeeksText()
    local weeks = ns.Weights().histWeeks
    return weeks == 1 and "week" or weeks .. " weeks"
end
