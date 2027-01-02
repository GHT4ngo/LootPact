-- Keeps the record of a raid night: who was there, for how long, which bosses
-- died, who had a flask. The loot leader's addon does this for everybody, so
-- mercs and guild members without the addon are counted too.

local _, ns = ...

local LATE_AFTER = 300      -- seconds after the start before you count as late
local KEEP = 40             -- raids remembered

local DETAILED = 5          -- raids that keep the numbers for every single fight

local seen = {}             -- [name] = { flask, elixir, boost, names, at }: buffs when last readable
local pull = nil            -- the boss fight going on
local dead = {}

--- Where the record lives: the saved file, or a pretend one while practising.
function ns.Store() return ns.testing and ns.testStore or ns.db end

--- Seconds since 1970. Practice can move this clock forward.
function ns.Now() return GetServerTime() + (ns.testing and ns.testStore.shift or 0) end

local function Join(raid, person, late)
    if late == nil then late = ns.Now() - raid.started > LATE_AFTER end
    local member = {
        name = person.name, class = person.class, merc = person.merc or false, seconds = 0,
        onTime = not late, late = late, stayed = false, kills = 0, wipes = 0,
        flask = 0, elixir = 0, boost = 0, flaskOf = 0, potions = 0, deaths = 0, adjust = 0,
        damage = 0, healing = 0, taken = 0, fought = 0, benched = 0, seen = {},
    }
    raid.members[person.name] = member
    return member
end

local function NoteRoles(raid)
    for _, person in ipairs(ns.Group()) do
        if person.unit and UnitIsGroupLeader(person.unit) then raid.leader = person.name end
    end
    if ns.testing then raid.leader = ns.Me() end
    raid.looter = ns.Leader() or raid.looter
end

--- Count the time since last time for everyone who is here.
local function Sample()
    local raid = ns.Store().raid
    if not raid or raid.state ~= "running" then return end
    local passed = math.max(0, ns.Now() - raid.last)
    -- A long hole means you were logged out. Nobody gets paid for that.
    if passed > 900 and not ns.testing then passed = 0 end
    raid.last = ns.Now()
    raid.seconds = raid.seconds + passed
    local here = {}
    for _, person in ipairs(ns.Group()) do
        here[person.name] = true
        local member = raid.members[person.name]
        if not member or member.noShow then
            Join(raid, person)
        elseif member.bench == "raid" then
            -- Benched while standing in the raid: that lasts until you say so.
            if person.online then member.benched = (member.benched or 0) + passed end
        else
            if person.online then member.seconds = member.seconds + passed end
            -- Called in from outside, so no longer on the bench.
            member.bench = nil
        end
    end
    for name, member in pairs(raid.members) do
        if member.bench and not here[name] then member.bench, member.benched = true, (member.benched or 0) + passed end
    end
    NoteRoles(raid)
end
ns.SampleRaid = Sample

--- The night -------------------------------------------------------------

function ns.StartRaid()
    local store = ns.Store()
    if store.raid and store.raid.state ~= "approved" then return end
    if not ns.Need("raid") then return end
    local zone = ns.live and "Test raid" or ns.testing and "Practice raid" or GetInstanceInfo() or "Raid"
    store.raid = {
        zone = zone, group = store.group, started = ns.Now(), last = ns.Now(), seconds = 0, state = "running",
        members = {}, loot = {}, kills = 0, wipes = 0, fights = {},
    }
    -- A new night: nobody has won anything yet. Accepted rules still count.
    if ns.testing then ns.testWins = {} else ns.db.wins, ns.db.lastWin = {}, nil end
    for _, person in ipairs(ns.Group()) do Join(store.raid, person) end
    -- Whoever was put on the bench beforehand.
    local waiting = store.bench or {}
    store.bench = nil
    for name, class in pairs(waiting) do ns.SetBench(name, class ~= "" and class or nil, true) end
    NoteRoles(store.raid)
    if not ns.testing then ns.LearnConsumables() end
    ns.Sound("gateopen")
    ns.Print("Raid started. Everyone here now is on time.")
    ns.Changed()
end

--- Who a raid counts for: nil is everyone, a number is that raid group alone.
ns.RAID_GROUPS = 3
function ns.GroupText(group) return group and "Group " .. group or "Everyone" end

--- Tonight's raid, or the next one if none is running.
function ns.RaidGroup()
    local store = ns.Store()
    if store.raid and store.raid.state ~= "approved" then return store.raid.group end
    return store.group
end

function ns.NextRaidGroup()
    if not ns.Need("raid") then return end
    local store, group = ns.Store(), (ns.RaidGroup() or 0) + 1
    if group > ns.RAID_GROUPS then group = nil end
    store.group = group
    if store.raid and store.raid.state ~= "approved" then store.raid.group = group end
    ns.Changed()
end

--- Someone who is ready to step in, but doesn't have a place right now.
function ns.SetBench(name, class, on)
    if not ns.Need("raid") then return end
    local store = ns.Store()
    local raid = store.raid
    if raid and raid.state == "review" then return ns.Print("The raid has ended. Approve the points first.") end
    if not raid or raid.state == "approved" then
        -- No raid yet: they are on the bench from the start of the next one.
        store.bench = store.bench or {}
        store.bench[name] = on and (class or "") or nil
        return ns.Changed()
    end
    Sample()
    local member, inside = raid.members[name], ns.Member(name) ~= nil
    if on then
        -- Nobody on the bench is late: they were ready, there just wasn't room.
        if not member or member.noShow then 
            local person = ns.Member(name)
            local merc = person and person.merc
            if not person then for _, known in ipairs(ns.Mercs()) do merc = merc or known.name == name end end
            member = Join(raid, { name = name, class = class, merc = merc }, false)
            member.onTime = ns.Now() - raid.started <= LATE_AFTER
        end
        member.bench = inside and "raid" or true
    elseif member and member.bench then
        member.bench = nil
        if not inside and member.seconds == 0 and member.benched < 60 then raid.members[name] = nil end
    end
    ns.Changed()
end

--- On the bench now, or from the start of the next raid?
function ns.IsBenched(name)
    local store = ns.Store()
    local raid = store.raid
    if not raid or raid.state == "approved" then return store.bench ~= nil and store.bench[name] ~= nil end
    return raid.members[name] ~= nil and raid.members[name].bench ~= nil
end

--- Someone who had signed up and never came.
function ns.SetNoShow(name, class, on)
    local raid = ns.Store().raid
    if not raid or raid.state == "approved" or not ns.Need("raid") or ns.Member(name) then return end
    local member = raid.members[name]
    if on and not member then
        Join(raid, { name = name, class = class }, false)
        raid.members[name].onTime, raid.members[name].noShow = false, true
    elseif not on and member and member.noShow then
        raid.members[name] = nil
    end
    ns.Changed()
end

--- Stop the clock. Officers can still correct things before approving.
function ns.EndRaid()
    local raid = ns.Store().raid
    if not raid or raid.state ~= "running" then return end
    Sample()
    for _, person in ipairs(ns.Group()) do
        if raid.members[person.name] then raid.members[person.name].stayed = person.online and true or false end
    end
    for _, member in pairs(raid.members) do
        if member.bench then member.stayed = true end
    end
    raid.state, pull = "review", nil
    ns.Sound("gateclose")
    ns.Changed()
end

--- A raid that shouldn't count: a test, or started by mistake. Nobody gets DKP
--- or attendance for it. What was paid for loot has been written down already.
function ns.ThrowAwayRaid()
    local raid = ns.Store().raid
    if not raid or raid.state ~= "review" or not ns.Need("raid") then return end
    StaticPopupDialogs.LOOTPACT_THROWAWAY = StaticPopupDialogs.LOOTPACT_THROWAWAY or {
        text = "Throw away this raid?\n\n%s\n\nNobody gets DKP or attendance for it, and it can't be brought back.%s",
        button1 = "Throw away", button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function(_, which)
            local store = ns.Store()
            -- Only the raid that was asked about, and only if it's still waiting.
            if store.raid ~= which or which.state ~= "review" then return end
            store.raid = nil
            ns.Sound("gateclose")
            ns.Print("The raid is thrown away. Nobody got DKP for it.")
            ns.Changed()
        end,
    }
    StaticPopup_Show("LOOTPACT_THROWAWAY", raid.zone .. ", " .. date("%d %b %H:%M", raid.started),
        #raid.loot > 0 and "\n\nDKP already paid for loot is not given back." or "", raid)
end

--- Pay out. Loot that hasn't been paid for yet is paid at the same time. Everything goes in the guild book.
function ns.ApproveRaid()
    local store = ns.Store()
    local raid = store.raid
    if not raid or raid.state ~= "review" then return end
    if not ns.Need("raid") then return end
    if not ns.Book() then return ns.Print("The game hasn't loaded your guild yet. Try again in a moment.") end
    ns.ApplyDecay()
    local earned, names = {}, {}
    for name in pairs(raid.members) do table.insert(names, name) end
    table.sort(names)
    for _, name in ipairs(names) do
        local member = raid.members[name]
        member.past = not member.merc and ns.PastOf(name, ns.Weights(), raid.started) or nil
        member.earned = ns.Earned(member, raid, ns.Weights())
        member.spent = member.merc and 0 or ns.Spent(name, raid)
        if not member.merc and member.earned ~= 0 then
            table.insert(earned, ns.Full(name))
            table.insert(earned, member.earned)
        end
    end
    -- Even a night where nobody earned anything starts the weekly clock.
    if #earned == 0 then earned = { ns.Full(ns.Me()), 0 } end
    ns.WriteList("E", { ns.Weights().cap }, earned, 2)
    local here = {}
    for _, name in ipairs(names) do
        local member = raid.members[name]
        if not member.merc then
            local time = member.seconds + (member.benched or 0)
            table.insert(here, ns.Full(name))
            table.insert(here, member.noShow and "n" or (member.benched or 0) > member.seconds and "b"
                or raid.seconds == 0 and 100 or math.min(100, math.floor(time / raid.seconds * 100 + 0.5)))
        end
    end
    ns.WriteList("A", { raid.started .. (raid.group and "g" .. raid.group or ""), raid.zone:sub(1, 24) }, here, 2)
    for _, win in ipairs(raid.loot) do
        local member = raid.members[win.name]
        -- Most loot was paid for when it was handed out.
        if member and not member.merc and not win.paid then
            ns.Write("D", ns.Full(win.name), -win.price, "Loot " .. (win.item:match("item:%d+") or ""), win.tier)
        end
    end
    for name, member in pairs(raid.members) do
        if not member.merc then member.after = ns.Balance(name) end
    end
    raid.state = "approved"
    table.insert(store.raids, raid)
    while #store.raids > KEEP do table.remove(store.raids, 1) end
    for index = 1, #store.raids - DETAILED do
        for _, fight in ipairs(store.raids[index].fights or {}) do fight.people, fight.potions = nil, nil end
    end
    ns.Sound("stamp")
    ns.Print("Points approved and paid out.")
    ns.Changed()
end

--- Add or take points by hand, before approving. It shows in the breakdown.
function ns.Correct(name, amount)
    local raid = ns.Store().raid
    if raid and raid.state ~= "approved" and raid.members[name] and not raid.members[name].merc then
        raid.members[name].adjust = raid.members[name].adjust + amount
        ns.Changed()
    end
end

function ns.LogLoot(name, link, tier, price, paid)
    local raid = ns.Store().raid
    if raid and raid.state == "running" then
        table.insert(raid.loot, { name = name, item = link, tier = tier, price = price, time = ns.Now(), paid = paid or nil })
    end
end

--- Bosses -----------------------------------------------------------------

--- Look for flasks, elixirs and other boosts. In fights the game may hide buffs, so this runs all
--- the time between them and the pull uses what was seen last.
local function ScanBuffs()
    if InCombatLockdown() then return end
    for _, person in ipairs(ns.Group()) do
        local buffs, readable = { names = {}, at = GetTime() }, true
        for index = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, person.unit, index)
            if not ok then readable = false break end
            if not aura then break end
            if not ns.Known(aura.name) or not ns.Known(aura.spellId) then readable = false break end
            local kind = ns.BuffKind(aura.spellId, aura.name)
            if kind then
                buffs[kind] = true
                table.insert(buffs.names, aura.name)
            end
        end
        if readable then seen[person.name] = buffs end
    end
end

local function StartPull(name)
    pull = { name = name, buffs = {}, there = {}, deaths = {}, time = GetTime() }
    dead = {}
    for _, person in ipairs(ns.Group()) do
        -- Sitting out counts neither the kill nor the missing flask.
        pull.there[person.name] = person.online and not ns.IsBenched(person.name)
        local buffs = seen[person.name]
        -- Older than two minutes is a guess, so that pull isn't held against anyone.
        if buffs and GetTime() - buffs.at < 120 then pull.buffs[person.name] = buffs end
    end
end

--- Count one boss fight. `fight` has there, buffs, deaths and meter per name.
function ns.CountPull(fight, killed)
    local raid = ns.Store().raid
    if not raid or raid.state ~= "running" then return end
    Sample()
    raid[killed and "kills" or "wipes"] = raid[killed and "kills" or "wipes"] + 1
    raid.fights = raid.fights or {}
    local record = { name = fight.name, killed = killed, time = ns.Now() }
    table.insert(raid.fights, record)
    for name, there in pairs(fight.there) do
        local member = there and raid.members[name]
        if member then
            local field = killed and "kills" or "wipes"
            member[field] = member[field] + 1
            member.deaths = member.deaths + (fight.deaths[name] or 0)
            if fight.buffs[name] then
                member.flaskOf = member.flaskOf + 1
                for _, kind in ipairs({ "flask", "elixir", "boost" }) do
                    if fight.buffs[name][kind] then member[kind] = (member[kind] or 0) + 1 end
                end
                member.seen = member.seen or {}
                for _, buff in ipairs(fight.buffs[name].names or {}) do member.seen[buff] = (member.seen[buff] or 0) + 1 end
            end
        end
    end
    ns.Changed()
    return record
end

function ns.StartRaidLog()
    local db = ns.db
    -- Left running last time and long ago: stop it where it was.
    if db.raid and db.raid.state == "running" and time() - db.raid.last > 7200 then
        db.raid.state = "review"
        ns.Print("Your last raid was never ended. Check it with /pact raid and approve the points.")
    end

    if db.raid and db.raid.state == "running" then ns.LearnConsumables() end

    -- Real, or a test with real people. Alone, the test tools make it all up.
    local function Running()
        local raid = ns.Store().raid
        return not ns.Solo() and raid and raid.state == "running"
    end
    ns.On("ENCOUNTER_START", function(_, name)
        if Running() then StartPull(name) end
    end)
    ns.On("ENCOUNTER_END", function(encounter, _, _, _, success)
        if not pull or ns.Solo() then return end
        local fight = pull
        pull = nil
        local record = ns.CountPull(fight, success == 1)
        if record then ns.ReadFight(record, encounter, fight.time) end
    end)
    C_Timer.NewTicker(0.5, function()
        if not pull or ns.Solo() then return end
        for _, person in ipairs(ns.Group()) do
            local now = UnitIsDeadOrGhost(person.unit)
            if ns.Known(now) then
                if now and not dead[person.name] then pull.deaths[person.name] = (pull.deaths[person.name] or 0) + 1 end
                dead[person.name] = now
            end
        end
    end)
    C_Timer.NewTicker(10, function()
        if not Running() then return end
        Sample()
        ScanBuffs()
        ns.Changed()
    end)
    ns.On("GROUP_ROSTER_UPDATE", function() if not ns.Solo() then Sample() end end)
    ns.On("READY_CHECK", function() if Running() then ScanBuffs() end end)
end
