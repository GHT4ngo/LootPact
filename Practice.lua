-- Practice: a pretend raid and pretend loot, for trying things out alone. Only
-- you see it. Nothing is sent, and nothing that happens here is saved. It ends
-- by itself the moment real loot or real rules turn up.

local _, ns = ...

local PEOPLE = {
    { "Oldmar", "WARRIOR" }, { "Vexley", "ROGUE" }, { "Tinkra", "MAGE" }, { "Grimtusk", "WARRIOR" },
    { "Sylwen", "PRIEST" }, { "Fenrik", "HUNTER" }, { "Hornmoss", "DRUID" }, { "Zulari", "HUNTER" },
    { "Morwyn", "WARLOCK" }, { "Karsk", "SHAMAN" }, { "Elsbet", "PRIEST" }, { "Pelwick", "MAGE" },
    { "Brannoc", "PALADIN" }, { "Thessa", "ROGUE" }, { "Ulvgrim", "WARRIOR" }, { "Rakjin", "SHAMAN" },
    { "Dorthe", "WARLOCK" }, { "Hallbar", "HUNTER" }, { "Nimwe", "DRUID" }, { "Skarn", "ROGUE" },
    { "Ingrith", "PRIEST" }, { "Bolvik", "WARRIOR" }, { "Cinderly", "MAGE" }, { "Mokthar", "WARLOCK" },
    { "Asgeir", "PALADIN" }, { "Liska", "ROGUE" }, { "Torvald", "WARRIOR" }, { "Zanjuba", "SHAMAN" },
    { "Yrsa", "DRUID" }, { "Wendric", "MAGE" }, { "Osmund", "PRIEST" }, { "Gnarltooth", "HUNTER" },
    { "Petra", "WARLOCK" }, { "Hakon", "WARRIOR" }, { "Silja", "PRIEST" }, { "Drubak", "SHAMAN" },
    { "Runolf", "HUNTER" }, { "Maelis", "MAGE" }, { "Krogash", "WARRIOR" },
}
local SIZES = { 10, 20, 40 }

-- Epics to drop. Any that this version of the game doesn't have are left out,
-- and your own gear fills the gap.
local LOOT = { 17076, 18803, 17104, 18816, 18832, 17063, 18821, 19147, 19137, 18814, 18817, 18810, 18824, 18820, 17102, 17107 }

local bar, buttons = nil, {}
ns.pretend = {}

ns.PRETEND_RANKS = { "Guild Master", "Council", "Veteran", "Raider", "Initiate" }
--- A pretend guild rank for everyone: a few high, most low.
function ns.PretendRank(name)
    if name == ns.Me() then return 0 end
    for index, person in ipairs(PEOPLE) do
        if person[1] == name then return index <= 2 and 1 or index <= 7 and 2 or index % 3 == 0 and 4 or 3 end
    end
end

--- You and the pretend raiders, in the same form as a real group.
function ns.PretendGroup()
    local list = { { name = ns.Me(), class = select(2, UnitClass("player")), merc = false, online = true } }
    for _, person in ipairs(ns.pretend) do table.insert(list, person) end
    return list
end

--- A few in the pretend guild who didn't get a place in the raid.
function ns.PretendOutside()
    local list = {}
    for index = #ns.pretend + 1, #PEOPLE do
        if index % 4 ~= 0 and #list < 4 and #ns.pretend > 0 then table.insert(list, { name = PEOPLE[index][1], class = PEOPLE[index][2] }) end
    end
    return list
end

--- Start practising. Returns false if there is something real going on.
local function Begin()
    if ns.live and not ns.IsHost() then
        ns.Print("Only " .. ns.live.host .. " can use the test tools in this test.")
        return false
    end
    if ns.testing then return true end
    if ns.round and ns.round.state ~= "done" then
        ns.Print("There is a real roll going on. Try again after it.")
        return false
    end
    ns.BeginTest()
    ns.Print("Practice mode. Only you see this, and nothing is saved.")
    return true
end

--- Settings that live in your own file. They are put back after a test, also if
--- the game was closed in the middle of it.
local MINE = { "penalty", "seconds", "reserved", "prices" }
local function Copy(value) return type(value) == "table" and CopyTable(value) or value end
function ns.RestoreSettings()
    if not ns.db.before then return end
    for _, key in ipairs(MINE) do ns.db[key] = ns.db.before[key] end
    ns.db.before = nil
end

local offer
--- From here on nothing is real, alone or with others.
function ns.BeginTest()
    ns.testing, ns.testWins, ns.testAccepted = true, {}, {}
    ns.testRole = ns.Solo() and 3 or nil
    ns.db.before = {}
    for _, key in ipairs(MINE) do ns.db.before[key] = Copy(ns.db[key]) end
    offer, ns.offer = ns.offer, nil
    ns.testStore = { book = { streams = {}, outbox = {} }, raids = {}, shift = 0 }
    ns.round, ns.loot, ns.pretend, ns.asked, ns.declined, ns.posted = nil, {}, {}, {}, {}, false
end

--- For tools that only make sense with a pretend raid.
local function OnlyAlone(text)
    if ns.live then ns.Print(text) end
    return not ns.live
end

--- Fill the raid: 10 people, then 20, then 40, then 10 again.
function ns.FillRaid()
    if not Begin() or not OnlyAlone("You are testing with real people, so nobody pretend joins.") then return end
    local size = SIZES[1]
    for _, option in ipairs(SIZES) do
        if #ns.pretend + 1 < option then size = option break end
    end
    ns.pretend = {}
    for index = 1, size - 1 do
        local person = PEOPLE[index]
        ns.pretend[index] = { name = person[1], class = person[2], merc = index % 4 == 0, online = true }
    end
    -- Two have already won something, so the penalty shows.
    for _, index in ipairs({ 1, 8 }) do
        local name = PEOPLE[index][1]
        ns.testWins[name] = ns.testWins[name] or { { tier = 1 } }
    end
    ns.SampleRaid()   -- anyone new joins the running raid now
    ns.Print("Pretend raid of " .. size .. ", every fourth is a merc.")
    ns.Changed()
end

--- Drop three random items.
function ns.DropLoot()
    if not Begin() then return end
    local pool, links, done = {}, {}, false
    for _, id in ipairs(LOOT) do
        if C_Item.DoesItemExistByID(id) then table.insert(pool, id) end
    end
    local function Finish()
        if done or not ns.testing then return end
        done = true
        for _, slot in ipairs({ 16, 5, 1, 11, 7, 8 }) do
            local worn = #links < 3 and GetInventoryItemLink("player", slot)
            if worn then table.insert(links, worn) end
        end
        if #links == 0 then return ns.Print("The game didn't answer about any item. Try again.") end
        for index = 1, math.min(3, #links) do table.insert(ns.loot, { link = links[index] }) end
        ns.ShowLootWindow()
        ns.Changed()
    end
    for _ = 1, math.min(3, #pool) do
        local item = Item:CreateFromItemID(table.remove(pool, math.random(#pool)))
        item:ContinueOnItemLoad(function()
            table.insert(links, item:GetItemLink())
            if #links == 3 then Finish() end
        end)
    end
    -- Don't wait for ever for items the game never sends.
    C_Timer.After(2, Finish)
end

--- One pretend raider rolls or passes.
local function Act(person, round)
    if ns.round ~= round or round.state ~= "rolling" then return end
    local function Roll(max)
        local roll = math.random(1, max)
        print("|cff808080Preview|r |cffffff00" .. RANDOM_ROLL_RESULT:format(person.name, roll, 1, max) .. "|r")
        ns.TakeRoll(person.name, roll, 1, max)
    end
    if round.tied then return Roll(100) end
    if round.rolls[person.name] or round.passed[person.name] then return end
    -- In a big raid most people don't want any given item.
    if math.random() < (#ns.pretend > 10 and 0.65 or 0.3) then
        round.passed[person.name] = true
        ns.Changed()
    else
        round.gear[person.name] = ns.MyGear(round.link)
        Roll(ns.CHOICES[math.random(1, 3)].max)
    end
end

--- Called when a round or a reroll starts: they answer over a few seconds.
function ns.StartPretending()
    local round = ns.round
    if not ns.testing or not round then return end
    for _, person in ipairs(ns.pretend) do
        C_Timer.After(1 + math.random() * 7, function() Act(person, round) end)
    end
end

function ns.EveryoneRolls()
    if not OnlyAlone("They are real people, so they roll themselves.") then return end
    local round = ns.round
    if not ns.testing or not round or round.state ~= "rolling" then return end
    for _, person in ipairs(ns.pretend) do Act(person, round) end
end

--- These two rolled 100 on best in slot, on everybody's screen.
function ns.SetTie(names)
    local round = ns.round
    if not ns.testing or not round or round.state ~= "rolling" then return end
    for _, name in ipairs(names) do
        round.passed[name] = nil
        round.rolls[name] = { roll = 100, tier = 1 }
        round.gear[name] = round.gear[name] or (ns.Solo() and ns.MyGear(round.link)) or nil
    end
    ns.Changed()
end

--- Two raiders without loot tonight both get 100.
function ns.ForceTie()
    local round, names = ns.round, {}
    if not ns.testing or not round or round.state ~= "rolling" or round.tied then return end
    if ns.live and not ns.IsHost() then return end
    for _, person in ipairs(ns.live and ns.Group() or ns.pretend) do
        if #names < 2 and (round.counts[person.name] or 0) == 0 and (round.history[person.name] or 0) == 0 and not (round.debt and round.debt.who[person.name]) then
            table.insert(names, person.name)
        end
    end
    if #names < 2 then return ns.Print("It takes two people who start equal: no loot tonight, no bonus and no debt.") end
    ns.SetTie(names)
    if ns.live then
        ns.Send("SAME", round.id, names[1], names[2])
        ns.Print(names[1] .. " and " .. names[2] .. " both have 100 now. When time is up they roll again.")
    end
end

--- Pretend raiders answer the ready check. Every seventh says no.
function ns.PretendAnswers()
    ns.Print("Everyone gets the game's ready check now. The pretend raid answers it.")
    for index, person in ipairs(ns.pretend) do
        C_Timer.After(0.5 + math.random() * 4, function()
            if ns.testing then ns.AnswerPact(person.name, index % 7 ~= 0) end
        end)
    end
end

function ns.StopTest()
    if not ns.testing then return end
    ns.EndLive()
    ns.testing, ns.testWins, ns.testAccepted, ns.testStore, ns.testRole = nil, nil, nil, nil, nil
    ns.RestoreSettings()
    ns.offer, offer = offer, nil
    ns.round, ns.loot, ns.pretend, ns.asked, ns.declined, ns.posted = nil, {}, {}, {}, {}, false
    ns.Print("The test is over, and everything in it is gone.")
    ns.Changed()
end

--- Time, bosses -----------------------------------------------------------

--- Make sure there is a pretend raid with the clock running.
local function Running()
    if not Begin() then return false end
    if not ns.live and #ns.pretend == 0 then ns.FillRaid() end
    local raid = ns.testStore.raid
    if raid and raid.state == "review" then
        ns.Print("This raid has ended. Approve the points first.")
        return false
    end
    if not raid or raid.state == "approved" then ns.StartRaid() end
    return true
end

--- Move the clock. People who join after this are late.
function ns.SkipTime(seconds)
    if not Running() then return end
    ns.ShiftTime(seconds)
    ns.SampleRaid()
    ns.Changed()
end

--- A whole week passes, between raids, so the decay shows.
function ns.SkipWeek()
    if not Begin() then return end
    local raid = ns.testStore.raid
    if raid and raid.state ~= "approved" then return ns.Print("End the raid and approve the points first. Then a week can pass.") end
    if not ns.State().anchor then return ns.Print("Nobody has any DKP yet. Approve a raid or stock the shop first.") end
    ns.ShiftTime(7 * 24 * 3600)
    ns.ApplyDecay()
    ns.Print("A week later: everyone's DKP shrank by " .. ns.Weights().decay .. "%.")
    ns.OpenPage("LootPactRaid")
    ns.Changed()
end

--- One pretend boss fight, eight to twelve minutes with the walk there.
function ns.PretendBoss(killed)
    if not Running() then return end
    ns.SkipTime(math.random(8, 12) * 60)
    local length = math.random(150, 330)
    local fight = { name = "Practice boss", there = {}, buffs = {}, deaths = {} }
    for _, person in ipairs(ns.Group()) do
        fight.there[person.name] = not ns.IsBenched(person.name)
        fight.buffs[person.name] = { flask = math.random() < 0.7, elixir = math.random() < 0.85, boost = math.random() < 0.5, names = {} }
        fight.deaths[person.name] = (not killed or math.random() < 0.15) and 1 or 0
    end
    local record = ns.CountPull(fight, killed)
    local HEALER = { PRIEST = true, DRUID = true, PALADIN = true }
    local people = {}
    for _, person in ipairs(ns.Group()) do
        local heals, tank = HEALER[person.class], person.class == "WARRIOR" and math.random() < 0.4
        people[person.name] = {
            damage = (heals and math.random(5, 40) or math.random(180, 420)) * length,
            healing = (heals and math.random(180, 380) or math.random(0, 15)) * length,
            taken = (tank and math.random(250, 500) or math.random(15, 70)) * length,
        }
        ns.TakePotions(person.name, math.random(0, 2), not person.merc)
    end
    ns.AddMeter(record, people, length)
    ns.Print(killed and "Boss killed." or "Wipe.")
    ns.OpenPage("LootPactRaid")
    ns.Changed()
end

--- Shop -------------------------------------------------------------------------

-- Old favourites: item, sells how many, for what, buys how many, for what, stop at, stock.
local GOODS = {
    { 13446, 5, 10, 5, 6, 200, 60 }, { 13444, 5, 10, 5, 6, 200, 85 }, { 13510, 1, 40, 0, 0, 0, 12 },
    { 13465, 20, 15, 20, 10, 100, 40 }, { 12360, 1, 30, 1, 20, 20, 3 }, { 14047, 20, 5, 20, 3, 400, 220 },
    { 12808, 1, 25, 1, 15, 10, 0 }, { 8952, 20, 4, 0, 0, 0, 140 },
}

--- Fill the shelves and give everyone some DKP to spend.
function ns.StockShop()
    if not Begin() then return end
    if not ns.live and #ns.pretend == 0 then ns.FillRaid() end
    local added = 0
    for _, g in ipairs(GOODS) do
        if C_Item.DoesItemExistByID(g[1]) then
            ns.SaveItem(g[1], g[2], g[3], math.max(1, g[4]), g[5], g[6], g[7])
            added = added + 1
        end
    end
    for _, person in ipairs(ns.Group()) do ns.Write("D", ns.Full(person.name), 100, "Practice") end
    ns.Print("The shop has " .. added .. " items, and everyone got 100 DKP.")
    ns.OpenPage("LootPactShop")
    ns.Changed()
end

--- Three pretend members buy or sell something.
function ns.PretendOrders()
    if not Begin() or not OnlyAlone("They are real people, so they can order something themselves in the shop.") then return end
    if not next(ns.State().items) then ns.StockShop() end
    local goods = ns.Goods()
    for _ = 1, #goods > 0 and 3 or 0 do
        local person, item = ns.pretend[math.random(#ns.pretend)], goods[math.random(#goods)]
        local id = person.name .. "-" .. math.random(1, 999999)
        if item.buyPrice > 0 and math.random() < 0.4 then
            ns.Answer(person.name, id, "sell", item.id, 1, item.buyLot, item.buyPrice)
        else
            ns.Answer(person.name, id, "buy", item.id, 1, item.sellLot, item.sellPrice)
        end
    end
    ns.OpenPage("LootPactShop")
    ns.Changed()
end

--- Eight raids over four weeks, with loot, so there is a history to look at.
function ns.PastRaids()
    if not Begin() then return end
    local raid = ns.testStore.raid
    if raid and raid.state ~= "approved" then return ns.Print("End the raid and approve the points first.") end
    if not ns.live and #ns.pretend == 0 then ns.FillRaid() end
    local items = {}
    for _, id in ipairs(LOOT) do if C_Item.DoesItemExistByID(id) then table.insert(items, id) end end
    local people = {}
    if ns.live then
        for _, person in ipairs(ns.Group()) do if not person.merc then table.insert(people, person.name) end end
    else
        for _, person in ipairs(ns.People()) do table.insert(people, person.name) end
    end
    for night = 1, 8 do
        ns.ApplyDecay()
        local started, earned, here = ns.Now(), {}, {}
        for index, name in ipairs(people) do
            -- Some come every time, some every now and then.
            local came = math.random() < (name == ns.Me() and 0.9 or 1 - (index % 4) * 0.2)
            local presence = came and (math.random() < 0.1 and "b" or 100) or math.random() < 0.2 and "n"
            if presence then
                table.insert(here, name)
                table.insert(here, presence)
            end
            if came then
                table.insert(earned, name)
                table.insert(earned, math.random(70, 110))
            end
        end
        if #earned > 0 then ns.WriteList("E", { ns.Weights().cap }, earned, 2) end
        ns.WriteList("A", { started, "Practice raid " .. night }, here, 2)
        for _ = 1, #items > 0 and 3 or 0 do
            ns.Write("D", people[math.random(#people)], -math.random(6, 18) * 5, "Loot item:" .. items[math.random(#items)], 1)
        end
        ns.ShiftTime(3 * 24 * 3600)
    end
    ns.Print("Eight raids went by. Look at everyone's record, and at what it does to the rolls.")
    ns.OpenRoster()
    ns.Changed()
end

--- Something on every best in slot list of a few classes.
function ns.FillLists()
    if not Begin() then return end
    if not ns.live and #ns.pretend == 0 then ns.FillRaid() end
    for _, id in ipairs(LOOT) do
        local place = C_Item.DoesItemExistByID(id) and ns.PlaceOf(id)
        if place then
            for class, specs in pairs(ns.SPECS) do
                local spec = math.random(#specs)
                local list = { unpack(ns.List(class, spec, place)) }
                if #list < ns.LIST_LENGTH and math.random() < 0.6 then
                    table.insert(list, id)
                    ns.SetList(class, spec, place, list)
                end
            end
        end
    end
    ns.Print("The lists have some random items now. Real lists are up to your officers.")
    ns.OpenPage("LootPactLists")
    ns.Changed()
end

--- Two pretend members wait on the bench, and a third never came.
function ns.PretendBench()
    if not OnlyAlone("Bench real people on the raid page: every name there has a Bench button.") then return end
    if not Running() then return end
    for index, person in ipairs(ns.PretendOutside()) do
        if index <= 2 then ns.SetBench(person.name, person.class, true)
        elseif index == 3 then ns.SetNoShow(person.name, person.class, true) end
    end
    ns.OpenPage("LootPactRaid")
    ns.Changed()
end

--- See the addon as another rank would: Leader, Officer, Helper, Member.
function ns.NextRole()
    if not Begin() then return end
    ns.testRole = ((ns.testRole or 3) + 3) % 4
    ns.Print("You now see what a " .. ns.RANKS[ns.testRole] .. " sees.")
    ns.Changed()
end

--- /pact test: everything at once.
function ns.StartTest()
    if not Begin() then return end
    if not ns.live and #ns.pretend == 0 then ns.FillRaid() end
    if #ns.loot == 0 then ns.DropLoot() end
    bar:Show()
end

local function Draw()
    if not bar:IsShown() then return end
    local round = ns.round
    local rolling = ns.testing and round and round.state == "rolling" or false
    bar.status:SetText(ns.testing and (ns.live and (ns.IsHost() and ns.TestersText() or ns.TestText()) or (#ns.pretend + 1) .. " in the raid") .. ", " .. #ns.loot .. " items waiting, "
        .. (ns.testStore.raid and ns.testStore.raid.state == "running" and ns.Clock(ns.testStore.raid.seconds) .. " on the clock" or "clock not running")
        or "Nothing pretend yet. Press any button to begin.")
    buttons.roll:Style(rolling and #ns.pretend > 0)
    buttons.tie:Style(rolling and not round.tied and (ns.live and ns.IsHost() or #ns.pretend > 3) or false)
    buttons.live.label:SetText(ns.IsHost() and "Invite again" or "Test with group")
    buttons.live:Style(IsInGroup() and (not ns.live or ns.IsHost()) or false)
    for _, name in ipairs({ "fill", "orders", "bench" }) do buttons[name]:Style(not ns.live) end
    buttons.as.label:SetText("As " .. ns.RANKS[ns.testRole or 3])
    buttons.stop:Style(ns.testing or false, false, true)
end

function ns.CreatePracticeBar()
    bar = CreateFrame("Frame", "LootPactPractice", UIParent)
    bar:SetSize(1336, 166)
    bar:SetScale(ns.db.scale)
    bar:SetPoint("TOP", LootPactLoot, "BOTTOM", 0, 4)
    bar:SetFrameStrata("HIGH")
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:Hide()
    ns.Fill(bar, "BACKGROUND", 0.05, 0.045, 0.06, 0.94):SetAllPoints()
    ns.Border(bar, 2, 0.6, 0.44, 0.18)
    local title = ns.Text(bar, 16, ns.GOLD, true)
    title:SetPoint("TOPLEFT", 18, -11)
    title:SetText("Test tools")
    bar.status = ns.Text(bar, 15, ns.DIM)
    bar.status:SetPoint("TOPLEFT", 138, -12)

    for row, line in ipairs({
        {
            { "fill", 134, "Fill raid", nil, ns.FillRaid },
            { "loot", 168, "Drop 3 items", nil, ns.DropLoot },
            { "roll", 188, "Everyone rolls", nil, ns.EveryoneRolls },
            { "tie", 154, "Force a tie", nil, ns.ForceTie },
            { "shop", 154, "Stock shop", nil, ns.StockShop },
            { "orders", 128, "3 orders", nil, ns.PretendOrders },
            { "past", 160, "Past raids", nil, ns.PastRaids },
            { "lists", 146, "Fill lists", nil, ns.FillLists },
        }, {
            { "live", 236, "Test with group", nil, ns.StartLive },
            { "kill", 160, "Kill boss", "dragon", function() ns.PretendBoss(true) end },
            { "wipe", 124, "Wipe", "skull", function() ns.PretendBoss(false) end },
            { "half", 154, "+30 min", "hourglass", function() ns.SkipTime(1800) end },
            { "week", 120, "+1 week", nil, ns.SkipWeek },
            { "bench", 120, "Bench 2", nil, ns.PretendBench },
            { "as", 170, "As Leader", nil, ns.NextRole },
            { "stop", 140, "Stop test", nil, ns.StopTest },
        },
    }) do
        local x = 14
        for _, info in ipairs(line) do
            local button = ns.Button(bar, info[2], info[3], info[4], function() info[5]() end)
            button:SetPoint("TOPLEFT", x, -38 - (row - 1) * 62)
            buttons[info[1]] = button
            if info[1] == "live" then button.tip = "Everyone in your group who has this addon is asked to join. They roll, buy and get DKP like in a real raid, but all of it is gone when you press Stop test." end
            x = x + info[2] + 11
        end
    end

    local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
    close:SetSize(30, 30)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() bar:Hide() end)
    -- Make room below the windows, unless you have moved them yourself.
    bar:SetScript("OnShow", function()
        if not ns.dragged then ns.PlacePages(0, 84) end
        Draw()
    end)
    bar:SetScript("OnHide", function()
        if not ns.dragged then ns.PlacePages(0, 0) end
    end)
    ns.Watch(Draw)
end

function ns.TogglePracticeBar()
    bar:SetShown(not bar:IsShown())
    if bar:IsShown() then ns.ShowLootWindow() end
end
