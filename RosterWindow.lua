-- "The guild": everyone's DKP, attendance and loot, and one person up close.

local _, ns = ...

local ROWS, LEFT, WIDTH, LINES = 7, 62, 830, 7
local window, sheet, rows, tabs, heads = nil, nil, {}, {}, {}
local view, offset, picked, wanted, detail, sortBy = "all", 0, nil, "", "items", "dkp"

-- What you can sort by, and where each column ends.
local COLUMNS = {
    { "name", "Name" }, { "dkp", "DKP", 452 }, { "share", "Attendance", 586 }, { "items", "Items", 672 }, { "mod", "On rolls", 780 },
}

local NAMES = { all = "Everyone", group = "In raid", raider = "Raiders", trial = "Trials", alt = "Alts", merc = "Mercs" }

local TIPS = { raider = "Everyone who raids as their main, officers included.", trial = "Trials and socials.", alt = "Alts, officer alts included.",
    merc = "People from outside the guild who are or were in your raids." }

local function Signed(number) return (number > 0 and "+" or "") .. number end
local function Tone(number) return number > 0 and ns.GOOD or number < 0 and ns.BAD or ns.DIM end

local function People()
    local list, records, average = {}, ns.Records()
    local everyone = ns.People()
    for _, merc in ipairs(ns.Mercs()) do table.insert(everyone, merc) end
    for _, person in ipairs(everyone) do
        person.kind = ns.KindOf(person)
        person.label = person.merc and "Merc" or person.title or ""
        local here = view == "all" or view == person.kind or view == "group" and ns.Member(person.name) ~= nil
        if here and (wanted == "" or person.name:lower():find(wanted, 1, true)) then
            local record = ns.RecordOf(records, person.name)
            person.record, person.dkp = record, ns.Balance(person.name)
            person.share, person.items, person.mod = record.share, record.items, record.mod
            -- Mercs have no DKP, so they come last whichever way you sort.
            if person.merc then person.dkp, person.share, person.items, person.mod = -math.huge, -1, -1, -math.huge end
            table.insert(list, person)
        end
    end
    table.sort(list, function(a, b)
        if sortBy ~= "name" and a[sortBy] ~= b[sortBy] then return a[sortBy] > b[sortBy] end
        return a.name < b.name
    end)
    return list, average
end

--- What happened to this person in tonight's raid, as { text, may act }.
local function Tonight(name)
    local raid = ns.Store().raid
    local member = raid and raid.members[name]
    if not raid or raid.state == "approved" then return nil end
    return raid, member
end

local function DrawSheet(person, average)
    sheet.inside:SetShown(person ~= nil)
    sheet.hint:SetShown(person == nil)
    if not person then return end
    local record = person.record
    sheet.title:SetText(person.name)
    sheet.rank:SetText(person.label .. (person.class and (person.label ~= "" and ", " or "") .. ns.ClassName(person.class) or ""))
    sheet.dkp:SetText(person.merc and "-" or person.dkp)
    sheet.person = person
    sheet.share:SetText(record.held > 0 and math.floor(record.share * 100 + 0.5) .. "%" or "-")
    sheet.mod:SetText(Signed(record.mod))
    local text
    if person.merc then text = "Not in the guild, so no DKP and nothing extra on rolls. They can still roll, and sit on the bench."
    elseif record.held == 0 then text = "Hasn't been in a raid in the last " .. ns.WeeksText() .. "."
    else
        text = "In " .. record.been .. " of " .. record.held .. " raids"
            .. (record.bench > 0 and ", " .. record.bench .. " on the bench" or "")
            .. (record.noShows > 0 and ", " .. record.noShows .. (record.noShows == 1 and " no-show" or " no-shows") or "")
            .. (". %d won, the average is %.1f."):format(record.items, average)
        if ns.HistoryLimit() == 0 then text = text .. " History doesn't change rolls."
        elseif record.new then text = text .. " Counts on rolls after " .. ns.Weights().histRaids .. " raids." end
    end
    if record.group then text = text .. " Raids with group " .. record.group .. "." end
    sheet.text:SetText(text)

    local list = detail == "items" and ns.WonBy(person.name) or ns.PointsOf(person.name, 40)
    sheet.offset = math.max(0, math.min(sheet.offset, #list - LINES))
    for index, line in ipairs(sheet.lines) do
        local entry = list[index + sheet.offset]
        line.item = entry and entry.item
        line.left:SetText(entry and (entry.item and ns.ItemName(entry.item) or entry.text) or "")
        line.when:SetText(entry and date("%d %b", entry.at) or "")
        local amount = entry and (entry.item and -entry.price or entry.amount)
        line.right:SetText(entry and Signed(amount) or "")
        if entry then
            if amount >= 0 then line.right:SetTextColor(0.13, 0.4, 0.05) else line.right:SetTextColor(0.64, 0.12, 0.05) end
        end
    end
    sheet.none:SetText(#list == 0 and (detail == "items" and "No loot yet." or "Nothing yet.") or "")
    sheet.items:Style(true, detail == "items", detail ~= "items")
    sheet.history:Style(true, detail == "history", detail ~= "history")

    local raid, member = Tonight(person.name)
    local may = raid ~= nil and ns.Can("raid") and not person.merc and not ns.Member(person.name)
    local benched, missing = member and member.bench or false, member and member.noShow or false
    benched = ns.IsBenched(person.name)
    sheet.bench:SetShown(ns.Can("raid") and (raid == nil or raid.state ~= "review"))
    sheet.bench.label:SetText(benched and "Off the bench" or "Bench")
    sheet.bench:Style(true, benched, not benched)
    sheet.noShow:SetShown(may and (member == nil or missing) or false)
    sheet.noShow.label:SetText("No-show")
    sheet.noShow:Style(true, missing, not missing)
    sheet.give:SetShown(ns.Can("dkp") and not person.merc)
end

local function Draw()
    if not window:IsShown() then return end
    for name, tab in pairs(tabs) do tab:Style(true, name == view, name ~= view) end
    local list, average = People()
    offset = math.max(0, math.min(offset, #list - ROWS))
    local chosen
    for _, person in ipairs(list) do if person.name == picked then chosen = person end end
    for index, row in ipairs(rows) do
        local person = list[index + offset]
        row:SetShown(person ~= nil)
        row.person = person and person.name
        if person then
            row:SetPerson(person.name, person.class, person.merc)
            local _, member = Tonight(person.name)
            row.note:SetText(ns.IsBenched(person.name) and (member and "On the bench tonight" or "On the bench next raid") or member and member.noShow and "Didn't show up tonight"
                or person.label .. (person.online and "" or ", offline"))
            local record = person.record
            row.cells.dkp:SetText(person.merc and "-" or person.dkp)
            row.cells.share:SetText(record.held > 0 and math.floor(record.share * 100 + 0.5) .. "%" or "-")
            row.cells.items:SetText(person.merc and "-" or record.items)
            row.cells.mod:SetText(person.merc and "-" or record.new and "New" or Signed(record.mod))
            row.cells.mod:SetTextColor(unpack(record.new and ns.DIM or Tone(record.mod)))
            row:SetAlpha(person.online and 1 or 0.6)
            if person.name == picked then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
        end
    end
    for key, head in pairs(heads) do head.text:SetTextColor(unpack(key == sortBy and { 1, 0.91, 0.69 } or ns.GOLD)) end
    window.empty:SetText(#list > 0 and "" or wanted ~= "" and "Nobody by that name." or view == "group" and "You're not in a group." or view == "merc" and "No mercs yet. They show up here once they've been in your group." or view ~= "all" and "Nobody with that rank."
        or IsInGuild() and "Loading the guild..." or "You're not in a guild. Try it with /pact dev.")
    window.more:SetText(#list > ROWS and (offset + 1) .. " to " .. math.min(#list, offset + ROWS) .. " of " .. #list .. ". Scroll for more." or "")
    window.subtitle:SetText(ns.testing and ns.TestText() or "Attendance and items: the last " .. ns.WeeksText())
    DrawSheet(chosen, average)
end

local function BuildSheet()
    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    sheet.offset = 0
    sheet.hint = ns.Text(sheet, 17, ns.INK)
    sheet.hint:SetPoint("CENTER", 0, 40)
    sheet.hint:SetWidth(290)
    sheet.hint:SetText("Click someone to see what they have won and where their DKP comes from.")
    local inside = CreateFrame("Frame", nil, sheet)
    inside:SetAllPoints()
    sheet.inside = inside
    sheet.title = ns.Text(inside, 21, ns.RED_INK, true)
    sheet.title:SetPoint("TOP", 0, -34)
    sheet.title:SetWidth(330)
    sheet.title:SetWordWrap(false)
    sheet.rank = ns.Text(inside, 15, ns.INK)
    sheet.rank:SetPoint("TOP", 0, -64)
    for index, info in ipairs({ { "dkp", "DKP" }, { "share", "Attendance" }, { "mod", "On rolls" } }) do
        local x = -112 + (index - 1) * 112
        local number, label = ns.Text(inside, 27, ns.RED_INK, true), ns.Text(inside, 14, ns.INK)
        number:SetPoint("TOP", x, ns.asylum and -84 or -92)
        label:SetPoint("TOP", x, ns.asylum and -128 or -126)
        label:SetText(info[2])
        sheet[info[1]] = number
    end
    sheet.text = ns.Text(inside, 15, ns.INK)
    sheet.text:SetPoint("TOPLEFT", 34, -154)
    sheet.text:SetWidth(326)
    sheet.text:SetJustifyH("LEFT")
    for index, info in ipairs({ { "items", "Items" }, { "history", "DKP history" } }) do
        local button = ns.Button(inside, index == 1 and 130 or 190, info[2], nil, function()
            detail, sheet.offset = info[1], 0
            ns.Changed()
        end)
        button:SetPoint("TOPLEFT", index == 1 and 32 or 168, -214)
        sheet[info[1]] = button
    end
    sheet.lines = {}
    for index = 1, LINES do
        local line = CreateFrame("Button", nil, inside)
        line:SetSize(330, 32)
        line:SetPoint("TOPLEFT", 32, -282 - (index - 1) * 33)
        line.when = ns.Text(line, 13, ns.INK)
        line.when:SetPoint("LEFT", 2, 0)
        line.left = ns.Text(line, 15, ns.INK)
        line.left:SetPoint("LEFT", 58, 0)
        line.left:SetWidth(210)
        line.left:SetJustifyH("LEFT")
        line.left:SetWordWrap(false)
        line.right = ns.Text(line, 17, ns.INK)
        line.right:SetShadowOffset(0, 0)
        line.right:SetPoint("RIGHT", -2, 0)
        line:SetScript("OnEnter", function(self)
            if not self.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.item)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sheet.lines[index] = line
    end
    sheet:EnableMouseWheel(true)
    sheet:SetScript("OnMouseWheel", function(_, delta) sheet.offset = sheet.offset - delta Draw() end)
    sheet.none = ns.Text(inside, 16, ns.INK)
    sheet.none:SetPoint("TOP", 0, -300)

    local function Class() return sheet.person and sheet.person.class end
    sheet.bench = ns.Button(inside, 172, "", nil, function()
        ns.SetBench(picked, Class(), not ns.IsBenched(picked))
    end)
    sheet.bench:SetPoint("BOTTOMLEFT", 28, 88)
    sheet.bench.tip = "Ready to raid, but sitting out. They earn DKP for the time they wait. Before a raid, this puts them on the bench from the start."
    sheet.noShow = ns.Button(inside, 158, "", nil, function()
        local _, member = Tonight(picked)
        ns.SetNoShow(picked, Class(), not (member and member.noShow))
    end)
    sheet.noShow:SetPoint("BOTTOMRIGHT", -28, 88)
    sheet.noShow.tip = "Signed up and never came. It costs DKP when the raid is approved."
    sheet.give = ns.Button(inside, 334, "Give or take DKP", nil, function() StaticPopup_Show("LOOTPACT_GIVE", picked, nil, picked) end)
    sheet.give:SetPoint("BOTTOM", 0, 28)
end

function ns.CreateRosterWindow()
    StaticPopupDialogs.LOOTPACT_GIVE = {
        text = "Change %s's DKP.\nWrite 50 to give or -50 to take, and why. Like: 50 helped with the bank",
        button1 = ACCEPT, button2 = CANCEL, hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function(self, name)
            local amount, why = self:GetEditBox():GetText():match("^%s*([%+%-]?%d+)%s*(.-)%s*$")
            if amount and ns.Need("dkp") then ns.Write("D", ns.Full(name), tonumber(amount), why:sub(1, 80)) end
        end,
    }
    window = ns.Window("LootPactRoster", "The guild")
    window.Where = function()  return view, NAMES[view] end
    window.GoTo = function(name) if tabs[name] then view, offset = name, 0 end end
    local x = LEFT
    for _, info in ipairs({ { "all", 130 }, { "group", 112 }, { "raider", 116 }, { "trial", 104 }, { "alt", 86 }, { "merc", 104 } }) do
        tabs[info[1]] = ns.Button(window, info[2], NAMES[info[1]], nil, function()
            view, offset = info[1], 0
            ns.Changed()
        end)
        tabs[info[1]]:SetPoint("TOPLEFT", x, -122)
        tabs[info[1]].tip = TIPS[info[1]]
        x = x + info[2] + 5
    end
    local search = ns.InputBox(window, 146, 36, "Search a name", function(text)
        wanted, offset = text:lower(), 0
        Draw()
    end)
    search:SetPoint("TOPLEFT", LEFT + WIDTH - 146, -132)
    window.search = search

    local panel = ns.Panel(window, WIDTH, 536)
    panel:SetPoint("TOPLEFT", LEFT, -190)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    for _, column in ipairs(COLUMNS) do
        local head = CreateFrame("Button", nil, panel)
        head:SetSize(column[3] and 84 or 100, 26)
        if column[3] then head:SetPoint("TOPRIGHT", panel, "TOPLEFT", column[3] + 14, -6) else head:SetPoint("TOPLEFT", 30, -6) end
        head.text = ns.Text(head, 15, ns.GOLD)
        head.text:SetPoint(column[3] and "RIGHT" or "LEFT")
        head.text:SetText(column[2])
        head:SetScript("OnClick", function()
            sortBy, offset = column[1], 0
            Draw()
        end)
        heads[column[1]] = head
    end
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, 60)
        row:SetPoint("TOPLEFT", 14, -36 - (index - 1) * 67)
        row.name:SetPoint("TOPLEFT", 20, -9)
        row.note:SetPoint("BOTTOMLEFT", 20, 8)
        row.cells = {}
        for _, column in ipairs(COLUMNS) do
            if column[3] then
                local cell = ns.Text(row, column[1] == "dkp" and 22 or 18, column[1] == "dkp" and { 1, 0.91, 0.69 } or nil, column[1] == "dkp")
                cell:SetPoint("RIGHT", row, "LEFT", column[3], 0)
                row.cells[column[1]] = cell
            end
        end
        row:SetScript("OnClick", function(self)
            picked, sheet.offset = self.person, 0
            ns.Changed()
        end)
        rows[index] = row
    end
    window.empty = ns.Text(panel, 19, ns.DIM)
    window.empty:SetPoint("CENTER")
    window.more = ns.Text(panel, 14, ns.DIM)
    window.more:SetPoint("BOTTOMLEFT", 16, 10)
    BuildSheet()
    window:SetScript("OnShow", function()
        picked = picked or ns.Me()
        Draw()
    end)
    -- Only there when the raid page sent you here.
    window.back = ns.Button(window, 330, "Back to " .. ns.SignName("LootPactRaid", "the raid"), "dragon", function() ns.OpenPage("LootPactRaid") end)
    window.back:SetPoint("TOPLEFT", LEFT, -738)
    window.back:Style(true, true)
    window.back:Hide()
    window:HookScript("OnHide", function() if not window:IsShown() then window.back:Hide() end end)
    ns.Watch(Draw)
    ns.On("GET_ITEM_INFO_RECEIVED", Draw)
end

--- The raid page sends you here to pick who is on the bench.
function ns.OpenRoster(fromRaid)
    view, offset = "all", 0
    ns.OpenPage("LootPactRoster")
    window.back:SetShown(fromRaid or false)
end
