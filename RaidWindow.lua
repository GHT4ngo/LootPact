-- "Raid chronicle": the night so far, who earned what, and approving it.

local _, ns = ...

local ROWS, LEFT, WIDTH = 6, 62, 1236
local window, rows, chips, offset, back = nil, {}, {}, 0, 0

-- Column heads and where each column ends.
local COLUMNS = {
    { "Time", 520 }, { "Flask", 604 }, { "Food", 688 }, { "Deaths", 772 }, { "Avoidable", 888 },
    { "Per second", 1010 }, { "Earned", 1110 }, { "DKP", 1200 },
}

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
    GameTooltip:Show()
end

local function Share(text, count, of)
    text:SetText(of > 0 and count .. "/" .. of or "-")
    text:SetTextColor(unpack(of == 0 and ns.DIM or count == of and ns.GOOD or ns.BAD))
end

local function Draw()
    if not window:IsShown() then return end
    local raid = Shown()
    local store = ns.Store()
    local list, weights = {}, ns.Weights()
    for name, member in pairs(raid and raid.members or {}) do
        table.insert(list, { name = name, member = member, earned = member.earned or ns.Earned(member, raid, weights) })
    end
    table.sort(list, function(a, b)
        if a.member.merc ~= b.member.merc then return not a.member.merc end
        if a.earned ~= b.earned then return a.earned > b.earned end
        return a.name < b.name
    end)
    offset = math.max(0, math.min(offset, #list - ROWS))

    window.subtitle:SetText(not raid and "Press Start raid when everyone is in"
        or raid.zone .. ", " .. date("%d %b %H:%M", raid.started) .. (raid.state == "running" and ", running" or ""))
    chips[1]:Set((raid and raid.kills or 0) .. " killed", "bosses")
    chips[2]:Set((raid and raid.wipes or 0) .. " wiped", "tries that failed")
    chips[3]:Set(ns.Clock(raid and raid.seconds or 0), "hours in the raid")
    chips[4]:Set((raid and #raid.loot or 0) .. " items", "handed out")

    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        row:SetShown(entry ~= nil)
        row.member, row.raid = entry and entry.member, raid
        if entry then
            local member = entry.member
            row:SetPerson(entry.name, member.class, member.merc)
            local note = member.bench and "On the bench" or member.noShow and "Didn't show up" or raid.leader == entry.name and "Raid leader" or raid.looter == entry.name and "Loot leader"
                or member.late and "Came late" or raid.state ~= "running" and not member.stayed and "Left early" or "On time"
            row.note:SetText(note)
            row.cells[1]:SetText(ns.Clock(member.seconds + (member.benched or 0)))
            Share(row.cells[2], member.flask, member.flaskOf)
            Share(row.cells[3], member.food, member.flaskOf)
            row.cells[4]:SetText(member.deaths)
            row.cells[5]:SetText(Short(member.avoidable))
            row.cells[6]:SetText(member.fightTime > 0 and Short(member.amount / member.fightTime) or "-")
            row.cells[7]:SetText(member.merc and "-" or (entry.earned >= 0 and "+" or "") .. entry.earned)
            row.cells[8]:SetText(member.merc and "-" or member.after or ns.Balance(entry.name))
        end
    end
    window.empty:SetText(#list == 0 and "No raid yet. Start one here, or try it with /pact dev." or "")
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
    window.bench:SetShown(leading and (state == "running" or state == "review"))
    window.bench:Style(true, false, true)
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
        if back > 0 then return "earlier", "earlier raids" end
        local raid = ns.Store().raid
        local state = raid and raid.state or "none"
        return state, ({ running = "raid running", review = "before approving", approved = "approved", none = "no raid" })[state]
    end
    for index, symbol in ipairs({ "dragon", "skull", "hourglass", "award" }) do
        local chip = ns.Panel(window, 300, 70)
        chip:SetPoint("TOPLEFT", LEFT + (index - 1) * 312, -122)
        ns.Symbol(chip, symbol, 42):SetPoint("LEFT", 16, 0)
        local big, small = ns.Text(chip, 21, { 1, 0.91, 0.69 }, true), ns.Text(chip, 14, ns.DIM)
        big:SetPoint("TOPLEFT", 72, -14)
        small:SetPoint("TOPLEFT", 72, -42)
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
    for _, column in ipairs(COLUMNS) do
        local text = ns.Text(panel, 15, ns.GOLD)
        text:SetPoint("TOPRIGHT", panel, "TOPLEFT", column[2] + 14, -14)
        text:SetText(column[1])
    end
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, 62)
        row:SetPoint("TOPLEFT", 14, -38 - (index - 1) * 68)
        row.name:SetPoint("TOPLEFT", 20, -10)
        row.note:SetPoint("BOTTOMLEFT", 20, 9)
        row.cells = {}
        for number, column in ipairs(COLUMNS) do
            local cell = ns.Text(row, number >= 7 and 22 or 18, number >= 7 and { 1, 0.91, 0.69 } or nil, number >= 7)
            cell:SetPoint("RIGHT", row, "LEFT", column[2], 0)
            row.cells[number] = cell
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

    window.earlier = ns.Button(window, 220, "Earlier raids", nil, function() back = back + 1 offset = 0 Draw() end)
    window.earlier:SetPoint("TOPLEFT", LEFT, -708)
    window.tonight = ns.Button(window, 160, "Latest", nil, function() back, offset = 0, 0 Draw() end)
    window.tonight:SetPoint("TOPLEFT", LEFT + 232, -708)
    window.bench = ns.Button(window, 290, "Bench and no-shows", nil, function() ns.OpenRoster() end)
    window.bench.tip = "Pick someone in the guild who is waiting for a place, or who never came."
    window.bench:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH - 302, -708)
    window.main = ns.Button(window, 290, "", "seal", function() window.action() end)
    window.main:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH, -708)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end
