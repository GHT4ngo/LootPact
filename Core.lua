-- Start-up, saved settings, events and small helpers shared by every file.

local ADDON, ns = ...

ns.VERSION = "0.11.0"
ns.TITLE = "Sanitarium Raid Council"     -- the folder and saved settings are still called LootPact
ns.HOME = "https://github.com/GHT4ngo/LootPact/releases"    -- where to download it
ns.ART = "Interface\\AddOns\\LootPact\\Art\\"
ns.FONT = "Interface\\AddOns\\LootPact\\Fonts\\Cinzel-ExtraBold.ttf"

ns.defaults = {
    penalty = 20,       -- taken off your rolls for each item won tonight
    seconds = 30,       -- time to roll
    reserved = "Recipes and crafting materials",
    prices = {},        -- [itemID] = price set by an officer
    wins = {},          -- [name] = { { item, tier, price, time }, ... } tonight
    accepted = {},      -- [name] = the rules version they said yes to
    books = {},         -- [guild] = the guild book: DKP and shop, see Book.lua
    raids = {},         -- approved raids, oldest first
    points = {},        -- weights; see POINT_DEFAULTS
    feedback = {},      -- reports received, on the developer's computer
    reports = {},       -- your own reports that are waiting to be sent
    mySpec = {},        -- [character] = the spec the loot page compares for, if you chose one
    spec = {},          -- [character] = the spec last looked at on the lists page
    authors = {},       -- [character] = the name of their list in the book
    scale = 0.72,
    sound = 1,          -- 0 off, 1 quiet, 2 medium, 3 loud
    theme = "asylum",   -- or "classic", see Theme.lua
    minimap = { angle = 200 },  -- where the button sits, and whether it is hidden
}

-- Keep our own errors, so they can be read from the saved file.
ns.errors = {}
ns.guild = {}      -- [name] = { rank, title, class, online }, see Guild.lua
do
    local previous = geterrorhandler()
    seterrorhandler(function(message, ...)
        local text = tostring(message)
        if text:find("LootPact", 1, true) and #ns.errors < 40 then
            for _, known in ipairs(ns.errors) do
                if known == text then return previous(message, ...) end
            end
            table.insert(ns.errors, text)
        end
        return previous(message, ...)
    end)
end

--- The game hides some values in boss fights. Using a hidden one is an error.
function ns.Known(value)
    return value ~= nil and not issecretvalue(value)
end

--- The value, or a stand-in when the game hides it.
function ns.Plain(value, fallback)
    if ns.Known(value) then return value end
    return fallback
end

--- Names -------------------------------------------------------------------------
-- On Forever everyone has a first name and a surname, and together they are
-- unique in the whole region. The game gives the surname where it used to give
-- the realm. In LootPact a name is always "First Surname", whatever the source.

--- The full name of someone you can point at.
local function UnitFull(unit)
    local first, surname = UnitName(unit)
    if not ns.Known(first) then return nil end
    if ns.Known(surname) and surname ~= "" and not first:find(" ", 1, true) then return first .. " " .. surname end
    return first
end

function ns.Me() return UnitFull("player") end

--- Turn any spelling the game may use into the full name: "First Surname",
--- "First-Surname", with a realm at the end, or just the first name if only one
--- person in your group or guild has it.
function ns.Name(name)
    if not ns.Known(name) or name == "" then return nil end
    if name:find(" ", 1, true) then
        if name:find("-", 1, true) and not ns.guild[name] then name = name:gsub("%-[^%-]*$", "") end
        return name
    end
    if name:find("-", 1, true) then return (name:gsub("%-", " ", 1)) end
    local found
    local function Look(full)
        if full == name then found = name return true end
        if full:match("^%S+") == name then
            if found and found ~= full then found = name return true end   -- two people: can't tell
            found = full
        end
    end
    if Look(ns.Me()) then return name end
    for _, member in ipairs(ns.Group()) do if Look(member.name) then return found end end
    if found then return found end
    for full in pairs(ns.guild) do if Look(full) then return found end end
    return found or name
end

--- Just the first name, for buttons and other small places.
function ns.First(name) return name:match("^%S+") or name end

function ns.Print(text)
    print("|cffffd100Raid Council:|r " .. text)
end

local handlers = {}
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do securecallfunction(fn, ...) end
end)

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        frame:RegisterEvent(event)
    end
    table.insert(handlers[event], fn)
end

--- Things that want to redraw when anything about the loot changes.
local watchers = {}
function ns.Watch(fn) table.insert(watchers, fn) end
function ns.Changed()
    if ns.quiet then return end   -- a lot is being written; redraw once at the end
    for _, fn in ipairs(watchers) do securecallfunction(fn) end
end

--- Everyone in your group as a list of { name, unit, class, merc, online }.
function ns.Group()
    if ns.Solo() then return ns.PretendGroup() end
    return ns.RealGroup()
end
function ns.RealGroup()
    local list = {}
    local function Add(unit)
        local name = UnitFull(unit)
        if not name then return end
        table.insert(list, {
            name = name, unit = unit, class = select(2, UnitClass(unit)),
            merc = not (UnitIsUnit(unit, "player") or UnitIsInMyGuild(unit)),
            online = UnitIsConnected(unit),
        })
    end
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do Add("raid" .. index) end
    else
        Add("player")
        for index = 1, GetNumSubgroupMembers() do Add("party" .. index) end
    end
    return list
end

function ns.Member(name)
    for _, member in ipairs(ns.Group()) do
        if member.name == name then return member end
    end
end

--- Who runs the loot: the master looter if there is one, else the leader.
function ns.Leader()
    if ns.live then return ns.live.host end
    if ns.testing or not IsInGroup() then return ns.Me() end
    local method, party, raid = C_PartyInfo.GetLootMethod()
    if method == Enum.LootMethod.Masterlooter then
        local unit
        if IsInRaid() then
            unit = raid and "raid" .. raid
        elseif party then
            unit = party == 0 and "player" or "party" .. party
        end
        for _, member in ipairs(unit and ns.Group() or {}) do
            if UnitIsUnit(member.unit, unit) then return member.name end
        end
    end
    for _, member in ipairs(ns.Group()) do
        if UnitIsGroupLeader(member.unit) then return member.name end
    end
end

function ns.IsLeader() return ns.Leader() == ns.Me() end

local function LoadSettings()
    LootPactDB = LootPactDB or {}
    for key, value in pairs(ns.defaults) do
        if LootPactDB[key] == nil then
            LootPactDB[key] = type(value) == "table" and CopyTable(value) or value
        end
    end
    ns.db = LootPactDB
    -- The game was closed in the middle of a test: take back your own settings.
    ns.RestoreSettings()
    for key, value in pairs(ns.POINT_DEFAULTS) do
        if ns.db.points[key] == nil then ns.db.points[key] = value end
    end
    ns.db.errors = ns.errors
    -- "Tonight" ends by itself when nothing has been won for ten hours.
    if ns.db.lastWin and time() - ns.db.lastWin > 36000 then ns.NewRaid(true) end
end

--- Forget tonight's wins and who has accepted the rules.
function ns.NewRaid(silent)
    if ns.testing then
        ns.testWins, ns.testAccepted = {}, {}
        return ns.Changed()
    end
    ns.db.wins, ns.db.accepted, ns.db.lastWin = {}, {}, nil
    if not silent then ns.Print("New raid. Nobody has won anything yet.") end
    ns.Changed()
end

ns.On("PLAYER_LOGIN", function()
    LoadSettings()
    ns.StartTheme()
    ns.StartComm()
    ns.StartLiveTests()
    ns.StartGuild()
    ns.StartRolls()
    ns.StartPact()
    ns.StartGear()
    ns.StartUpgrade()
    ns.StartRaidLog()
    ns.StartPrep()
    ns.StartMeter()
    ns.StartShop()
    ns.StartFeedback()
    ns.StartAddons()
    ns.CreateLootWindow()
    ns.CreatePactWindow()
    ns.CreateRaidWindow()
    ns.CreatePointsWindow()
    ns.CreateShopWindow()
    ns.CreateRosterWindow()
    ns.CreateListsWindow()
    ns.CreateAdminWindow()
    ns.CreateDevWindows()
    ns.CreatePracticeBar()
    ns.CreateMinimapButton()
end)

local HELP = {
    "/pact  -  the rules and who has accepted them",
    "/pact loot  -  the loot window",
    "/pact addons  -  who has the addons that make everything work",
    "/pact raid  -  start, end and approve a raid night",
    "/pact roster  -  everyone's DKP, attendance and loot",
    "/pact bis  -  the best in slot lists",
    "/pact shop  -  buy from and sell to the guild",
    "/pact shop [item link]  -  officers: add or change an item",
    "/pact give Name 50 why  -  officers: give DKP, or take it with -50",
    "/pact admin  -  give people ranks and choose what each rank may do",
    "/pact settings  -  loot rules, DKP debt and what everything is worth",
    "/pact add [item link]  -  put an item up for rolling",
    "/pact price [item link] 150  -  set your own price (0 removes it)",
    "/pact keep Recipes and materials  -  what the guild keeps, shown in the rules",
    "/pact minimap  -  show or hide the button on the minimap",
    "/pact theme  -  switch between the asylum look and the classic one",
    "/pact effects  -  turn fog, lightning and other movement on or off",
    "/pact version  -  which version you have, and whether there is a newer one",
    "/pact new  -  start a new raid: forgets tonight's wins",
    "/pact test  -  try it alone with pretend raiders; nothing is sent or saved",
    "/pact test group  -  test with the real people in your group; nothing in it is real",
    "/pact clear  -  guild master: wipe all DKP, raids, loot and orders before you go live",
    "/pact dev  -  show or hide the test tools",
}

SLASH_LOOTPACT1, SLASH_LOOTPACT2, SLASH_LOOTPACT3 = "/pact", "/lootpact", "/council"
SlashCmdList.LOOTPACT = function(text)
    local command, rest = text:match("^(%S*)%s*(.-)%s*$")
    command = command:lower()
    if command == "" then
        ns.TogglePage("LootPactRules")
    elseif command == "loot" then
        ns.TogglePage("LootPactLoot")
    elseif command == "addons" then
        ns.OpenAddons()
    elseif command == "raid" then
        ns.TogglePage("LootPactRaid")
    elseif command == "shop" then
        if rest:find("item:") then ns.AddShopItem(rest) else ns.TogglePage("LootPactShop") end
    elseif command == "roster" then
        ns.TogglePage("LootPactRoster")
    elseif command == "bis" then
        ns.TogglePage("LootPactLists")
    elseif command == "minimap" then
        ns.ToggleMinimapButton()
    elseif command == "theme" then
        ns.AskTheme()
    elseif command == "effects" then
        ns.ToggleEffects()
    elseif command == "version" then
        if rest == "test" then ns.NoteVersion("99.0.0", true) else ns.TellVersion() end
    elseif command == "give" then
        local name, amount, why = rest:match("^(.-)%s+(%-?%d+)%s*(.*)$")
        if not name then
            ns.Print("Write it like /pact give Oldmar 50 helped with the bank")
        elseif ns.Need("dkp") then
            name = ns.Name((name:gsub("(%S)(%S*)", function(first, others) return first:upper() .. others end)))
            ns.Write("D", ns.Full(name), amount, why:sub(1, 80))
            ns.Print(name .. " now has " .. ns.Balance(name) .. " DKP.")
        end
    elseif command == "admin" then
        if ns.Need("admin") then ns.TogglePage("LootPactAdmin") end
    elseif command == "points" or command == "settings" then
        ns.TogglePage("LootPactPoints")
    elseif command == "add" and rest:find("item:") then
        if not ns.IsLeader() then ns.Print("Only the one handing out loot can add items.") elseif ns.Need("loot") then ns.AddItem(rest) end
    elseif command == "price" and rest:find("item:") then
        local id = tonumber(rest:match("item:(%d+)"))
        local price = tonumber(rest:match("(%d+)%s*$"))
        if not price or rest:match("|r%s*$") then
            ns.Print("Write the price after the item, like /pact price [item link] 150")
        else
            ns.db.prices[id] = price > 0 and price or nil
            ns.Print(price > 0 and ("Price set to " .. price .. " DKP.") or "Back to the calculated price.")
            ns.Changed()
        end
    elseif command == "keep" then
        -- Has to fit in one chat message with the rest of the line.
        ns.db.reserved = rest:sub(1, 150)
        ns.Print("Kept by the guild: " .. (rest ~= "" and ns.db.reserved or "nothing") .. ".")
        ns.Changed()
    elseif command == "new" then
        ns.NewRaid()
    elseif command == "test" and rest == "group" then
        ns.StartLive()
    elseif command == "test" and rest == "stop" then
        ns.StopTest()
    elseif command == "test" then
        ns.StartTest()
    elseif command == "clear" then
        ns.AskClear()
    elseif command == "dev" and rest == "page" then
        if ns.IsDev() then ns.TogglePage("LootPactDev") else ns.Print("That page is for the developer. Use the Feedback button on any page to reach them.") end
    elseif command == "dev" then
        ns.TogglePracticeBar()
    else
        for _, line in ipairs(HELP) do ns.Print(line) end
    end
end
