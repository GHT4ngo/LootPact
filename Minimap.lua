-- The button on the minimap. Click for LootPact, right-click for the guild,
-- drag to move it around the edge.

local _, ns = ...

local button

local function Place()
    local angle, radius = math.rad(ns.db.minimap.angle or 200), Minimap:GetWidth() / 2 + 6
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function Follow()
    local x, y = GetCursorPosition()
    local middleX, middleY = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    if not middleX or not ns.Known(x) then return end
    ns.db.minimap.angle = math.deg(math.atan2(y / scale - middleY, x / scale - middleX)) % 360
    Place()
end

function ns.CreateMinimapButton()
    button = CreateFrame("Button", "LootPactMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    local back = button:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetSize(24, 24)
    back:SetPoint("CENTER", 0, 1)
    ns.Symbol(button, "seal", 22):SetPoint("CENTER", 0, 1)
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(54, 54)
    ring:SetPoint("TOPLEFT")
    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then ns.TogglePage("LootPactRoster") else ns.ToggleLastPage() end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", Follow)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("LootPact")
        GameTooltip:AddLine("You have " .. ns.Balance(ns.Me()) .. " DKP", 1, 1, 1)
        GameTooltip:AddLine("Click to open. Right-click for the guild. Drag to move.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Place()
    button:SetShown(not ns.db.minimap.hidden)
end

function ns.ToggleMinimapButton()
    ns.db.minimap.hidden = not ns.db.minimap.hidden or nil
    button:SetShown(not ns.db.minimap.hidden)
    ns.Print(ns.db.minimap.hidden and "The minimap button is hidden. /pact minimap brings it back." or "The minimap button is back.")
end
