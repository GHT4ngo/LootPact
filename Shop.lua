-- The guild shop: what it sells and buys, orders, and counting the vault tab.
-- Members ask; an officer's addon answers and writes it in the book. If no
-- officer is online the question waits and is asked again.

local _, ns = ...

local SLOTS = 98
local MOST_WAITING = 10

ns.unlisted = {}        -- [itemID] = count: in the shop tab but not in the shop
local bankOpen, asked, emptyOnce, scanning = false, false, false, false

--- "Greater Healing Potion", or a stand-in until the game has loaded it.
function ns.ItemName(id) return (C_Item.GetItemInfo(id)) or "Item " .. id end

--- Sorted list of what the shop holds. `test` picks which.
function ns.Goods(test)
    local list = {}
    for _, item in pairs(ns.State().items) do
        if not test or test(item) then table.insert(list, item) end
    end
    table.sort(list, function(a, b)
        local x, y = ns.ItemName(a.id), ns.ItemName(b.id)
        if x ~= y then return x < y end
        return a.id < b.id
    end)
    return list
end

--- How many more the guild wants to buy. Nil means no limit.
function ns.Wanted(item)
    if item.most == 0 then return nil end
    local state = ns.State()
    local coming = (state.coming[item.id] or 0) - (state.arrived[item.id] or 0)
    return math.max(0, item.most - ns.Available(state, item.id) - coming)
end

--- Officers: answering --------------------------------------------------------

--- Try to carry out what someone asked. Returns why not, or nil if it's done.
function ns.Answer(name, id, kind, itemID, lots, lot, price)
    local state, full = ns.State(), ns.Full(name)
    if kind == "cancel" then
        local order = state.orders[itemID]
        if not order or order.name ~= full then return "That isn't your order" end
        if order.state == "waiting" then ns.Write("X", order.id, "Changed their mind") end
        return nil
    end
    if state.orders[id] then return nil end
    local item = state.items[tonumber(itemID)]
    lots, lot, price = tonumber(lots), tonumber(lot), tonumber(price)
    if not item or not lots or lots < 1 or lots > 100 or lots % 1 ~= 0 then return "The shop doesn't have that any more" end
    local waiting = 0
    for _, order in ipairs(state.list) do
        if order.name == full and order.state == "waiting" then waiting = waiting + 1 end
    end
    if waiting >= MOST_WAITING then return "You already have " .. MOST_WAITING .. " orders waiting" end
    if kind == "buy" then
        if item.sellPrice == 0 then return "That isn't for sale any more" end
        if lot ~= item.sellLot or price ~= item.sellPrice then return "The price has changed, look again" end
        if ns.Available(state, item.id) < lots * lot then return "There aren't that many left" end
        if (state.balances[full] or 0) < lots * price then return "You don't have enough DKP" end
        ns.Write("B", id, full, item.id, lots * lot, lots * price)
    elseif kind == "sell" then
        if item.buyPrice == 0 then return "The guild doesn't buy that any more" end
        if lot ~= item.buyLot or price ~= item.buyPrice then return "The price has changed, look again" end
        local wanted = ns.Wanted(item)
        if wanted and wanted < lots * lot then return "The guild only wants " .. wanted .. " more" end
        ns.Write("V", id, full, item.id, lots * lot, lots * price)
    end
    return nil
end

--- Members: asking -------------------------------------------------------------

local function NewID()
    return ("%s-%x%02x"):format(ns.First(ns.Me()), ns.Now() % 0x1000000, math.random(0, 255))
end

local function Ask(id, ...)
    if ns.live and not ns.IsHost() and not ns.Can("orders") then
        ns.Send("ASK", id, ...)
        ns.Sound("coins")
        return true
    end
    if ns.testing or ns.Can("orders") then
        local why = ns.Answer(ns.Me(), id, ...)
        if why then ns.Print(why .. ".") else ns.Sound("coins") end
        return why == nil
    end
    local book = ns.RealBook()
    if not book then return false end
    book.outbox[id] = { ... }
    ns.SendGuild("ASK", id, ...)
    ns.Sound("coins")
    if ns.OfficersOnline() == 0 then
        ns.Print("No officer with this addon is online. Your request is sent when one logs in.")
    end
    ns.Changed()
    return true
end

function ns.Buy(item, lots) return Ask(NewID(), "buy", item.id, lots, item.sellLot, item.sellPrice) end
function ns.Offer(item, lots) return Ask(NewID(), "sell", item.id, lots, item.buyLot, item.buyPrice) end
function ns.CancelOrder(order) return Ask("x" .. order.id, "cancel", order.id) end

--- Forget questions that the book has an answer to.
function ns.CleanOutbox()
    local book = ns.RealBook()
    if not book or not next(book.outbox) then return end
    local state = ns.State(book)
    for id, question in pairs(book.outbox) do
        local order = question[1] == "cancel" and state.orders[question[2]]
        if state.orders[id] or (order and order.state ~= "waiting") then book.outbox[id] = nil end
    end
end

local sentAt = {}
--- Ask again for everything that never got an answer.
function ns.SendOutbox()
    ns.CleanOutbox()
    local book = ns.RealBook()
    if not book or ns.testing or ns.OfficersOnline() == 0 then return end
    for id, question in pairs(book.outbox) do
        if GetTime() - (sentAt[id] or -100) > 20 then
            sentAt[id] = GetTime()
            ns.SendGuild("ASK", id, unpack(question))
        end
    end
end

--- Officers: handling orders and goods -------------------------------------------

function ns.FinishOrder(order)
    if order.state == "waiting" then
        ns.Sound("coins")
        ns.Write("C", order.id)
    end
    ns.ScanSoon()
end
function ns.RefuseOrder(order)
    if order.state == "waiting" then ns.Write("X", order.id, "Cancelled by an officer") end
end

--- Add or change an item. `stock` is only written when it differs.
function ns.SaveItem(id, sellLot, sellPrice, buyLot, buyPrice, most, stock)
    local state = ns.State()
    local old = state.items[id]
    if not old or old.sellLot ~= sellLot or old.sellPrice ~= sellPrice or old.buyLot ~= buyLot
        or old.buyPrice ~= buyPrice or old.most ~= most then
        ns.Write("I", id, sellLot, sellPrice, buyLot, buyPrice, most)
    end
    if stock ~= (state.vault[id] or 0) then ns.Write("T", id .. "=" .. stock) end
    ns.unlisted[id] = nil
end

function ns.RemoveItem(id) ns.Write("R", id) end

--- What it goes for at the auction house, if Auctionator is installed.
function ns.AuctionPrice(id)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionPriceByItemID then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "LootPact", id)
    return ok and type(price) == "number" and price or nil
end

--- Counting the vault -----------------------------------------------------------

function ns.ShopTab() return tonumber(ns.State().settings.tab) or 0 end

local function Scan()
    scanning = false
    local tab = ns.ShopTab()
    if not bankOpen or ns.testing or tab == 0 or tab > GetNumGuildBankTabs() or not (ns.Can("shop") or ns.Can("orders")) then return end
    local counts, any = {}, false
    for slot = 1, SLOTS do
        local link = GetGuildBankItemLink(tab, slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
            local _, count = GetGuildBankItemInfo(tab, slot)
            counts[id] = (counts[id] or 0) + (count or 1)
            any = true
        end
    end
    -- An empty tab may just not have loaded. Ask again before believing it.
    if not any and not emptyOnce then
        emptyOnce = true
        QueryGuildBankTab(tab)
        C_Timer.After(3, ns.ScanSoon)
        return
    end
    emptyOnce = false
    local state, changes, unlisted = ns.State(), {}, {}
    for id in pairs(state.items) do
        if (counts[id] or 0) ~= (state.vault[id] or 0) then table.insert(changes, id .. "=" .. (counts[id] or 0)) end
    end
    for id, count in pairs(counts) do
        if not state.items[id] then unlisted[id] = count end
    end
    ns.unlisted = unlisted
    table.sort(changes)
    if #changes > 0 then
        ns.WriteList("T", { "same" }, changes, 1)
    elseif ns.Now() - (state.countedAt or 0) > 3600 then
        ns.Write("T", "same")
    end
    ns.Changed()
end

--- Count in a moment, once things have stopped moving.
function ns.ScanSoon()
    if scanning or not bankOpen or not asked then return end
    scanning = true
    C_Timer.After(1.5, Scan)
end

--- News -------------------------------------------------------------------------

--- Tell people about notes that concern them.
function ns.Announce(entry)
    if not entry then return end
    if entry.kind == "P" and ns.Name(entry.fields[1]) == ns.Me() and not ns.testing then
        ns.Print(entry.by .. " changed your rank. You are now " .. ns.RANKS[ns.Role(ns.Me())] .. ".")
    end
    local kind, id = entry.kind, entry.fields[1]
    if kind ~= "B" and kind ~= "V" and kind ~= "C" and kind ~= "X" then return end
    local order = ns.State().orders[id]
    if not order then return end
    local who, what = ns.Name(order.name), order.amount .. " x " .. ns.ItemName(order.item)
    local mine = who == ns.Me()
    if kind == "B" and order.state == "refused" then
        if mine then ns.Print("Your order of " .. what .. " didn't go through: " .. order.why:lower() .. ".") end
    elseif kind == "B" then
        if mine then ns.Print("You bought " .. what .. " for " .. order.price .. " DKP. An officer will hand it over.")
        elseif ns.Can("orders") then ns.Print(who .. " bought " .. what .. ". See /pact shop, Orders.") end
    elseif kind == "V" then
        if mine then ns.Print("You offered " .. what .. ". Give it to an officer to get " .. order.price .. " DKP.")
        elseif ns.Can("orders") then ns.Print(who .. " offers " .. what .. ". See /pact shop, Orders.") end
    elseif mine and kind == "C" then
        ns.Print(order.kind == "buy" and "Your order of " .. what .. " is handed over."
            or "The guild received " .. what .. ". You got " .. order.price .. " DKP.")
    elseif mine and order.state == "cancelled" then
        ns.Print("Your order of " .. what .. " was cancelled." .. (order.kind == "buy" and " You got your DKP back." or ""))
    end
end

function ns.StartShop()
    ns.ReceiveGuild("ASK", function(sender, rest)
        if ns.testing or not ns.Can("orders") or not ns.guild[sender] then return end
        local fields = { strsplit("\t", rest) }
        -- With several officers online, the quickest one answers.
        C_Timer.After(0.2 + math.random() * 2, function()
            if ns.testing then return end
            local why = ns.Answer(sender, unpack(fields))
            if why then ns.SendGuild("NO", fields[1], why) end
        end)
    end)
    ns.ReceiveGuild("NO", function(sender, rest)
        if not ns.RealCan(sender, "orders") then return end
        local id, why = rest:match("^([^\t]+)\t(.+)$")
        local book = ns.RealBook()
        if book and id and book.outbox[id] then
            book.outbox[id] = nil
            ns.Print(why .. ".")
            ns.Changed()
        end
    end)
    C_Timer.NewTicker(30, ns.SendOutbox)

    local function Opened()
        bankOpen, asked, emptyOnce = true, false, false
        local tab = ns.ShopTab()
        if tab > 0 and (ns.Can("shop") or ns.Can("orders")) then
            QueryGuildBankTab(tab)
            asked = true
        end
    end
    ns.On("GUILDBANKFRAME_OPENED", Opened)
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
        if kind == Enum.PlayerInteractionType.GuildBanker and not bankOpen then Opened() end
    end)
    local function Closed() bankOpen = false end
    ns.On("GUILDBANKFRAME_CLOSED", Closed)
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
        if kind == Enum.PlayerInteractionType.GuildBanker then Closed() end
    end)
    ns.On("GUILDBANKBAGSLOTS_CHANGED", ns.ScanSoon)
end

--- Pick the vault tab the shop uses.
function ns.SetShopTab(tab)
    ns.Write("S", "tab", tab)
    if bankOpen and tab > 0 then
        asked = true
        QueryGuildBankTab(tab)
        ns.ScanSoon()
    end
end
