-- What a raid night is worth. Pure sums again: no screen, no network.

local _, ns = ...

ns.POINT_DEFAULTS = {
    onTime = 10, hour = 10, finish = 10,
    kill = 5, wipe = 2, leader = 20, looter = 10,
    flask = 10, elixir = 5, boost = 0, late = -5,
    bench = 10, noShow = -15, history = 10,
    -- Past raids on a roll, and extra DKP for coming often.
    histFull = 10, histItem = 5, histWeeks = 4, histRaids = 3, histBench = 100, herePart = 50,
    regular = 0, regularShare = 75, streak = 0, streakMax = 10,
    decay = 10, cap = 1500,
    -- Prices. What each slot costs comes from ns.PRICE_SLOTS.
    priceScale = 100, offspecPercent = 25, costRare = 60, costLevel = 66, costDouble = 16,
    debtRule = 1, debtLimit = -200, debtMinus = 20, debtCap = 0, debtForgive = 0,
}

for _, info in ipairs(ns.PRICE_SLOTS) do ns.POINT_DEFAULTS[info[1]] = info[3] end

-- What can happen to the rolls of someone in debt. The number that is saved is
-- the place in this list minus one.
ns.DEBT_RULES = {
    { "Nothing", "Debt doesn't change rolls. They still have to earn it back." },
    { "Minus on rolls", "A number is taken off every roll until they are out of debt." },
    { "Last in their bracket", "Others who made the same choice go first: best in slot, upgrade or off spec." },
    { "Everything counts as off spec", "They can still win, but only what nobody needs for their main spec." },
    { "After everyone else", "They only win what nobody else rolled for." },
}

local function Round(value) return math.floor(value + 0.5) end

--- What one raider earned, as a total and the lines that make it up.
--- Flasks, elixirs and boosts are paid for the share of pulls they were seen on.
function ns.Earned(member, raid, points)
    local total, lines = 0, {}
    local function Add(label, amount)
        amount = Round(amount)
        if amount == 0 then return end
        total = total + amount
        table.insert(lines, { label = label, amount = amount })
    end
    if member.merc then return 0, lines end
    if member.noShow then
        Add("Didn't show up", points.noShow)
        if member.adjust ~= 0 then Add("Corrected by an officer", member.adjust) end
        return total, lines
    end
    if member.onTime then Add("On time", points.onTime) end
    if member.late then Add("Late", points.late) end
    Add(ns.Clock(member.seconds) .. " in the raid", points.hour * member.seconds / 3600)
    local benched = member.benched or 0
    Add(ns.Clock(benched) .. " on the bench", points.bench * benched / 3600)
    Add(member.kills .. (member.kills == 1 and " boss killed" or " bosses killed"), points.kill * member.kills)
    Add(member.wipes .. (member.wipes == 1 and " wipe" or " wipes"), points.wipe * member.wipes)
    if member.stayed then Add("Stayed to the end", points.finish) end
    if member.flaskOf > 0 then
        Add("Flask on " .. member.flask .. " of " .. member.flaskOf .. " pulls", points.flask * member.flask / member.flaskOf)
        local elixir, boost = member.elixir or 0, member.boost or 0
        Add("Elixir on " .. elixir .. " of " .. member.flaskOf .. " pulls", points.elixir * elixir / member.flaskOf)
        Add("Other boosts on " .. boost .. " of " .. member.flaskOf .. " pulls", points.boost * boost / member.flaskOf)
    end
    -- Once approved, what counted that night is kept with it.
    local past = member.past or (points.regular ~= 0 or points.streak ~= 0) and ns.PastOf(member.name, points, raid.started)
    local time, length = member.seconds + benched, raid.seconds or 0
    if past and time > 0 and (length == 0 or time / length * 100 >= points.herePart) then
        if past.held >= points.histRaids and past.share * 100 >= points.regularShare then Add("Regular raider", points.regular) end
        Add(past.row + 1 .. " raids in a row", math.min(points.streakMax, points.streak * past.row))
    end
    if raid.leader == member.name then Add("Raid leader", points.leader) end
    if raid.looter == member.name then Add("Master looter", points.looter) end
    if member.adjust ~= 0 then Add("Corrected by an officer", member.adjust) end
    return total, lines
end

--- DKP spent on loot during a raid.
function ns.Spent(name, raid)
    local total = 0
    for _, win in ipairs(raid.loot) do
        if win.name == name then total = total + win.price end
    end
    return total
end

--- A balance after some weeks of decay. A debt doesn't shrink by itself.
function ns.Decay(balance, percent, weeks)
    if balance <= 0 then return balance end
    return Round(balance * (1 - percent / 100) ^ weeks)
end

--- 5400 -> "1:30"
function ns.Clock(seconds)
    local minutes = math.floor(seconds / 60 + 0.5)
    return ("%d:%02d"):format(math.floor(minutes / 60), minutes % 60)
end
