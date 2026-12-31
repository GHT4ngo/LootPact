-- "Spoils of battle": the item, what you wear, the four choices and the standing.

local _, ns = ...

local ROWS, ROW_HEIGHT, RIGHT, WIDTH = 5, 66, 476, 822
local window, item, right, rows = nil, {}, {}, {}
local offset = 0

--- What to show: the running round, or the leader's next item.
local function Current()
    local round = ns.round
    if round and round.state ~= "done" then return round.link, round end
    if ns.loot[1] and ns.IsLeader() and ns.Can("loot") then return ns.loot[1].link, nil end
    if round then return round.link, round end
end

local function Person(name)
    return ns.Member(name) or { name = name }
end

local function BuildItem()
    local sheet = ns.Parchment(window)
    item.icon = ns.ItemIcon(sheet, 112)
    item.icon:SetPoint("TOP", 0, -30)
    item.Halo = ns.Halo(sheet, item.icon, 250)
    item.Stamp = ns.Stamp(sheet, 6, -462)
    item.name = ns.Text(sheet, 22, ns.INK, true)
    item.name:SetPoint("TOP", 0, -154)
    item.name:SetWidth(330)
    item.kind = ns.Text(sheet, 17, ns.INK)
    item.kind:SetPoint("TOP", item.name, "BOTTOM", 0, -6)

    -- Is it good for you? Click it to compare for another spec.
    local verdict = CreateFrame("Button", nil, sheet)
    verdict:SetSize(330, 62)
    verdict:SetPoint("TOP", 0, -222)
    verdict.back = ns.Fill(verdict, "BACKGROUND", 1, 1, 1)
    verdict.back:SetAllPoints()
    verdict.big = ns.Text(verdict, 22, { 1, 1, 1 }, true)
    verdict.big:SetPoint("TOP", 0, -8)
    verdict.small = ns.Text(verdict, 14, { 1, 1, 1 })
    verdict.small:SetPoint("BOTTOM", 0, 8)
    verdict:SetScript("OnClick", function() ns.NextSpec() end)
    verdict:SetScript("OnEnter", function(self)
        local class, spec = ns.MySpec()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Compared for " .. (spec and ns.SPECS[class][spec] .. " " or "") .. ns.ClassName(class))
        GameTooltip:AddLine("This adds up what each stat is worth to your spec. Special effects like \"chance on hit\" aren't counted.", 1, 1, 1, true)
        GameTooltip:AddLine("Click to change spec", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    verdict:SetScript("OnLeave", function() GameTooltip:Hide() end)
    item.verdict = verdict

    local heading = ns.Text(sheet, 19, ns.RED_INK, true)
    heading:SetPoint("TOPLEFT", 32, -294)
    heading:SetText("You wear now")
    item.worn = {}
    for index = 1, 2 do
        local icon = ns.ItemIcon(sheet, 42)
        icon:SetPoint("TOPLEFT", 32, -322 - (index - 1) * 48)
        icon.text = ns.Text(sheet, 15, ns.INK)
        icon.text:SetPoint("LEFT", icon, "RIGHT", 12, 0)
        icon.text:SetWidth(270)
        icon.text:SetJustifyH("LEFT")
        item.worn[index] = icon
    end
    item.nothing = ns.Text(sheet, 16, ns.INK)
    item.nothing:SetPoint("TOPLEFT", 32, -328)
    item.stats = {}
    for index = 1, 5 do
        local left, value = ns.Text(sheet, 17, ns.INK), ns.Text(sheet, 17, ns.INK)
        left:SetPoint("TOPLEFT", 32, -424 - (index - 1) * 24)
        value:SetPoint("TOPRIGHT", -32, -424 - (index - 1) * 24)
        item.stats[index] = { left = left, value = value }
    end
    local line = ns.Fill(sheet, "ARTWORK", 0.48, 0.29, 0.1, 0.5)
    line:SetSize(328, 2)
    line:SetPoint("TOP", 0, -552)
    item.priceLabel = ns.Text(sheet, 17, ns.INK)
    item.priceLabel:SetPoint("TOPLEFT", 32, -566)
    item.priceLabel:SetText("Price for guild members")
    item.price = ns.Text(sheet, 20, ns.RED_INK, true)
    item.price:SetPoint("TOPRIGHT", -32, -564)
    item.offspec = ns.Text(sheet, 15, ns.INK)
    item.offspec:SetPoint("TOPLEFT", 32, -592)
    item.list = ns.Text(sheet, 15, ns.RED_INK)
    item.list:SetPoint("TOPLEFT", 32, -614)
end

local function Column(row, x, width, size, title)
    local text = ns.Text(row, size, nil, title)
    text:SetPoint("RIGHT", row, "LEFT", x + width, 0)
    text:SetWidth(width)
    text:SetJustifyH("RIGHT")
    return text
end

local function BuildStanding()
    local panel = ns.Panel(window, WIDTH, 456)
    panel:SetPoint("TOPLEFT", RIGHT, -234)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta ns.Changed() end)
    for _, head in ipairs({ { "Name", 58 }, { "Choice", 330 }, { "Roll", 516 }, { "+ / -", 580 }, { "Total", 668 }, { "Wears", 744 } }) do
        local text = ns.Text(panel, 15, ns.GOLD)
        text:SetPoint("TOPLEFT", head[2], -14)
        text:SetText(head[1])
    end
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 14, -38 - (index - 1) * (ROW_HEIGHT + 8))
        row.place = ns.Text(row, 20, { 1, 0.91, 0.69 }, true)
        row.place:SetPoint("LEFT", 18, 0)
        row.name:SetPoint("TOPLEFT", 46, -11)
        row.note:SetPoint("BOTTOMLEFT", 46, 10)
        row.choice = ns.Text(row, 18)
        row.list = ns.Text(row, 13)
        row.list:SetPoint("BOTTOMLEFT", 316, 11)
        row.roll = Column(row, 460, 80, 20)
        row.change = Column(row, 544, 70, 20)
        row.total = Column(row, 620, 78, 26, true)
        row.worn = {}
        for slot = 1, 2 do
            row.worn[slot] = ns.ItemIcon(row, 38)
            row.worn[slot]:SetPoint("RIGHT", -8 - (slot - 1) * 42, 0)
        end
        row:SetScript("OnClick", function()
            local round = ns.round
            if row.person and round and round.state == "closed" and round.leader == ns.Me() then
                window.pick = row.person
                ns.Changed()
            end
        end)
        rows[index] = row
    end
    right.empty = ns.Text(panel, 19, ns.DIM)
    right.empty:SetPoint("CENTER", 0, 20)
    right.empty:SetWidth(620)
    right.foot = ns.Text(panel, 15, ns.DIM)
    right.foot:SetPoint("BOTTOMLEFT", 18, 14)
end

local function BuildControls()
    local x = RIGHT
    right.choices = {}
    for tier, width in ipairs({ 238, 196, 196 }) do
        local choice = ns.CHOICES[tier]
        local button = ns.Button(window, width, choice.name, choice.key, function() ns.Choose(tier) end)
        button:SetPoint("TOPLEFT", x, -122)
        button.tip = "The same as typing /roll " .. choice.max .. " yourself. Everyone sees your roll in chat."
        right.choices[tier] = button
        x = x + width + 10
    end
    right.pass = ns.Button(window, 126, "Pass", nil, function() ns.Pass() end)
    right.pass:SetPoint("TOPLEFT", x, -122)

    local track = ns.Panel(window, WIDTH, 24)
    track:SetPoint("TOPLEFT", RIGHT, -194)
    right.bar = CreateFrame("StatusBar", nil, track)
    right.bar:SetPoint("TOPLEFT", 3, -3)
    right.bar:SetPoint("BOTTOMRIGHT", -3, 3)
    right.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    right.bar:GetStatusBarTexture():SetGradient("VERTICAL", ns.asylum and CreateColor(0.03, 0.30, 0.06, 1) or CreateColor(0.62, 0.2, 0.03, 1),
        ns.asylum and CreateColor(0.55, 1, 0.42, 1) or CreateColor(1, 0.72, 0.25, 1))
    right.bar:SetMinMaxValues(0, 1)
    right.time = ns.Text(right.bar, 15)
    right.time:SetPoint("RIGHT", -8, 0)

    right.next = ns.Text(window, 19, ns.GOLD, true)
    right.next:SetPoint("TOPLEFT", RIGHT + 2, -726)
    right.next:SetText("Next")
    right.upcoming = {}
    for index = 1, 5 do
        right.upcoming[index] = ns.ItemIcon(window, 48)
        right.upcoming[index]:SetPoint("TOPLEFT", RIGHT + 66 + (index - 1) * 56, -713)
    end
    right.skip = ns.Button(window, 118, "Skip", nil, function() window.pick = nil ns.SkipItem() end)
    right.skip:SetPoint("TOPRIGHT", window, "TOPLEFT", RIGHT + WIDTH - 306, -708)
    right.main = ns.Button(window, 296, "", "award", function() window.action() end)
    right.main:SetPoint("TOPRIGHT", window, "TOPLEFT", RIGHT + WIDTH, -708)
end

local function DrawItem(link, round)
    item.icon:SetItem(link)
    local name, _, quality, level, _, _, kind, _, slot = C_Item.GetItemInfo(link)
    item.name:SetText(name or "Loading...")
    local r, g, b = C_Item.GetItemQualityColor(quality or 1)
    item.Halo(r, g, b)
    local big, small, tone = ns.Verdict(link)
    item.verdict:SetShown(big ~= nil)
    if big then
        item.verdict.big:SetText(big)
        item.verdict.small:SetText(small)
        local colour = tone == "good" and { 0.07, 0.34, 0.06 } or tone == "bad" and { 0.42, 0.06, 0.06 } or { 0.22, 0.22, 0.20 }
        item.verdict.back:SetVertexColor(colour[1], colour[2], colour[3], 0.92)
    end
    item.Stamp(round ~= nil and round.winner ~= nil)
    -- Quality colours are made for dark backgrounds; ink needs to be darker.
    item.name:SetTextColor(r * 0.5, g * 0.42, b * 0.6)
    level = C_Item.GetDetailedItemLevelInfo(link) or level
    local place = slot and slot ~= "" and _G[slot] or kind
    item.kind:SetText(level and ((place or "Item") .. ", item level " .. level) or "")

    local worn, canWear = ns.MyGear(link), ns.SlotsFor(link) ~= nil
    for index, icon in ipairs(item.worn) do
        icon:SetItem(worn[index])
        icon.text:SetText("")
        if worn[index] then
            local wornName = C_Item.GetItemInfo(worn[index]) or "Loading..."
            icon.text:SetText(wornName .. "\nItem level " .. (C_Item.GetDetailedItemLevelInfo(worn[index]) or "?"))
        end
    end
    item.nothing:SetText(worn[1] and "" or canWear and "Nothing in that slot" or "This item isn't worn")
    local change = canWear and ns.CompareStats(link, worn[1]) or {}
    for index, line in ipairs(item.stats) do
        local stat = change[index]
        line.left:SetText(stat and stat.name or "")
        line.value:SetText(stat and ((stat.amount > 0 and "+" or "") .. math.floor(stat.amount * 10 + 0.5) / 10) or "")
        if stat then
            if stat.amount > 0 then line.value:SetTextColor(0.13, 0.4, 0.05) else line.value:SetTextColor(0.64, 0.12, 0.05) end
        end
    end
    local price = round and round.price or ns.ItemPrice(link)
    item.price:SetText(price and price .. " DKP" or "...")
    item.offspec:SetText(price and "Off spec: " .. ns.PriceFor(price, 3) .. " DKP. Mercs pay nothing." or "")
    item.list:SetText((ns.ListText(select(2, UnitClass("player")), link)) or "")
end

local function DrawStanding(round)
    local standing = round and ns.Standing() or {}
    if round and round.state == "closed" and standing[1] then
        if not (window.pick and round.rolls[window.pick]) then window.pick = standing[1].name end
    else
        window.pick = nil
    end
    offset = math.max(0, math.min(offset, #standing - ROWS))
    for index, row in ipairs(rows) do
        local entry = standing[index + offset]
        row:SetShown(entry ~= nil)
        row.person = entry and entry.name
        if entry then
            local person = Person(entry.name)
            row:SetPerson(entry.name, person.class, person.merc)
            row.place:SetText(index + offset)
            row.note:SetText((entry.won == 0 and "No loot tonight" or entry.won == 1 and "1 item tonight" or entry.won .. " items tonight")
                .. (entry.history ~= 0 and ", history " .. (entry.history > 0 and "+" or "") .. entry.history or "")
                .. ((entry.owes > 0 or entry.broke) and (entry.broke and ", can't afford it" or ", in debt") or ""))
            if round.tied and round.tied[entry.name] then
                row.note:SetText(round.rerolled[entry.name] and "Rerolled " .. entry.again % 101 or "Tied, rolling again")
            end
            local choice = ns.CHOICES[entry.tier]
            row.choice:SetText(choice.name)
            row.choice:SetTextColor(unpack(choice.colour))
            -- What the best in slot lists say about it. Only a help: you decide.
            local text, colour, short = ns.ListText(person.class, round.link, entry.tier == 1)
            local gain = round.gain[entry.name]
            if gain then
                short = (short and short .. ", " or "") .. (gain > 0 and "+" or "") .. gain .. "%"
                text, colour = text or short, colour or (gain > 0 and ns.GOOD or ns.BAD)
            end
            row.list:SetText(short or "")
            if text then row.list:SetTextColor(unpack(colour)) end
            row.choice:ClearAllPoints()
            row.choice:SetPoint("LEFT", 316, text and 10 or 0)
            row.roll:SetText(entry.roll)
            row.change:SetText((entry.change > 0 and "+" or "") .. entry.change)
            row.change:SetTextColor(unpack(entry.change < 0 and ns.BAD or entry.change > 0 and ns.GOOD or ns.DIM))
            row.total:SetText(entry.total)
            for slot, icon in ipairs(row.worn) do icon:SetItem((round.gear[entry.name] or {})[slot]) end
            local marked = round.winner == entry.name or window.pick == entry.name
                or (round.state == "rolling" and index + offset == 1)
            if marked then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
        end
    end
    local passed = 0
    for _ in pairs(round and round.passed or {}) do passed = passed + 1 end
    right.empty:SetText(#standing > 0 and "" or round and round.state ~= "rolling" and "Nobody rolled."
        or round and "Waiting for the first roll. You can press a button, or type /roll 100, 99 or 98."
        or "Ready when you are.")
    right.foot:SetText(round and (#standing .. " rolled, " .. passed .. " passed" .. (#standing > ROWS and ". Scroll for more." or "")) or "")
    return standing
end

local function Main(label, enabled, action)
    right.main.label:SetText(label)
    right.main:Style(enabled)
    window.action = action
    right.main:Show()
end

local function DrawControls(link, round, standing)
    local me = ns.Me()
    local mine = round and round.rolls[me]
    local open = ns.CanRoll()
    for tier, button in ipairs(right.choices) do
        button.label:SetText(round and round.tied and tier == 1 and "Roll again" or ns.CHOICES[tier].name)
        button:Style(open and not (round.tied and tier > 1), mine and mine.tier == tier or false)
    end
    right.pass:Style(open and not round.tied and not round.passed[me], round and round.passed[me] or false, true)

    local leading = ns.IsLeader() and ns.Can("loot")
    local upcoming = leading and #ns.loot - 1 or 0
    right.next:SetShown(upcoming > 0)
    for index, icon in ipairs(right.upcoming) do icon:SetItem(leading and ns.loot[index + 1] and ns.loot[index + 1].link or nil) end
    right.skip:SetShown(leading and ns.loot[1] ~= nil and (not round or round.state == "closed"))
    right.skip:Style(true, false, true)

    if leading and not round then
        Main("Start rolling", true, function() ns.StartRound() end)
    elseif leading and round.leader == me and round.state == "rolling" then
        Main("Stop rolling", #standing > 0, function() ns.CloseEarly() end)
    elseif leading and round.leader == me and round.state == "closed" and window.pick then
        local pick = window.pick
        Main("Award to " .. ns.First(pick), true, function()
            if ns.testing then return ns.Award(pick) end
            StaticPopup_Show("LOOTPACT_AWARD", round.link, pick, pick)
        end)
    else
        right.main:Hide()
    end

    local leader = round and round.leader ~= me and "Loot by " .. round.leader or nil
    local count = ns.testing and "Practice, only you see this" or leader
        or (#ns.loot > 1 and #ns.loot .. " items left" or "Last item")
    if round and round.winner then count = round.winner .. " won this" end
    window.subtitle:SetText(count)
end

local function Draw()
    if not window:IsShown() then return end
    local link, round = Current()
    if not link then
        window.title:SetText(ns.SignName("LootPactLoot", "No loot yet"))
        window.subtitle:SetText("Open a boss with master loot, or use /pact add")
    else
        window.title:SetText(ns.SignName("LootPactLoot", "Spoils of battle"))
        DrawItem(link, round)
    end
    window.sheet:SetShown(link ~= nil)
    local standing = DrawStanding(round)
    DrawControls(link, round, standing)
    if not link then
        right.main:Hide()
        right.empty:SetText("Nothing to roll for. Type /pact dev for the test tools.")
    end
end

function ns.CreateLootWindow()
    StaticPopupDialogs.LOOTPACT_AWARD = {
        text = "Give %s to %s?\nThis can't be undone.", button1 = YES, button2 = NO,
        OnAccept = function(_, name) ns.Award(name) end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    window = ns.Window("LootPactLoot", "Spoils of battle")
    window.Where = function()
        local state = ns.round and ns.round.state or ns.loot[1] and "ready" or "empty"
        return state, ({ rolling = "while rolling", closed = "after rolling", done = "item handed out", ready = "before rolling", empty = "no loot" })[state]
    end
    BuildItem()
    window.sheet = item.icon:GetParent()
    BuildControls()
    BuildStanding()
    window:SetScript("OnUpdate", function()
        local round = ns.round
        local rolling = round and round.state == "rolling"
        local left = rolling and ns.TimeLeft() or 0
        right.bar:SetValue(rolling and left / round.seconds or 0)
        -- The last seconds tick, but only for those who haven't chosen yet.
        local second = rolling and math.ceil(left) or 0
        if second ~= window.second then
            window.second = second
            if second > 0 and second <= 5 and ns.CanRoll() then ns.Sound("tick") end
        end
        right.time:SetText(rolling and math.ceil(left) .. " seconds" or "")
    end)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
    ns.On("GET_ITEM_INFO_RECEIVED", Draw)
end

function ns.ShowLootWindow() ns.OpenPage("LootPactLoot") end
