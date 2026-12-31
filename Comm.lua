-- Talking to other LootPact users, and writing in chat. The game refuses both
-- during boss fights, so everything waits in a queue until it gets through.

local _, ns = ...

local PREFIX = "LootPact"
local LOCKED, THROTTLED, CHANNEL_THROTTLED = 11, 3, 8

local queue, receivers = {}, {}
ns.queue = queue
ns.users = {}   -- [name] = version, for everyone seen with the addon

--- Versions ------------------------------------------------------------------------
-- An addon can't look on the internet, but it hears which version others have.

--- Is version `a` older than `b`? "0.9.2" is older than "0.10.0".
function ns.Older(a, b)
    local x, y = { tostring(a):match("^(%d+)%.(%d+)%.(%d+)$") }, { tostring(b):match("^(%d+)%.(%d+)%.(%d+)$") }
    if not x[1] or not y[1] then return false end
    for index = 1, 3 do
        local one, two = tonumber(x[index]), tonumber(y[index])
        if one ~= two then return one < two end
    end
    return false
end

function ns.TellVersion()
    if not ns.newest then return ns.Print("You have version " .. ns.VERSION .. ". Nobody here has a newer one.") end
    ns.Print("|cffff7a5cPlease update " .. ns.TITLE .. ".|r Version " .. ns.newest .. " is out and you have " .. ns.VERSION .. ". "
        .. (ns.HOME and "Get it from " .. ns.HOME or "Ask your guild for the new one."))
end

--- Someone has this version. Warns you once for each newer one.
function ns.NoteVersion(version, pretend)
    if not ns.Older(ns.newest or ns.VERSION, version) then return end
    ns.newest = version
    ns.TellVersion()
    -- Only a look at the warning: it goes away again by itself.
    if pretend then
        C_Timer.After(30, function()
            if ns.newest == version then ns.newest = nil ns.Changed() end
        end)
    end
    ns.Changed()
end

local function Channel()
    if IsInRaid() then return "RAID" elseif IsInGroup() then return "PARTY" end
end

--- Send fields to every LootPact user in the group.
function ns.Send(...)
    if not Channel() or ns.Solo() then return end
    -- A test with others has its own channel. Which addons you have is always true.
    if ns.live and ... ~= "HELLO" and ... ~= "HERE" then return table.insert(queue, ns.LiveMessage(...)) end
    table.insert(queue, { addon = table.concat({ ... }, "\t") })
end

function ns.Receive(kind, fn) receivers[kind] = fn end
function ns.Dispatch(kind, sender, fields)
    if receivers[kind] then receivers[kind](sender, unpack(fields)) end
end

--- Practice: show a line as it would look to everyone in the raid.
function ns.Preview(text, warning)
    local colour = warning and "|cffff4809" or "|cffff7f00"
    text = text:gsub("{rt(%d)}", "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%1:0|t")
    -- An item link ends its own colour, so start ours again after it.
    text = text:gsub("|h|r", "|h|r" .. colour)
    print("|cff808080Preview|r " .. colour .. (warning and "[Raid Warning] [" or "[Raid] [") .. ns.Me() .. "]: " .. text .. "|r")
end

--- Write in group chat. With a warning, it's shown across the screen.
function ns.Say(text, warning)
    if ns.Solo() then return ns.Preview(text, warning) end
    -- Everyone in the group reads this, also those who aren't in the test.
    if ns.live and #text <= 248 then text = "[Test] " .. text end
    if not Channel() then return ns.Print(text) end
    table.insert(queue, { chat = text, warning = warning })
end

--- Send one waiting message. Returns false if it has to wait.
local function SendNext()
    local message = queue[1]
    if message.addon then
        local channel = Channel()
        if channel then
            local result = C_ChatInfo.SendAddonMessage(message.prefix or PREFIX, message.addon, channel)
            if result == LOCKED or result == THROTTLED or result == CHANNEL_THROTTLED then return false end
        end
    else
        if C_ChatInfo.InChatMessagingLockdown() then return false end
        if Channel() then
            local loud = message.warning and IsInRaid()
                and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player"))
            C_ChatInfo.SendChatMessage(message.chat, loud and "RAID_WARNING" or Channel())
        end
    end
    table.remove(queue, 1)
    return true
end

function ns.StartComm()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    ns.On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
        if not ns.Known(prefix) or prefix ~= PREFIX or not ns.Known(text) then return end
        sender = ns.Name(sender)
        if not sender or sender == ns.Me() then return end
        local fields = { strsplit("\t", text) }
        -- Something real is starting, so practice is over.
        if fields[1] == "START" or fields[1] == "PACT" then ns.StopTest() end
        if ns.testing and fields[1] ~= "HELLO" and fields[1] ~= "HERE" then return end
        ns.Dispatch(table.remove(fields, 1), sender, fields)
    end)
    -- About four messages a second keeps us well clear of the game's limit.
    C_Timer.NewTicker(0.25, function()
        if queue[1] then SendNext() end
    end)

    ns.Receive("HELLO", function(sender, version, helpers)
        ns.users[sender] = version
        ns.NoteHelpers(sender, helpers)
        ns.NoteVersion(version)
        ns.Send("HERE", ns.VERSION, ns.HelperCode())
        ns.Changed()
    end)
    ns.Receive("HERE", function(sender, version, helpers)
        ns.users[sender] = version
        ns.NoteHelpers(sender, helpers)
        ns.NoteVersion(version)
        ns.Changed()
    end)

    local wasGrouped = false
    local function Greet()
        local grouped = IsInGroup()
        if grouped and not wasGrouped then ns.Send("HELLO", ns.VERSION, ns.HelperCode()) end
        if not grouped then ns.users, ns.helpers = {}, {} end
        wasGrouped = grouped
        ns.Changed()
    end
    ns.On("GROUP_ROSTER_UPDATE", Greet)
    ns.On("PLAYER_ENTERING_WORLD", Greet)
end
