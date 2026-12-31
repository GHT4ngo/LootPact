-- What a raid night is worth. Pure sums again: no screen, no network.

local _, ns = ...

ns.POINT_DEFAULTS = {
    onTime = 10, hour = 10, finish = 10,
    kill = 5, wipe = 2, leader = 20, looter = 10,
    flask = 10, food = 5, late = -5,
    bench = 10, noShow = -15, history = 10,
    decay = 10, cap = 1500,
}

local function Round(value) return math.floor(value + 0.5) end

--- What one raider earned, as a total and the lines that make it up.
--- Flask and food are paid for the share of pulls they were seen on.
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
        Add("Food on " .. member.food .. " of " .. member.flaskOf .. " pulls", points.food * member.food / member.flaskOf)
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
