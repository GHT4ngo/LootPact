-- Keeping everyone's copy of the guild book the same. New notes are sent to the
-- guild as they are written. Whoever logs in says how far they have read, and
-- an officer sends the rest. Every addon checks that the writer had the right to.

local _, ns = ...

local PREFIX = "LootPactBook"
local SEND_OK_LATER = { [3] = true, [8] = true, [11] = true }   -- throttled, busy or locked

local fast, slow, receivers = {}, {}, {}
local early, bulk = {}, {}      -- notes that came too soon; half-received bundles
local lastHello, giveTimer = -100, nil
ns.online = {}    -- roster by name; who has been heard with the addon

--- People -----------------------------------------------------------------

--- Anyone above Member, who may have written in the book.
local function HasRank(name) return ns.RealRole(name) > 0 end

--- Officers and up may pass on what others wrote. Everyone else only their own.
local function MayPass(sender, author, text)
    local writer = author:match("^[^.]+")
    if writer == sender then
        local fields = { strsplit("\t", text) }
        table.remove(fields, 1)
        return ns.MayWrite(sender, table.remove(fields, 1), fields)
    end
    return ns.RealRole(sender) >= 2
end

--- Who can answer shop orders right now, besides you.
function ns.OfficersOnline()
    local count = 0
    for name in pairs(ns.online) do
        if ns.guild[name] and ns.guild[name].online and ns.RealCan(name, "orders") then count = count + 1 end
    end
    return count
end

local function ReadRoster()
    local list = {}
    for index = 1, (GetNumGuildMembers()) do
        local name, title, rank, _, _, _, _, _, online, _, class = GetGuildRosterInfo(index)
        name = ns.Name(name)
        if name and ns.Known(rank) then
            ns.titles[rank] = ns.Plain(title, nil)
            list[name] = { rank = rank, title = ns.Plain(title, ""), class = class, online = ns.Known(online) and online or false }
        end
    end
    ns.guild = list
end

--- Sending -----------------------------------------------------------------

function ns.SendGuild(...)
    if IsInGuild() then table.insert(fast, table.concat({ ... }, "\t")) end
end
local function SendSlow(...) table.insert(slow, table.concat({ ... }, "\t")) end

local function SendNext()
    local queue = fast[1] and fast or slow
    if not queue[1] then return end
    if not IsInGuild() then wipe(queue) return end
    local result = C_ChatInfo.SendAddonMessage(PREFIX, queue[1], "GUILD")
    if not SEND_OK_LATER[result] then table.remove(queue, 1) end
end

--- How far we have read: "author=notes,author=notes".
local function Progress(book)
    local parts, size = {}, 0
    for author, stream in pairs(book.streams) do
        local part = author .. "=" .. #stream
        size = size + #part + 1
        if size < 220 then table.insert(parts, part) end
    end
    return #parts > 0 and table.concat(parts, ",") or "-"
end

local function ReadProgress(text)
    local list = {}
    for author, count in (text or ""):gmatch("([^,=]+)=(%d+)") do list[author] = tonumber(count) end
    return list
end

--- Tell the guild how far we have read, now and then at most.
local function Hello(delay)
    if GetTime() - lastHello < 25 then return end
    lastHello = GetTime()
    C_Timer.After(delay or 0, function()
        local book = ns.RealBook()
        if book and IsInGuild() then ns.SendGuild("HI", ns.VERSION, Progress(book)) end
    end)
end

--- Send everything beyond what someone has read.
local function Give(progress)
    local book = ns.RealBook()
    if not book then return end
    local lines = {}
    local all, me = ns.RealRole(ns.Me()) >= 2, ns.Full(ns.Me()) .. "."
    for author, stream in pairs(book.streams) do
        if not all and author:sub(1, #me) ~= me then stream = {} end
        for seq = (progress[author] or 0) + 1, #stream do
            table.insert(lines, author .. "\t" .. seq .. "\t" .. stream[seq])
        end
    end
    if #lines == 0 then return end
    ns.SendGuild("GIVE", Progress(book))
    if #lines <= 6 then
        for _, line in ipairs(lines) do SendSlow("LOG", line) end
        return
    end
    local packed = C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(table.concat(lines, "\n")))
    local id, size = math.random(1, 99999), 210
    local count = math.ceil(#packed / size)
    for index = 1, count do
        SendSlow("BULK", id, index, count, packed:sub((index - 1) * size + 1, index * size))
    end
end

--- Receiving ---------------------------------------------------------------

--- Take in one note. Fills holes as soon as the missing ones arrive.
local function Take(author, seq, text, quiet)
    local book = ns.RealBook()
    if not book or not seq then return end
    local ok, entry = ns.Store_Note(book, author, seq, text)
    if not ok then
        early[author] = early[author] or {}
        early[author][seq] = text
        return Hello(2 + math.random() * 6)
    end
    ns.NoteClear(entry)
    if entry and not quiet and not ns.testing then ns.Announce(entry) end
    local waiting = early[author] and early[author][seq + 1]
    if waiting then
        early[author][seq + 1] = nil
        Take(author, seq + 1, waiting, quiet)
    end
end

local function Behind(mine, theirs)
    for author, count in pairs(theirs) do
        if (mine[author] or 0) < count then return true end
    end
    return false
end

function ns.ReceiveGuild(kind, fn) receivers[kind] = fn end

function ns.StartGuild()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
        if not ns.Known(prefix) or prefix ~= PREFIX or not ns.Known(text) or channel ~= "GUILD" then return end
        sender = ns.Name(sender)
        if not sender or sender == ns.Me() then return end
        ns.online[sender] = true
        local kind, rest = text:match("^(%u+)\t?(.*)$")
        if receivers[kind] then receivers[kind](sender, rest) end
    end)
    C_Timer.NewTicker(0.3, SendNext)

    ns.ReceiveGuild("LOG", function(sender, rest)
        local author, seq, text = rest:match("^([^\t]+)\t(%d+)\t(.+)$")
        if not author or not MayPass(sender, author, text) then return end
        Take(author, tonumber(seq), text)
        ns.CleanOutbox()
        ns.Changed()
    end)
    ns.ReceiveGuild("BULK", function(sender, rest)
        if not HasRank(sender) then return end
        local id, index, count, data = rest:match("^(%d+)\t(%d+)\t(%d+)\t(.+)$")
        if not id then return end
        local key = sender .. id
        local bundle = bulk[key] or { got = 0 }
        bulk[key] = bundle
        if not bundle[tonumber(index)] then bundle.got = bundle.got + 1 end
        bundle[tonumber(index)] = data
        if bundle.got < tonumber(count) then return end
        bulk[key] = nil
        local packed = C_EncodingUtil.DecodeBase64(table.concat(bundle))
        local plain = packed and C_EncodingUtil.DecompressString(packed)
        for line in (plain or ""):gmatch("[^\n]+") do
            local author, seq, text = line:match("^([^\t]+)\t(%d+)\t(.+)$")
            if author and MayPass(sender, author, text) then Take(author, tonumber(seq), text, true) end
        end
        ns.CleanOutbox()
        ns.Changed()
    end)
    -- Somebody logged in with an old version: one of us tells them.
    local telling
    ns.ReceiveGuild("VER", function(_, version)
        ns.NoteVersion(version)
        if telling and not ns.Older(version, ns.VERSION) then telling = nil end
    end)
    ns.ReceiveGuild("HI", function(sender, rest)
        local version = rest:match("^[^\t]+")
        ns.NoteVersion(version)
        if ns.Older(version, ns.VERSION) and not telling then
            telling = true
            C_Timer.After(2 + math.random() * 8, function()
                if telling then ns.SendGuild("VER", ns.VERSION) end
                telling = nil
            end)
        end
        local book = ns.RealBook()
        if not book then return end
        local theirs, mine = ReadProgress(rest:match("\t(.*)$")), ReadProgress(Progress(book))
        if HasRank(sender) and Behind(mine, theirs) then Hello(1 + math.random() * 8) end
        if HasRank(ns.Me()) and not ns.testing and Behind(theirs, mine) then
            -- Wait a moment: another officer may answer first, and more may ask.
            if giveTimer then
                for author, count in pairs(giveTimer) do giveTimer[author] = math.min(count, theirs[author] or 0) end
            else
                giveTimer = theirs
                C_Timer.After(1.5 + math.random() * 3, function()
                    local progress = giveTimer
                    giveTimer = nil
                    if progress and not progress.cancelled then Give(progress) end
                end)
            end
        end
        ns.SendOutbox()
    end)
    ns.ReceiveGuild("GIVE", function(sender, rest)
        local book = ns.RealBook()
        if giveTimer and book and ns.RealRole(sender) >= 2 and not Behind(ReadProgress(rest), ReadProgress(Progress(book))) then
            giveTimer.cancelled = true
        end
    end)

    local greeted = false
    ns.On("GUILD_ROSTER_UPDATE", function()
        ReadRoster()
        if not greeted and next(ns.guild) and ns.RealBook() then
            greeted = true
            Hello(1)
        end
    end)
    if IsInGuild() then C_GuildInfo.GuildRoster() end
    -- Officers repeat it now and then, in case someone missed a message.
    C_Timer.NewTicker(900, function()
        if IsInGuild() and HasRank(ns.Me()) then Hello(math.random() * 20) end
    end)
end
