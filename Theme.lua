-- The look. "asylum" is the gothic one, "classic" the carved gold one. All the
-- colours in the other files are written for the classic look and translated
-- here, so a page never has to know which one is on.

local _, ns = ...

ns.THEMES = { asylum = "Asylum", classic = "Classic" }
local asylum = false

local COLOURS = {
    GOLD = { 0.60, 0.94, 0.52 }, CREAM = { 0.87, 0.92, 0.88 }, DIM = { 0.55, 0.63, 0.64 },
    INK = { 0.09, 0.10, 0.08 }, RED_INK = { 0.46, 0.02, 0.07 },
    GOOD = { 0.45, 0.95, 0.38 }, BAD = { 1, 0.36, 0.40 },
}

--- Called once the settings are loaded, before any window is made.
function ns.StartTheme()
    if not ns.THEMES[ns.db.theme] then ns.db.theme = "asylum" end
    asylum = ns.db.theme == "asylum"
    ns.asylum, ns.fontScale = asylum, asylum and 1.2 or 1
    if not asylum then return end
    ns.ART = ns.ART .. "Asylum\\"
    ns.FONT = "Interface\\AddOns\\LootPact\\Fonts\\LootPactAsylum.ttf"
    -- Other files hold on to these tables, so change what is in them.
    for name, colour in pairs(COLOURS) do
        for index = 1, 3 do ns[name][index] = colour[index] end
    end
end

--- What the pages are called on the sign. The plain name is still in the tip of
--- each tab, so nobody has to guess.
local SIGNS = {
    LootPactLoot = "Patient Belongings", LootPactRules = "House Rules", LootPactPoints = "The Warden's Office",
    LootPactRaid = "Night Shift", LootPactRoster = "The Inmates", LootPactLists = "Prescriptions",
    LootPactShop = "The Dispensary", LootPactAdmin = "The Staff Room", LootPactDev = "The Laboratory",
}
function ns.SignName(page, title) return asylum and SIGNS[page] or title end

--- Translate a colour for a surface or a line.
function ns.Shade(r, g, b, a)
    if not asylum then return r, g, b, a end
    if r > g and g >= b and r - b > 0.12 then
        if g < 0.25 and r > 0.3 then return 0.42, 0.05, 0.10, a end              -- enamel
        if r > 0.9 then return 0.48, 1, 0.40, a end                              -- chosen
        if g > 0.6 then return 0.74, 0.82, 0.68, a end                           -- bone
        local light = (r + g + b) / 3 * 1.2
        return light * 0.78, light * 0.98, light * 1.10, a                       -- gold becomes steel
    end
    if r < 0.12 and g < 0.12 and b < 0.12 then return r * 0.6, g * 0.95, b * 1.02, a end
    return r, g, b, a
end

--- Translate a colour for writing.
function ns.Tone(colour)
    local r, g, b = colour[1], colour[2], colour[3]
    if asylum and r > 0.6 and g > 0.6 and r - b > 0.12 then
        if b / r < 0.5 then return 0.66, 1, 0.56 end
        return 0.88, 0.96, 0.84
    end
    return r, g, b
end

--- Moving parts --------------------------------------------------------------------

--- A soft light that is added on top of what's under it.
local function Glow(parent, layer, size, r, g, b, a)
    local glow = parent:CreateTexture(nil, layer)
    glow:SetTexture(ns.ART .. "glow")
    glow:SetBlendMode("ADD")
    glow:SetSize(size, size)
    glow:SetVertexColor(r, g, b, a or 1)
    return glow
end

local LIGHTNING = { { 0, 0 }, { 0.05, 0.34 }, { 0.16, 0.10 }, { 0.24, 0.26 }, { 0.75, 0 } }   -- seconds, strength
local function Strength(passed)
    for index = 2, #LIGHTNING do
        local from, to = LIGHTNING[index - 1], LIGHTNING[index]
        if passed <= to[1] then return from[2] + (to[2] - from[2]) * (passed - from[1]) / (to[1] - from[1]) end
    end
end

--- The gothic frame around a window, with its fog and weather.
function ns.DressWindow(window)
    if not asylum then return false end
    -- Three pieces side by side. They reach outside the window on every side.
    for index, piece in ipairs({ { 0, 496, 992 }, { 496, 488, 976 }, { 984, 496, 992 } }) do
        local art = window:CreateTexture(nil, "BACKGROUND", nil, -8)
        art:SetTexture(ns.ART .. "frame" .. index)
        art:SetTexCoord(0, piece[3] / 1024, 0, 1920 / 2048)
        art:SetSize(piece[2], 960)
        art:SetPoint("TOPLEFT", -60 + piece[1], 74)
    end
    local flash = window:CreateTexture(nil, "BACKGROUND", nil, -6)
    flash:SetTexture(ns.ART .. "flash")
    flash:SetBlendMode("ADD")
    flash:SetPoint("TOPLEFT", 30, -100)
    flash:SetSize(1300, 650)
    flash:SetVertexColor(0.75, 0.9, 1, 1)
    flash:SetAlpha(0)
    local fogs = {}
    for index = 1, 2 do
        local fog = window:CreateTexture(nil, "BACKGROUND", nil, -5)
        fog:SetTexture(ns.ART .. "fog", "REPEAT", "CLAMP")
        fog:SetPoint("BOTTOMLEFT", 52, 46)
        fog:SetSize(1256, index == 1 and 330 or 220)
        fog:SetVertexColor(0.62, 0.80, 0.78, index == 1 and 0.16 or 0.24)
        fogs[index] = fog
    end
    local weather, clock, strike = CreateFrame("Frame", nil, window), math.random() * 50, 4 + math.random() * 10
    local function Place()
        for index, fog in ipairs(fogs) do
            local from = (clock * (index == 1 and 0.006 or -0.011)) % 1
            fog:SetTexCoord(from, from + 0.7, 0, 1)
        end
    end
    Place()
    weather:SetScript("OnUpdate", function(_, passed)
        if ns.db.still then return flash:SetAlpha(0) end
        clock, strike = clock + passed, strike - passed
        Place()
        if strike <= 0 then
            local now = Strength(-strike)
            flash:SetAlpha((now or 0) * 0.7)
            if not now then strike = 14 + math.random() * 18 end
        end
    end)

    -- It rises out of the dark when you open it, but not when you turn pages.
    local group = window:CreateAnimationGroup()
    local fade = group:CreateAnimation("Alpha")
    fade:SetFromAlpha(0)
    fade:SetToAlpha(1)
    fade:SetDuration(0.28)
    fade:SetSmoothing("OUT")
    function window.Appear() if not ns.db.still then group:Play() end end
    return true
end

--- Iron corners and a sheen on a dark panel.
function ns.DressPanel(panel)
    if not asylum then return end
    local gloss = panel:CreateTexture(nil, "BORDER")
    gloss:SetTexture(ns.ART .. "gloss")
    gloss:SetBlendMode("ADD")
    gloss:SetVertexColor(0.5, 0.75, 0.8, 0.13)
    gloss:SetPoint("TOPLEFT", 2, -2)
    gloss:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", -2, -60)
    if (panel:GetHeight() or 0) < 60 then return end
    for _, corner in ipairs({ { "TOPLEFT", -4, 4, 0, 1, 0, 1 }, { "TOPRIGHT", 4, 4, 1, 0, 0, 1 }, { "BOTTOMLEFT", -4, -4, 0, 1, 1, 0 }, { "BOTTOMRIGHT", 4, -4, 1, 0, 1, 0 } }) do
        local iron = panel:CreateTexture(nil, "ARTWORK")
        iron:SetTexture(ns.ART .. "corner")
        iron:SetSize(30, 30)
        iron:SetPoint(corner[1], corner[2], corner[3])
        iron:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
    end
end

--- A sheen on a raider's row and light from its edge. Returns a function that
--- gives the light its colour.
function ns.DressRow(row, height)
    if not asylum then return function() end end
    local gloss = row:CreateTexture(nil, "ARTWORK")
    gloss:SetTexture(ns.ART .. "gloss")
    gloss:SetBlendMode("ADD")
    gloss:SetVertexColor(1, 1, 1, 0.20)
    gloss:SetPoint("TOPLEFT", 1, -1)
    gloss:SetPoint("BOTTOMRIGHT", -1, 1)
    local light = Glow(row, "ARTWORK", 10, 1, 1, 1)
    light:SetTexCoord(0.5, 1, 0, 1)
    light:SetSize(120, height - 2)
    light:SetPoint("LEFT", 2, 0)
    return function(r, g, b) light:SetVertexColor(r, g, b, 0.55) end
end

--- An iron plate for a tab.
function ns.DressTab(tab, current)
    if not asylum then return false end
    local plate = tab:CreateTexture(nil, "BACKGROUND")
    plate:SetTexture(ns.ART .. (current and "tab-on" or "tab"))
    plate:SetPoint("TOPLEFT", -2, 2)
    plate:SetPoint("BOTTOMRIGHT", 2, -2)
    if current then Glow(tab, "BORDER", 92, 0.35, 1, 0.3, 0.34):SetPoint("CENTER") end
    return true
end

--- Slowly turning rays behind an item. Returns a function that colours them.
function ns.Halo(parent, icon, size)
    if not asylum then return function() end end
    local rays = parent:CreateTexture(nil, "ARTWORK")
    rays:SetTexture(ns.ART .. "rays")
    rays:SetSize(size, size)
    rays:SetPoint("CENTER", icon, "CENTER")
    local group = rays:CreateAnimationGroup()
    local turn = group:CreateAnimation("Rotation")
    turn:SetDegrees(-360)
    turn:SetDuration(48)
    group:SetLooping("REPEAT")
    if not ns.db.still then group:Play() end
    return function(r, g, b) rays:SetVertexColor(r * 0.55, g * 0.55, b * 0.55, 0.85) end
end

--- The stamp that slams down on the file when an item has found its owner.
--- Returns a function: true shows it, false takes it away.
function ns.Stamp(parent, x, y)
    if not asylum then return function() end end
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(290, 145)
    holder:SetPoint("CENTER", parent, "TOP", x, y)
    holder:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
    local ink = holder:CreateTexture(nil, "OVERLAY")
    ink:SetTexture(ns.ART .. "stamp")
    ink:SetVertexColor(0.62, 0.02, 0.06, 0.86)
    ink:SetAllPoints()
    holder:Hide()
    local group = holder:CreateAnimationGroup()
    local slam, fade = group:CreateAnimation("Scale"), group:CreateAnimation("Alpha")
    slam:SetScaleFrom(2.4, 2.4)
    slam:SetScaleTo(1, 1)
    slam:SetDuration(0.16)
    slam:SetSmoothing("IN")
    fade:SetFromAlpha(0)
    fade:SetToAlpha(1)
    fade:SetDuration(0.10)
    return function(show)
        if show and not holder:IsShown() then
            holder:Show()
            if not ns.db.still then group:Play() end
        elseif not show then
            holder:Hide()
        end
    end
end

--- Changing it ----------------------------------------------------------------------

function ns.AskTheme()
    if InCombatLockdown() then return ns.Print("Wait until the fight is over.") end
    local other = asylum and "classic" or "asylum"
    StaticPopupDialogs.LOOTPACT_THEME = StaticPopupDialogs.LOOTPACT_THEME or {
        text = "Change the look to %s?\nThe game reloads its windows, which takes a few seconds.", button1 = YES, button2 = NO,
        OnAccept = function(_, theme)
            ns.db.theme = theme
            ReloadUI()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("LOOTPACT_THEME", ns.THEMES[other], nil, other)
end

function ns.ToggleEffects()
    ns.db.still = not ns.db.still or nil
    ns.Print(ns.db.still and "Fog, lightning and other movement are off." or "Fog, lightning and other movement are on.")
end
