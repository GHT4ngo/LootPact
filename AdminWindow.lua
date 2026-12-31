-- "Ranks and rights": who is what, what each rank may do, and what happened.

local _, ns = ...

local ROWS, LEFT, WIDTH = 7, 62, 830
local window, sheet, people, rights, history, tabs, ranks = nil, nil, {}, {}, {}, {}, {}
local view, offset, picked, wanted = "people", 0, nil, ""

local COLOURS = { [3] = { 1, 0.72, 0.18 }, [2] = { 0.45, 0.75, 1 }, [1] = { 0.5, 0.87, 0.32 }, [0] = { 0.66, 0.61, 0.5 } }
local ABOUT = {
    [3] = "Can do everything. The guild master is always Leader.",
    [2] = "Runs raids and the shop.",
    [1] = "Helps out with shop orders.",
    [0] = "Rolls on loot, buys and sells.",
}

local function Scroll(total)
    offset = math.max(0, math.min(offset, total - ROWS))
    window.more:SetText(total > ROWS and (offset + 1) .. " to " .. math.min(total, offset + ROWS) .. " of " .. total .. ". Scroll for more." or "")
end

local function DrawPeople()
    local list = {}
    for _, person in ipairs(ns.People()) do
        if wanted == "" or person.name:lower():find(wanted, 1, true) then table.insert(list, person) end
    end
    Scroll(#list)
    for index, row in ipairs(people) do
        local person = list[index + offset]
        row:SetShown(person ~= nil)
        row.person = person and person.name
        if person then
            row:SetPerson(person.name, person.class, false)
            row.note:SetText((person.title or "") .. (ns.ByHand(person.name) and ", set by hand" or "") .. (person.online and "" or ", offline"))
            row.role:SetText(ns.RANKS[person.role])
            row.role:SetTextColor(unpack(COLOURS[person.role]))
            row:SetAlpha(person.online and 1 or 0.6)
            if person.name == picked then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
        end
    end
    window.empty:SetText(#list > 0 and "" or wanted ~= "" and "Nobody by that name." or IsInGuild() and "Loading the guild..." or "You're not in a guild. Try it with /pact dev.")
end

local function DrawRights()
    local state, mine = ns.State(), ns.Role(ns.Me())
    for index, row in ipairs(rights) do
        local right = ns.RIGHTS[index]
        for role, box in pairs(row.boxes) do
            local on = ns.RoleCan(role, right.key, state)
            box.mark:SetText(on and "Yes" or "No")
            box.mark:SetTextColor(unpack(on and ns.GOOD or ns.DIM))
            box.back:SetVertexColor(on and 0.12 or 0.05, on and 0.24 or 0.05, on and 0.08 or 0.05, 1)
            box:SetAlpha(role < mine and 1 or 0.5)
        end
    end
end

local function DrawRanks()
    local list, state, mine = ns.GuildRanks(), ns.State(), ns.Role(ns.Me())
    for index, row in ipairs(ranks) do
        local info = list[index]
        row:SetShown(info ~= nil)
        if info then
            row.rank = info.rank
            row.name:SetText(info.name)
            row.count:SetText(info.count == 1 and "1 person" or info.count .. " people")
            for role, box in pairs(row.boxes) do
                local on = ns.RoleOfRank(info.rank, state) == role
                box.mark:SetText(ns.RANKS[role])
                box.mark:SetTextColor(unpack(on and COLOURS[role] or { 0.42, 0.39, 0.33 }))
                box.back:SetVertexColor(on and 0.24 or 0.05, on and 0.17 or 0.05, on and 0.08 or 0.05, 1)
                box:SetAlpha((on or ns.MayMap(mine, info.rank, role, state)) and 1 or 0.35)
            end
        end
    end
    window.empty:SetText(#list == 0 and "You're not in a guild. Try it with /pact dev." or "")
end

local function DrawHistory()
    local list = ns.History(200)
    Scroll(#list)
    for index, row in ipairs(history) do
        local entry = list[index + offset]
        row:SetShown(entry ~= nil)
        if entry then
            row.text:SetText(entry.text)
            row.by:SetText(entry.by .. ", " .. date("%d %b %H:%M", entry.at))
        end
    end
    window.empty:SetText(#list == 0 and "Nothing has happened yet." or "")
end

local function DrawSheet()
    local name = view == "people" and picked
    local role = name and ns.Role(name)
    sheet.title:SetText(name or view == "ranks" and "Guild ranks" or view == "rights" and "Rights" or view == "history" and "History" or "Ranks")
    sheet.text:SetText(name and "Now: " .. ns.RANKS[role] .. (ns.ByHand(name) and ", set by hand" or ", from their guild rank") .. "\n" .. ABOUT[role]
        or view == "ranks" and "Choose what each of your guild's ranks counts as here.\n\nPeople follow along by themselves when you promote or demote them in the guild.\n\nSomeone set by hand under People keeps that rank instead. The guild master is always Leader."
        or view == "rights" and "Click Yes or No to change what a rank may do.\n\nA Leader can always do everything. You can only change ranks below your own.\n\nIt applies to the whole guild at once, and every addon checks it."
        or view == "history" and "Every change to DKP, the shop and the ranks is written down with a name and a time. Nobody can remove a line."
        or "Everyone gets their rank from the guild. Set that up under Guild ranks.\n\nClick someone to give just that person another rank.")
    for number, button in pairs(sheet.buttons) do
        button:SetShown(name ~= nil and name ~= false)
        if name then button:Style(ns.MayRank(ns.Me(), name, number), role == number, role ~= number) end
    end
    sheet.follow:SetShown(name and ns.ByHand(name) and ns.MayRank(ns.Me(), name, 0) or false)
    local why = ""
    if name and name == ns.Me() then why = "You can't change your own rank."
    elseif name and not ns.MayRank(ns.Me(), name, 0) then why = "You can't change this rank." end
    sheet.why:SetText(why)
end

local function Draw()
    if not window:IsShown() then return end
    if not ns.Can("admin") then return window:Hide() end
    for name, tab in pairs(tabs) do tab:Style(true, name == view, name ~= view) end
    for _, row in ipairs(people) do row:Hide() end
    for _, row in ipairs(history) do row:Hide() end
    window.matrix:SetShown(view == "rights")
    window.ranks:SetShown(view == "ranks")
    window.search:SetShown(view == "people")
    window.empty:SetText("")
    window.more:SetText("")
    if view == "people" then DrawPeople() elseif view == "rights" then DrawRights() elseif view == "ranks" then DrawRanks() else DrawHistory() end
    DrawSheet()
    window.subtitle:SetText(ns.testing and "Practice, only you see this" or "Only people with the right \"Rank people\" see this page")
end

function ns.CreateAdminWindow()
    window = ns.Window("LootPactAdmin", "Ranks and rights")
    window.Where = function() return view, ({ people = "People", ranks = "Guild ranks", rights = "Rights", history = "History" })[view] end
    window.GoTo = function(name) if tabs[name] then view, offset, picked = name, 0, nil end end
    local x = LEFT
    for _, info in ipairs({ { "people", 140, "People" }, { "ranks", 184, "Guild ranks" }, { "rights", 130, "Rights" }, { "history", 144, "History" } }) do
        local name = info[1]
        tabs[name] = ns.Button(window, info[2], info[3], nil, function()
            view, offset, picked = name, 0, nil
            ns.Changed()
        end)
        tabs[name]:SetPoint("TOPLEFT", x, -122)
        x = x + info[2] + 10
    end
    window.search = ns.InputBox(window, 184, 36, "Search a name", function(text)
        wanted, offset = text:lower(), 0
        Draw()
    end)
    window.search:SetPoint("TOPLEFT", x + 6, -132)

    local panel = ns.Panel(window, WIDTH, 536)
    panel:SetPoint("TOPLEFT", LEFT, -190)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    window.empty = ns.Text(panel, 19, ns.DIM)
    window.empty:SetPoint("CENTER")
    window.more = ns.Text(panel, 14, ns.DIM)
    window.more:SetPoint("BOTTOMLEFT", 16, 14)
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, 62)
        row:SetPoint("TOPLEFT", 14, -14 - (index - 1) * 69)
        row.name:SetPoint("TOPLEFT", 20, -10)
        row.note:SetPoint("BOTTOMLEFT", 20, 9)
        row.role = ns.Text(row, 19)
        row.role:SetPoint("RIGHT", -18, 0)
        row:SetScript("OnClick", function(self) picked = self.person ns.Changed() end)
        people[index] = row

        local line = CreateFrame("Frame", nil, panel)
        line:SetSize(WIDTH - 28, 62)
        line:SetPoint("TOPLEFT", 14, -14 - (index - 1) * 69)
        ns.Fill(line, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        ns.Border(line, 1, 0.36, 0.27, 0.12)
        line.text = ns.Text(line, 17)
        line.text:SetPoint("TOPLEFT", 16, -11)
        line.text:SetWidth(WIDTH - 64)
        line.text:SetJustifyH("LEFT")
        line.text:SetWordWrap(false)
        line.by = ns.Text(line, 14, ns.DIM)
        line.by:SetPoint("BOTTOMLEFT", 16, 9)
        history[index] = line
    end

    window.ranks = CreateFrame("Frame", nil, panel)
    window.ranks:SetAllPoints()
    for index = 1, 10 do
        local row = CreateFrame("Frame", nil, window.ranks)
        row:SetSize(WIDTH - 28, 48)
        row:SetPoint("TOPLEFT", 14, -12 - (index - 1) * 51.5)
        ns.Fill(row, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        ns.Border(row, 1, 0.36, 0.27, 0.12)
        row.name = ns.Text(row, 18, { 1, 0.91, 0.69 })
        row.name:SetPoint("TOPLEFT", 16, -6)
        row.name:SetWidth(330)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.count = ns.Text(row, 13, ns.DIM)
        row.count:SetPoint("BOTTOMLEFT", 16, 6)
        row.boxes = {}
        for role = 0, 3 do
            local box = CreateFrame("Button", nil, row)
            box:SetSize(98, 34)
            box:SetPoint("RIGHT", -10 - role * 104, 0)
            box.back = ns.Fill(box, "BACKGROUND", 1, 1, 1)
            box.back:SetAllPoints()
            ns.Border(box, 1, 0.5, 0.37, 0.15)
            box.mark = ns.Text(box, 16)
            box.mark:SetPoint("CENTER")
            box:SetScript("OnClick", function() ns.SetRankRole(row.rank, role) end)
            row.boxes[role] = box
        end
        ranks[index] = row
    end

    window.matrix = CreateFrame("Frame", nil, panel)
    window.matrix:SetAllPoints()
    for role = 0, 2 do
        local head = ns.Text(window.matrix, 16, COLOURS[role])
        head:SetPoint("TOP", panel, "TOPLEFT", 540 + (2 - role) * 104, -16)
        head:SetText(ns.RANKS[role])
    end
    for index, right in ipairs(ns.RIGHTS) do
        local y = -42 - (index - 1) * 70
        local row = CreateFrame("Frame", nil, window.matrix)
        row:SetSize(WIDTH - 28, 64)
        row:SetPoint("TOPLEFT", 14, y)
        ns.Fill(row, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        ns.Border(row, 1, 0.36, 0.27, 0.12)
        local name = ns.Text(row, 18, { 1, 0.91, 0.69 })
        name:SetPoint("TOPLEFT", 16, -6)
        name:SetText(right.name)
        local text = ns.Text(row, 13, ns.DIM)
        text:SetPoint("TOPLEFT", 16, -28)
        text:SetWidth(430)
        text:SetJustifyH("LEFT")
        text:SetText(right.text)
        row.boxes = {}
        for role = 0, 2 do
            local box = CreateFrame("Button", nil, row)
            box:SetSize(84, 40)
            box:SetPoint("CENTER", row, "LEFT", 526 + (2 - role) * 104, 0)
            box.back = ns.Fill(box, "BACKGROUND", 1, 1, 1)
            box.back:SetAllPoints()
            ns.Border(box, 1, 0.6, 0.44, 0.18)
            box.mark = ns.Text(box, 18)
            box.mark:SetPoint("CENTER")
            box:SetScript("OnClick", function() ns.SetRight(role, right.key, not ns.RoleCan(role, right.key, ns.State())) end)
            row.boxes[role] = box
        end
        rights[index] = row
    end

    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    ns.Symbol(sheet, "seal", 74):SetPoint("TOP", 0, -36)
    sheet.title = ns.Text(sheet, 24, ns.RED_INK, true)
    sheet.title:SetPoint("TOP", 0, -126)
    sheet.text = ns.Text(sheet, 17, ns.INK)
    sheet.text:SetPoint("TOPLEFT", 34, -172)
    sheet.text:SetWidth(326)
    sheet.text:SetJustifyH("LEFT")
    sheet.buttons = {}
    for role = 3, 0, -1 do
        local button = ns.Button(sheet, 290, ns.RANKS[role], nil, function() ns.SetRole(picked, role) end)
        button:SetPoint("TOP", 0, -290 - (3 - role) * 66)
        button.tip = ABOUT[role]
        sheet.buttons[role] = button
    end
    sheet.why = ns.Text(sheet, 15, ns.RED_INK)
    sheet.why:SetPoint("TOP", 0, -262)
    sheet.follow = ns.Button(sheet, 290, "Follow guild rank", nil, function() ns.FollowGuild(picked) end)
    sheet.follow:Style(true, false, true)
    sheet.follow:SetPoint("TOP", 0, -566)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end
