-- One round of rolling, from "start" to "award". The rolls are the game's own
-- /roll, read from chat, so nobody has to trust the addon for the numbers.

local _, ns = ...

-- ns.loot: items waiting, as { link, slot }. Only the loot leader has these.
-- ns.round: the item being rolled for right now, on everybody's screen.
ns.loot = {}
ns.round = nil

local rollPattern
local roundNumber = 0

--- Make a pattern out of the game's own "%s rolls %d (%d-%d)" in any language.
local function RollPattern()
    local pattern = RANDOM_ROLL_RESULT:gsub("%%%d%$", "%%"):gsub("[%(%)%-%.%+%[%]%*%?%^%$]", "%%%0")
    return "^" .. pattern:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
end

--- Items won tonight per name.
function ns.WinCounts()
    local counts = {}
    for name, wins in pairs(ns.testing and ns.testWins or ns.db.wins) do counts[name] = ns.CountWins(wins) end
    return counts
end

function ns.Standing()
    return ns.Rank(ns.round.rolls, ns.round.counts, ns.round.penalty, ns.round.history, ns.round.debt)
end

function ns.TimeLeft()
    return ns.round and math.max(0, ns.round.ends - GetTime()) or 0
end

--- Queue ------------------------------------------------------------------

function ns.AddItem(link, slot)
    table.insert(ns.loot, { link = link, slot = slot })
    ns.ShowLootWindow()
    ns.Changed()
end

function ns.SkipItem()
    table.remove(ns.loot, 1)
    ns.round = nil
    ns.Changed()
end

--- Price of an item for this guild: the officers' own, or the calculated one.
function ns.ItemPrice(link)
    local id = tonumber(link:match("item:(%d+)"))
    if ns.db.prices[id] then return ns.db.prices[id], true end
    local _, _, quality, level, _, _, _, _, slot = C_Item.GetItemInfo(link)
    if not quality then return nil end
    level = C_Item.GetDetailedItemLevelInfo(link) or level
    return ns.CalculatePrice(level, quality, slot), false
end

--- Rounds -----------------------------------------------------------------

local function OpenRound(round)
    round.rolls, round.passed, round.gear, round.gain = {}, {}, {}, {}
    round.ends = GetTime() + round.seconds
    round.state = "rolling"
    ns.round = round
    ns.Sound("bell")
    ns.ShowLootWindow()
    ns.Changed()
end

--- Who in the group is in debt or can't afford this item, for ns.Rank.
local function DebtFor(price)
    local rules = ns.MyRules()
    local debt = { rule = rules.debtRule, minus = rules.debtMinus, who = {} }
    if rules.debtRule == 0 and rules.debtCap == 0 then return debt end
    for _, person in ipairs(ns.Group()) do
        if not person.merc then
            local balance = ns.Balance(person.name)
            local code = (rules.debtRule > 0 and balance < rules.debtLimit) and 1 or 0
            if rules.debtCap < 0 then
                if balance - price < rules.debtCap then code = code + 2 end
                if balance - ns.PriceFor(price, 3) < rules.debtCap then code = code + 4 end
            end
            if code > 0 then debt.who[person.name] = code end
        end
    end
    return debt
end

--- Send { [name] = number } as "name=1,name=2", in as many messages as it takes.
local function SendList(kind, list, ...)
    local part = ""
    local extra = { ... }
    local function Send() ns.Send(kind, roundNumber, part, unpack(extra)) end
    for name, number in pairs(list) do
        local text = name .. "=" .. number
        if #part + #text > 200 then
            Send()
            part = ""
        end
        part = part .. (part ~= "" and "," or "") .. text
    end
    if part ~= "" then Send() end
end
local function ReadList(text, into)
    for name, number in (text or ""):gmatch("([^,=]+)=(%-?%d+)") do into[name] = tonumber(number) end
end

--- Leader: open rolling for the first item waiting.
function ns.StartRound()
    local item = ns.loot[1]
    if not item or (ns.round and ns.round.state ~= "done") then return end
    local price = ns.ItemPrice(item.link)
    if not price then return ns.Print("The game is still loading that item. Try again in a second.") end
    roundNumber = roundNumber + 1
    local counts = ns.WinCounts()
    local itemString = item.link:match("item[%-?%d:]+")
    ns.Send("START", roundNumber, itemString, price, ns.db.seconds, ns.db.penalty, #ns.loot)
    for name, count in pairs(counts) do
        if count > 0 then ns.Send("WON", roundNumber, name, count) end
    end
    -- What past raids are worth on this roll, several names in each message.
    local history, debt = ns.HistoryForGroup(), DebtFor(price)
    SendList("PAST", history)
    SendList("DEBT", debt.who, debt.rule, debt.minus)
    local headline, how = ns.StartLines(item.link, ns.db.seconds)
    ns.Say(headline, true)
    ns.Say(how)
    OpenRound({
        id = roundNumber, leader = ns.Me(), link = item.link, price = price, slot = item.slot,
        seconds = ns.db.seconds, penalty = ns.db.penalty, counts = counts, history = history, debt = debt, waiting = #ns.loot,
    })
    ns.StartPretending()
end

--- Whether a roll from you would count right now.
function ns.CanRoll()
    local round, me = ns.round, ns.Me()
    if not round or round.state ~= "rolling" then return false end
    if round.tied then return (round.tied[me] and not round.rerolled[me]) or false end
    return not round.rolls[me]
end

--- You: press a button. This is exactly the same as typing /roll yourself.
function ns.Choose(tier)
    if not ns.CanRoll() then return end
    local max = ns.CHOICES[ns.round.tied and 1 or tier].max
    ns.Sound("dice")
    -- Practising in a real group: don't bother the others with your roll.
    if ns.Solo() and IsInGroup() then return ns.TakeRoll(ns.Me(), math.random(1, max), 1, max) end
    RandomRoll(1, max)
end

function ns.Pass()
    local round = ns.round
    if not round or round.state ~= "rolling" or round.rolls[ns.Me()] then return end
    round.passed[ns.Me()] = true
    ns.Send("PASS", round.id)
    ns.Changed()
end

--- A roll was seen in chat. Only the first one from each person counts.
function ns.TakeRoll(name, roll, low, high)
    local round = ns.round
    if not round or round.state ~= "rolling" or not name then return end
    if not ns.Solo() and not ns.Member(name) then return end
    local tier = ns.TierFromRoll(low, high)
    if not tier then return end
    if round.tied then
        local entry = round.tied[name] and round.rolls[name]
        if not entry or round.rerolled[name] then return end
        -- Later rerolls weigh more than earlier ones, so whoever is still in it
        -- always stays ahead of those who already lost one.
        entry.again = (entry.again or 0) * 101 + roll
        round.rerolled[name] = true
        local everyone = round.leader == ns.Me()
        for tied in pairs(round.tied) do everyone = everyone and round.rerolled[tied] end
        if everyone then round.ends = GetTime() end
    elseif not round.rolls[name] then
        round.rolls[name] = { roll = roll, tier = tier }
        round.passed[name] = nil
        ns.WantGear(name)
    end
    ns.Changed()
end

local function StartReroll(names, seconds)
    local round = ns.round
    round.tied, round.rerolled = {}, {}
    for _, name in ipairs(names) do
        round.tied[name] = true
    end
    round.seconds, round.ends, round.state = seconds, GetTime() + seconds, "rolling"
    ns.StartPretending()
    ns.Changed()
end

--- Time is up. The leader settles ties; everyone else just waits.
local function CloseRound()
    local round = ns.round
    round.state = "closed"
    if round.leader == ns.Me() then
        local standing = ns.Standing()
        local tie = standing[1] and ns.FindTie(standing)
        if tie then
            -- Someone who doesn't reroll keeps 0, so a second tie at 0 means
            -- nobody bothered. Then the leader picks.
            local anyone = not round.tied
            for name in pairs(round.rerolled or {}) do anyone = anyone or name end
            if anyone then
                ns.Send("TIE", round.id, 15)
                for _, name in ipairs(tie) do ns.Send("TIED", round.id, name) end
                local who = #tie <= 5 and table.concat(tie, " and ") or #tie .. " players on " .. standing[1].total
                ns.Say("{rt7} TIE! " .. who .. ": /roll 100 again, 15 sec", true)
                StartReroll(tie, 15)
                return
            end
        end
        ns.Send("CLOSE", round.id)
        for _, line in ipairs(ns.ResultLines(round.link, standing)) do ns.Say(line) end
    end
    ns.Changed()
end

function ns.CloseEarly()
    if ns.round and ns.round.state == "rolling" and ns.round.leader == ns.Me() then
        ns.round.ends = GetTime()
        CloseRound()
    end
end

--- Awarding ---------------------------------------------------------------

--- Leader: take the DKP right away. Returns true if it's paid. Mercs pay nothing.
--- If your rank can't change DKP, the one running the raid takes it on approval.
local function Charge(name, link, tier, price)
    local person = ns.Member(name)
    if person and person.merc then return false end
    if not (ns.Can("dkp") or ns.Can("raid")) then
        local raid = ns.Store().raid
        if not raid or raid.state ~= "running" then
            ns.Print("Your rank can't change DKP, so nothing was taken from " .. name .. ". An officer can do it on the guild page.")
        end
        return false
    end
    ns.ApplyDecay()
    -- With a cap, loot never takes anyone further down than that.
    local cap = ns.MyRules().debtCap
    if cap < 0 then price = math.max(0, math.min(price, ns.Balance(name) - cap)) end
    if not ns.Write("D", ns.Full(name), -price, "Loot " .. (link:match("item:%d+") or ""), tier) then
        ns.Print("The DKP couldn't be taken from " .. name .. ". The game hasn't loaded your guild yet.")
        return false
    end
    ns.Print(name .. " paid " .. price .. " DKP and has " .. ns.Balance(name) .. " left.")
    return true
end

local function RecordWin(name, link, tier, price, paid)
    ns.Sound("stamp")
    local wins = ns.testing and ns.testWins or ns.db.wins
    wins[name] = wins[name] or {}
    table.insert(wins[name], { item = link, tier = tier, price = price, time = time() })
    if not ns.testing then ns.db.lastWin = time() end
    ns.LogLoot(name, link, tier, price, paid)
end

--- Hand the item over through master loot. Returns false if that isn't possible
--- right now, and it has to be traded instead.
local function GiveFromCorpse(round, name)
    if not round.slot or GetLootSlotLink(round.slot) ~= round.link then return false end
    for index = 1, MAX_RAID_MEMBERS or 40 do
        local candidate = GetMasterLootCandidate(round.slot, index)
        if candidate and ns.Name(candidate) == name then
            GiveMasterLoot(round.slot, index)
            return true
        end
    end
    return false
end

--- Leader: give the item to someone on the list, normally the first.
function ns.Award(name)
    local round = ns.round
    if not round or round.state ~= "closed" or round.leader ~= ns.Me() then return end
    local entry = round.rolls[name]
    if not entry then return end
    local price = ns.PriceFor(round.price, entry.tier)
    local paid = Charge(name, round.link, entry.tier, price)
    RecordWin(name, round.link, entry.tier, price, paid)
    round.state, round.winner = "done", name
    ns.Send("AWARD", round.id, name, entry.tier, price, paid and 1 or 0)
    ns.Say("{rt1} " .. name .. " wins " .. round.link .. "! {rt1}", true)
    if not ns.testing and name ~= ns.Me() and not GiveFromCorpse(round, name) then
        ns.Print("Trade " .. round.link .. " to " .. name .. ". It couldn't be given from the corpse.")
    elseif not ns.testing and name == ns.Me() then
        GiveFromCorpse(round, name)
    end
    table.remove(ns.loot, 1)
    ns.Changed()
end

--- Other people's rounds ---------------------------------------------------

local function FromLeader(sender, id)
    return ns.round and ns.round.leader == sender and ns.round.id == tonumber(id)
end

function ns.StartRolls()
    rollPattern = RollPattern()

    ns.On("CHAT_MSG_SYSTEM", function(text)
        if not ns.Known(text) then return end
        local name, roll, low, high = text:match(rollPattern)
        if name and not (ns.Solo() and ns.Name(name) ~= ns.Me()) then ns.TakeRoll(ns.Name(name), tonumber(roll), tonumber(low), tonumber(high)) end
    end)

    C_Timer.NewTicker(0.1, function()
        local round = ns.round
        if not round or round.state ~= "rolling" then return end
        if GetTime() >= round.ends then
            CloseRound()
        elseif round.leader == ns.Me() and not round.warned and not round.tied and round.seconds >= 20 and ns.TimeLeft() <= 10 then
            round.warned = true
            ns.Say("{rt7} 10 seconds left for " .. round.link)
        end
    end)

    ns.Receive("START", function(sender, id, itemString, price, seconds, penalty, waiting)
        if sender ~= ns.Leader() or not itemString then return end
        if ns.guild[sender] and not ns.RealCan(sender, "loot") then return end
        local round = {
            id = tonumber(id), leader = sender, link = itemString, price = tonumber(price) or 0,
            seconds = tonumber(seconds) or 30, penalty = tonumber(penalty) or 0,
            waiting = tonumber(waiting) or 1, counts = {}, history = {}, debt = { rule = 0, minus = 0, who = {} },
        }
        OpenRound(round)
        Item:CreateFromItemLink(itemString):ContinueOnItemLoad(function()
            round.link = select(2, C_Item.GetItemInfo(itemString)) or itemString
            ns.Changed()
        end)
    end)
    ns.Receive("WON", function(sender, id, name, count)
        if FromLeader(sender, id) then ns.round.counts[name] = tonumber(count) ns.Changed() end
    end)
    ns.Receive("PAST", function(sender, id, list)
        if not FromLeader(sender, id) then return end
        ReadList(list, ns.round.history)
        ns.Changed()
    end)
    ns.Receive("DEBT", function(sender, id, list, rule, minus)
        if not FromLeader(sender, id) then return end
        ns.round.debt.rule, ns.round.debt.minus = tonumber(rule) or 0, tonumber(minus) or 0
        ReadList(list, ns.round.debt.who)
        ns.Changed()
    end)
    ns.Receive("PASS", function(sender, id)
        if ns.round and ns.round.id == tonumber(id) and not ns.round.rolls[sender] then
            ns.round.passed[sender] = true
            ns.Changed()
        end
    end)
    ns.Receive("TIE", function(sender, id, seconds)
        if FromLeader(sender, id) then StartReroll({}, tonumber(seconds) or 15) end
    end)
    ns.Receive("TIED", function(sender, id, name)
        if FromLeader(sender, id) and ns.round.tied and ns.round.rolls[name] then
            ns.round.tied[name] = true
            ns.Changed()
        end
    end)
    ns.Receive("CLOSE", function(sender, id)
        if FromLeader(sender, id) then ns.round.state = "closed" ns.Changed() end
    end)
    ns.Receive("AWARD", function(sender, id, name, tier, price, paid)
        if not FromLeader(sender, id) then return end
        RecordWin(name, ns.round.link, tonumber(tier) or 1, tonumber(price) or 0, paid == "1")
        ns.round.state, ns.round.winner = "done", name
        ns.Changed()
    end)

    -- The leader's list fills itself when a corpse is opened under master loot.
    ns.On("LOOT_OPENED", function()
        if not IsInGroup() then return end
        if C_PartyInfo.GetLootMethod() ~= Enum.LootMethod.Masterlooter then return end
        -- Real loot never goes into a test with others: it would be given away for real.
        if ns.live then return ns.Print("You are testing, so this loot isn't put up for rolls. Stop the test first if it should be.") end
        ns.StopTest()
        if not ns.IsLeader() or not ns.Can("loot") then return end
        if ns.round and ns.round.state ~= "done" then return end
        local fresh = {}
        for slot = 1, GetNumLootItems() do
            local link = GetLootSlotLink(slot)
            local quality = select(5, GetLootSlotInfo(slot))
            if link and quality and quality >= math.max(3, GetLootThreshold()) then
                table.insert(fresh, { link = link, slot = slot })
            end
        end
        if #fresh > 0 then
            ns.loot, ns.round = fresh, nil
            ns.ShowLootWindow()
            ns.Changed()
        end
    end)
end
