-- Testing with real people. Whoever starts it invites the group, and those who
-- say yes share a test book: DKP, shop, raids and lists that are gone when the
-- test ends. It has a channel of its own, so nothing of it can reach the guild's
-- real book, and people who aren't in the test never notice.

local _, ns = ...

local PREFIX = "LootPactTest"
local BEAT, SILENT = 20, 100    -- seconds between signs of life; when to give up
local MOST_NO = 2               -- after this many "no" someone isn't asked again

ns.live = nil    -- { id, host, author, with = { [name] = true }, heard }

local outgoing, early, bundles, refused = {}, {}, {}, {}
local bookSoon

--- Practising alone, with pretend raiders.
function ns.Solo() return (ns.testing and not ns.live) or false end
function ns.IsHost() return ns.live ~= nil and ns.live.host == ns.Me() end

--- What every page says at the top while nothing is real.
function ns.TestText()
    if not ns.live then return "Practice, only you see this" end
    return ns.IsHost() and "Test with your group, nothing is real" or "Test by " .. ns.First(ns.live.host) .. ", nothing is real"
end

function ns.TestersText()
    local count = 0
    for _ in pairs(ns.live.with) do count = count + 1 end
    return count == 0 and "Nobody has joined yet" or count .. (count == 1 and " person" or " people") .. " testing with you"
end

--- Sending --------------------------------------------------------------------------

--- Used by ns.Send while a test is on. The test's number goes with everything.
function ns.LiveMessage(kind, ...)
    return { prefix = PREFIX, addon = table.concat({ kind, ns.live.id, ... }, "\t") }
end

--- A note was written in the test book.
function ns.ShareNote(author, seq, text)
    table.insert(outgoing, author .. "\t" .. seq .. "\t" .. text)
end

local function SendPacked(lines)
    if #lines == 0 then return end
    local packed = C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(table.concat(lines, "\n")))
    local id, size = math.random(1, 99999), 200
    local count = math.ceil(#packed / size)
    for index = 1, count do ns.Send("BOOK", id, index, count, packed:sub((index - 1) * size + 1, index * size)) end
end

--- What was written since last time: a few notes as they are, many as a bundle.
local function Flush()
    if #outgoing == 0 or not ns.live then return end
    local lines, short = outgoing, #outgoing <= 3
    outgoing = {}
    for _, line in ipairs(lines) do short = short and #line < 225 end
    if not short then return SendPacked(lines) end
    for _, line in ipairs(lines) do ns.Send("NOTE", line) end
end

--- Host: everything so far, for people who come in later.
local function SendBook()
    local lines = {}
    for author, stream in pairs(ns.testStore.book.streams) do
        for seq, text in ipairs(stream) do table.insert(lines, author .. "\t" .. seq .. "\t" .. text) end
    end
    SendPacked(lines)
end

--- Move the test's clock, for everybody in it.
function ns.ShiftTime(seconds)
    ns.testStore.shift = ns.testStore.shift + seconds
    if ns.IsHost() then ns.Send("BEAT", ns.testStore.shift) end
end

--- Starting and joining ---------------------------------------------------------------

local function Enter(id, host)
    ns.StopTest()
    ns.live = { id = id, host = host, with = {}, heard = GetTime(), author = ns.Full(ns.Me()) .. (".%04x"):format(math.random(0, 65535)) }
    outgoing, early, bundles = {}, {}, {}
    ns.BeginTest()
end

--- Something real that a test would get in the way of.
local function Busy()
    if ns.round and ns.round.state ~= "done" and not ns.testing then return "a real roll is going on" end
    if ns.db.raid and ns.db.raid.state == "running" then return "a real raid is running" end
end

local function MayInvite(name)
    for _, person in ipairs(ns.RealGroup()) do
        if person.name == name then
            return UnitIsGroupLeader(person.unit) or UnitIsGroupAssistant(person.unit) or (ns.guild[name] ~= nil and ns.RealCan(name, "raid"))
        end
    end
    return false
end

--- Invite the group, or invite again those who haven't joined.
function ns.StartLive()
    if ns.live and not ns.IsHost() then return ns.Print("You are in " .. ns.live.host .. "'s test. Leave it before you start your own.") end
    if not IsInGroup() then return ns.Print("Join a group first. Alone you can use Fill raid.") end
    if not ns.live then
        local busy = Busy()
        if busy then return ns.Print("Not now, " .. busy .. ".") end
        local me = ns.Me()
        if not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") or (IsInGuild() and ns.RealCan(me, "raid"))) then
            return ns.Print("Only the group leader, an assistant or an officer can start a test with others.")
        end
        Enter(math.random(1000, 9999), me)
        -- Test with the guild's own rules and ranks.
        local real = ns.State(ns.RealBook())
        for key, value in pairs(real.settings) do if key ~= "tab" then ns.Write("S", key, value) end end
        for name, role in pairs(real.people) do ns.Write("P", name, role) end
        for right, on in pairs(real.rights) do ns.Write("F", right:sub(1, 1), right:sub(2), on and 1 or 0) end
        ns.Print("Test with your group. Everyone with this addon is asked to join. Nothing in it is real, and it's gone when you stop.")
    else
        ns.Print("Asked again. Those who already joined aren't bothered.")
    end
    ns.Send("INVITE", ns.VERSION)
    local old = {}
    for name, version in pairs(ns.users) do
        if ns.Older(version, "0.11.0") and ns.Member(name) then table.insert(old, name) end
    end
    if #old > 0 then ns.Print("They need the newest version to join: " .. table.concat(old, ", ") .. ".") end
    ns.Changed()
end

local function JoinTest(info)
    local busy = Busy()
    if busy then return ns.Print("You can't join now, " .. busy .. ".") end
    Enter(info.id, info.host)
    ns.Send("JOIN")
    ns.Print("You joined " .. info.host .. "'s test. Roll, buy and try everything: nothing is real. Press Leave test when you've had enough.")
    ns.ShowLootWindow()
    ns.Changed()
end

--- The one way out, for host and guests. Called by ns.StopTest.
function ns.EndLive()
    if not ns.live then return end
    ns.Send(ns.IsHost() and "END" or "LEAVE")
    ns.live = nil
end

--- Receiving ----------------------------------------------------------------------------

--- Put a note in the test book. One that comes too early waits for its turn.
local function Take(author, seq, text, quiet)
    local ok, entry = ns.Store_Note(ns.testStore.book, author, seq, text)
    early[author] = early[author] or {}
    if not ok then
        early[author][seq] = text
        return
    end
    if entry and not quiet then ns.Announce(entry) end
    local waiting = early[author][seq + 1]
    if waiting then
        early[author][seq + 1] = nil
        Take(author, seq + 1, waiting, quiet)
    end
end
local function TakeLine(line, quiet)
    local author, seq, text = line:match("^([^\t]+)\t(%d+)\t(.+)$")
    if author then Take(author, tonumber(seq), text, quiet) end
end

local HANDLE = {
    JOIN = function(sender)
        if not ns.IsHost() then return end
        if not ns.live.with[sender] then ns.Print(sender .. " joined the test.") end
        ns.live.with[sender] = true
        ns.Send("BEAT", ns.testStore.shift)
        -- Several often join at once; one book is enough for all of them.
        if not bookSoon then
            bookSoon = true
            C_Timer.After(1.5, function()
                bookSoon = nil
                if ns.IsHost() then SendBook() end
            end)
        end
    end,
    LEAVE = function(sender)
        if not ns.IsHost() or not ns.live.with[sender] then return end
        ns.live.with[sender] = nil
        ns.Print(sender .. " left the test.")
    end,
    NO = function(sender) if ns.IsHost() then ns.Print(sender .. " doesn't want to test now.") end end,
    BUSY = function(sender) if ns.IsHost() then ns.Print(sender .. " is busy with a real raid or roll.") end end,
    END = function(sender)
        if sender ~= ns.live.host then return end
        ns.live = nil
        ns.StopTest()
    end,
    BEAT = function(sender, shift)
        if sender ~= ns.live.host then return end
        ns.live.heard, ns.testStore.shift = GetTime(), tonumber(shift) or 0
    end,
    NOTE = function(_, ...) TakeLine(table.concat({ ... }, "\t")) end,
    BOOK = function(sender, id, index, count, data)
        index, count = tonumber(index), tonumber(count)
        if not index or not count or not data then return end
        local key = sender .. id
        local bundle = bundles[key] or { got = 0 }
        bundles[key] = bundle
        if not bundle[index] then bundle.got = bundle.got + 1 end
        bundle[index] = data
        if bundle.got < count then return end
        bundles[key] = nil
        local packed = C_EncodingUtil.DecodeBase64(table.concat(bundle))
        local plain = packed and C_EncodingUtil.DecompressString(packed)
        for line in (plain or ""):gmatch("[^\n]+") do TakeLine(line, true) end
    end,
    -- A guest without the right to handle orders asks the host, like the guild's officers.
    ASK = function(sender, id, ...)
        if not ns.IsHost() then return end
        local why = ns.Answer(sender, id, ...)
        if why then ns.Send("REFUSED", sender, why) end
    end,
    REFUSED = function(sender, name, why)
        if sender == ns.live.host and name == ns.Me() then ns.Print(why .. ".") end
    end,
    SAME = function(sender, id, one, two)
        if ns.round and ns.round.leader == sender and ns.round.id == tonumber(id) then ns.SetTie({ one, two }) end
    end,
}

local function Invited(sender, id)
    if ns.live and ns.live.id == id and ns.live.host == sender then return ns.Send("JOIN") end
    if ns.live or not id or (refused[sender] or 0) >= MOST_NO or not MayInvite(sender) then return end
    local info = { id = id, host = sender }
    if Busy() then
        table.insert(ns.queue, { prefix = PREFIX, addon = "BUSY\t" .. id })
        return
    end
    StaticPopup_Show("LOOTPACT_JOINTEST", sender, nil, info)
end

function ns.StartLiveTests()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    StaticPopupDialogs.LOOTPACT_JOINTEST = {
        text = "%s wants to test " .. ns.TITLE .. " with you.\n\nIt's only a test: no DKP, loot or orders in it are real, and it ends when you like.",
        button1 = "Join", button2 = "Not now",
        OnAccept = function(_, info) JoinTest(info) end,
        OnCancel = function(_, info, reason)
            if reason ~= "clicked" or not info then return end
            refused[info.host] = (refused[info.host] or 0) + 1
            table.insert(ns.queue, { prefix = PREFIX, addon = "NO\t" .. info.id })
        end,
        timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    ns.On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
        if not ns.Known(prefix) or prefix ~= PREFIX or not ns.Known(text) then return end
        sender = ns.Name(sender)
        if not sender or sender == ns.Me() then return end
        local fields = { strsplit("\t", text) }
        local kind, id = table.remove(fields, 1), tonumber(table.remove(fields, 1))
        if kind == "INVITE" then return Invited(sender, id) end
        if not ns.live or ns.live.id ~= id then return end
        if HANDLE[kind] then HANDLE[kind](sender, unpack(fields)) else ns.Dispatch(kind, sender, fields) end
        ns.Changed()
    end)

    C_Timer.NewTicker(0.3, Flush)
    C_Timer.NewTicker(BEAT, function()
        if not ns.live then return end
        if ns.IsHost() then return ns.Send("BEAT", ns.testStore.shift) end
        -- Nothing gets through during a boss fight, so silence means nothing then.
        if C_ChatInfo.InChatMessagingLockdown() then ns.live.heard = GetTime() end
        if GetTime() - ns.live.heard > SILENT then
            ns.Print("Nothing heard from " .. ns.live.host .. " for a while.")
            ns.StopTest()
        end
    end)
    ns.On("GROUP_ROSTER_UPDATE", function()
        if not ns.live then return end
        local here = {}
        for _, person in ipairs(ns.RealGroup()) do here[person.name] = true end
        if not IsInGroup() or not here[ns.live.host] then return ns.StopTest() end
        for name in pairs(ns.live.with) do if not here[name] then ns.live.with[name] = nil end end
    end)
end
