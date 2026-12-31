-- "Best in slot": pick a class and a spec, and see the top five for every slot.

local _, ns = ...

local LEFT, WIDTH = 62, 830
local window, sheet, cells, classes, specs, paper = nil, nil, {}, {}, {}, nil
local class, spec, picked = nil, 1, 1
local chosen, sources = nil, {}   -- the list you picked: guild, t1 or preraid

--- The list on screen. Until you pick one: the guild's own if it has anything
--- for this spec, else the raid list from OneForAll.
local function Source()
    if chosen then return chosen end
    return (ns.HasOneForAll() and ns.WriteOutLists(class, spec) == "") and "t1" or "guild"
end

local function Shown(place)
    local source = Source()
    if source == "guild" then return ns.List(class, spec, place) end
    return ns.OutsideList(source, class, spec, place)
end

--- Your own gear in a slot, as { [item number] = true }.
local function Wearing(place)
    local list = {}
    for _, slot in ipairs(place == 11 and { 11, 12 } or place == 13 and { 13, 14 } or { place }) do
        local link = GetInventoryItemLink("player", slot)
        if ns.Known(link) then list[tonumber(link:match("item:(%d+)"))] = true end
    end
    return list
end

local function Mine() return class == select(2, UnitClass("player")) end

local function Choose(newClass, newSpec)
    class, spec = newClass, newSpec
    -- Open on your own spec next time.
    if Mine() then ns.db.spec[ns.Me()] = spec end
    ns.Changed()
end

local function DrawSheet(editor)
    local outside = Source() ~= "guild"
    local list, worn = Shown(picked), Mine() and Wearing(picked) or {}
    sheet.title:SetText(ns.PlaceName(picked))
    sheet.spec:SetText(ns.SPECS[class][spec] .. " " .. ns.ClassName(class))
    for index, line in ipairs(sheet.lines) do
        local id = list[index]
        line:SetShown(id ~= nil)
        line.id = id
        if id then
            line.icon:SetItem("item:" .. id)
            local name, _, quality, level = C_Item.GetItemInfo(id)
            line.name:SetText(name or "Item " .. id)
            local r, g, b = C_Item.GetItemQualityColor(quality or 1)
            line.name:SetTextColor(r * 0.5, g * 0.42, b * 0.6)
            local best = index <= ns.BestCount(list, picked)
            line.place.text:SetText(list.best and not best and "+" or list.best and 1 or index)
            line.note:SetText((best and "Best in slot" or level and "Item level " .. level or "") .. (worn[id] and ", you wear it" or ""))
            line.up:SetShown(editor and index > 1)
            line.remove:SetShown(editor)
        end
    end
    sheet.hint:SetText(outside and #list == 0 and "Nothing listed for this slot."
        or outside and "From wowtbc.gg, through your OneForAll addon."
        or #list == 0 and not editor and "Nobody has filled in this slot yet."
        or editor and #list < ns.LIST_LENGTH and "Drag an item here from your bags to add it. Or use Paste a list to fill the whole spec at once." or "")
    sheet.hint:ClearAllPoints()
    sheet.hint:SetPoint("TOP", 0, -108 - #list * 58)
    sheet.paste:SetShown(editor)
    sheet.copy:SetShown(not outside)
    sheet.copy:Style(ns.WriteOutLists(class, spec) ~= "", false, true)
end

local function Draw()
    if not window:IsShown() then return end
    local editor = ns.Can("lists") and Source() == "guild"
    for key, button in pairs(sources) do button:Style(true, key == Source(), key ~= Source()) end
    for key, button in pairs(classes) do
        local on = key == class
        button.Edge(on and 1 or 0.36, on and 0.8 or 0.27, on and 0.35 or 0.12, 1)
        button:SetAlpha(on and 1 or 0.6)
    end
    for index, button in ipairs(specs) do
        local name = ns.SPECS[class][index]
        button:SetShown(name ~= nil)
        if name then
            button.label:SetText(name)
            button:Style(true, index == spec, index ~= spec)
        end
    end
    local filled, have = 0, 0
    for _, cell in ipairs(cells) do
        local list, worn = Shown(cell.place), Mine() and Wearing(cell.place) or {}
        for index, icon in ipairs(cell.icons) do
            local id = list[index]
            icon:SetItem(id and "item:" .. id or nil)
            icon.tick:SetShown(id ~= nil and worn[id] or false)
        end
        if list[1] then
            filled = filled + 1
            for index = 1, math.min(#list, ns.BestCount(list, cell.place)) do
                if worn[list[index]] then have = have + 1 break end
            end
        end
        if cell.place == picked then cell.Outline(0.94, 0.72, 0.24, 1) else cell.Outline(0.36, 0.27, 0.12, 1) end
    end
    window.subtitle:SetText(ns.testing and "Practice, only you see this" or filled == 0 and "This list is empty"
        or Mine() and "You wear the best item in " .. have .. " of " .. filled .. " slots" or "Best first")
    DrawSheet(editor)
end

--- An item dragged onto the page.
local function DropItem()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not id or not ns.Can("lists") then return end
    if Source() ~= "guild" then return ns.Print("Press Guild first. Only the guild's own list can be changed.") end
    ClearCursor()
    picked = ns.AddToList(class, spec, id, picked) or picked
    ns.Changed()
end

--- A small red square button with a sign in it.
local function Small(parent, x, sign, tip, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(24, 24)
    button:SetPoint("RIGHT", x, 0)
    ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
    ns.Border(button, 1, 0.69, 0.48, 0.17)
    if sign == "up" then
        local arrow = button:CreateTexture(nil, "ARTWORK")
        arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
        arrow:SetTexCoord(0.2, 0.8, 0.25, 0.75)
        arrow:SetPoint("TOPLEFT", 1, -1)
        arrow:SetPoint("BOTTOMRIGHT", -1, 1)
    else
        local mark = ns.Text(button, 16, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign)
    end
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tip)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", onClick)
    return button
end

local function BuildSheet()
    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    sheet:EnableMouse(true)
    sheet:SetScript("OnReceiveDrag", DropItem)
    sheet:SetScript("OnMouseUp", DropItem)
    sheet.title = ns.Text(sheet, 24, ns.RED_INK, true)
    sheet.title:SetPoint("TOP", 0, -34)
    sheet.spec = ns.Text(sheet, 16, ns.INK)
    sheet.spec:SetPoint("TOP", 0, -66)
    sheet.lines = {}
    for index = 1, ns.LIST_LENGTH do
        local line = CreateFrame("Frame", nil, sheet)
        line:SetSize(334, 54)
        line:SetPoint("TOPLEFT", 28, -100 - (index - 1) * 58)
        line.place = CreateFrame("Button", nil, line)
        line.place:SetSize(22, 44)
        line.place:SetPoint("LEFT")
        line.place.text = ns.Text(line.place, 19, ns.RED_INK, true)
        line.place.text:SetPoint("LEFT", 2, 0)
        -- Editors decide here how many of the items count as best.
        line.place:SetScript("OnClick", function()
            if not ns.Can("lists") or Source() ~= "guild" then return end
            local count = ns.BestCount(ns.List(class, spec, picked), picked)
            ns.SetBest(class, spec, picked, count == index and index - 1 or index)
        end)
        line.place:SetScript("OnEnter", function(self)
            if not ns.Can("lists") or Source() ~= "guild" then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Click to choose if it counts as best in slot")
            GameTooltip:Show()
        end)
        line.place:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line.icon = ns.ItemIcon(line, 44)
        line.icon:SetPoint("LEFT", 24, 0)
        line.name = ns.Text(line, 16, ns.INK)
        line.name:SetShadowOffset(0, 0)
        line.name:SetPoint("TOPLEFT", 78, -8)
        line.name:SetWidth(196)
        line.name:SetJustifyH("LEFT")
        line.name:SetWordWrap(false)
        line.note = ns.Text(line, 13, ns.INK)
        line.note:SetPoint("BOTTOMLEFT", 78, 9)
        line.up = Small(line, -30, "up", "Move up", function() ns.MoveUp(class, spec, picked, index) end)
        line.remove = Small(line, -2, "X", "Remove", function() ns.RemoveFromList(class, spec, picked, line.id) end)
        sheet.lines[index] = line
    end
    sheet.hint = ns.Text(sheet, 15, ns.INK)
    sheet.hint:SetWidth(310)
    sheet.paste = ns.Button(sheet, 310, "Paste a list", "scroll", function()
        paper.Open("Paste a list for " .. ns.SPECS[class][spec] .. " " .. ns.ClassName(class),
            "Paste item numbers, item links or web addresses with item=123. The first item for a slot is the best one. Headings like [Fury Warrior] fill several specs at once.",
            "", function(text) return ns.ImportLists(class, spec, text) end)
    end)
    sheet.paste:SetPoint("BOTTOM", 0, 92)
    sheet.copy = ns.Button(sheet, 310, "Copy this list", nil, function()
        paper.Open("Copy this list", "Press Ctrl+C to copy it. Another guild can paste it on their own page.", ns.WriteOutLists(class, spec))
    end)
    sheet.copy:SetPoint("BOTTOM", 0, 30)
end

--- A sheet of paper with a big text box, for pasting and copying.
local function BuildPaper()
    paper = CreateFrame("Frame", "LootPactPaper", UIParent)
    paper:SetSize(640, 520)
    paper:SetScale(ns.db.scale)
    paper:SetPoint("CENTER", window, "CENTER")
    paper:SetFrameStrata("DIALOG")
    paper:EnableMouse(true)
    paper:Hide()
    table.insert(UISpecialFrames, "LootPactPaper")
    ns.Fill(paper, "BACKGROUND", 0.07, 0.055, 0.06, 0.98):SetAllPoints()
    ns.Border(paper, 3, 0.69, 0.48, 0.17)
    local title, text = ns.Text(paper, 20, ns.GOLD, true), ns.Text(paper, 15)
    title:SetPoint("TOPLEFT", 28, -24)
    text:SetPoint("TOPLEFT", 28, -56)
    text:SetWidth(584)
    text:SetJustifyH("LEFT")
    local well = ns.Panel(paper, 584, 304)
    well:SetPoint("TOPLEFT", 28, -122)
    local scroll = CreateFrame("ScrollFrame", nil, well, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -10)
    scroll:SetPoint("BOTTOMRIGHT", -32, 10)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetSize(536, 280)
    box:SetFont(STANDARD_TEXT_FONT, 15, "")
    box:SetTextColor(0.95, 0.9, 0.78)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function() paper:Hide() end)
    scroll:SetScrollChild(box)
    paper.box = box
    -- Clicking anywhere in the empty part starts writing too.
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
    local save = ns.Button(paper, 200, "Save list", nil, function()
        local onSave, content = paper.onSave, box:GetText()
        if onSave(content) ~= 0 then paper:Hide() end
    end)
    save:SetPoint("BOTTOMLEFT", 28, 20)
    local close = ns.Button(paper, 160, "Close", nil, function() paper:Hide() end)
    close:Style(true, false, true)
    close:SetPoint("BOTTOMRIGHT", -28, 20)
    function paper.Open(heading, about, content, onSave)
        title:SetText(heading)
        text:SetText(about)
        paper.onSave = onSave
        save:SetShown(onSave ~= nil)
        box:SetText(content)
        paper:Show()
        box:SetFocus()
        if not onSave then box:HighlightText() end
    end
end

--- How to get the new version, with the address ready to copy.
function ns.ShowUpdate()
    if not ns.HOME then return ns.TellVersion() end
    paper.Open("Please update " .. ns.TITLE, "Version " .. ns.newest .. " is out and you have " .. ns.VERSION
        .. ". Press Ctrl+C to copy the address, and open it in your web browser. Restart the game afterwards.", ns.HOME)
end

function ns.CreateListsWindow()
    class = select(2, UnitClass("player"))
    if not ns.SPECS[class] then class = ns.CLASS_ORDER[1] end
    spec = Mine() and ns.SPECS[class][ns.db.spec[ns.Me()] or 1] and ns.db.spec[ns.Me()] or 1
    window = ns.Window("LootPactLists", "Best in slot")
    window.Where = function() return class .. spec, ns.SPECS[class][spec] .. " " .. ns.ClassName(class) end
    window.GoTo = function(name)
        local other, number = name:match("^(%u+)(%d)$")
        if ns.SPECS[other or ""] and ns.SPECS[other][tonumber(number)] then class, spec = other, tonumber(number) end
    end
    for index, key in ipairs(ns.CLASS_ORDER) do
        local button = CreateFrame("Button", nil, window)
        button:SetSize(46, 46)
        button:SetPoint("TOPLEFT", LEFT + 4 + (index - 1) * 52, -128)
        local colour = RAID_CLASS_COLORS[key] or NORMAL_FONT_COLOR
        ns.Fill(button, "BACKGROUND", colour.r * 0.6, colour.g * 0.6, colour.b * 0.6):SetAllPoints()
        local picture = button:CreateTexture(nil, "ARTWORK")
        picture:SetPoint("TOPLEFT", 3, -3)
        picture:SetPoint("BOTTOMRIGHT", -3, 3)
        picture:SetAtlas("classicon-" .. key:lower())
        button.Edge = ns.Border(button, 2, 0.36, 0.27, 0.12)
        button:SetScript("OnClick", function() Choose(key, key == select(2, UnitClass("player")) and ns.db.spec[ns.Me()] or 1) end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(ns.ClassName(key))
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        classes[key] = button
    end
    local x = LEFT + WIDTH - 366
    for _, info in ipairs({ { "guild", 112, "Guild" }, { "t1", 100, "Raid" }, { "preraid", 142, "Pre-raid" } }) do
        local button = ns.Button(window, info[2], info[3], nil, function()
            if info[1] ~= "guild" and not ns.HasOneForAll() then
                return ns.Print("That list comes from the addon OneForAll. Install it from CurseForge to see it here.")
            end
            chosen = info[1]
            ns.Changed()
        end)
        button.tip = info[1] == "guild" and "The guild's own lists. Officers fill them in."
            or "From wowtbc.gg, for level 60. Needs the addon OneForAll."
        button:SetPoint("TOPLEFT", x, -122)
        sources[info[1]] = button
        x = x + info[2] + 6
    end
    for index = 1, 4 do
        specs[index] = ns.Button(window, 200, "", nil, function() Choose(class, index) end)
        specs[index]:SetPoint("TOPLEFT", LEFT + (index - 1) * 210, -182)
    end

    local panel = ns.Panel(window, WIDTH, 522)
    panel:SetPoint("TOPLEFT", LEFT, -248)
    for index, place in ipairs(ns.PLACES) do
        local cell = CreateFrame("Button", nil, panel)
        cell:SetSize(396, 57)
        cell:SetPoint("TOPLEFT", 14 + math.floor((index - 1) / 8) * 406, -14 - (index - 1) % 8 * 62)
        ns.Fill(cell, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        cell.Outline = ns.Border(cell, 2, 0.36, 0.27, 0.12)
        cell.place = place[1]
        local name = ns.Text(cell, 17, { 1, 0.91, 0.69 })
        name:SetPoint("LEFT", 14, 0)
        name:SetText(place[2])
        local function Pick()
            picked = cell.place
            ns.Changed()
        end
        cell:SetScript("OnClick", function() if GetCursorInfo() then picked = cell.place DropItem() else Pick() end end)
        cell:SetScript("OnReceiveDrag", function() picked = cell.place DropItem() end)
        cell.icons = {}
        for number = 1, ns.LIST_LENGTH do
            local x = 128 + (number - 1) * 53
            local hole = ns.Fill(cell, "BORDER", 0.03, 0.025, 0.035)
            hole:SetSize(44, 44)
            hole:SetPoint("LEFT", x, 0)
            local icon = ns.ItemIcon(cell, 44)
            icon:SetPoint("LEFT", x, 0)
            icon.tick = icon:CreateTexture(nil, "OVERLAY")
            icon.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            icon.tick:SetSize(20, 20)
            icon.tick:SetPoint("BOTTOMRIGHT", 4, -4)
            icon:HookScript("OnClick", function() if not IsModifiedClick() then Pick() end end)
            cell.icons[number] = icon
        end
        cells[index] = cell
    end
    BuildSheet()
    BuildPaper()
    window:SetScript("OnShow", Draw)
    window:HookScript("OnHide", function() paper:Hide() end)
    ns.Watch(Draw)
    ns.On("GET_ITEM_INFO_RECEIVED", Draw)
    ns.On("PLAYER_EQUIPMENT_CHANGED", Draw)
end
