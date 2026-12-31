-- The guild's book: every change to DKP and the shop, as a list of short notes.
-- Each officer only ever adds to their own list, so two officers can work at the
-- same time and nothing is overwritten. Everybody replays the same notes in the
-- same order and arrives at the same balances, stock and orders.

local _, ns = ...

local WEEK = 7 * 24 * 3600
local states = setmetatable({}, { __mode = "k" })

--- Names ------------------------------------------------------------------

--- The full name, the same on everybody's screen.
function ns.Full(name) return ns.Name(name) or name end

--- The book of your guild. Nil while the game hasn't told us the guild yet.
function ns.RealBook()
    local key = "solo"
    if IsInGuild() then
        local guild = GetGuildInfo("player")
        if not ns.Known(guild) then return nil end
        key = guild
    end
    ns.db.books[key] = ns.db.books[key] or { streams = {}, outbox = {} }
    return ns.db.books[key]
end

function ns.Book() return ns.testing and ns.testStore.book or ns.RealBook() end

--- Replaying --------------------------------------------------------------

local function Add(list, key, amount) list[key] = (list[key] or 0) + amount end

--- Items in the vault that nobody has claimed yet. Things an officer already
--- took out for an order are not counted twice.
function ns.Available(state, id)
    return (state.vault[id] or 0) - ((state.held[id] or 0) - (state.taken[id] or 0))
end

local APPLY = {
    -- Earned in a raid: cap, then name and amount in turn.
    E = function(state, _, cap, ...)
        local list = { ... }
        for index = 1, #list, 2 do
            local name, amount = list[index], tonumber(list[index + 1]) or 0
            local before = state.balances[name] or 0
            state.balances[name] = math.max(math.min(before, before + amount), math.min(tonumber(cap) or 0, before + amount))
        end
    end,
    -- Given or taken: name, amount, why.
    D = function(state, entry, name, amount, why, tier)
        amount = tonumber(amount) or 0
        Add(state.balances, name, amount)
        local id = tonumber((why or ""):match("^Loot item:(%d+)"))
        if id then
            state.won[name] = state.won[name] or {}
            table.insert(state.won[name], { item = id, price = -amount, at = entry.at, tier = tonumber(tier) or 1 })
        end
    end,
    -- Who was in a raid: when it started, where, then name and presence in turn.
    -- Presence is percent of the night, b for the bench, n for a no-show.
    A = function(state, _, key, zone, ...)
        -- "1798730000", or "1798730000g2" for a raid of group 2 alone.
        local at, group = key:match("^(%d+)g?(%d*)")
        at = tonumber(at) or 0
        local list = { ... }
        state.raids[key] = state.raids[key] or { at = at, group = tonumber(group), zone = zone, here = {} }
        for index = 1, #list, 2 do
            local name = list[index]
            state.raids[key].here[name] = list[index + 1]
            state.since[name] = math.min(state.since[name] or at, at)
        end
    end,
    -- A best in slot list: spec, slot, then the items, best first. It may end
    -- with b and how many of them count as best.
    L = function(state, _, spec, place, ...)
        local items = {}
        for _, field in ipairs({ ... }) do
            local best = field:match("^b(%d)$")
            if best then items.best = tonumber(best) elseif tonumber(field) then table.insert(items, tonumber(field)) end
        end
        state.lists[spec] = state.lists[spec] or {}
        state.lists[spec][tonumber(place) or 0] = items
    end,
    -- Weekly decay: week number, percent, and how much debt is forgiven. The same
    -- week only counts once.
    W = function(state, _, week, percent, forgive)
        if tonumber(week) ~= state.weeks + 1 then return end
        state.weeks = state.weeks + 1
        for name, balance in pairs(state.balances) do
            state.balances[name] = balance < 0 and -ns.Decay(-balance, tonumber(forgive) or 0, 1) or ns.Decay(balance, tonumber(percent) or 0, 1)
        end
    end,
    -- Shop item: id, sells how many, for what, buys how many, for what, until when.
    I = function(state, _, id, sellLot, sellPrice, buyLot, buyPrice, most)
        state.items[tonumber(id)] = {
            id = tonumber(id), sellLot = tonumber(sellLot) or 1, sellPrice = tonumber(sellPrice) or 0,
            buyLot = tonumber(buyLot) or 1, buyPrice = tonumber(buyPrice) or 0, most = tonumber(most) or 0,
        }
    end,
    R = function(state, _, id) state.items[tonumber(id)] = nil end,
    -- The vault was counted: "id=count" for each item that changed.
    T = function(state, entry, ...)
        for _, pair in ipairs({ ... }) do
            local id, count = pair:match("^(%d+)=(%d+)$")
            id, count = tonumber(id), tonumber(count)
            if id then
                local change = count - (state.vault[id] or 0)
                -- Fewer than before while orders wait: somebody fetched them.
                -- More than before while offers wait: they were put in already.
                if change < 0 then
                    Add(state.taken, id, math.min(-change, (state.held[id] or 0) - (state.taken[id] or 0)))
                else
                    Add(state.arrived, id, math.min(change, (state.coming[id] or 0) - (state.arrived[id] or 0)))
                end
                state.vault[id] = count
            end
        end
        state.countedAt, state.countedBy = entry.at, entry.by
    end,
    -- Someone buys: order, name, item, how many, total price.
    B = function(state, entry, order, name, id, amount, price)
        if state.orders[order] then return end
        id, amount, price = tonumber(id), tonumber(amount), tonumber(price)
        local new = { id = order, kind = "buy", name = name, item = id, amount = amount, price = price, at = entry.at, state = "waiting" }
        state.orders[order] = new
        table.insert(state.list, new)
        if ns.Available(state, id) < amount then
            new.state, new.why = "refused", "Someone else was first"
        elseif (state.balances[name] or 0) < price then
            new.state, new.why = "refused", "Not enough DKP"
        else
            Add(state.balances, name, -price)
            Add(state.held, id, amount)
        end
    end,
    -- Someone offers to sell: the same fields. Paid when an officer has the goods.
    V = function(state, entry, order, name, id, amount, price)
        if state.orders[order] then return end
        local new = { id = order, kind = "sell", name = name, item = tonumber(id), amount = tonumber(amount), price = tonumber(price), at = entry.at, state = "waiting" }
        state.orders[order] = new
        table.insert(state.list, new)
        Add(state.coming, new.item, new.amount)
    end,
    -- An officer handed it over, or received it.
    C = function(state, entry, id)
        local order = state.orders[id]
        if not order or order.state ~= "waiting" then return end
        order.state, order.by, order.closed = "done", entry.by, entry.at
        local item, amount = order.item, order.amount
        if order.kind == "buy" then
            local fetched = math.min(amount, state.taken[item] or 0)
            Add(state.taken, item, -fetched)
            Add(state.held, item, -amount)
            state.vault[item] = math.max(0, (state.vault[item] or 0) - (amount - fetched))
        else
            local there = math.min(amount, state.arrived[item] or 0)
            Add(state.arrived, item, -there)
            Add(state.coming, item, -amount)
            Add(state.vault, item, amount - there)
            Add(state.balances, order.name, order.price)
        end
    end,
    -- Cancelled: order, why. The DKP comes back.
    X = function(state, entry, id, why)
        local order = state.orders[id]
        if not order or order.state ~= "waiting" then return end
        order.state, order.why, order.by, order.closed = "cancelled", why, entry.by, entry.at
        if order.kind == "buy" then
            Add(state.held, order.item, -order.amount)
            Add(state.balances, order.name, order.price)
            state.taken[order.item] = math.min(state.taken[order.item] or 0, state.held[order.item])
        else
            Add(state.coming, order.item, -order.amount)
            state.arrived[order.item] = math.min(state.arrived[order.item] or 0, state.coming[order.item])
        end
    end,
    S = function(state, _, key, value) state.settings[key] = value end,
    -- A fresh start. What the guild has set up stays: prices, rules, ranks, lists.
    Z = function(state)
        for _, key in ipairs({ "balances", "vault", "held", "taken", "coming", "arrived", "orders", "list", "raids", "since", "won" }) do state[key] = {} end
        state.weeks, state.anchor, state.countedAt, state.countedBy = 0, nil, nil, nil
    end,
    -- Ranks: a person's rank, and whether a rank has a right.
    P = function(state, _, name, role) state.people[name] = tonumber(role) end,
    F = function(state, _, role, right, on) state.rights[role .. right] = on == "1" end,
}

local function Parse(author, seq, text)
    local fields = { strsplit("\t", text) }
    return {
        author = author, seq = seq, by = author:match("^[^.]+") or author,
        at = tonumber(table.remove(fields, 1)) or 0, kind = table.remove(fields, 1), fields = fields,
    }
end

local function Before(a, b)
    if a.at ~= b.at then return a.at < b.at end
    if a.author ~= b.author then return a.author < b.author end
    return a.seq < b.seq
end

local function Apply(state, entry)
    -- Weeks are counted from the first note about DKP.
    if not state.anchor and (entry.kind == "E" or entry.kind == "D") then state.anchor = entry.at end
    local fn = APPLY[entry.kind]
    if fn then fn(state, entry, unpack(entry.fields)) end
    state.last = entry
end

local function Empty()
    return { balances = {}, items = {}, vault = {}, held = {}, taken = {}, coming = {}, arrived = {},
        orders = {}, list = {}, settings = {}, people = {}, rights = {}, weeks = 0,
        raids = {}, since = {}, won = {}, lists = {} }
end

--- Everything the book says right now.
function ns.State(book)
    book = book or ns.Book()
    if not book then return Empty() end
    if not states[book] then
        local all, state = {}, Empty()
        for author, stream in pairs(book.streams) do
            for seq, text in ipairs(stream) do table.insert(all, Parse(author, seq, text)) end
        end
        table.sort(all, Before)
        for _, entry in ipairs(all) do Apply(state, entry) end
        states[book] = state
    end
    return states[book]
end

--- All notes, newest first.
function ns.Notes()
    local list = {}
    for author, stream in pairs((ns.Book() or { streams = {} }).streams) do
        for seq, text in ipairs(stream) do table.insert(list, Parse(author, seq, text)) end
    end
    table.sort(list, function(a, b) return Before(b, a) end)
    return list
end

function ns.Balance(name) return ns.State().balances[ns.Full(name)] or 0 end

--- Writing ----------------------------------------------------------------

--- Put a note in its author's list. Notes have to come in order; returns false
--- if an earlier one is missing.
function ns.Store_Note(book, author, seq, text)
    local stream = book.streams[author]
    if not stream then
        stream = {}
        book.streams[author] = stream
    end
    if seq <= #stream then return true end
    if seq > #stream + 1 then return false end
    stream[seq] = text
    local state, entry = states[book], Parse(author, seq, text)
    if state then
        if state.last and Before(entry, state.last) then states[book] = nil else Apply(state, entry) end
    end
    return true, entry
end

--- Write something in the book and tell the guild, if your rank allows it.
function ns.Write(kind, ...)
    local book = ns.Book()
    local fields = { ... }
    if not book or not (ns.testing or ns.MayWrite(ns.Me(), kind, fields)) then return false end
    -- One list per character. The number tells two installations apart.
    local me = ns.Full(ns.Me())
    ns.db.authors[me] = ns.db.authors[me] or me .. "." .. ("%04x"):format(math.random(0, 65535))
    local author = ns.live and ns.live.author or ns.db.authors[me]
    for index, field in ipairs(fields) do fields[index] = tostring(field):gsub("[\t\n]", " ") end
    local stream = book.streams[author] or {}
    local last = stream[#stream] and tonumber(stream[#stream]:match("^%d+")) or 0
    local text = table.concat({ math.max(ns.Now(), last), kind, unpack(fields) }, "\t")
    local seq = #stream + 1
    local _, entry = ns.Store_Note(book, author, seq, text)
    if ns.live then ns.ShareNote(author, seq, text) elseif not ns.testing then ns.SendGuild("LOG", author, seq, text) end
    ns.NoteClear(entry)
    ns.Announce(entry)
    ns.Changed()
    return true
end

--- Write a long list as several notes that each fit in one message. `first` is
--- the fields that every one of them starts with.
function ns.WriteList(kind, first, list, step)
    local start = 0
    for _, field in ipairs(first) do start = start + #tostring(field) + 1 end
    local part, size = { unpack(first) }, start
    for index = 1, #list, step do
        local length = 0
        for offset = 0, step - 1 do length = length + #tostring(list[index + offset]) + 1 end
        if size + length > 170 then
            ns.Write(kind, unpack(part))
            part, size = { unpack(first) }, start
        end
        for offset = 0, step - 1 do table.insert(part, list[index + offset]) end
        size = size + length
    end
    if #part > #first then ns.Write(kind, unpack(part)) end
end

--- Fresh start -------------------------------------------------------------

--- The guild was wiped clean: forget your own copies of the old nights too.
function ns.NoteClear(entry)
    if ns.testing or not entry or entry.kind ~= "Z" or entry.at <= (ns.db.cleared or 0) then return end
    ns.db.cleared = entry.at
    ns.db.wins, ns.db.lastWin, ns.db.raids, ns.db.raid = {}, nil, {}, nil
    ns.Print(ns.Name(entry.by) .. " cleared everything. All DKP starts from 0.")
end

function ns.AskClear()
    if ns.testing then return ns.Print("This is only a test. Press Stop test first if you want to clear the real DKP.") end
    if not IsInGuild() or ns.RealRole(ns.Me()) < 3 then return ns.Print("Only a Leader can clear the guild's DKP.") end
    if ns.db.raid and ns.db.raid.state ~= "approved" then return ns.Print("End your raid and approve it first.") end
    StaticPopupDialogs.LOOTPACT_CLEAR = StaticPopupDialogs.LOOTPACT_CLEAR or {
        text = "Clear everything for the whole guild?\n\nAll DKP, raids, attendance, loot history and shop orders and stock are wiped. Shop prices, settings, ranks and best in slot lists stay.\n\nThis can't be undone. Write CLEAR to do it.",
        button1 = ACCEPT, button2 = CANCEL, hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function(self)
            if strtrim(self:GetEditBox():GetText()):upper() == "CLEAR" then ns.Write("Z", 1) else ns.Print("Nothing was cleared.") end
        end,
    }
    StaticPopup_Show("LOOTPACT_CLEAR")
end

--- Weekly decay ------------------------------------------------------------

--- Officers: write down the weeks of decay that are due. Returns how many.
function ns.ApplyDecay()
    local state = ns.State()
    if not state.anchor or not ns.Can("raid") then return 0 end
    local due = math.floor((ns.Now() - state.anchor) / WEEK) - state.weeks
    for _ = 1, due do ns.Write("W", ns.State().weeks + 1, ns.Weights().decay, ns.Weights().debtForgive) end
    return math.max(0, due)
end
