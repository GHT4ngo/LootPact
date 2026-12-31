-- Which addons this one works together with, and who in the raid has them.
-- Nobody can look into someone else's game: each addon tells the others itself.

local _, ns = ...

local WORKS, OFF, MISSING = 2, 1, 0

--- `need` says who should have it, `has` whether it is there and works.
ns.HELPERS = {
    { key = "OneForAll", name = "OneForAll", who = "Everyone in the guild",
        what = "Best in slot lists for every class, and which potions and elixirs to look for.",
        need = function() return true end, has = function() return ns.HasOneForAll() end },
    { key = "Auctionator", name = "Auctionator", who = "Those who manage the guild shop",
        what = "Auction house prices in the shop. Scan the auction house now and then.",
        need = function(name) return ns.Can("shop", name) end,
        has = function() return type(Auctionator) == "table" and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil end },
    { key = "Details", name = "Details", who = "Those who run raids",
        what = "Keeps the numbers of every boss fight, if the game's own meter has been emptied.",
        need = function(name) return ns.Can("raid", name) end,
        has = function() return type(Details) == "table" and type(Details.GetCombatSegments) == "function" end },
}

ns.helpers = {}     -- [name] = { WORKS, OFF or MISSING for each of the above }

--- What you have yourself.
function ns.MyHelpers()
    local list = {}
    for index, helper in ipairs(ns.HELPERS) do
        local ok, works = pcall(helper.has)
        list[index] = ok and works and WORKS or C_AddOns.DoesAddOnExist(helper.key) and OFF or MISSING
    end
    return list
end

--- The same as text, to send along with the version: "210".
function ns.HelperCode() return table.concat(ns.MyHelpers()) end

function ns.NoteHelpers(name, code)
    if type(code) ~= "string" or not code:match("^[012]+$") then return end
    local list = {}
    for digit in code:gmatch("%d") do table.insert(list, tonumber(digit)) end
    ns.helpers[name] = list
end

--- What to write about one person and one helper: a word, and how it is:
--- "good", "bad", or "dim" when it doesn't matter.
local function State(person, number)
    local helper = ns.HELPERS[number]
    local list = person.name == ns.Me() and ns.MyHelpers() or ns.helpers[person.name]
    local state = list and list[number]
    if state == WORKS then return "Yes", "good" end
    if person.merc or not helper.need(person.name) then return state == OFF and "Turned off" or "Not needed", "dim" end
    if not state then return "Can't tell", "dim" end
    return state == OFF and "Turned off" or "Missing", "bad"
end

--- Everyone in the group, as { name, class, merc, version, note, tone, cells }.
--- Those with something to fix come first.
function ns.CheckAddons()
    local list = {}
    for index, person in ipairs(ns.Group()) do
        local me = person.name == ns.Me()
        local version = me and ns.VERSION or ns.users[person.name]
        if ns.testing and not me and not person.merc then
            -- A pretend raid with a bit of everything.
            version = index % 5 == 0 and "0.9.2" or index % 7 ~= 0 and ns.VERSION or nil
            ns.helpers[person.name] = version and { index % 3 == 0 and MISSING or WORKS, index % 4 == 0 and OFF or WORKS, WORKS } or nil
        end
        local entry = { name = person.name, class = person.class, merc = person.merc, online = person.online, cells = {}, wrong = 0 }
        local old = version and ns.Older(version, ns.newest or ns.VERSION)
        if version then entry.cells[1] = { old and "Old, " .. version or version, old and "bad" or "good" }
        elseif not person.online then entry.cells[1] = { "Offline", "dim" }
        elseif person.merc then entry.cells[1] = { "Not needed", "dim" }
        else entry.cells[1] = { "Missing", "bad" } end
        for number in ipairs(ns.HELPERS) do entry.cells[number + 1] = { State(person, number) } end
        for _, cell in ipairs(entry.cells) do if cell[2] == "bad" then entry.wrong = entry.wrong + 1 end end
        table.insert(list, entry)
    end
    table.sort(list, function(a, b)
        if a.wrong ~= b.wrong then return a.wrong > b.wrong end
        if a.merc ~= b.merc then return not a.merc end
        return a.name < b.name
    end)
    return list
end

--- Ask everyone's addon again.
function ns.AskAddons()
    ns.Send("HELLO", ns.VERSION, ns.HelperCode())
    ns.Print(IsInGroup() and "Asking everyone. The answers come within a few seconds." or "You aren't in a group, so this only shows your own addons.")
    ns.Changed()
end

--- Write in the raid chat who needs what. Whispering everyone would be spam.
function ns.TellMissing()
    local names, said = { ns.TITLE }, false
    for number, helper in ipairs(ns.HELPERS) do names[number + 1] = helper.name end
    local list = ns.CheckAddons()
    for number, addon in ipairs(names) do
        local get, update = {}, {}
        for _, entry in ipairs(list) do
            local cell = entry.cells[number]
            if cell[2] == "bad" then table.insert(cell[1]:find("^Old") and update or get, entry.name) end
        end
        for text, people in pairs({ ["Please install or turn on "] = get, ["Please update "] = update }) do
            local line
            for _, name in ipairs(people) do
                if line and #line + #name > 230 then ns.Say(line) line = nil end
                line = line and line .. ", " .. name or text .. addon .. ": " .. name
            end
            if line then ns.Say(line) said = true end
        end
    end
    if not said then ns.Print("Nobody is missing anything.") end
end

--- Tell you once what you are missing yourself, and again only if it changes.
local function TellMe()
    if not IsInGuild() then return end
    local me, lacking = { name = ns.Me() }, {}
    for number, helper in ipairs(ns.HELPERS) do
        local word, tone = State(me, number)
        if tone == "bad" then table.insert(lacking, helper.name .. (word == "Turned off" and " (turned off)" or "")) end
    end
    local text = table.concat(lacking, ", ")
    if text ~= (ns.db.lacking or "") and text ~= "" then
        ns.Print("Everything works best together with " .. text .. ". Type /pact addons to see why.")
    end
    ns.db.lacking = text
end

--- Your rank isn't known until the guild has loaded, so wait a little.
function ns.StartAddons() C_Timer.After(20, TellMe) end
