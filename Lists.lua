-- Best in slot lists: up to five items per slot for every spec, kept by the
-- officers and shared through the guild book. When someone rolls best in slot,
-- the lists for their class say whether it is.

local _, ns = ...

ns.LIST_LENGTH = 5
ns.SPECS = {
    WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution", "Shockadin" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival", "Survival Melee" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Cat", "Bear", "Restoration" },
}
ns.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

-- The slots on the page, by the game's own slot numbers.
ns.PLACES = {
    { 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 9, "Wrist" }, { 10, "Hands" }, { 6, "Waist" },
    { 7, "Legs" }, { 8, "Feet" }, { 11, "Ring", 2 }, { 13, "Trinket", 2 }, { 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged" },
}
local PLACE = {}
for _, place in ipairs(ns.PLACES) do PLACE[place[1]] = place end
local MAIN = { INVTYPE_WEAPONOFFHAND = 17, INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17 }

function ns.PlaceName(place) return PLACE[place] and PLACE[place][2] or "?" end

function ns.ClassName(class)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class or ""] or (class or "?"):sub(1, 1) .. (class or ""):sub(2):lower()
end

local function ItemID(link) return tonumber(link) or tonumber(tostring(link):match("item:(%d+)")) end

--- The slot an item belongs in, and a second one if it fits in either hand.
function ns.PlaceOf(link)
    local where = select(4, C_Item.GetItemInfoInstant(ItemID(link) or 0))
    local slots = ns.EQUIP_SLOTS[where or ""]
    if not slots then return nil end
    return MAIN[where] or slots[1], where == "INVTYPE_WEAPON" and 17 or nil
end

--- The items for one slot, best first.
function ns.List(class, spec, place)
    local lists = ns.State().lists[class .. spec]
    return lists and lists[place] or {}
end

--- How many at the top of a list count as best. You wear two rings and two
--- trinkets, so that is two for those unless the list says otherwise.
function ns.BestCount(list, place) return list.best or PLACE[place][3] or 1 end

--- How good an item is for a class: the best place it has on any of its lists.
--- Returns position, spec name, whether that counts as best, and whether the
--- class has a list for this slot at all, and if the rest are in order.
function ns.FindOnLists(class, link, only)
    local first, second = ns.PlaceOf(link)
    local id, best, where, isBest, any, ranked = ItemID(link), nil, nil, false, false, true
    if not first or not ns.SPECS[class or ""] then return nil end
    for spec, name in ipairs(ns.SPECS[class]) do
        for _, place in ipairs((not only or only == spec) and { first, second } or {}) do
            for position, item in ipairs(ns.List(class, spec, place)) do
                any = true
                local isTop = position <= ns.BestCount(ns.List(class, spec, place), place)
                if item == id and (not best or (isTop and not isBest) or (isTop == isBest and position < best)) then
                    best, where, isBest = position, name, position <= ns.BestCount(ns.List(class, spec, place), place)
                    ranked = ns.List(class, spec, place).best == nil
                end
            end
        end
    end
    return best, where, isBest, any, ranked
end

--- One line about it, a colour, and a shorter line. Nil when the lists have
--- nothing to say. The guild's own lists count first, then OneForAll's.
function ns.ListText(class, link, claimed)
    local position, spec, isBest, any, ranked = ns.FindOnLists(class, link)
    if isBest then return "Guild list: best for " .. spec, ns.GOOD, "Best: " .. spec end
    local rank, name, source, looked = nil, nil, nil, nil
    if ns.PlaceOf(link) and ns.SPECS[class or ""] then rank, name, source, looked = ns.FindOutside(class, ItemID(link)) end
    if rank == 1 and source.key == "t1" then return "Raid list: best for " .. name, ns.GOOD, "Best: " .. name end
    if position then
        return "Guild list: " .. (ranked and "number " .. position or "good, not best,") .. " for " .. spec, ns.GOLD,
            (ranked and "No. " .. position or "Good") .. ": " .. spec
    end
    if rank then
        return source.name .. " list: " .. (rank == 1 and "best" or "number " .. rank) .. " for " .. name, ns.GOLD,
            source.name .. " " .. rank .. ": " .. name
    end
    if (any or looked) and claimed then return "Not on the " .. ns.ClassName(class) .. " lists", ns.BAD, "Not on the lists" end
end

--- Changing them ------------------------------------------------------------------

local function Same(a, b)
    if #a ~= #b or a.best ~= b.best then return false end
    for index, id in ipairs(a) do if b[index] ~= id then return false end end
    return true
end

function ns.SetList(class, spec, place, items)
    if Same(items, ns.List(class, spec, place)) then return end
    local fields = { unpack(items) }
    if items.best then table.insert(fields, "b" .. items.best) end
    ns.Write("L", class .. spec, place, unpack(fields))
end

--- Say how many at the top of a list are best in slot.
function ns.SetBest(class, spec, place, count)
    if not ns.Need("lists") then return end
    local copy = { unpack(ns.List(class, spec, place)) }
    copy.best = count
    ns.SetList(class, spec, place, copy)
end

--- A copy of a list without one item, to change and save again.
local function Without(list, id)
    local copy = { best = list.best }
    for index, item in ipairs(list) do
        if item ~= id then table.insert(copy, item)
        elseif list.best and index <= list.best then copy.best = copy.best - 1 end
    end
    return copy
end

--- Put an item last on the list of its slot. `wish` is the slot on screen.
function ns.AddToList(class, spec, link, wish)
    if not ns.Need("lists") then return end
    local first, second = ns.PlaceOf(link)
    if not first then return ns.Print("That item isn't something you wear.") end
    local place = second and wish == second and second or first
    local list = Without(ns.List(class, spec, place), ItemID(link))
    if #list >= ns.LIST_LENGTH then return ns.Print("That slot already has " .. ns.LIST_LENGTH .. " items. Remove one first.") end
    table.insert(list, ItemID(link))
    ns.SetList(class, spec, place, list)
    return place
end

function ns.RemoveFromList(class, spec, place, id)
    if ns.Need("lists") then ns.SetList(class, spec, place, Without(ns.List(class, spec, place), id)) end
end

function ns.MoveUp(class, spec, place, position)
    if position < 2 or not ns.Need("lists") then return end
    local list = Without(ns.List(class, spec, place), 0)
    list[position], list[position - 1] = list[position - 1], list[position]
    ns.SetList(class, spec, place, list)
end

--- A whole spec as text, one line per slot, that ReadLists understands.
function ns.WriteOutLists(class, spec)
    local lines = {}
    for _, place in ipairs(ns.PLACES) do
        local parts = {}
        local list = ns.List(class, spec, place[1])
        for index, id in ipairs(list) do parts[index] = "item=" .. id .. (list.best and index <= list.best and "*" or "") end
        if parts[1] then table.insert(lines, place[2] .. ": " .. table.concat(parts, ", ") .. (list.best == 0 and " (none best)" or "")) end
    end
    return table.concat(lines, "\n")
end

--- Find items in any text: item links, web addresses with item=123, or plain
--- numbers. The first one for a slot is the best, unless some have a * after
--- them, or the line says "none best". Returns { [place] = ids },
--- how many were used, and how many weren't something you wear.
function ns.ReadLists(text)
    local found, used, unknown = {}, 0, 0
    local plain = not text:find("item[=:]%d")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local heading, wish = line:match("^%s*(%a[%a ]*):") or "", nil
        for _, place in ipairs(ns.PLACES) do
            if place[2]:lower() == heading:lower() then wish = place[1] end
        end
        local none = line:find("none best", 1, true)
        for number, star in line:gmatch(plain and "%f[%d](%d+)(%*?)" or "item[=:](%d+)(%*?)") do
            local id = tonumber(number)
            -- Without "item=" a small number is more likely a rank or a level.
            if not plain or id > 255 then
                local first, second = nil, nil
                if C_Item.DoesItemExistByID(id) then first, second = ns.PlaceOf(id) end
                local place = second and wish == second and second or first
                if place then
                    found[place] = Without(found[place] or {}, id)
                    if #found[place] < ns.LIST_LENGTH then
                        table.insert(found[place], id)
                        if star == "*" then found[place].best = #found[place] elseif none then found[place].best = 0 end
                        used = used + 1
                    end
                else
                    unknown = unknown + 1
                end
            end
        end
    end
    return found, used, unknown
end

--- Which spec a heading like [Fury Warrior] means.
local function ReadHeading(line)
    local name = line:match("^%s*%[([^%]|]+)%]%s*$")
    if not name then return nil end
    for class, specs in pairs(ns.SPECS) do
        for spec, title in ipairs(specs) do
            if name:lower() == (title .. " " .. class):lower() then return class, spec end
        end
    end
    return "?"
end

--- Replace the slots that the text has items for. The others stay as they are.
--- Headings like [Fury Warrior] fill several specs at once.
function ns.ImportLists(class, spec, text)
    if not ns.Need("lists") then return 0 end
    local parts, current = {}, { class = class, spec = spec, lines = {} }
    table.insert(parts, current)
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        local newClass, newSpec = ReadHeading(line)
        if newClass then
            current = { class = newClass, spec = newSpec, lines = {} }
            table.insert(parts, current)
        else
            table.insert(current.lines, line)
        end
    end
    local total, skipped, filled = 0, 0, {}
    ns.quiet = true
    for _, part in ipairs(parts) do
        if part.spec then
            local found, used, unknown = ns.ReadLists(table.concat(part.lines, "\n"))
            for place, items in pairs(found) do ns.SetList(part.class, part.spec, place, items) end
            total, skipped = total + used, skipped + unknown
            if used > 0 then table.insert(filled, ns.SPECS[part.class][part.spec] .. " " .. ns.ClassName(part.class)) end
        end
    end
    ns.quiet = nil
    ns.Changed()
    if total == 0 then ns.Print("No items found in that text. It needs item numbers, item links or web addresses with item=123.")
    else
        ns.Print("Saved " .. total .. " items for " .. (#filled == 1 and filled[1] or #filled .. " specs") .. "."
            .. (skipped > 0 and " Skipped " .. skipped .. " that you can't wear or that this game doesn't have." or "")
            .. (#filled > 3 and not ns.testing and " It takes a few minutes to reach everyone in the guild." or ""))
        if ns.testing then ns.Print("This is practice, so it isn't kept. Type /pact dev, press Stop test and paste it again to save it.") end
    end
    return total
end
