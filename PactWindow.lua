-- "The raid pact": tonight's rules on parchment, and who has said yes.

local _, ns = ...

local ROWS, LEFT, WIDTH = 7, 724, 574
local window, sheet, rows, offset = nil, nil, {}, 0
local lines, dials = {}, {}

local RULES = {
    { "dice", "Everyone rolls in the open", function() return "Guild and mercs all use the game's own /roll. Everybody sees every number." end },
    { "best", "Best in slot, upgrade, off spec", function() return "/roll 100, /roll 99 or /roll 98, and they win in that order. No roll means pass." end },
    { "bag", "Winning makes the next one harder", function(rules) return "Each item you win tonight takes " .. rules.penalty .. " off your later rolls. The same for everyone. Off spec wins are free." end },
    { "roster", "Past raids", function(rules) return (rules.history or 0) == 0 and "Only tonight counts."
        or "Guild members: up to +" .. rules.history .. " if you raid a lot and win little, up to -" .. rules.history .. " the other way. Mercs stay on 0." end },
    { "award", "The price", function() return "Guild members pay DKP for what they win. Mercs pay nothing. DKP never decides who wins." end },
    { "seal", "Kept by the guild", function(rules) return rules.reserved ~= "" and rules.reserved .. "." or "Nothing." end },
}

--- A number with minus and plus, for the one leading.
local function Dial(parent, x, label, key, step, low, high, suffix)
    local text = ns.Text(parent, 15, ns.INK)
    text:SetPoint("BOTTOMLEFT", x, 74)
    text:SetText(label)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(66, 28)
    box:SetPoint("BOTTOMLEFT", x + 32, 40)
    ns.Fill(box, "BACKGROUND", 0.03, 0.02, 0.03):SetAllPoints()
    ns.Border(box, 1, 0.43, 0.32, 0.15)
    local value = ns.Text(box, 17)
    value:SetPoint("CENTER")
    for side, sign in ipairs({ -1, 1 }) do
        local button = CreateFrame("Button", nil, parent)
        button:SetSize(28, 28)
        button:SetPoint("BOTTOMLEFT", side == 1 and x or x + 102, 40)
        ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
        ns.Border(button, 1, 0.69, 0.48, 0.17)
        local mark = ns.Text(button, 20, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign < 0 and "-" or "+")
        button:SetScript("OnClick", function()
            if not ns.IsLeader() or not ns.Need("loot") then return end
            ns.db[key] = math.max(low, math.min(high, ns.db[key] + step * sign))
            ns.Changed()
        end)
    end
    table.insert(dials, function() value:SetText(ns.db[key] .. (suffix or "")) end)
end

local function Draw()
    if not window:IsShown() then return end
    local rules, leading = ns.Rules(), ns.IsLeader() and ns.Can("loot")
    for index, line in ipairs(lines) do line:SetText(RULES[index][3](rules)) end
    for _, update in ipairs(dials) do update() end
    window.dials:SetShown(leading)
    window.from:SetText(leading and "" or ns.offer and "Sent by " .. ns.offer.from or "Waiting for the loot leader to send tonight's rules.")

    local group, accepted = ns.Group(), 0
    for _, member in ipairs(group) do
        member.yes = ns.HasAccepted(member.name)
        if member.yes then accepted = accepted + 1 end
    end
    -- Those still missing come first.
    table.sort(group, function(a, b)
        if a.yes ~= b.yes then return not a.yes end
        return a.name < b.name
    end)
    offset = math.max(0, math.min(offset, #group - ROWS))
    window.count:SetText(accepted .. " of " .. #group .. " accepted")
    for index, row in ipairs(rows) do
        local member = group[index + offset]
        row:SetShown(member ~= nil)
        if member then
            row:SetPerson(member.name, member.class, member.merc)
            local has = ns.users[member.name] or member.name == ns.Me() or (ns.testing and not member.merc)
            local no = ns.declined[member.name] and not member.yes
            row.note:SetText(not member.online and "Offline" or member.name == ns.Me() and "You"
                or ns.Older(ns.users[member.name] or ns.VERSION, ns.newest or ns.VERSION) and "Old version, " .. ns.users[member.name]
                or has and "Has the addon" or "No addon, uses /roll")
            row.answer:SetText(member.yes and "Accepted" or no and "Said no" or ns.posted and "Waiting" or "Not asked yet")
            row.answer:SetTextColor(unpack(member.yes and ns.GOOD or no and ns.BAD or ns.GOLD))
            row.person = member.name
        end
    end
    window.hint:SetText(leading and "Click a name if they said yes some other way." or "")
    window.post:SetShown(leading)
    window.remind:Style(ns.posted or false)
    window.remind:SetShown(leading)
    window.agree:SetShown(not leading and ns.offer ~= nil)
    local mine = ns.HasAccepted(ns.Me())
    window.agree:Style(not mine, mine)
    window.agree.label:SetText(mine and "Accepted" or "I accept")
    window.subtitle:SetText(ns.testing and "Practice, only you see this" or IsInGroup() and "Agree before the first pull" or "Join a group to use it, or try /pact test")
end

function ns.CreatePactWindow()
    window = ns.Window("LootPactRules", "The raid pact")
    sheet = ns.Parchment(window, true)
    local heading = ns.Text(sheet, 23, ns.RED_INK, true)
    heading:SetPoint("TOP", 0, -36)
    heading:SetText("Tonight's loot rules")
    for index, rule in ipairs(RULES) do
        local y = -76 - (index - 1) * 77
        ns.Symbol(sheet, rule[1], 44):SetPoint("TOPLEFT", 40, y)
        local title = ns.Text(sheet, 18, ns.RED_INK, true)
        title:SetPoint("TOPLEFT", 102, y)
        title:SetText(rule[2])
        lines[index] = ns.Text(sheet, 16, ns.INK)
        lines[index]:SetPoint("TOPLEFT", 102, y - 24)
        lines[index]:SetWidth(490)
        lines[index]:SetJustifyH("LEFT")
    end
    window.from = ns.Text(sheet, 16, ns.INK)
    window.from:SetPoint("BOTTOM", 0, 56)
    window.dials = CreateFrame("Frame", nil, sheet)
    window.dials:SetAllPoints()
    Dial(window.dials, 62, "Off per item", "penalty", 5, 0, 50)
    Dial(window.dials, 252, "Seconds to roll", "seconds", 5, 10, 90)
    Dial(window.dials, 442, "All prices", "priceScale", 10, 10, 300, "%")

    local title = ns.Text(window, 21, ns.GOLD, true)
    title:SetPoint("TOPLEFT", LEFT, -128)
    title:SetText("Raid check")
    window.count = ns.Text(window, 18)
    window.count:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH - 52, -130)
    local panel = ns.Panel(window, WIDTH, 532)
    panel:SetPoint("TOPLEFT", LEFT, -164)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    for index = 1, ROWS do
        local row = ns.Row(panel, WIDTH - 28, 58)
        row:SetPoint("TOPLEFT", 14, -12 - (index - 1) * 70)
        row.name:SetPoint("TOPLEFT", 20, -9)
        row.note:SetPoint("BOTTOMLEFT", 20, 8)
        row.answer = ns.Text(row, 18)
        row.answer:SetPoint("RIGHT", -16, 0)
        row:SetScript("OnClick", function(self) ns.ToggleAccepted(self.person) end)
        rows[index] = row
    end
    window.post = ns.Button(window, 276, "Post rules", "scroll", function() ns.PostRules() end)
    window.post.tip = "Writes the rules in raid chat. Everyone can read them, also without the addon."
    window.post:SetPoint("TOPLEFT", LEFT, -708)
    window.remind = ns.Button(window, 286, "Ready check", "seal", function() ns.AskEveryone() end)
    window.remind.tip = "Everyone gets the game's own ready check, also without the addon. Ready means they accept the rules."
    window.remind:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH, -708)
    window.hint = ns.Text(panel, 14, ns.DIM)
    window.hint:SetPoint("BOTTOMLEFT", 16, 4)
    window.agree = ns.Button(window, 290, "I accept", "seal", function() ns.AcceptOffer() end)
    window.agree:SetPoint("TOPRIGHT", window, "TOPLEFT", LEFT + WIDTH, -708)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end

function ns.ShowPactWindow() ns.OpenPage("LootPactRules") end
