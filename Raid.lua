-- Keeps the record of a raid night: who was there, for how long, which bosses
-- died, who had a flask. The loot leader's addon does this for everybody, so
-- mercs and guild members without the addon are counted too.

local _, ns = ...

local LATE_AFTER = 300      -- seconds after the start before you count as late
local KEEP = 40             -- raids remembered

-- Flask buffs whose name doesn't say "Flask".
local FLASKS = { [17626] = true, [17627] = true, [17628] = true, [17629] = true }
local WELL_FED = 19705

local seen = {}             -- [name] = { flask, food, at }: buffs when last readable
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
        flask = 0, food = 0, flaskOf = 0, deaths = 0, avoidable = 0, adjust = 0,
        amount = 0, fightTime = 0, benched = 0,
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
    for _, person in ipairs(ns.Group()) do
        local member = raid.members[person.name]
        if not member or member.noShow then
            Join(raid, person)
        elseif person.online then
            member.seconds = member.seconds + passed
        end
        -- Called in from the bench.
        if member then member.bench = nil end
    end
    for _, member in pairs(raid.members) do
        if member.bench then member.benched = (member.benched or 0) + passed end
    end
    NoteRoles(raid)
end
ns.SampleRaid = Sample

--- The night -------------------------------------------------------------

function ns.StartRaid()
    local store = ns.Store()
    if store.raid and store.raid.state ~= "approved" then return end
    if not ns.Need("raid") then return end
    local zone = ns.testing and "Practice raid" or GetInstanceInfo() or "Raid"
    store.raid = {
        zone = zone, started = ns.Now(), last = ns.Now(), seconds = 0, state = "running",
        members = {}, loot = {}, kills = 0, wipes = 0, bosses = {},
    }
    -- A new night: nobody has won anything yet. Accepted rules still count.
    if ns.testing then ns.testWins = {} else ns.db.wins, ns.db.lastWin = {}, nil end
    for _, person in ipairs(ns.Group()) do Join(store.raid, person) end
    NoteRoles(store.raid)
    ns.Print("Raid started. Everyone here now is on time.")
    ns.Changed()
end

--- Someone who is ready to step in, but doesn't have a place right now.
function ns.SetBench(name, class, on)
    local raid = ns.Store().raid
    if not raid or raid.state ~= "running" or not ns.Need("raid") or ns.Member(name) then return end
    Sample()
    local member = raid.members[name]
    if on then
        -- Nobody on the bench is late: they were ready, there just wasn't room.
        if not member or member.noShow then
            member = Join(raid, { name = name, class = class }, false)
            member.onTime = ns.Now() - raid.started <= LATE_AFTER
        end
        member.bench = true
    elseif member then
        member.bench = nil
        if member.seconds == 0 and member.benched < 60 then raid.members[name] = nil end
    end
    ns.Changed()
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
    ns.Changed()
end

--- Pay out. Loot is paid for at the same time. Everything goes in the guild book.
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
            table.insert(here, member.noShow and "n" or member.seconds == 0 and (member.benched or 0) > 0 and "b"
                or raid.seconds == 0 and 100 or math.min(100, math.floor(time / raid.seconds * 100 + 0.5)))
        end
    end
    ns.WriteList("A", { raid.started, raid.zone:sub(1, 24) }, here, 2)
    for _, win in ipairs(raid.loot) do
        local member = raid.members[win.name]
        if member and not member.merc then
            ns.Write("D", ns.Full(win.name), -win.price, "Loot " .. (win.item:match("item:%d+") or ""), win.tier)
        end
    end
    for name, member in pairs(raid.members) do
        if not member.merc then member.after = ns.Balance(name) end
    end
    raid.state = "approved"
    table.insert(store.raids, raid)
    while #store.raids > KEEP do table.remove(store.raids, 1) end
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

function ns.LogLoot(name, link, tier, price)
    local raid = ns.Store().raid
    if raid and raid.state == "running" then
        table.insert(raid.loot, { name = name, item = link, tier = tier, price = price, time = ns.Now() })
    end
end

--- Bosses -----------------------------------------------------------------

--- Look for flask and food. In fights the game may hide buffs, so this runs all
--- the time between them and the pull uses what was seen last.
local function ScanBuffs()
    if InCombatLockdown() then return end
    local fed = C_Spell.GetSpellName(WELL_FED)
    for _, person in ipairs(ns.Group()) do
        local flask, food, readable = false, false, true
        for index = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, person.unit, index)
            if not ok then readable = false break end
            if not aura then break end
            if not ns.Known(aura.name) or not ns.Known(aura.spellId) then readable = false break end
            if FLASKS[aura.spellId] or aura.name:find("Flask", 1, true) then flask = true end
            if aura.name == fed then food = true end
        end
        if readable then seen[person.name] = { flask = flask, food = food, at = GetTime() } end
    end
end

local function StartPull(name)
    pull = { name = name, buffs = {}, there = {}, deaths = {}, time = GetTime() }
    dead = {}
    for _, person in ipairs(ns.Group()) do
        pull.there[person.name] = person.online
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
    table.insert(raid.bosses, { name = fight.name, killed = killed, time = ns.Now() })
    for name, there in pairs(fight.there) do
        local member = there and raid.members[name]
        if member then
            local field = killed and "kills" or "wipes"
            member[field] = member[field] + 1
            member.deaths = member.deaths + (fight.deaths[name] or 0)
            if fight.buffs[name] then
                member.flaskOf = member.flaskOf + 1
                if fight.buffs[name].flask then member.flask = member.flask + 1 end
                if fight.buffs[name].food then member.food = member.food + 1 end
            end
        end
    end
    ns.Changed()
end

--- Damage, healing and avoidable damage from one fight.
function ns.AddMeter(name, amount, avoidable, seconds)
    local raid = ns.Store().raid
    local member = raid and raid.members[name]
    if not member then return end
    member.amount = member.amount + amount
    member.avoidable = member.avoidable + avoidable
    member.fightTime = member.fightTime + seconds
end

--- Read the game's own meter. It hides its numbers until combat is over.
local function ReadMeter(session, tries)
    if InCombatLockdown() then
        if tries > 0 then C_Timer.After(3, function() ReadMeter(session, tries - 1) end) end
        return
    end
    local people, seconds = {}, 0
    local function Read(kind, field)
        local ok, data = pcall(C_DamageMeter.GetCombatSessionFromID, session, kind)
        if not ok or not data then return end
        if ns.Known(data.durationSeconds) then seconds = data.durationSeconds end
        for _, source in ipairs(data.combatSources) do
            local name = ns.Name(source.name)
            if name and ns.Known(source.totalAmount) then
                people[name] = people[name] or { damage = 0, healing = 0, avoidable = 0 }
                people[name][field] = source.totalAmount
            end
        end
    end
    Read(Enum.DamageMeterType.DamageDone, "damage")
    Read(Enum.DamageMeterType.HealingDone, "healing")
    Read(Enum.DamageMeterType.AvoidableDamageTaken, "avoidable")
    if seconds > 0 then
        for name, person in pairs(people) do
            ns.AddMeter(name, math.max(person.damage, person.healing), person.avoidable, seconds)
        end
        ns.Changed()
    end
end

function ns.StartRaidLog()
    local db = ns.db
    -- Left running last time and long ago: stop it where it was.
    if db.raid and db.raid.state == "running" and time() - db.raid.last > 7200 then
        db.raid.state = "review"
        ns.Print("Your last raid was never ended. Check it with /pact raid and approve the points.")
    end

    ns.On("ENCOUNTER_START", function(_, name)
        if not ns.testing and db.raid and db.raid.state == "running" then StartPull(name) end
    end)
    ns.On("ENCOUNTER_END", function(_, _, _, _, success)
        if not pull or ns.testing then return end
        local fight = pull
        pull = nil
        ns.CountPull(fight, success == 1)
        if C_DamageMeter.IsDamageMeterAvailable() then
            local sessions = C_DamageMeter.GetAvailableCombatSessions()
            local last = sessions[#sessions]
            if last then C_Timer.After(3, function() ReadMeter(last.sessionID, 20) end) end
        end
    end)
    C_Timer.NewTicker(0.5, function()
        if not pull or ns.testing then return end
        for _, person in ipairs(ns.Group()) do
            local now = UnitIsDeadOrGhost(person.unit)
            if ns.Known(now) then
                if now and not dead[person.name] then pull.deaths[person.name] = (pull.deaths[person.name] or 0) + 1 end
                dead[person.name] = now
            end
        end
    end)
    C_Timer.NewTicker(10, function()
        if ns.testing or not db.raid or db.raid.state ~= "running" then return end
        Sample()
        ScanBuffs()
        ns.Changed()
    end)
    ns.On("GROUP_ROSTER_UPDATE", function() if not ns.testing then Sample() end end)
    ns.On("READY_CHECK", function() if not ns.testing and db.raid and db.raid.state == "running" then ScanBuffs() end end)
end
