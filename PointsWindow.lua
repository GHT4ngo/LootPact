-- "Points and rules": every weight, and what a normal night is worth with them.

local _, ns = ...

local window, updates, preview = nil, {}, {}

local GROUPS = {
    { "hourglass", "Attendance", { { "On time", "onTime", 5 }, { "Each hour", "hour", 1 }, { "Stay to the end", "finish", 5 }, { "Late", "late", 5, -50, 0 }, { "Each hour on the bench", "bench", 1 }, { "Didn't show up", "noShow", 5, -100, 0 } } },
    { "best", "Bosses and roles", { { "Boss killed", "kill", 1 }, { "Wipe on a boss", "wipe", 1 }, { "Raid leader", "leader", 5 }, { "Loot leader", "looter", 5 } } },
    { "flask", "Preparation", { { "Flask on every pull", "flask", 5 }, { "Food on every pull", "food", 5 } } },
    { "bag", "Saving", { { "Weekly decay", "decay", 5, 0, 50, "%" }, { "Most you can save", "cap", 100, 100, 10000 }, { "Past raids on a roll, at most", "history", 5, 0, 30 } } },
}

--- The night on the parchment: three hours, six bosses, two wipes.
local NIGHT = { name = "", seconds = 3 * 3600, onTime = true, stayed = true, kills = 6, wipes = 2,
    flask = 8, food = 8, flaskOf = 8, adjust = 0 }

local function Stepper(parent, x, y, info)
    local label = ns.Text(parent, 17)
    label:SetPoint("TOPLEFT", x, y - 5)
    label:SetText(info[1])
    local key, step, low, high = info[2], info[3], info[4] or 0, info[5] or 100
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(68, 28)
    box:SetPoint("TOPRIGHT", -50, y)
    ns.Fill(box, "BACKGROUND", 0.02, 0.02, 0.02):SetAllPoints()
    ns.Border(box, 1, 0.43, 0.32, 0.15)
    local value = ns.Text(box, 17)
    value:SetPoint("CENTER")
    for side, sign in ipairs({ -1, 1 }) do
        local button = CreateFrame("Button", nil, parent)
        button:SetSize(28, 28)
        button:SetPoint("TOPRIGHT", side == 1 and -122 or -18, y)
        ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
        ns.Border(button, 1, 0.69, 0.48, 0.17)
        local mark = ns.Text(button, 20, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign < 0 and "-" or "+")
        button:SetScript("OnClick", function()
            if not ns.Need("raid") then return end
            ns.SetWeight(key, math.max(low, math.min(high, ns.Weights()[key] + step * sign)))
        end)
    end
    table.insert(updates, function(weights)
        local amount = weights[key]
        value:SetText(amount == 0 and "Off" or amount .. (info[6] or ""))
        value:SetTextColor(unpack(amount == 0 and ns.DIM or ns.CREAM))
    end)
end

local function Draw()
    if not window:IsShown() then return end
    local weights = ns.Weights()
    for _, update in ipairs(updates) do update(weights) end
    local total, lines = ns.Earned(NIGHT, {}, weights)
    for index, line in ipairs(preview) do
        line.left:SetText(lines[index] and lines[index].label or "")
        line.value:SetText(lines[index] and (lines[index].amount > 0 and "+" or "") .. lines[index].amount or "")
    end
    window.total:SetText(total)
    local chest = ns.CalculatePrice(66, 4, "INVTYPE_CHEST", ns.db.priceScale)
    local weapon = ns.CalculatePrice(66, 4, "INVTYPE_2HWEAPON", ns.db.priceScale)
    window.worth:SetText(total > 0 and ("Epic chest, %d DKP: %.1f raids\nEpic two-hander, %d DKP: %.1f raids")
        :format(chest, chest / total, weapon, weapon / total) or "")
end

function ns.CreatePointsWindow()
    window = ns.Window("LootPactPoints", "Points and rules")
    window.subtitle:SetText("The same for the whole guild")
    for index, group in ipairs(GROUPS) do
        local column, row = (index - 1) % 2, math.floor((index - 1) / 2)
        local panel = ns.Panel(window, 410, row == 0 and 332 or 200)
        panel:SetPoint("TOPLEFT", 62 + column * 424, -126 - row * 344)
        ns.Symbol(panel, group[1], 34):SetPoint("TOPLEFT", 14, -12)
        local title = ns.Text(panel, 19, ns.GOLD, true)
        title:SetPoint("TOPLEFT", 58, -19)
        title:SetText(group[2])
        for number, info in ipairs(group[3]) do Stepper(panel, 20, -62 - (number - 1) * 44, info) end
    end
    local note = ns.Text(window, 16, ns.DIM)
    note:SetPoint("TOPLEFT", 66, -684)
    note:SetWidth(820)
    note:SetJustifyH("LEFT")
    note:SetText("Mercs earn nothing and pay nothing. Points off per item, seconds to roll and prices are on the rules page.")

    local sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    local heading = ns.Text(sheet, 21, ns.RED_INK, true)
    heading:SetPoint("TOP", 0, -36)
    heading:SetText("A normal raid night")
    for index = 1, 9 do
        local left, value = ns.Text(sheet, 17, ns.INK), ns.Text(sheet, 17, { 0.13, 0.4, 0.05 })
        value:SetShadowOffset(0, 0)
        left:SetPoint("TOPLEFT", 34, -84 - (index - 1) * 38)
        value:SetPoint("TOPRIGHT", -34, -84 - (index - 1) * 38)
        preview[index] = { left = left, value = value }
    end
    local line = ns.Fill(sheet, "ARTWORK", 0.48, 0.29, 0.1, 0.5)
    line:SetSize(324, 2)
    line:SetPoint("TOP", 0, -440)
    local label = ns.Text(sheet, 20, ns.RED_INK, true)
    label:SetPoint("TOPLEFT", 34, -466)
    label:SetText("Total")
    window.total = ns.Text(sheet, 38, ns.RED_INK, true)
    window.total:SetPoint("TOPRIGHT", -34, -454)
    window.worth = ns.Text(sheet, 16, ns.INK)
    window.worth:SetPoint("TOPLEFT", 34, -530)
    window.worth:SetJustifyH("LEFT")
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end
