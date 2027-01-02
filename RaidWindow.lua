-- "Raid chronicle": the night so far, who earned what, and approving it.

local _, ns = ...

local ROWS, LEFT, WIDTH = 6, 62, 1236
local window, rows, chips, offset, back = nil, {}, {}, 0, 0
local view, sortBy, fightIndex, tabs, heads = "raid", "dps", 0, {}, {}     -- fight 0 is all bosses together

-- Column heads, where each column ends, and what it means.
local COLUMNS = {
    raid = {
        { "Time", 500, "Hours in the raid, the bench included." },
        { "Flask", 584, "Boss pulls with a flask, of the pulls where their buffs could be read." },
        { "Elixir", 668, "Boss pulls with at least one elixir." },
        { "Boosts", 758, "Boss pulls with another boost: scrolls, juju, Zanza, Blasted Lands and world buffs. Weapon oils and stones can't be seen on others." },
        { "Potions", 856, "Healing and mana potions drunk in boss fights. A + means at least that many: they don't have the addon, so only healing potions can be seen." },
        { "Deaths", 944, "Deaths in boss fights." },
        { "Earned", 1074, "DKP for this raid. Point at someone to see how it adds up." },
        { "DKP", 1200, "What they have in total." },
    },
    numbers = {
        { "DPS", 600, "Damage per second in boss fights.", "dps" },
        { "Healing per sec", 780, "Healing per second in boss fights.", "hps" },
        { "Damage taken", 960, "All damage taken in boss fights.", "taken" },
        { "Taken per sec", 1100, "Damage taken per second. High is normal for tanks.", "tps" },
        { "Deaths", 1200, "Deaths in boss fights, the whole night.", "deaths" },
    },
    addons = { { "Raid Council", 590, "Everyone in the guild. Without it you can still roll, but you don't see DKP, the shop or the standing. Mercs don't need it." } },
}

for number, helper in ipairs(ns.HELPERS) do
    COLUMNS.addons[number + 1] = { helper.name, 590 + number * 203, helper.what .. " For: " .. helper.who:sub(1, 1):lower() .. helper.who:sub(2) .. "." }
end

--- The raid on screen: tonight's, or one from before.
local function Shown()
    local store = ns.Store()
    local tonight = store.raid
    if back == 0 then return tonight or store.raids[#store.raids] end
    local last = #store.raids - ((tonight and tonight.state == "approved" or not tonight) and 1 or 0)
    back = math.min(back, math.max(0, last))
    return back == 0 and Shown() or store.raids[last - back + 1]
end

local function Short(number)
    if number >= 1000000 then return ("%.1fm"):format(number / 1000000) end
    if number >= 10000 then return ("%.0fk"):format(number / 1000) end
    if number >= 1000 then return ("%.1fk"):format(number / 1000) end
    return ("%.0f"):format(number)
end

local function Explain(row)
    local member, raid = row.member, row.raid
    if not member then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(member.name)
    if member.merc then
        GameTooltip:AddLine("Mercs earn no DKP and pay none.", 0.8, 0.8, 0.8)
    else
        local total, lines = ns.Earned(member, raid, ns.Weights())
        for _, line in ipairs(lines) do
            local good = line.amount > 0
            GameTooltip:AddDoubleLine(line.label, (good and "+" or "") .. line.amount, 0.9, 0.86, 0.76,
                good and 0.5 or 1, good and 0.87 or 0.48, good and 0.32 or 0.36)
        end
        GameTooltip:AddDoubleLine("Earned", member.earned or total, 1, 0.82, 0, 1, 1, 1)
        for _, win in ipairs(raid.loot) do
            if win.name == member.name then GameTooltip:AddDoubleLine(win.item, "-" .. win.price, 1, 1, 1, 1, 0.48, 0.36) end
        end
        if raid.state ~= "approved" then GameTooltip:AddLine("Click to correct", 0.6, 0.6, 0.6) end
    end
    if member.seen and next(member.seen) then
        local names = {}
        for name in pairs(member.seen) do table.insert(names, name) end
        table.sort(names)
        GameTooltip:AddLine("Seen: " .. table.concat(names, ", ", 1, math.min(#names, 12)), 0.62, 0.73, 0.89, true)
    end
    GameTooltip:Show()
end

local function Share(text, count, of)
    text:SetText(of > 0 and count .. "/" .. of or "-")
    text:SetTextColor(unpack(of == 0 and ns.DIM or count == of and ns.GOOD or ns.BAD))
end

local function DrawRaid(raid, list)
    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        if entry then
            local member, cells = entry.member, row.cells.raid
            row.note:SetText(member.bench and "On the bench" or member.noShow and "Didn't show up" or raid.leader == entry.name and "Raid leader"
                or raid.looter == entry.name and "Loot leader" or member.late and "Came late"
                or raid.state ~= "running" and not member.stayed and "Left early" or "On time")
            cells[1]:SetText(ns.Clock(member.seconds + (member.benched or 0)))
            row.sit:SetShown(ns.IsLeader() and ns.Can("raid") and back == 0 and raid.state == "running")
            row.sit.label:SetText(member.bench and "Call in" or "Bench")
            row.sit:Mark(member.bench ~= nil)
            Share(cells[2], member.flask, member.flaskOf)
            Share(cells[3], member.elixir or 0, member.flaskOf)
            Share(cells[4], member.boost or 0, member.flaskOf)
            -- Boosts are a bonus, so missing one isn't marked red.
            if member.flaskOf > 0 and (member.boost or 0) < member.flaskOf then cells[4]:SetTextColor(unpack(ns.CREAM)) end
            cells[5]:SetText((member.potions or 0) .. (member.guessed and "+" or ""))
            cells[6]:SetText(member.deaths)
            cells[7]:SetText(member.merc and "-" or (entry.earned >= 0 and "+" or "") .. entry.earned)
            cells[8]:SetText(member.merc and "-" or member.after or ns.Balance(entry.name))
        end
    end
end

--- Everyone's numbers for one fight, or for the whole night.
local function Numbers(raid, list)
    local fight = raid and raid.fights and raid.fights[fightIndex]
    for _, entry in ipairs(list) do
        local member = entry.member
        local from = fight and (fight.people or {})[entry.name] or not fight and member or {}
        local seconds = fight and fight.seconds or not fight and member.fought or 0
        local function Per(amount) return seconds > 0 and (amount or 0) / seconds or 0 end
        entry.dps, entry.hps, entry.tps = Per(from.damage), Per(from.healing), Per(from.taken)
        entry.taken, entry.deaths, entry.any = from.taken or 0, member.deaths, seconds > 0 and from.damage ~= nil
    end
    table.sort(list, function(a, b)
        if a[sortBy] ~= b[sortBy] then return a[sortBy] > b[sortBy] end
        return a.name < b.name
    end)
end

local function DrawNumbers(list)
    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        if entry then
            row.note:SetText(entry.any and "Number " .. index + offset or "No numbers")
            for number, column in ipairs(COLUMNS.numbers) do
                local cell, value = row.cells.numbers[number], entry[column[4]]
                cell:SetText(column[4] ~= "deaths" and not entry.any and "-" or Short(value))
                cell:SetTextColor(unpack(column[4] == sortBy and { 1, 0.91, 0.69 } or ns.CREAM))
            end
        end
    end
end

local TONES = { good = ns.GOOD, bad = ns.BAD, dim = ns.DIM }
local function DrawAddons(list)
    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        if entry then
            row.note:SetText(entry.name == ns.Me() and "You" or not entry.online and "Offline" or entry.wrong == 0 and "All good"
                or entry.wrong == 1 and "1 thing to fix" or entry.wrong .. " things to fix")
            for number, cell in ipairs(row.cells.addons) do
                cell:SetText(entry.cells[number][1])
                cell:SetTextColor(unpack(TONES[entry.cells[number][2]]))
            end
        end
    end
end

local function Draw()
    if not window:IsShown() then return end
    local raid = Shown()
    local store = ns.Store()
    local list, weights = {}, ns.Weights()
    local checking = view == "addons"
    if checking then list = ns.CheckAddons() end
    for name, member in pairs(not checking and raid and raid.members or {}) do
        if view == "raid" or (member.kills + member.wipes) > 0 then
            table.insert(list, { name = name, member = member, earned = member.earned or ns.Earned(member, raid, weights) })
        end
    end
    local fights = raid and raid.fights or {}
    if fightIndex > #fights then fightIndex = 0 end
    if view == "raid" then
        table.sort(list, function(a, b)
            if a.member.merc ~= b.member.merc then return not a.member.merc end
            if a.earned ~= b.earned then return a.earned > b.earned end
            return a.name < b.name
        end)
    elseif not checking then
        Numbers(raid, list)
    end
    offset = math.max(0, math.min(offset, #list - ROWS))

    window.subtitle:SetText(not raid and "Press Start raid when everyone is in"
        or raid.zone .. (raid.group and ", group " .. raid.group or "") .. ", " .. date("%d %b %H:%M", raid.started) .. (raid.state == "running" and ", running" or ""))
    chips[1]:Set((raid and raid.kills or 0) .. " killed", "bosses")
    chips[2]:Set((raid and raid.wipes or 0) .. " wiped", "failed tries")
    chips[3]:Set(ns.Clock(raid and raid.seconds or 0), "hours in the raid")
    chips[4]:Set((raid and #raid.loot or 0) .. " items", "handed out")
    for _, chip in ipairs(chips) do chip:Plain(checking) end
    if checking then
        window.subtitle:SetText(ns.testing and ns.TestText() or IsInGroup() and "Who has the addons that make everything work" or "Only you, until you join a group")
        for number, chip in ipairs(chips) do
            local good, all = 0, 0
            for _, entry in ipairs(list) do
                local tone = entry.cells[number][2]
                if tone ~= "dim" then all, good = all + 1, good + (tone == "good" and 1 or 0) end
            end
            chip:Set(good .. " of " .. all, COLUMNS.addons[number][1])
        end
    end
    for name, tab in pairs(tabs) do tab:Style(true, name == view, name ~= view) end
    for name, group in pairs(heads) do
        for number, head in ipairs(group) do
            head:SetShown(name == view)
            head.text:SetTextColor(unpack(name == "numbers" and COLUMNS.numbers[number][4] == sortBy and { 1, 0.95, 0.8 } or ns.GOLD))
        end
    end
    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        row:SetShown(entry ~= nil)
        row.member, row.raid = entry and entry.member, raid
        local person = entry and (entry.member or entry)
        if entry then row:SetPerson(entry.name, person.class, person.merc) end
        for name, cells in pairs(row.cells) do
            for _, cell in ipairs(cells) do cell:SetShown(name == view) end
        end
    end
    if checking then DrawAddons(list) elseif view == "raid" then DrawRaid(raid, list) else DrawNumbers(list) end
    window.picker:SetShown(view == "numbers" and #fights > 0)
    local fight = fights[fightIndex]
    window.fight:SetText(not fight and "All boss fights" or fightIndex .. ". " .. fight.name .. (fight.killed and ", killed" or ", wipe")
        .. (fight.seconds and ", " .. ns.Clock(fight.seconds * 60) or ""))
    window.empty:SetText(#list > 0 and "" or not raid and "No raid yet. Start one here, or try it with /pact dev."
        or view == "numbers" and "No boss fights yet. The numbers come after the first one." or "")
    window.foot:SetText(#list > ROWS and #list .. " raiders. Scroll for more." or #list .. " raiders")

    local leading, tonight = ns.IsLeader() and ns.Can("raid"), store.raid
    local state = back == 0 and (tonight and tonight.state or "none") or "old"
    local label, action = nil, nil
    if state == "none" or state == "approved" then label, action = "Start raid", ns.StartRaid
    elseif state == "running" then label, action = "End raid", ns.EndRaid
    elseif state == "review" then label, action = "Approve points", ns.ApproveRaid end
    window.main:SetShown(leading and label ~= nil)
    window.action = action
    window.main.label:SetText(label or "")
    window.earlier:Style(#store.raids > (tonight and tonight.state == "approved" and 1 or 0) or back > 0, false, true)
    window.earlier.label:SetText(back > 0 and "Even earlier" or "Earlier raids")
    window.tonight:SetShown(back > 0)
    window.tonight:Style(true, false, true)
    window.group:SetShown(leading and state ~= "old")
    window.group:Style(true, false, true)
    window.group.label:SetText("For: " .. ns.GroupText(ns.RaidGroup()))
    window.bench:SetShown(leading and state ~= "old")
    window.throw:SetShown(back == 0 and state == "review" and ns.Can("raid"))
    window.throw:Style(true, false, true)
    window.bench:Style(true, false, true)
    window.again:SetShown(checking)
    window.again:Style(true, false, true)
    window.tell:SetShown(checking and ns.IsLeader())
    if checking then
        for _, button in ipairs({ window.earlier, window.tonight, window.group, window.bench, window.main, window.throw }) do button:Hide() end
    else
        window.earlier:Show()
    end
end

--- Straight to the addon check.
function ns.OpenAddons()
    view, offset = "addons", 0
    ns.OpenPage("LootPactRaid")
end

function ns.CreateRaidWindow()
    StaticPopupDialogs.LOOTPACT_CORRECT = {
        text = "Correct %s's points.\nWrite 10 to add, or -10 to take away.", button1 = ACCEPT, button2 = CANCEL,
        hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function(self, name)
            local amount = tonumber(self:GetEditBox():GetText())
            if amount then ns.Correct(name, math.floor(amount)) end
        end,
    }
    window = ns.Window("LootPactRaid", "Raid chronicle")
    window.Where = function()
        if view == "numbers" then return "numbers", "Performance" end
        if view == "addons" then return "addons", "Addons" end
        if back > 0 then return "earlier", "earlier raids" end
        local raid = ns.Store().raid
        local state = raid and raid.state or "none"
        return state, ({ running = "raid running", review = "before approving", approved = "approved", none = "no raid" })[state]
    end
    window.GoTo = function(name) if name == "numbers" or name == "addons" then view, offset = name, 0 end end
    for index, info in ipairs({ { "raid", 110, "Raid" }, { "numbers", 200, "Performance" }, { "addons", 150, "Addons" } }) do
        tabs[info[1]] = ns.Button(window, info[2], info[3], nil, function()
            view, offset = info[1], 0
            Draw()
        end)
        tabs[info[1]]:SetPoint("TOPLEFT", LEFT + ({ 0, 118, 326 })[index], -128)
    end
    for index, symbol in ipairs({ "dragon", "skull", "hourglass", "award" }) do
        local chip = ns.Panel(window, 178, 70)
        chip:SetPoint("TOPLEFT", LEFT + 488 + (index - 1) * 190, -122)
        chip.symbol = ns.Symbol(chip, symbol, 40)
        chip.symbol:SetPoint("LEFT", 10, 0)
        local big, small = ns.Text(chip, 21, { 1, 0.91, 0.69 }, true), ns.Text(chip, 14, ns.DIM)
        function chip:Plain(plain)
            chip.symbol:SetShown(not plain)
            big:SetPoint("TOPLEFT", plain and 20 or 60, -14)
            small:SetPoint("TOPLEFT", plain and 20 or 60, -42)
        end
        function chip:Set(a, b) big:SetText(a) small:SetText(b) end
        chips[index] = chip
    end
    local panel = ns.Panel(window, WIDTH, 486)
    panel:SetPoint("TOPLEFT", LEFT, -206)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    local head = ns.Text(panel, 15, ns.GOLD)
    head:SetPoint("TOPLEFT", 34, -14)
    head:SetText("Raider")
    for name, columns in pairs(COLUMNS) do
        heads[name] = {}
        for number, column in ipairs(columns) do
            local button = CreateFrame("Button", nil, panel)
            button:SetSize(name == "raid" and 80 or name == "addons" and 160 or 130, 26)
            button:SetPoint("TOPRIGHT", panel, "TOPLEFT", column[2] + 14, -8)
            button.text = ns.Text(button, 15, ns.GOLD)
            button.text:SetPoint("RIGHT")
            button.text:SetText(column[1])
            button:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(column[1])
                GameTooltip:AddLine(column[3], 1, 1, 1, true)
                if column[4] then GameTooltip:AddLine("Click to sort", 0.6, 0.6, 0.6) end
                GameTooltip:Show()
            end)
            button:SetScript("OnLeave", function() GameTooltip:Hide() end)
            button:SetScript("OnClick", function()
                if not column[4] then return end
                sortBy, offset = column[4], 0
                Draw()
            end)
            heads[name][number] = button
        end
    end
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, 62)
        row:SetPoint("TOPLEFT", 14, -38 - (index - 1) * 68)
        row.name:SetPoint("TOPLEFT", 20, -10)
        row.note:SetPoint("BOTTOMLEFT", 20, 9)
        local sit = CreateFrame("Button", nil, row)
        sit:SetSize(82, 28)
        sit:SetPoint("LEFT", 334, 0)
        local fill = ns.Fill(sit, "BACKGROUND", 0.1, 0.07, 0.06)
        fill:SetAllPoints()
        local Frame = ns.Border(sit, 1, 0.6, 0.44, 0.18)
        sit.label = ns.Text(sit, 15)
        sit.label:SetPoint("CENTER")
        function sit:Mark(on) if on then Frame(1, 0.8, 0.35, 1) else Frame(0.6, 0.44, 0.18, 1) end end
        sit:SetScript("OnClick", function() ns.SetBench(row.member.name, row.member.class, row.member.bench == nil) end)
        sit:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("The bench")
            GameTooltip:AddLine("For people who are ready but sit out. They earn the bench's DKP while they wait, and bosses don't count for them.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        sit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.sit = sit
        row.cells = {}
        for name, columns in pairs(COLUMNS) do
            row.cells[name] = {}
            for number, column in ipairs(columns) do
                local big = name == "raid" and number >= 7
                local cell = ns.Text(row, big and 22 or 18, big and { 1, 0.91, 0.69 } or nil, big)
                cell:SetPoint("RIGHT", row, "LEFT", column[2], 0)
                row.cells[name][number] = cell
            end
        end
        row:SetScript("OnEnter", Explain)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            if ns.IsLeader() and ns.Can("raid") and back == 0 and self.member and not self.member.merc and self.raid.state ~= "approved" then
                StaticPopup_Show("LOOTPACT_CORRECT", self.member.name, nil, self.member.name)
            end
        end)
        rows[index] = row
    end
    window.empty = ns.Text(panel, 19, ns.DIM)
    window.empty:SetPoint("CENTER")
    window.foot = ns.Text(panel, 14, ns.DIM)
    window.foot:SetPoint("BOTTOMLEFT", 20, 9)

    -- Pick one boss fight, or all of them.
    window.picker = CreateFrame("Frame", nil, panel)
    window.picker:SetSize(560, 28)
    window.picker:SetPoint("BOTTOMRIGHT", -14, 6)
    window.fight = ns.Text(window.picker, 16, ns.CREAM)
    window.fight:SetPoint("CENTER")
    window.fight:SetWidth(480)
    window.fight:SetWordWrap(false)
    for side, sign in ipairs({ -1, 1 }) do
        local button = CreateFrame("Button", nil, window.picker)
        button:SetSize(28, 28)
        button:SetPoint(side == 1 and "LEFT" or "RIGHT")
        ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
        ns.Border(button, 1, 0.69, 0.48, 0.17)
        local mark = ns.Text(button, 18, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign < 0 and "<" or ">")
        button:SetScript("OnClick", function()
            local raid = Shown()
            local count = raid and raid.fights and #raid.fights or 0
            fightIndex, offset = (fightIndex + sign) % (count + 1), 0
            Draw()
        end)
    end

    window.earlier = ns.Button(window, 220, "Earlier raids", nil, function() back = back + 1 offset, fightIndex = 0, 0 Draw() end)
    window.earlier:SetPoint("TOPLEFT", LEFT, -708)
    window.tonight = ns.Button(window, 160, "Latest", nil, function() back, offset, fightIndex = 0, 0, 0 Draw() end)
    window.tonight:SetPoint("TOPLEFT", LEFT + 232, -708)
    window.group = ns.Button(window, 230, "", nil, function() ns.NextRaidGroup() end)
    window.group.tip = "Who this raid counts for. Everyone: missing it lowers your attendance. Group 1, 2 or 3: it only counts for people who usually raid with that group, and for those who help out. Click to change."
    window.group:SetPoint("TOPLEFT", LEFT + 404, -708)
    -- In the same place as Latest, which is only there while you look at old raids.
    window.throw = ns.Button(window, 166, "Throw away", nil, ns.ThrowAwayRaid)
    window.throw.tip = "For a test, or a raid started by mistake. Nobody gets DKP or attendance for it. It asks first."
    window.throw:SetPoint("TOPLEFT", LEFT + 229, -708)
    window.bench = ns.Button(window, 290, "Bench and no-shows", nil, function() ns.OpenRoster(true) end)
    window.bench.tip = "Pick anyone in the guild: who waits for a place, or who never came. You can do it before the raid starts too."
    window.bench:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH - 302, -708)
    window.again = ns.Button(window, 220, "Check again", nil, ns.AskAddons)
    window.again:SetPoint("TOPLEFT", LEFT, -708)
    window.tell = ns.Button(window, 340, "Tell them in chat", "scroll", ns.TellMissing)
    window.tell.tip = "Writes in the raid chat who is missing which addon, or has an old version. Mercs are left out."
    window.tell:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH, -708)
    window.main = ns.Button(window, 290, "", "seal", function() window.action() end)
    window.main:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH, -708)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end
