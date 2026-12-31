-- Who may do what. Four ranks, and a list of rights each rank has. The guild
-- master is always Leader with every right, so nobody can lock the guild out.

local _, ns = ...

ns.RANKS = { [3] = "Leader", [2] = "Officer", [1] = "Helper", [0] = "Member" }

-- `from` is the lowest rank that has the right until somebody changes it.
ns.RIGHTS = {
    { key = "loot", name = "Hand out loot", from = 0, text = "Start rolls, award items and set the loot rules, when they lead the loot in a group." },
    { key = "raid", name = "Run raids", from = 2, text = "Start and end raids, approve points, and change what things are worth." },
    { key = "dkp", name = "Give and take DKP", from = 2, text = "Change someone's DKP by hand, on the guild page or with /pact give." },
    { key = "orders", name = "Handle orders", from = 1, text = "Accept shop orders, hand goods over and receive them." },
    { key = "shop", name = "Manage the shop", from = 2, text = "Add items, set prices and stock, and choose the vault tab." },
    { key = "lists", name = "Edit best in slot lists", from = 2, text = "Change what is best for each spec. Everyone can look at the lists." },
    { key = "admin", name = "Rank people", from = 2, text = "Use this page: give people ranks, and change the rights of lower ranks. Never their own rank or higher." },
}
local FROM = {}
for _, right in ipairs(ns.RIGHTS) do FROM[right.key] = right.from end

-- Guilds whose rank names we know from the start. The page can still change it.
ns.GUILD_PRESETS = {
    Sanitarium = { ["medical staff"] = 2, ["officer alt"] = 2, insane = 0, unmedicated = 0, undiagnosed = 0 },
}
ns.titles = {}     -- [guild rank] = its name

-- Which list each of those ranks belongs in on the guild page.
local KINDS = {
    Sanitarium = { warden = "raider", ["medical staff"] = "raider", insane = "raider", unmedicated = "trial", undiagnosed = "alt", ["officer alt"] = "alt" },
}
-- Other guilds: words in the name of the rank that give it away.
local WORDS = { { "alt", "alt" }, { "twink", "alt" }, { "trial", "trial" }, { "initiate", "trial" }, { "recruit", "trial" }, { "social", "trial" }, { "friend", "trial" }, { "casual", "trial" } }

--- "raider", "trial", "alt" or "merc".
function ns.KindOf(person)
    if person.merc then return "merc" end
    local title = strtrim(person.title or ""):lower()
    local known = not ns.Solo() and IsInGuild() and KINDS[ns.Plain(GetGuildInfo("player"), "")]
    if known and known[title] then return known[title] end
    for _, word in ipairs(WORDS) do
        if (" " .. title .. " "):find("%A" .. word[1] .. "s?%A") then return word[2] end
    end
    return "raider"
end

--- Mercs we know of: in the group now, on the bench, or in one of the last raids.
function ns.Mercs()
    local list, seen, store = {}, {}, ns.Store()
    local function Add(name, class, online)
        if seen[name] or ns.guild[name] and not ns.Solo() then return end
        seen[name] = true
        table.insert(list, { name = name, class = class, merc = true, online = online or false, role = 0 })
    end
    for _, person in ipairs(ns.Group()) do if person.merc then Add(person.name, person.class, person.online) end end
    local raids = { store.raid }
    for index = #store.raids, math.max(1, #store.raids - 4), -1 do table.insert(raids, store.raids[index]) end
    for _, raid in ipairs(raids) do
        for name, member in pairs(raid.members) do if member.merc then Add(name, member.class) end end
    end
    return list
end

local function Preset(rank, state)
    if (ns.Solo() and state == ns.State()) or not IsInGuild() then return nil end
    local known = ns.GUILD_PRESETS[ns.Plain(GetGuildInfo("player"), "")]
    if not known then return nil end
    local title = ns.titles[rank] or ns.Plain(GuildControlGetRankName(rank + 1), "")
    return known[strtrim(title or ""):lower()]
end

--- What a guild rank counts as. 0 is the guild master, and always Leader. Until
--- someone chooses, the rank below is Officer and the rest are Member.
function ns.RoleOfRank(rank, state)
    if not rank then return 0 end
    if rank == 0 then return 3 end
    return tonumber(state.settings["g:" .. rank]) or Preset(rank, state) or (rank == 1 and 2 or 0)
end

local function GuildRank(name)
    if ns.Solo() then return ns.PretendRank(name) end
    return ns.RealGuildRank(name)
end

function ns.RealGuildRank(name)
    if name == ns.Me() then
        local rank = select(3, GetGuildInfo("player"))
        return ns.Known(rank) and rank or nil
    end
    return ns.guild[name] and ns.guild[name].rank
end

--- Someone's rank in the real guild, also while practising.
function ns.RealRole(name)
    if not IsInGuild() then return name == ns.Me() and 3 or 0 end
    local rank, state = ns.RealGuildRank(name), ns.State(ns.RealBook())
    if not rank or rank == 0 then return ns.RoleOfRank(rank, state) end
    return state.people[ns.Full(name)] or ns.RoleOfRank(rank, state)
end

function ns.Role(name)
    if not ns.testing then return ns.RealRole(name) end
    if ns.live then
        -- Real ranks, except that whoever runs the test may do everything in it.
        if name == ns.Me() and ns.testRole then return ns.testRole end
        if name == ns.live.host then return 3 end
        local rank = ns.RealGuildRank(name)
        return ns.State().people[ns.Full(name)] or (rank and ns.RoleOfRank(rank, ns.State()) or 0)
    end
    if name == ns.Me() then return ns.testRole or 3 end
    return ns.State().people[ns.Full(name)] or ns.RoleOfRank(GuildRank(name), ns.State())
end

function ns.RoleCan(role, right, state)
    if role == 3 then return true end
    local set = state.rights[role .. right]
    if set ~= nil then return set end
    return role >= FROM[right]
end

--- May this person do that? Yourself if no name is given.
function ns.Can(right, name) return ns.RoleCan(ns.Role(name or ns.Me()), right, ns.State()) end
local function RealCan(name, right) return ns.RoleCan(ns.RealRole(name), right, ns.State(ns.RealBook())) end
ns.RealCan = RealCan

--- The same, but tells you when you may not.
function ns.Need(right)
    if ns.Can(right) then return true end
    for _, info in ipairs(ns.RIGHTS) do
        if info.key == right then ns.Print("Your rank can't do that. It needs the right \"" .. info.name .. "\".") end
    end
    return false
end

--- Can `by` give `name` this rank? You can only touch ranks below your own,
--- except that a Leader can touch everything but the guild master.
function ns.MayRank(by, name, role, roleOf)
    roleOf = roleOf or ns.Role
    local mine = roleOf(by)
    if not ns.testing and IsInGuild() and GuildRank(name) == 0 then return false end
    if by == name then return false end
    return mine == 3 or (roleOf(name) < mine and role < mine)
end

-- Which right each kind of note in the book needs.
local NEEDS = { E = "raid", W = "raid", A = "raid", L = "lists", I = "shop", R = "shop", B = "orders", V = "orders", C = "orders", X = "orders" }

--- Is this person allowed to have written this note? Checked by everybody who
--- receives it, so changing your own copy of the addon gets you nowhere.
function ns.MayWrite(name, kind, fields)
    if not IsInGuild() then return true end
    if NEEDS[kind] then return RealCan(name, NEEDS[kind]) end
    if kind == "D" then return RealCan(name, "dkp") or RealCan(name, "raid") end
    if kind == "T" then return RealCan(name, "shop") or RealCan(name, "orders") end
    if kind == "P" then
        local who = ns.Name(fields[1] or "") or ""
        local role = tonumber(fields[2]) or ns.RoleOfRank(ns.RealGuildRank(who), ns.State(ns.RealBook()))
        return RealCan(name, "admin") and ns.MayRank(name, who, role, ns.RealRole)
    end
    if kind == "Z" then return ns.RealRole(name) == 3 end
    if kind == "F" then return RealCan(name, "admin") and (tonumber(fields[1]) or 3) < ns.RealRole(name) end
    if kind == "S" then
        local key = fields[1] or ""
        local rank = tonumber(key:match("^g:(%d+)$"))
        if rank then
            return RealCan(name, "admin") and ns.MayMap(ns.RealRole(name), rank, tonumber(fields[2]) or 3, ns.State(ns.RealBook()))
        end
        return RealCan(name, key:find("^p:") and "raid" or "shop")
    end
    return false
end

--- Can someone with rank `mine` decide what a guild rank counts as?
function ns.MayMap(mine, rank, role, state)
    if rank == 0 then return false end
    return mine == 3 or (role < mine and ns.RoleOfRank(rank, state) < mine)
end

--- Has this person been given a rank by hand?
function ns.ByHand(name) return ns.State().people[ns.Full(name)] ~= nil end

function ns.SetRole(name, role)
    if not ns.Need("admin") or not ns.MayRank(ns.Me(), name, role) then return end
    if ns.Role(name) ~= role then ns.Write("P", ns.Full(name), role) end
end

--- Back to whatever their guild rank says.
function ns.FollowGuild(name)
    local role = ns.RoleOfRank(GuildRank(name), ns.State())
    if ns.ByHand(name) and ns.Need("admin") and ns.MayRank(ns.Me(), name, role) then ns.Write("P", ns.Full(name), "-") end
end

function ns.SetRankRole(rank, role)
    if not ns.Need("admin") or not ns.MayMap(ns.Role(ns.Me()), rank, role, ns.State()) then return end
    if ns.RoleOfRank(rank, ns.State()) ~= role then ns.Write("S", "g:" .. rank, role) end
end

--- The guild's own ranks, highest first: { rank, name, count }.
function ns.GuildRanks()
    local list, byRank = {}, {}
    if ns.Solo() then
        for index, title in ipairs(ns.PRETEND_RANKS) do byRank[index - 1] = { rank = index - 1, name = title, count = 0 } end
    else
        for index = 1, IsInGuild() and GuildControlGetNumRanks() or 0 do
            byRank[index - 1] = { rank = index - 1, name = ns.Plain(GuildControlGetRankName(index), ""), count = 0 }
        end
    end
    for _, person in ipairs(ns.People()) do
        local rank = GuildRank(person.name)
        if rank then
            byRank[rank] = byRank[rank] or { rank = rank, name = person.title, count = 0 }
            byRank[rank].count = byRank[rank].count + 1
        end
    end
    for _, info in pairs(byRank) do table.insert(list, info) end
    table.sort(list, function(a, b) return a.rank < b.rank end)
    return list
end

function ns.SetRight(role, right, on)
    if not ns.Need("admin") or role >= ns.Role(ns.Me()) then return end
    ns.Write("F", role, right, on and 1 or 0)
end

--- Everyone on the page: the guild, or the pretend raid.
function ns.People()
    local list = {}
    if ns.Solo() then
        for _, person in ipairs(ns.PretendGroup()) do
            if not person.merc then
                table.insert(list, { name = person.name, class = person.class, online = true, title = ns.PRETEND_RANKS[GuildRank(person.name) + 1] })
            end
        end
        for _, person in ipairs(ns.PretendOutside()) do
            table.insert(list, { name = person.name, class = person.class, online = true, title = ns.PRETEND_RANKS[GuildRank(person.name) + 1] })
        end
    else
        for name, member in pairs(ns.guild) do
            table.insert(list, { name = name, class = member.class, online = member.online, title = member.title, master = member.rank == 0 })
        end
    end
    for _, person in ipairs(list) do person.role = ns.Role(person.name) end
    table.sort(list, function(a, b)
        if a.role ~= b.role then return a.role > b.role end
        if a.online ~= b.online then return a.online end
        return a.name < b.name
    end)
    return list
end

--- What points are worth: shared by the guild, else your own numbers. ----------

function ns.Weights()
    local settings, list = ns.State().settings, {}
    for key in pairs(ns.POINT_DEFAULTS) do
        list[key] = ns.unsaved[key] or tonumber(settings["p:" .. key]) or ns.db.points[key]
    end
    return list
end

ns.unsaved = {}
local saving = false
--- Change a weight. It's written once you stop clicking.
function ns.SetWeight(key, value)
    ns.unsaved[key] = value
    if not saving then
        saving = true
        C_Timer.After(1.5, function()
            saving = false
            for changed, amount in pairs(ns.unsaved) do ns.Write("S", "p:" .. changed, amount) end
            ns.unsaved = {}
            ns.Changed()
        end)
    end
    ns.Changed()
end

--- History ----------------------------------------------------------------------

-- What the guild's numbers are called in the log.
local NAMES = {
    onTime = "on time", hour = "each hour", finish = "stay to the end", kill = "boss killed", wipe = "wipe on a boss",
    leader = "raid leader", looter = "loot leader", noShow = "didn't show up", bench = "each hour on the bench",
    boost = "other boosts", decay = "weekly decay", cap = "most you can save",
    history = "past raids on a roll, at most", histFull = "rolls, here every raid", histItem = "rolls, off per item won",
    histWeeks = "weeks that count", histRaids = "raids before it starts", histBench = "a night on the bench, %",
    herePart = "a row needs, % of each raid", regular = "DKP for regulars", regularShare = "regular from, %",
    streak = "DKP for each raid in a row", streakMax = "raids in a row, at most",
    debtLimit = "debt starts at", debtMinus = "debt, minus on rolls", debtCap = "loot can't take you below", debtForgive = "debt forgiven each week, %",
}

for key, name in pairs({ priceScale = "all prices, %", offspecPercent = "off spec costs, %", costRare = "rare items cost, %",
    costLevel = "prices are for item level", costDouble = "price doubles every, item levels" }) do NAMES[key] = name end
for _, info in ipairs(ns.PRICE_SLOTS) do NAMES[info[1]] = "price, " .. info[2]:lower() end

local TELL = {
    Z = function() return "Cleared everything for a fresh start" end,
    E = function(f)
        local names = (#f - 1) / 2
        return "Raid points for " .. names .. (names == 1 and " raider" or " raiders"), "raid"
    end,
    D = function(f)
        local amount, why = tonumber(f[2]) or 0, f[3] or ""
        local id = tonumber(why:match("^Loot item:(%d+)"))
        why = id and "loot: " .. ns.ItemName(id) or why
        return (amount >= 0 and "Gave " .. amount or "Took " .. -amount) .. " DKP " .. (amount >= 0 and "to " or "from ")
            .. ns.Name(f[1]) .. (why ~= "" and ", " .. why or "")
    end,
    A = function(f) return "Wrote down who was in " .. (f[2] ~= "" and f[2] or "the raid") .. (f[1]:match("g%d") and ", group " .. f[1]:match("g(%d)") or "") end,
    L = function(f)
        local class, spec = f[1]:match("^(%u+)(%d)$")
        local name = ns.SPECS[class or ""] and ns.SPECS[class][tonumber(spec)] or "?"
        return "Best in slot, " .. name .. " " .. ns.ClassName(class) .. ", " .. ns.PlaceName(tonumber(f[2]))
            .. ": " .. (f[3] and f[3] ~= "" and ns.ItemName(tonumber(f[3])) .. (#f > 3 and " and " .. #f - 3 .. " more" or "") or "emptied")
    end,
    W = function(f) return "Weekly decay, " .. f[2] .. "%" .. ((tonumber(f[3]) or 0) > 0 and ", and " .. f[3] .. "% of debts forgiven" or "") end,
    I = function(f)
        return ns.ItemName(tonumber(f[1])) .. ": " .. (f[3] ~= "0" and "sells " .. f[2] .. " for " .. f[3] or "not for sale")
            .. ", " .. (f[5] ~= "0" and "buys " .. f[4] .. " for " .. f[5] or "doesn't buy")
    end,
    R = function(f) return "Removed " .. ns.ItemName(tonumber(f[1])) .. " from the shop" end,
    T = function() return "Counted the stock" end,
    B = function(f) return ns.Name(f[2]) .. " ordered " .. f[4] .. " x " .. ns.ItemName(tonumber(f[3])) .. " for " .. f[5] .. " DKP" end,
    V = function(f) return ns.Name(f[2]) .. " offered " .. f[4] .. " x " .. ns.ItemName(tonumber(f[3])) .. " for " .. f[5] .. " DKP" end,
    C = function(f, state)
        local order = state.orders[f[1]]
        if not order then return "Finished an order" end
        return (order.kind == "buy" and "Handed " or "Received ") .. order.amount .. " x " .. ns.ItemName(order.item)
            .. (order.kind == "buy" and " to " or " from ") .. ns.Name(order.name)
    end,
    X = function(f, state)
        local order = state.orders[f[1]]
        return "Cancelled " .. (order and ns.Name(order.name) .. "'s order of " .. ns.ItemName(order.item) or "an order")
    end,
    P = function(f)
        if f[2] == "-" then return ns.Name(f[1]) .. " follows their guild rank again" end
        return "Made " .. ns.Name(f[1]) .. " " .. (ns.RANKS[tonumber(f[2])] or "?")
    end,
    F = function(f)
        local name = f[2]
        for _, right in ipairs(ns.RIGHTS) do if right.key == f[2] then name = right.name end end
        return (ns.RANKS[tonumber(f[1])] or "?") .. ": " .. name .. (f[3] == "1" and " turned on" or " turned off")
    end,
    S = function(f)
        if f[1] == "tab" then return f[2] == "0" and "Turned off the vault tab" or "The shop uses vault tab " .. f[2] end
        local rank = tonumber(f[1]:match("^g:(%d+)$"))
        if rank then
            local title = "Guild rank " .. rank
            for _, info in ipairs(ns.GuildRanks()) do if info.rank == rank then title = info.name end end
            return title .. " now counts as " .. (ns.RANKS[tonumber(f[2])] or "?")
        end
        if f[1] == "p:debtRule" then return "In debt: " .. (ns.DEBT_RULES[(tonumber(f[2]) or 0) + 1] or { "?" })[1]:lower() end
        local key = f[1]:gsub("^p:", "")
        return "Setting: " .. (NAMES[key] or key) .. " is now " .. f[2]
    end,
}

--- The latest notes, newest first, as { text, by, at }.
function ns.History(most)
    local state, list = ns.State(), {}
    for _, entry in ipairs(ns.Notes()) do
        if #list >= most then break end
        local tell = TELL[entry.kind]
        if tell then table.insert(list, { text = (tell(entry.fields, state)), by = entry.by, at = entry.at }) end
    end
    return list
end
