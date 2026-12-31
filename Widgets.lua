-- The look: carved frame, parchment, enamel buttons, class-coloured rows.

local _, ns = ...

local W, H = 1360, 850
ns.GOLD, ns.CREAM, ns.DIM = { 0.95, 0.8, 0.4 }, { 0.92, 0.87, 0.77 }, { 0.66, 0.61, 0.5 }
ns.INK, ns.RED_INK = { 0.17, 0.09, 0.03 }, { 0.42, 0.1, 0.05 }
ns.GOOD, ns.BAD = { 0.5, 0.87, 0.32 }, { 1, 0.48, 0.36 }

function ns.Text(parent, size, colour, title)
    local text = parent:CreateFontString(nil, "OVERLAY")
    if title then text:SetFont(ns.FONT, size, "") else text:SetFont(STANDARD_TEXT_FONT, size, "") end
    text:SetTextColor(unpack(colour or ns.CREAM))
    if colour ~= ns.INK and colour ~= ns.RED_INK then
        text:SetShadowColor(0, 0, 0, 0.9)
        text:SetShadowOffset(1.5, -1.5)
    end
    return text
end

function ns.Fill(parent, layer, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(r, g, b, a or 1)
    return texture
end

function ns.Symbol(parent, name, size)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(ns.ART .. name)
    texture:SetSize(size, size)
    return texture
end

--- A thin line around a frame. Returns a function that recolours it.
function ns.Border(frame, thickness, r, g, b, a)
    local edges = {}
    for index, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = ns.Fill(frame, "BORDER", 1, 1, 1)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if index < 3 then edge:SetHeight(thickness) else edge:SetWidth(thickness) end
        edges[index] = edge
    end
    local function Colour(...)
        for _, edge in ipairs(edges) do edge:SetVertexColor(...) end
    end
    Colour(r, g, b, a or 1)
    return Colour
end

--- A dark inset panel.
function ns.Panel(parent, width, height)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetSize(width, height)
    ns.Fill(panel, "BACKGROUND", 0.05, 0.045, 0.06, 0.88):SetAllPoints()
    ns.Border(panel, 2, 0.48, 0.35, 0.15)
    return panel
end

--- Pages -----------------------------------------------------------------
-- The windows share one spot on the screen and a row of tabs along the side.

local PAGES = {
    { "LootPactLoot", "award", "Loot" }, { "LootPactRules", "scroll", "The raid pact" },
    { "LootPactRaid", "dragon", "Raid chronicle" }, { "LootPactRoster", "roster", "The guild" },
    { "LootPactLists", "helm", "Best in slot" }, { "LootPactPoints", "hourglass", "Points and rules" },
    { "LootPactShop", "bag", "Guild shop" },
    { "LootPactAdmin", "seal", "Ranks and rights", function() return ns.Can("admin") end },
    { "LootPactDev", "bug", "Developer", function() return ns.IsDev() end },
}
local windows, spot = {}, { 0, 0 }

--- Put every page at the same place, measured from the middle of the screen.
function ns.PlacePages(x, y)
    spot = { x, y }
    for _, window in pairs(windows) do
        window:ClearAllPoints()
        window:SetPoint("CENTER", UIParent, "CENTER", x, y)
    end
end

function ns.IsPage(name) return windows[name] ~= nil end

function ns.PageSpot() return unpack(spot) end

function ns.OpenPage(name)
    for other, window in pairs(windows) do
        if other ~= name then window:Hide() end
    end
    windows[name]:Show()
    ns.lastPage = name
    ns.Changed()
end

function ns.TogglePage(name)
    if windows[name]:IsShown() then windows[name]:Hide() else ns.OpenPage(name) end
end

--- Close whatever is open, or open the page you looked at last.
function ns.ToggleLastPage()
    for _, window in pairs(windows) do
        if window:IsShown() then return window:Hide() end
    end
    local last = ns.lastPage
    if not last or last == "LootPactDev" or last == "LootPactAdmin" then last = "LootPactRoster" end
    ns.OpenPage(last)
end

--- A one-line text field with a hint in it while it's empty.
function ns.InputBox(parent, width, height, hint, onChange)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, height)
    box:SetFont(STANDARD_TEXT_FONT, 17, "")
    box:SetTextColor(0.95, 0.9, 0.78)
    box:SetTextInsets(12, 12, 0, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(24)
    ns.Fill(box, "BACKGROUND", 0.04, 0.035, 0.05, 0.95):SetAllPoints()
    ns.Border(box, 1, 0.55, 0.38, 0.14)
    local text = ns.Text(box, 16, ns.DIM)
    text:SetPoint("LEFT", 12, 0)
    text:SetText(hint)
    box:SetScript("OnTextChanged", function(self)
        text:SetShown((self:GetText() or "") == "")
        onChange(self:GetText() or "")
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

local function AddTabs(window, name)
    for index, page in ipairs(PAGES) do
        local current = page[1] == name
        local tab = CreateFrame("Button", nil, window)
        tab:SetSize(62, 62)
        tab:SetPoint("TOPLEFT", window, "TOPRIGHT", current and -4 or -10, -150 - (index - 1) * 70)
        ns.Fill(tab, "BACKGROUND", current and 0.36 or 0.1, current and 0.08 or 0.07, current and 0.05 or 0.06, 0.96):SetAllPoints()
        ns.Border(tab, 2, current and 0.95 or 0.48, current and 0.74 or 0.35, current and 0.28 or 0.15)
        local symbol = ns.Symbol(tab, page[2], 44)
        symbol:SetPoint("CENTER")
        symbol:SetAlpha(current and 1 or 0.7)
        tab:SetScript("OnClick", function() ns.OpenPage(page[1]) end)
        -- Some pages are only there for those who may use them.
        if page[4] then ns.Watch(function() tab:SetShown(page[4]()) end) end
        if page[1] == "LootPactDev" then
            local count = ns.Text(tab, 17, { 1, 0.85, 0.3 })
            count:SetPoint("TOPRIGHT", -5, -4)
            ns.Watch(function() count:SetText(ns.UnreadReports() > 0 and ns.UnreadReports() or "") end)
        end
        tab:SetScript("OnEnter", function(self)
            symbol:SetAlpha(1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(page[3])
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", function()
            symbol:SetAlpha(current and 1 or 0.7)
            GameTooltip:Hide()
        end)
    end
end

--- The carved window. Everything inside uses the artwork's own coordinates.
function ns.Window(name, title)
    local window = CreateFrame("Frame", name, UIParent)
    window:SetSize(W, H)
    window:SetScale(ns.db.scale)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local middleX, middleY = UIParent:GetCenter()
        ns.PlacePages(x - middleX / ns.db.scale, y - middleY / ns.db.scale)
        ns.dragged = true
    end)
    window:Hide()
    windows[name] = window
    AddTabs(window, name)
    table.insert(UISpecialFrames, name)

    local art = window:CreateTexture(nil, "BACKGROUND")
    art:SetTexture(ns.ART .. "frame")
    art:SetTexCoord(0, 1632 / 2048, 0, 1020 / 1024)
    art:SetAllPoints()

    window.title = ns.Text(window, 32, { 1, 0.84, 0.42 }, true)
    window.title:SetPoint("CENTER", window, "TOP", 0, -56)
    window.title:SetText(title)
    window.subtitle = ns.Text(window, 16, { 0.94, 0.85, 0.66 })
    window.subtitle:SetPoint("CENTER", window, "TOP", 0, -83)

    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetSize(44, 44)
    close:SetPoint("TOPRIGHT", -48, -84)
    close:SetScript("OnClick", function() window:Hide() end)

    -- On every page: a warning when others have a newer version.
    local update = CreateFrame("Button", nil, window)
    update:SetSize(214, 28)
    update:SetPoint("TOPRIGHT", -100, -86)
    ns.Fill(update, "BACKGROUND", 0.55, 0.1, 0.06, 0.96):SetAllPoints()
    ns.Border(update, 1, 1, 0.75, 0.3)
    local news = ns.Text(update, 15, { 1, 0.92, 0.7 })
    news:SetPoint("CENTER")
    update:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Please update LootPact")
        GameTooltip:AddLine("You have " .. ns.VERSION .. ". With different versions, points and lists may not reach you.", 1, 1, 1, true)
        GameTooltip:AddLine("Click to see how.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    update:SetScript("OnLeave", function() GameTooltip:Hide() end)
    update:SetScript("OnClick", function() ns.ShowUpdate() end)
    ns.Watch(function()
        update:SetShown(ns.newest ~= nil)
        news:SetText("Update: " .. (ns.newest or "") .. " is out")
    end)
    update:Hide()

    -- On every page: tell the developer about exactly this place.
    window.pageTitle = title
    local feedback = CreateFrame("Button", nil, window)
    feedback:SetSize(132, 28)
    feedback:SetPoint("TOPLEFT", 172, -86)
    ns.Fill(feedback, "BACKGROUND", 0.1, 0.07, 0.06, 0.9):SetAllPoints()
    local Edge = ns.Border(feedback, 1, 0.6, 0.44, 0.18)
    ns.Symbol(feedback, "bug", 22):SetPoint("LEFT", 6, 0)
    local label = ns.Text(feedback, 15, ns.CREAM)
    label:SetPoint("LEFT", 34, 0)
    label:SetText("Feedback")
    feedback:SetScript("OnEnter", function() Edge(1, 0.8, 0.35, 1) end)
    feedback:SetScript("OnLeave", function() Edge(0.6, 0.44, 0.18, 1) end)
    feedback:SetScript("OnClick", function() ns.OpenFeedback(window) end)
    return window
end

function ns.Parchment(parent, wide)
    local sheet = CreateFrame("Frame", nil, parent)
    sheet:SetSize(wide and 640 or 392, 666)
    sheet:SetPoint("TOPLEFT", 62, -126)
    local art = sheet:CreateTexture(nil, "BACKGROUND")
    art:SetTexture(ns.ART .. (wide and "parchment-wide" or "parchment"))
    art:SetTexCoord(0, wide and 768 / 1024 or 470 / 512, 0, 799 / 1024)
    art:SetAllPoints()
    return sheet
end

--- An enamel button in three pieces, so any width keeps its corners.
function ns.Button(parent, width, label, symbol, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 58)
    local pieces = {}
    -- Each piece: its width here, and its left and right edge in the artwork.
    for index, piece in ipairs({ { 24, 0, 48 }, { width - 48, 48, 432 }, { 24, 432, 480 } }) do
        local texture = button:CreateTexture(nil, "BACKGROUND")
        texture:SetSize(piece[1], 64)
        texture:SetTexCoord(piece[2] / 512, piece[3] / 512, 0, 1)
        if index == 1 then texture:SetPoint("TOPLEFT") else texture:SetPoint("LEFT", pieces[index - 1], "RIGHT") end
        pieces[index] = texture
    end
    button.glow = button:CreateTexture(nil, "BORDER")
    button.glow:SetPoint("TOPLEFT", 9, -9)
    button.glow:SetPoint("BOTTOMRIGHT", -9, 9)
    button.glow:SetColorTexture(1, 0.75, 0.25, 0.28)
    button.glow:Hide()
    button.label = ns.Text(button, 17, { 1, 0.88, 0.54 }, true)
    button.label:SetPoint("CENTER", symbol and 13 or 0, 1)
    button.label:SetText(label)
    if symbol then ns.Symbol(button, symbol, 34):SetPoint("LEFT", 14, 1) end

    local function Paint()
        local dull = button.grey or not (button:IsEnabled() or button.chosen)
        for _, piece in ipairs(pieces) do piece:SetTexture(ns.ART .. (dull and "button-grey" or "button")) end
        button:SetAlpha((button:IsEnabled() or button.chosen) and 1 or 0.6)
        button.glow:SetShown(button.chosen or false)
    end
    --- chosen: it glows. grey: a quieter button.
    function button:Style(enabled, chosen, grey)
        self:SetEnabled(enabled and true or false)
        self.chosen, self.grey = chosen, grey
        Paint()
    end
    button:SetScript("OnEnter", function(self)
        if self:IsEnabled() then self.glow:Show() end
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
        Paint()
    end)
    button:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick()
    end)
    button:Style(true)
    return button
end

--- An item icon with a quality border and the game's tooltip.
function ns.ItemIcon(parent, size)
    local icon = CreateFrame("Button", nil, parent)
    icon:SetSize(size, size)
    ns.Fill(icon, "BACKGROUND", 0, 0, 0):SetAllPoints()
    local picture = icon:CreateTexture(nil, "ARTWORK")
    picture:SetPoint("TOPLEFT", 2, -2)
    picture:SetPoint("BOTTOMRIGHT", -2, 2)
    picture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local Colour = ns.Border(icon, size > 60 and 3 or 2, 1, 1, 1)
    function icon:SetItem(link)
        self.link = link
        self:SetShown(link ~= nil)
        if not link then return end
        picture:SetTexture(C_Item.GetItemIconByID(tonumber(link:match("item:(%d+)"))))
        local quality = select(3, C_Item.GetItemInfo(link)) or 1
        -- The game adds a fourth value here, a text code, which isn't a colour.
        local r, g, b = C_Item.GetItemQualityColor(quality)
        Colour(r, g, b, 1)
    end
    icon:SetScript("OnEnter", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function(self)
        if not self.link then return end
        HandleModifiedItemClick(select(2, C_Item.GetItemInfo(self.link)) or self.link)
    end)
    return icon
end

--- A raider's row in their class colour.
function ns.Row(parent, width, height)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    ns.Fill(row, "BACKGROUND", 0.07, 0.06, 0.08):SetAllPoints()
    local wash = ns.Fill(row, "BORDER", 1, 1, 1)
    wash:SetPoint("TOPLEFT", 1, -1)
    wash:SetPoint("BOTTOMLEFT", 1, 1)
    wash:SetWidth(width * 0.45)
    local edge = ns.Fill(row, "ARTWORK", 1, 1, 1)
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(6)
    row.Outline = ns.Border(row, 2, 0.36, 0.27, 0.12)
    row.name = ns.Text(row, 21)
    row.name:SetJustifyH("LEFT")
    row.note = ns.Text(row, 14, ns.DIM)
    --- A small coloured tag after the name.
    local function Tag(text, r, g, b, ink)
        local tag = CreateFrame("Frame", nil, row)
        tag:SetSize(text == "Dev" and 42 or 50, 20)
        ns.Fill(tag, "BACKGROUND", r, g, b):SetAllPoints()
        local label = ns.Text(tag, 13, ink)
        label:SetPoint("CENTER")
        label:SetText(text)
        return tag
    end
    row.merc = Tag("Merc", 0.8, 0.62, 0.32, ns.INK)
    row.merc:SetPoint("LEFT", row.name, "RIGHT", 9, 0)
    row.dev = Tag("Dev", 0.45, 0.16, 0.62, { 1, 0.9, 0.6 })

    function row:SetPerson(name, class, merc)
        local colour = RAID_CLASS_COLORS[class or ""] or NORMAL_FONT_COLOR
        self.name:SetText(name)
        -- A little lighter than the class colour, to stand out from the wash.
        self.name:SetTextColor(colour.r * 0.7 + 0.3, colour.g * 0.7 + 0.3, colour.b * 0.7 + 0.3)
        edge:SetVertexColor(colour.r, colour.g, colour.b)
        wash:SetGradient("HORIZONTAL", CreateColor(colour.r, colour.g, colour.b, 0.36), CreateColor(colour.r, colour.g, colour.b, 0))
        self.merc:SetShown(merc or false)
        self.dev:SetShown(ns.IsDev(name))
        self.dev:ClearAllPoints()
        self.dev:SetPoint("LEFT", merc and self.merc or self.name, "RIGHT", 9, 0)
        -- Long names get smaller instead of running into the next column.
        self.name:SetFont(STANDARD_TEXT_FONT, #name > 20 and 16 or #name > 15 and 18 or 21, "")
    end
    return row
end
