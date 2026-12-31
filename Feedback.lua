-- Feedback and bug reports. A report is kept on the sender's computer until the
-- developer is online in the same guild or group, then sent through the game's
-- hidden addon channel and kept on the developer's computer.

local _, ns = ...

-- The developer's characters. Names on Forever are unique in the whole region,
-- so nobody else can have them. Everyone's addon checks this list by itself.
local DEVS = {
    ["Dr Respekt"] = true, ["Furiosa Furyroad"] = true, ["Glitter Gravedust"] = true,
    ["Tango Thejoker"] = true, ["Windfuriosa Thunderforge"] = true,
}
local CHUNK, MOST_WAITING, MOST_KEPT = 180, 20, 500

ns.FEEDBACK_LETTERS = 500

function ns.IsDev(name) return DEVS[name or ns.Me()] or false end

--- Where a developer can be reached right now: "guild", "group" or nil.
local function DevOnline()
    for name in pairs(DEVS) do
        if name ~= ns.Me() then
            if IsInGuild() and ns.guild[name] and ns.guild[name].online then return "guild" end
            if ns.users[name] then return "group" end
        end
    end
end

--- The latest LootPact error this session, from BugGrabber or our own list.
local function LatestError()
    if BugGrabber and BugGrabber.GetDB then
        local ok, text = pcall(function()
            local list, session = BugGrabber:GetDB(), BugGrabber:GetSessionId()
            for index = #list, 1, -1 do
                local entry = list[index]
                if entry.session == session and tostring(entry.message):find("LootPact", 1, true) then return entry.message end
            end
        end)
        if ok and text then return tostring(text):sub(1, 250) end
    end
    return (ns.errors[#ns.errors] or ""):sub(1, 250)
end

--- Everything a report holds, ready to send or copy.
function ns.NewReport(kind, page, view, place, text)
    return {
        id = ("%x%04x"):format(GetServerTime(), math.random(0, 65535)), kind = kind, page = page, view = view or "",
        place = place, text = text, version = ns.VERSION, game = tostring((select(2, GetBuildInfo()))),
        rank = ns.RANKS[ns.RealRole(ns.Me())], practice = ns.testing and "yes" or "", error = LatestError(), at = GetServerTime(),
    }
end

local FIELDS = { "id", "kind", "page", "view", "place", "text", "version", "game", "rank", "practice", "error", "at" }

local function Pack(report)
    local parts = {}
    for index, field in ipairs(FIELDS) do parts[index] = tostring(report[field] or ""):gsub("[\t]", " "):gsub("\n", "~n") end
    -- Base64, so that letters like å are never cut in half between two messages.
    return C_EncodingUtil.EncodeBase64(table.concat(parts, "\t"))
end

local function Unpack(packed)
    local plain = C_EncodingUtil.DecodeBase64(packed)
    if not plain then return nil end
    local report, parts = {}, { strsplit("\t", plain) }
    for index, field in ipairs(FIELDS) do report[field] = (parts[index] or ""):gsub("~n", "\n") end
    report.at = tonumber(report.at) or GetServerTime()
    return report
end

--- The report as text, for pasting somewhere else.
function ns.ReportText(report)
    return ("[%s] %s\n%s\n\nFrom: %s (%s)\nRaid Council %s, game %s%s%s"):format(report.kind == "bug" and "Bug" or "Idea", report.place,
        report.text, report.from or ns.Me(), report.rank or "?", report.version, report.game,
        report.practice == "yes" and ", in practice mode" or "", report.error ~= "" and "\nLatest error: " .. report.error or "")
end

--- Sending ------------------------------------------------------------------------

local sentAt = {}
local function SendWaiting()
    local where = next(ns.db.reports) and DevOnline()
    if not where then return end
    for id, report in pairs(ns.db.reports) do
        if GetTime() - (sentAt[id] or -1000) > 90 then
            sentAt[id] = GetTime()
            local packed = Pack(report)
            local count = math.ceil(#packed / CHUNK)
            local send = where == "guild" and ns.SendGuild or ns.Send
            for index = 1, count do send("FB", id, index, count, packed:sub((index - 1) * CHUNK + 1, index * CHUNK)) end
            return   -- one report at a time
        end
    end
end

--- Send a report, or keep it until the developer is around.
function ns.SendReport(report)
    if ns.IsDev() then
        report.from = ns.Me()
        table.insert(ns.db.feedback, report)
        ns.Print("Saved on your developer page.")
        return ns.Changed()
    end
    local waiting = 0
    for _ in pairs(ns.db.reports) do waiting = waiting + 1 end
    if waiting >= MOST_WAITING then return ns.Print("You already have " .. waiting .. " reports waiting. Use Copy as text instead.") end
    ns.db.reports[report.id] = report
    ns.Print(DevOnline() and "Thank you! Sending your report now."
        or "Thank you! Your report is saved, and sent when the developer is online in your guild or group.")
    SendWaiting()
end

--- Receiving ----------------------------------------------------------------------

local parts, seen = {}, {}
local function Receive(sender, reply, id, index, count, data)
    index, count = tonumber(index), tonumber(count)
    if not ns.IsDev() or not id or not index or not count or count > 20 or not data then return end
    local key = sender .. id
    if seen[key] then return reply("FBOK", id) end
    for _, old in ipairs(ns.db.feedback) do
        if old.id == id and old.from == sender then
            seen[key] = true
            return reply("FBOK", id)
        end
    end
    local bundle = parts[key] or { got = 0 }
    parts[key] = bundle
    if not bundle[index] then bundle.got = bundle.got + 1 end
    bundle[index] = data
    if bundle.got < count then return end
    parts[key] = nil
    local report = Unpack(table.concat(bundle))
    if not report then return end
    -- The name comes from the game, not from the message, so it can't be faked.
    report.from, report.id = sender, id
    seen[key] = true
    table.insert(ns.db.feedback, report)
    while #ns.db.feedback > MOST_KEPT do table.remove(ns.db.feedback, 1) end
    ns.Print("New " .. (report.kind == "bug" and "bug report" or "idea") .. " from " .. sender .. " about " .. report.place .. ". See /pact dev page.")
    reply("FBOK", id)
    ns.Changed()
end

local function Delivered(sender, id)
    if ns.IsDev(sender) and ns.db.reports[id] then
        ns.db.reports[id] = nil
        ns.Print("Your report has reached the developer. Thank you!")
    end
end

--- Reports not opened yet.
function ns.UnreadReports()
    local count = 0
    for _, report in ipairs(ns.db.feedback) do
        if not report.read and not report.done then count = count + 1 end
    end
    return count
end

function ns.DeleteReport(report)
    for index, other in ipairs(ns.db.feedback) do
        if other == report then table.remove(ns.db.feedback, index) break end
    end
    ns.Changed()
end

function ns.StartFeedback()
    ns.Receive("FB", function(sender, ...) Receive(sender, ns.Send, ...) end)
    ns.Receive("FBOK", Delivered)
    ns.ReceiveGuild("FB", function(sender, rest) Receive(sender, ns.SendGuild, strsplit("\t", rest)) end)
    ns.ReceiveGuild("FBOK", Delivered)
    C_Timer.NewTicker(15, SendWaiting)
end
