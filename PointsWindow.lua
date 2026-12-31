-- "Settings": how loot is rolled for, what happens when someone is in debt, and
-- what everything is worth. You change as many numbers as you like, and nothing
-- happens until you press Save.

local _, ns = ...

local LEFT = 62
local window, sheet, tabs, views, boxes = nil, nil, {}, {}, {}
local view, draft = "loot", {}

-- Numbers that belong to you when you hand out loot. The rest are the guild's.
local MINE = { penalty = true, seconds = true, reserved = true }

local function Saved(key)
    if MINE[key] then return ns.db[key] end
    return ns.Weights()[key]
end
local function Value(key)
    if draft[key] ~= nil then return draft[key] end
    return Saved(key)
end
local function Change(key, value)
    draft[key] = value
    if value == Saved(key) then draft[key] = nil end
    ns.Changed()
end
local function May(key) return ns.Can(MINE[key] and "loot" or "raid") end

--- Everything as it would be with the changes on screen.
local function Draft()
    local list = ns.Weights()
    for key, value in pairs(draft) do if not MINE[key] then list[key] = value end end
    return list
end

local function Save()
    for _, box in ipairs(boxes) do box:ClearFocus() end
    for key, value in pairs(draft) do
        if not ns.Need(MINE[key] and "loot" or "raid") then return end
        if MINE[key] then ns.db[key] = value else ns.Write("S", "p:" .. key, value) end
    end
    draft = {}
    ns.Sound("pen")
    ns.Print("Settings saved.")
    ns.Changed()
end

--- A number you can type in, with minus and plus beside it.
local function Field(parent, x, y, label, key, step, low, high, suffix)
    local text = ns.Text(parent, 17)
    text:SetPoint("TOPLEFT", x, y - 5)
    text:SetText(label)
    local box = ns.NumberBox(parent, 70, 28, low, high, function(number) Change(key, number) end)
    box:SetPoint("TOPRIGHT", -50, y)
    local after = ns.Text(box, 14, ns.DIM)
    after:SetPoint("RIGHT", box, "RIGHT", -5, 0)
    after:SetText(suffix or "")
    for side, sign in ipairs({ -1, 1 }) do
        local button = ns.SignButton(parent, sign < 0 and "-" or "+", function()
            if May(key) then Change(key, math.max(low, math.min(high, Value(key) + step * sign))) end
        end)
        button:SetPoint("TOPRIGHT", side == 1 and -124 or -18, y)
    end
    table.insert(boxes, box)
    box.Update = function()
        box:Put(Value(key))
        box:SetEnabled(May(key))
        text:SetTextColor(unpack(draft[key] ~= nil and { 1, 0.82, 0.3 } or ns.CREAM))
    end
end

local function Group(parent, x, y, width, height, symbol, title, about, fields, spacing)
    local panel = ns.Panel(parent, width, height)
    panel:SetPoint("TOPLEFT", x, y)
    ns.Symbol(panel, symbol, 34):SetPoint("TOPLEFT", 14, -12)
    local head = ns.Text(panel, 19, ns.GOLD, true)
    head:SetPoint("TOPLEFT", 58, -19)
    head:SetText(title)
    local top = -62
    if about then
        local text = ns.Text(panel, 14, ns.DIM)
        text:SetPoint("TOPLEFT", 20, -54)
        text:SetWidth(width - 40)
        text:SetJustifyH("LEFT")
        text:SetText(about)
        top = -100
    end
    for number, info in ipairs(fields or {}) do
        Field(panel, 20, top - (number - 1) * (spacing or 44), info[1], info[2], info[3], info[4] or 0, info[5] or 100, info[6])
    end
    return panel
end

--- Loot ---------------------------------------------------------------------------------

local function BuildLoot(page)
    Group(page, LEFT, -186, 410, 210, "dice", "Rolling", "Yours. Everyone sees them when you post the rules.", {
        { "Off per item won tonight", "penalty", 5, 0, 50 }, { "Seconds to roll", "seconds", 5, 10, 90 } })
    local panel = Group(page, LEFT + 424, -186, 410, 210, "seal", "Kept by the guild", "What isn't rolled for. It is in the rules you post.")
    local box = ns.InputBox(panel, 372, 36, "Nothing. Write for example recipes", function(text) if page.kept:HasFocus() then Change("reserved", text) end end)
    box:SetMaxLetters(150)
    box:SetPoint("TOPLEFT", 19, -104)
    page.kept = box
    table.insert(boxes, box)
    box.Update = function() if not box:HasFocus() and box:GetText() ~= Value("reserved") then box:SetText(Value("reserved")) end end
end

local function ShowLoot()
    local lines, off = {}, Value("penalty")
    for won, label in ipairs({ "Nothing won tonight", "1 item won tonight", "2 items won tonight", "3 items won tonight" }) do
        table.insert(lines, { label, won == 1 and "84" or "84 - " .. off * (won - 1) .. " = " .. 84 - off * (won - 1) })
    end
    return "Someone rolls 84", lines, "Off spec wins don't count.\n\nEveryone has " .. Value("seconds") .. " seconds to roll. If the best rolls are the same, those players roll again."
end

--- Prices -------------------------------------------------------------------------------

local function BuildPrices(page)
    local armour, weapons = {}, {}
    for index, info in ipairs(ns.PRICE_SLOTS) do
        table.insert(index <= 12 and armour or weapons, { info[2], info[1], 5, 0, 9999 })
    end
    Group(page, LEFT, -180, 410, 424, "helm", "Armour and jewellery", nil, armour, 30)
    Group(page, LEFT + 424, -180, 410, 304, "best", "Weapons and the rest", nil, weapons, 30)
    local usual = ns.Panel(page, 410, 82)
    usual:SetPoint("TOPLEFT", LEFT, -612)
    Field(usual, 20, -12, "Prices are for item level", "costLevel", 1, 1, 400)
    Field(usual, 20, -44, "Doubles every, item levels", "costDouble", 1, 0, 100)
    Group(page, LEFT + 424, -492, 410, 202, "bag", "For all items", nil, {
        { "All prices", "priceScale", 10, 0, 500, "%" }, { "Off spec costs", "offspecPercent", 5, 0, 100, "%" }, { "Rare items cost", "costRare", 5, 0, 100, "%" } }, 40)
end

local function ShowPrices()
    local w = Draft()
    local level, lines = w.costLevel, {}
    local function Line(label, itemLevel, quality, slot, tier)
        local price = ns.PriceFor(ns.CalculatePrice(itemLevel, quality, slot, w), tier or 1, w.offspecPercent)
        table.insert(lines, { label, price == 0 and "Free" or price .. " DKP" })
    end
    Line("Epic two-hander", level, 4, "INVTYPE_2HWEAPON")
    Line("Epic trinket", level, 4, "INVTYPE_TRINKET")
    Line("Epic chest", level, 4, "INVTYPE_CHEST")
    Line("The same, off spec", level, 4, "INVTYPE_CHEST", 3)
    Line("Rare chest", level, 3, "INVTYPE_CHEST")
    for _, more in ipairs({ -8, 8, 16 }) do Line("Epic chest, item level " .. level + more, level + more, 4, "INVTYPE_CHEST") end
    return "What things cost", lines, (w.costDouble == 0 and "Every item in a slot costs the same, whatever its item level."
        or "Better items cost more. Write 0 at Doubles every to give each slot one fixed price.")
        .. "\n\nOne item can have its own price with /pact price. Mercs pay nothing."
end

--- Debt ---------------------------------------------------------------------------------

local function BuildDebt(page)
    local panel = ns.Panel(page, 834, 330)
    panel:SetPoint("TOPLEFT", LEFT, -186)
    page.rules = {}
    for index, rule in ipairs(ns.DEBT_RULES) do
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(806, 56)
        row:SetPoint("TOPLEFT", 14, -14 - (index - 1) * 61)
        ns.Fill(row, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        row.Outline = ns.Border(row, 2, 0.36, 0.27, 0.12)
        local title, text = ns.Text(row, 18), ns.Text(row, 14, ns.DIM)
        title:SetPoint("TOPLEFT", 18, -8)
        title:SetText(rule[1])
        text:SetPoint("BOTTOMLEFT", 18, 8)
        text:SetText(rule[2])
        row.mark = ns.Text(row, 17, ns.GOOD)
        row.mark:SetPoint("RIGHT", -18, 0)
        row:SetScript("OnClick", function() if May("debtRule") then Change("debtRule", index - 1) end end)
        page.rules[index] = row
    end
    Group(page, LEFT, -528, 410, 158, "skull", "Being in debt", nil, {
        { "Starts at", "debtLimit", 50, -5000, 0 }, { "Minus on rolls", "debtMinus", 5, 0, 100 } })
    Group(page, LEFT + 424, -528, 410, 158, "bag", "Limits", nil, {
        { "Loot can't take you below", "debtCap", 50, -10000, 0 }, { "Debt forgiven each week", "debtForgive", 5, 0, 100, "%" } })
end

local function ShowDebt()
    local w = Draft()
    for index, row in ipairs(views.debt.rules) do
        local on = w.debtRule == index - 1
        row.mark:SetText(on and "In use" or "")
        if on then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
    end
    local lines, balance = {}, math.min(w.debtLimit, 0) - 60
    table.insert(lines, { "Someone has", balance .. " DKP" })
    table.insert(lines, { "They roll", "84" })
    local result = w.debtRule == 0 and "84" or w.debtRule == 1 and "84 - " .. w.debtMinus .. " = " .. 84 - w.debtMinus
        or w.debtRule == 2 and "84, last in line" or w.debtRule == 3 and "84, as off spec" or "84, after everyone"
    table.insert(lines, { "It counts as", result })
    table.insert(lines, { "After a raid night", balance + ns.Earned(views.points.night, {}, w) .. " DKP" })
    local text = w.debtCap == 0 and "There is no cap, so loot can take someone as low as it wants."
        or "If an item would take someone below " .. w.debtCap .. " DKP, they only win it when nobody else wants it. They then pay down to " .. w.debtCap .. "."
    return "An example", lines, text .. "\n\nMercs have no DKP, so none of this touches them. 0 as a cap means no cap."
end

--- Attendance ---------------------------------------------------------------------------

local function BuildAttendance(page)
    Group(page, LEFT, -186, 410, 290, "dice", "On rolls", "Raid a lot and win little: a bonus. The other way around: a minus. 0 at most turns it off.", {
        { "Bonus or minus, at most", "history", 5, 0, 30 }, { "Here every raid", "histFull", 1, 0, 50 }, { "Off per item won", "histItem", 1, 0, 50 } })
    Group(page, LEFT + 424, -186, 410, 290, "award", "Extra DKP", "Paid with the rest when a raid is approved. 0 turns it off.", {
        { "Regulars get, each raid", "regular", 5, 0, 200 }, { "Regular: here for at least", "regularShare", 5, 0, 100, "%" },
        { "For each raid in a row", "streak", 1, 0, 50 }, { "Raids in a row, at most", "streakMax", 5, 0, 500 } })
    Group(page, LEFT, -488, 410, 158, "hourglass", "Looking back", nil, {
        { "Weeks that count", "histWeeks", 1, 1, 26 }, { "Raids before it starts", "histRaids", 1, 1, 20 } })
    Group(page, LEFT + 424, -488, 410, 158, "roster", "What counts as here", nil, {
        { "A night on the bench", "histBench", 10, 0, 100, "%" }, { "A row needs, of each raid", "herePart", 5, 1, 100, "%" } })
end

local function ShowAttendance()
    local w, lines = Draft(), {}
    -- Against someone who is there three times out of four and won one item.
    local normal = 0.75 * w.histFull - w.histItem
    for _, info in ipairs({ { "Every raid, no items", 1, 0 }, { "Every raid, 1 item", 1, 1 }, { "Every raid, 3 items", 1, 3 }, { "Half the raids, 1 item", 0.5, 1 } }) do
        local change = math.floor(info[2] * w.histFull - info[3] * w.histItem - normal + 0.5)
        change = math.max(-w.history, math.min(w.history, change))
        table.insert(lines, { info[1], (change > 0 and "+" or "") .. change .. " on rolls" })
    end
    table.insert(lines, { "A regular", "+" .. w.regular .. " DKP" })
    for _, raids in ipairs({ 2, 5, 10 }) do
        table.insert(lines, { raids .. " raids in a row", "+" .. math.min(w.streakMax, w.streak * (raids - 1)) .. " DKP" })
    end
    return "What it does", lines, "Rolls are compared with a guild that comes to 3 of 4 raids and wins 1 item each.\n\nWith more than one raid group, only your own group's raids and raids for everyone can be missed. Pick the group where you start the raid.\n\nMercs get none of this, plus or minus."
end

--- Points -------------------------------------------------------------------------------

local function BuildPoints(page)
    Group(page, LEFT, -186, 410, 306, "hourglass", "Being there", nil, {
        { "On time", "onTime", 5 }, { "Each hour", "hour", 1 }, { "Stay to the end", "finish", 5 }, { "Late", "late", 5, -50, 0 },
        { "Each hour on the bench", "bench", 1 }, { "Didn't show up", "noShow", 5, -100, 0 } }, 39)
    Group(page, LEFT + 424, -186, 410, 306, "best", "Bosses and roles", nil, {
        { "Boss killed", "kill", 1 }, { "Wipe on a boss", "wipe", 1 }, { "Raid leader", "leader", 5 }, { "Loot leader", "looter", 5 } }, 39)
    Group(page, LEFT, -504, 410, 186, "flask", "Preparation", nil, {
        { "Flask on every pull", "flask", 5 }, { "Elixir on every pull", "elixir", 5 }, { "Other boost on every pull", "boost", 5 } }, 39)
    Group(page, LEFT + 424, -504, 410, 186, "bag", "Saving", nil, {
        { "Weekly decay", "decay", 5, 0, 50, "%" }, { "Most you can save", "cap", 100, 100, 10000 } }, 39)
    -- The night on the parchment: three hours, six bosses, two wipes.
    page.night = { name = "", seconds = 3 * 3600, onTime = true, stayed = true, kills = 6, wipes = 2,
        flask = 8, elixir = 8, boost = 8, flaskOf = 8, adjust = 0,
        past = { held = 12, share = 0.9, row = 4 } }
end

local function ShowPoints()
    local total, earned = ns.Earned(views.points.night, {}, Draft())
    local lines = {}
    for _, line in ipairs(earned) do table.insert(lines, { line.label, (line.amount > 0 and "+" or "") .. line.amount }) end
    table.insert(lines, { "Total", total .. " DKP" })
    local chest = Draft().costChest
    return "A normal raid night", lines, (total > 0 and ("A chest for %d DKP is %.1f raids."):format(chest, chest / total) or "")
        .. " Mercs earn nothing and pay nothing."
end

--- The page -----------------------------------------------------------------------------

local SHOW = { loot = ShowLoot, prices = ShowPrices, attendance = ShowAttendance, debt = ShowDebt, points = ShowPoints }

local function Draw()
    if not window:IsShown() then return end
    for name, page in pairs(views) do page:SetShown(name == view) end
    for name, tab in pairs(tabs) do tab:Style(true, name == view, name ~= view) end
    for _, box in ipairs(boxes) do box.Update() end
    local title, lines, text = SHOW[view]()
    sheet.title:SetText(title)
    for index, line in ipairs(sheet.lines) do
        line.left:SetText(lines[index] and lines[index][1] or "")
        line.value:SetText(lines[index] and lines[index][2] or "")
    end
    sheet.text:SetText(text)
    sheet.text:ClearAllPoints()
    sheet.text:SetPoint("TOPLEFT", 34, -96 - #lines * 34)
    local count = 0
    for _ in pairs(draft) do count = count + 1 end
    window.save:Style(count > 0)
    window.undo:Style(count > 0, false, true)
    window.subtitle:SetText(count > 0 and (count == 1 and "1 change, not saved yet" or count .. " changes, not saved yet")
        or not ns.Can("raid") and "Only officers can change the guild's settings" or "Type a number, or use + and -")
end

function ns.CreatePointsWindow()
    window = ns.Window("LootPactPoints", "Settings")
    window.Where = function() return view, ({ loot = "Loot", prices = "Prices", attendance = "Attendance", debt = "DKP debt", points = "Points" })[view] end
    window.GoTo = function(name) if SHOW[name] then view = name end end
    local x = LEFT
    for _, info in ipairs({ { "loot", 116, "Loot" }, { "prices", 140, "Prices" }, { "debt", 176, "DKP debt" }, { "attendance", 196, "Attendance" }, { "points", 140, "Points" } }) do
        tabs[info[1]] = ns.Button(window, info[2], info[3], nil, function()
            for _, box in ipairs(boxes) do box:ClearFocus() end
            view = info[1]
            Draw()
        end)
        tabs[info[1]]:SetPoint("TOPLEFT", x, -120)
        x = x + info[2] + 10
        local page = CreateFrame("Frame", nil, window)
        page:SetAllPoints()
        views[info[1]] = page
    end
    BuildLoot(views.loot)
    BuildPrices(views.prices)
    BuildPoints(views.points)
    BuildAttendance(views.attendance)
    BuildDebt(views.debt)
    ns.TabThrough(boxes)

    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    sheet.title = ns.Text(sheet, 21, ns.RED_INK, true)
    sheet.title:SetPoint("TOP", 0, -36)
    sheet.lines = {}
    for index = 1, 11 do
        local left, value = ns.Text(sheet, 16, ns.INK), ns.Text(sheet, 16, ns.RED_INK)
        left:SetPoint("TOPLEFT", 34, -84 - (index - 1) * 34)
        value:SetPoint("TOPRIGHT", -34, -84 - (index - 1) * 34)
        sheet.lines[index] = { left = left, value = value }
    end
    sheet.text = ns.Text(sheet, 15, ns.INK)
    sheet.text:SetWidth(324)
    sheet.text:SetJustifyH("LEFT")

    window.undo = ns.Button(window, 150, "Undo", nil, function()
        draft = {}
        for _, box in ipairs(boxes) do box:ClearFocus() end
        draft = {}
        ns.Changed()
    end)
    window.undo:SetPoint("TOPLEFT", LEFT + 474, -704)
    window.save = ns.Button(window, 200, "Save", "award", Save)
    window.save:SetPoint("TOPLEFT", LEFT + 634, -704)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end

--- Open one part of the settings.
function ns.OpenSettings(name)
    view = SHOW[name] and name or view
    ns.OpenPage("LootPactPoints")
end
