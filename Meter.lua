-- Damage, healing and damage taken in boss fights. On Forever the game has its
-- own meter, and Details reads the same one. Details also empties it after a
-- fight, so when it is empty we ask Details for the fight it has stored.

local _, ns = ...

local waiting = {}      -- fights that haven't been read yet

--- Put the numbers of one fight in the record. `people` is
--- { [name] = { damage, healing, taken } }.
function ns.AddMeter(fight, people, seconds)
    local raid = ns.Store().raid
    if not raid or seconds <= 0 then return end
    fight.seconds, fight.people = seconds, {}
    for name, numbers in pairs(people) do
        local member = raid.members[name]
        if member then
            fight.people[name] = numbers
            for _, key in ipairs({ "damage", "healing", "taken" }) do member[key] = (member[key] or 0) + numbers[key] end
            member.fought = (member.fought or 0) + seconds
        end
    end
    ns.Changed()
end

local function Person(people, name)
    people[name] = people[name] or { damage = 0, healing = 0, taken = 0 }
    return people[name]
end

--- Is the session still the one we want? Numbers start over after a reset.
local function StillThere(job)
    for _, session in ipairs(C_DamageMeter.GetAvailableCombatSessions()) do
        if session.sessionID == job.session then
            return not (ns.Known(session.name) and ns.Known(job.sessionName)) or session.name == job.sessionName
        end
    end
    return false
end

local function FromGame(job)
    if not job.session or not StillThere(job) then return nil end
    local people, seconds, found, guids = {}, 0, false, {}
    for kind, key in pairs({ DamageDone = "damage", HealingDone = "healing", DamageTaken = "taken" }) do
        local ok, data = pcall(C_DamageMeter.GetCombatSessionFromID, job.session, Enum.DamageMeterType[kind])
        if ok and data then
            if ns.Known(data.durationSeconds) then seconds = data.durationSeconds end
            for _, source in ipairs(data.combatSources) do
                local name = ns.Name(source.name)
                if name and ns.Known(source.totalAmount) then
                    Person(people, name)[key] = source.totalAmount
                    found = found or source.totalAmount > 0
                    if key == "healing" and ns.Known(source.sourceGUID) then guids[name] = source.sourceGUID end
                end
            end
        end
    end
    if not found or seconds <= 0 then return nil end
    return people, seconds, guids
end

local function FromDetails(job)
    if type(Details) ~= "table" or type(Details.GetCombatSegments) ~= "function" then return nil end
    local ok, people, seconds = pcall(function()
        for _, combat in ipairs(Details:GetCombatSegments()) do
            local boss = combat:GetBossInfo()
            if boss and boss.id == job.encounter and (combat:GetEndTime() or 0) >= job.started then
                local list, any = {}, false
                for _, actor in ipairs(combat:GetActorList(DETAILS_ATTRIBUTE_DAMAGE) or {}) do
                    local name = actor:IsPlayer() and ns.Name(actor:name())
                    if name then
                        Person(list, name).damage, Person(list, name).taken = actor.total or 0, actor.damage_taken or 0
                        any = true
                    end
                end
                for _, actor in ipairs(combat:GetActorList(DETAILS_ATTRIBUTE_HEAL) or {}) do
                    local name = actor:IsPlayer() and ns.Name(actor:name())
                    if name then Person(list, name).healing, any = actor.total or 0, true end
                end
                if any and combat:GetCombatTime() > 0 then return list, combat:GetCombatTime() end
            end
        end
    end)
    if ok and people then return people, seconds end
end

--- Healing potions of people without the addon. Mana potions don't show here.
local function LookForPotions(job, guids)
    for name, guid in pairs(guids or {}) do
        if not ns.users[name] and name ~= ns.Me() then
            local ok, data = pcall(C_DamageMeter.GetCombatSessionSourceFromID, job.session, Enum.DamageMeterType.HealingDone, guid)
            for _, spell in ipairs(ok and data and data.combatSpells or {}) do
                if ns.Known(spell.spellID) and ns.IsPotionSpell(spell.spellID) then ns.TakePotions(name, 1, false) end
            end
        end
    end
end

--- A boss fight ended. The numbers are hidden until everyone is out of combat.
function ns.ReadFight(fight, encounter, started)
    local ok, available = pcall(C_DamageMeter.IsDamageMeterAvailable)
    local sessions = ok and available and C_DamageMeter.GetAvailableCombatSessions() or {}
    local last = sessions[#sessions]
    table.insert(waiting, { fight = fight, encounter = encounter, started = started, tries = 0,
        session = last and last.sessionID, sessionName = last and last.name })
end

function ns.StartMeter()
    C_Timer.NewTicker(0.5, function()
        local job = waiting[1]
        if not job or ns.testing or InCombatLockdown() then return end
        local people, seconds, guids = FromGame(job)
        if people then
            LookForPotions(job, guids)
        else
            people, seconds = FromDetails(job)
        end
        job.tries = job.tries + 1
        if people then ns.AddMeter(job.fight, people, seconds) end
        if people or job.tries >= 60 then table.remove(waiting, 1) end
    end)
end
