-- The rules themselves: what things cost and who wins. Nothing here touches the
-- screen or the network, and every player's addon comes to the same answer.

local _, ns = ...

-- Choices, best first. `max` is what you type: /roll 100, /roll 99, /roll 98.
ns.CHOICES = {
    { key = "best", name = "Best in slot", max = 100, colour = { 1, 0.72, 0.18 } },
    { key = "upgrade", name = "Upgrade", max = 99, colour = { 0.45, 0.87, 0.33 } },
    { key = "offspec", name = "Off spec", max = 98, colour = { 0.62, 0.73, 0.89 } },
}

--- Price ------------------------------------------------------------------

-- What an epic of the usual item level costs in each slot: setting, name, price
-- until the guild changes it, and what the game calls it. A chest is about one
-- raid night, and the rest follow how much of your power the slot carries.
ns.PRICE_SLOTS = {
    { "costHead", "Head", 90, "HEAD" }, { "costNeck", "Neck", 45, "NECK" }, { "costShoulder", "Shoulders", 70, "SHOULDER" },
    { "costCloak", "Back", 45, "CLOAK" }, { "costChest", "Chest", 90, "CHEST", "ROBE" }, { "costWrist", "Wrists", 45, "WRIST" },
    { "costHand", "Hands", 70, "HAND" }, { "costWaist", "Waist", 70, "WAIST" }, { "costLegs", "Legs", 90, "LEGS" },
    { "costFeet", "Feet", 70, "FEET" }, { "costRing", "Ring", 45, "FINGER" }, { "costTrinket", "Trinket", 90, "TRINKET" },
    { "costTwoHand", "Two-hand weapon", 180, "2HWEAPON" }, { "costMainHand", "Main hand weapon", 135, "WEAPONMAINHAND" },
    { "costOneHand", "One-hand weapon", 115, "WEAPON" }, { "costOffHand", "Off hand weapon", 70, "WEAPONOFFHAND" },
    { "costShield", "Shield", 70, "SHIELD" }, { "costHeld", "Held in off hand", 45, "HOLDABLE" },
    { "costRanged", "Ranged and relics", 45, "RANGED", "RANGEDRIGHT", "THROWN", "RELIC" },
    { "costOther", "Everything else", 90 },
}
local SETTING = {}
for _, info in ipairs(ns.PRICE_SLOTS) do
    for index = 4, #info do SETTING["INVTYPE_" .. info[index]] = info[1] end
end

--- Whole numbers, and in steps of 5 when they aren't small. Only free if you say so.
local function Tidy(price)
    if price <= 0 then return 0 end
    local step = price >= 20 and 5 or 1
    return math.max(1, math.floor(price / step + 0.5) * step)
end

--- What an item costs. `w` is the guild's numbers, unless you want to try others.
function ns.CalculatePrice(level, quality, slot, w)
    w = w or ns.Weights()
    local base = w[SETTING[slot] or "costOther"]
    local factor = w.priceScale / 100 * (quality == 4 and 1 or quality == 5 and 2 or quality == 3 and w.costRare / 100 or w.costRare / 200)
    if w.costDouble > 0 then factor = factor * 2 ^ ((level - w.costLevel) / w.costDouble) end
    -- Exactly what was typed in, for exactly the item it was typed in for.
    if factor == 1 then return base end
    return Tidy(base * factor)
end

--- Off spec wins are cheap: the item would otherwise be thrown away.
function ns.PriceFor(price, tier, percent)
    if tier ~= 3 then return price end
    return Tidy(price * (percent or ns.Weights().offspecPercent) / 100)
end

--- Winning ----------------------------------------------------------------

--- Turn "/roll 99" into choice 2. Nil if it isn't one of ours.
function ns.TierFromRoll(low, high)
    if low ~= 1 then return nil end
    for tier, choice in ipairs(ns.CHOICES) do
        if choice.max == high then return tier end
    end
end

--- How many best in slot or upgrade items someone has won tonight.
function ns.CountWins(wins)
    local count = 0
    for _, win in ipairs(wins or {}) do
        if win.tier < 3 then count = count + 1 end
    end
    return count
end

--- Sort rolls into a standing. `rolls` is { [name] = { roll, tier, again } },
--- `counts` is { [name] = items won tonight }, `history` what the guild's past
--- raids do to each roll. Better choice first, then the highest total. A reroll
--- only separates people who were level.
--- `debt` is { rule, minus, who = { [name] = code } }. In the code, 1 means in
--- debt, 2 that a main spec win would break the cap, and 4 the same for off spec.
function ns.Rank(rolls, counts, penalty, history, debt)
    local list = {}
    for name, entry in pairs(rolls) do
        local past, lost = history and history[name] or 0, (counts[name] or 0) * penalty
        local code = debt and debt.who[name] or 0
        local owes = code % 2 == 1 and debt.rule or 0
        local minus = owes == 1 and debt.minus or 0
        local change = past - lost - minus
        -- `order` is the bracket they end up in. It can be worse than their choice.
        local order = entry.tier
        if owes == 2 then order = order + 0.5 elseif owes == 3 then order = 3 elseif owes == 4 then order = 4 end
        local broke = math.floor(code / (entry.tier == 3 and 4 or 2)) % 2 == 1
        if broke then order = 5 end
        table.insert(list, {
            name = name, tier = entry.tier, roll = entry.roll, change = change,
            history = past, lost = lost, minus = minus, owes = owes, broke = broke, order = order, total = entry.roll + change, again = entry.again or 0, won = counts[name] or 0,
        })
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.total ~= b.total then return a.total > b.total end
        if a.again ~= b.again then return a.again > b.again end
        return a.name < b.name
    end)
    return list
end

--- Names that share first place and must roll again, or nil.
function ns.FindTie(standing)
    local first, tied = standing[1], {}
    for _, entry in ipairs(standing) do
        if entry.order == first.order and entry.total == first.total and entry.again == first.again then
            table.insert(tied, entry.name)
        end
    end
    return #tied > 1 and tied or nil
end

--- Chat ------------------------------------------------------------------
-- Plain chat that everyone can read, with or without the addon. {rt1} and the
-- like turn into the game's raid icons on every player's screen. Each line has
-- to fit in one message, and some item links are very long.

ns.HOW_TO_ROLL = "Best in slot: /roll 100  -  Upgrade: /roll 99  -  Off spec: /roll 98"

--- The rules. The first line is the headline.
function ns.RuleLines(rules)
    local lines = {
        "{rt1} LOOT RULES TONIGHT {rt1}",
        "{rt3} " .. ns.HOW_TO_ROLL,
        "{rt3} Best in slot beats upgrade, upgrade beats off spec. No roll = pass. First roll counts. Time: " .. rules.seconds .. " sec.",
        "{rt3} Each item you win tonight = " .. rules.penalty .. " off your next rolls. Same for guild and mercs. Off spec is free.",
        "{rt3} Kept by the guild: " .. (rules.reserved ~= "" and rules.reserved or "nothing") .. ".",
        "{rt4} A ready check comes next. READY = you accept the rules. You can also just write yes.",
    }
    if (rules.history or 0) > 0 then
        table.insert(lines, 5, "{rt3} Past raids, guild members only: up to +" .. rules.history .. " if you raid a lot and win little, up to -"
            .. rules.history .. " the other way. Mercs stay on 0.")
    end
    local text = ns.DebtLine(rules)
    if text then table.insert(lines, #lines, "{rt3} " .. text) end
    return lines
end

--- The debt rule in one sentence, or nil when there isn't one.
function ns.DebtLine(rules)
    local rule = rules.debtRule or 0
    local what = ({ rules.debtMinus and "-" .. rules.debtMinus .. " on every roll", "last among those who made the same choice",
        "every roll counts as off spec", "you only win what nobody else rolled for" })[rule]
    local text = what and "Guild members below " .. rules.debtLimit .. " DKP: " .. what .. "." or ""
    if (rules.debtCap or 0) < 0 then text = text .. (what and " " or "") .. "Items that would take you below " .. rules.debtCap .. " go to others first." end
    return text ~= "" and text .. " Mercs have no DKP." or nil
end

function ns.StartLines(link, seconds)
    return "{rt1} " .. link .. " {rt1} ROLL NOW, " .. seconds .. " sec", ns.HOW_TO_ROLL
end

--- The best three with their sums, so anyone can check the maths.
function ns.ResultLines(link, standing)
    if #standing == 0 then return { "Nobody rolled for " .. link .. "." } end
    local lines = { "Results for " .. link .. ":" }
    for index = 1, math.min(3, #standing) do
        local entry = standing[index]
        local sum = tostring(entry.roll)
        if entry.history ~= 0 then sum = sum .. (entry.history > 0 and " + " or " - ") .. math.abs(entry.history) .. " history" end
        if entry.lost ~= 0 then sum = sum .. " - " .. entry.lost end
        if entry.minus ~= 0 then sum = sum .. " - " .. entry.minus .. " debt" end
        if entry.history ~= 0 or entry.lost ~= 0 or entry.minus ~= 0 then sum = sum .. " = " .. entry.total end
        local again = entry.again > 0 and ", reroll " .. entry.again % 101 or ""
        table.insert(lines, index .. ". " .. entry.name .. ": " .. sum .. again
            .. " (" .. ns.CHOICES[entry.tier].name:lower() .. (entry.broke and ", can't afford it" or entry.owes >= 2 and ", in debt" or "") .. ")")
    end
    return lines
end
