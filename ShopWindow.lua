-- "Guild shop": buying, selling, orders, and an officers' page to manage it all.

local _, ns = ...

local ROWS, LEFT, WIDTH = 7, 62, 830
local window, sheet, rows, tabs, fields = nil, nil, {}, {}, {}
local view, offset, picked, lots, loaded = "buy", 0, nil, 1, nil
local Draw

local STATES = {
    waiting = { buy = "Ready to collect", sell = "Waiting for goods" },
    done = { buy = "Collected", sell = "Paid" },
    refused = { buy = "Refused", sell = "Refused" }, cancelled = { buy = "Cancelled", sell = "Cancelled" },
}

--- How many you carry.
local function Carried(id) return ns.Plain(C_Item.GetItemCount(id), 0) end

local function OpenOrders()
    local count = 0
    for _, order in ipairs(ns.State().list) do
        if order.state == "waiting" and (ns.Can("orders") or ns.Name(order.name) == ns.Me()) then count = count + 1 end
    end
    return count
end

local function Coins(copper)
    if copper >= 10000 then return ("%dg %ds"):format(copper / 10000, copper / 100 % 100) end
    return ("%ds %dc"):format(copper / 100, copper % 100)
end

--- Lists ------------------------------------------------------------------------
-- Each entry: key, item, title, note, right and small, plus colours if special.

local LISTS = {}

function LISTS.buy()
    local list, state = {}, ns.State()
    for _, item in ipairs(ns.Goods(function(item) return item.sellPrice > 0 end)) do
        local left = math.max(0, ns.Available(state, item.id))
        table.insert(list, {
            key = item.id, item = item.id, data = item,
            note = left >= item.sellLot and left .. " in stock" or left > 0 and "Only " .. left .. " left" or "Sold out",
            faded = left < item.sellLot,
            right = item.sellPrice .. " DKP", small = "for " .. item.sellLot,
        })
    end
    return list, "Nothing for sale yet."
end

function LISTS.sell()
    local list = {}
    for _, item in ipairs(ns.Goods(function(item) return item.buyPrice > 0 end)) do
        local wanted, have = ns.Wanted(item), Carried(item.id)
        table.insert(list, {
            key = item.id, item = item.id, data = item, faded = wanted == 0 or have < item.buyLot,
            note = (wanted == 0 and "The guild has enough" or wanted and "The guild wants " .. wanted .. " more" or "The guild wants more")
                .. ". You carry " .. have .. ".",
            right = "+" .. item.buyPrice .. " DKP", small = "for " .. item.buyLot,
        })
    end
    return list, "The guild isn't buying anything yet."
end

function LISTS.orders()
    local list, all = {}, ns.State().list
    local admin = ns.Can("orders")
    for pass = 1, 2 do
        for index = #all, 1, -1 do
            local order = all[index]
            local waiting = order.state == "waiting"
            if (pass == 1) == waiting and (admin or ns.Name(order.name) == ns.Me()) and #list < 100 then
                table.insert(list, {
                    key = order.id, item = order.item, data = order, amount = order.amount, faded = not waiting,
                    note = ns.Name(order.name) .. (order.kind == "buy" and " buys" or " sells") .. ", " .. date("%d %b %H:%M", order.at),
                    right = (order.kind == "buy" and "-" or "+") .. order.price .. " DKP", small = STATES[order.state][order.kind],
                    colour = waiting and ns.GOLD or order.state == "done" and ns.GOOD or ns.BAD,
                })
            end
        end
    end
    local book = ns.Book()
    for id, question in pairs(book and not ns.testing and book.outbox or {}) do
        if question[1] ~= "cancel" and not ns.State().orders[id] then
            table.insert(list, 1, { key = id, item = question[2], amount = question[3] * question[4],
                note = "Waiting for an officer to come online", right = question[3] * question[5] .. " DKP", small = "Not sent yet" })
        end
    end
    return list, "No orders."
end

function LISTS.manage()
    local list, state = {}, ns.State()
    for id, count in pairs(ns.unlisted) do
        if not state.items[id] then
            table.insert(list, { key = id, item = id, note = count .. " in the vault tab, no price yet", right = "New", small = "click to add", colour = ns.GOOD, count = count })
        end
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    if picked and view == "manage" and not state.items[picked] and not ns.unlisted[picked] then
        table.insert(list, 1, { key = picked, item = picked, note = "Not saved yet", right = "New", small = "set a price", colour = ns.GOOD })
    end
    for _, item in ipairs(ns.Goods()) do
        local held = (state.held[item.id] or 0) - (state.taken[item.id] or 0)
        table.insert(list, {
            key = item.id, item = item.id, data = item,
            note = (ns.AuctionPrice(item.id) and "AH " .. Coins(ns.AuctionPrice(item.id)) .. ", " or "") .. (state.vault[item.id] or 0) .. " in stock" .. (held > 0 and ", " .. held .. " promised" or "")
                .. (item.most > 0 and ", buys up to " .. item.most or ""),
            right = item.sellPrice > 0 and "Sells " .. item.sellLot .. " for " .. item.sellPrice or "Not for sale",
            small = item.buyPrice > 0 and "Buys " .. item.buyLot .. " for " .. item.buyPrice or "Doesn't buy",
            plain = true,
        })
    end
    return list, "Drop an item on the parchment to add it."
end

--- Drawing ----------------------------------------------------------------------

local function DrawList(list, empty)
    offset = math.max(0, math.min(offset, #list - ROWS))
    for index, row in ipairs(rows) do
        local entry = list[index + offset]
        row:SetShown(entry ~= nil)
        row.entry = entry
        if entry then
            row.icon:SetItem("item:" .. entry.item)
            row.name:SetText((entry.amount and entry.amount .. " x " or "") .. ns.ItemName(entry.item))
            local r, g, b = C_Item.GetItemQualityColor(select(3, C_Item.GetItemInfo(entry.item)) or 1)
            row.name:SetTextColor(r, g, b)
            row.note:SetText(entry.note)
            row.right:SetText(entry.right)
            row.small:SetText(entry.small)
            row.small:SetTextColor(unpack(entry.colour or ns.DIM))
            row:SetAlpha(entry.faded and 0.55 or 1)
            if entry.key == picked then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
        end
    end
    window.empty:SetText(#list == 0 and empty or "")
    window.more:SetText(#list > ROWS and (offset + 1) .. " to " .. math.min(#list, offset + ROWS) .. " of " .. #list .. ". Scroll for more." or "")
end

local function Main(label, enabled, action)
    sheet.main:Show()
    sheet.main.label:SetText(label)
    sheet.main:Style(enabled)
    sheet.main.action = action
end
local function Second(label, action)
    sheet.second:Show()
    sheet.second.label:SetText(label)
    sheet.second:Style(true, false, true)
    sheet.second.action = action
end

local DETAILS = {}

function DETAILS.buy(entry)
    local item, state = entry.data, ns.State()
    local left, money = math.max(0, ns.Available(state, item.id)), ns.Balance(ns.Me())
    lots = math.max(1, math.min(lots, math.floor(left / item.sellLot)))
    local price = lots * item.sellPrice
    local enough = left >= item.sellLot
    sheet.count:SetText(lots * item.sellLot)
    sheet.stepper:SetShown(enough)
    sheet.body:SetText("Price: " .. price .. " DKP\nYou have: " .. money .. " DKP\n"
        .. (enough and money >= price and "Left after: " .. money - price .. " DKP\n" or "")
        .. "\n" .. (not enough and "Sold out for now." or money < price and "You need " .. price - money .. " more DKP."
            or "It's set aside for you at once. An officer then trades or mails it to you."))
    Main("Buy", enough and money >= price, function() if ns.Buy(item, lots) then lots = 1 end end)
end

function DETAILS.sell(entry)
    local item = entry.data
    local wanted, have = ns.Wanted(item), Carried(item.id)
    local most = math.floor(math.min(have, wanted or have) / item.buyLot)
    lots = math.max(1, math.min(lots, most))
    sheet.count:SetText(lots * item.buyLot)
    sheet.stepper:SetShown(most > 0)
    sheet.body:SetText("You get: " .. lots * item.buyPrice .. " DKP\nYou carry: " .. have .. "\n\n"
        .. (wanted == 0 and "The guild has enough of these."
            or most < 1 and "You need at least " .. item.buyLot .. " to sell."
            or "Offer it here, then trade or mail it to an officer. You get the DKP when they have it."))
    Main("Offer to guild", most > 0, function() if ns.Offer(item, lots) then lots = 1 end end)
end

function DETAILS.orders(entry)
    local order = entry.data
    if not order then
        sheet.body:SetText("This is sent as soon as an officer with this addon is online.")
        return
    end
    local mine, buy = ns.Name(order.name) == ns.Me(), order.kind == "buy"
    sheet.body:SetText((buy and "Buyer: " or "Seller: ") .. ns.Name(order.name) .. "\nAmount: " .. order.amount
        .. "\nPrice: " .. order.price .. " DKP\nStatus: " .. STATES[order.state][order.kind]
        .. (order.why and "\n" .. order.why or "") .. (order.by and order.state == "done" and "\nHandled by " .. order.by or ""))
    if order.state ~= "waiting" then return end
    if ns.Can("orders") then
        Main(buy and "Handed over" or "Received it", true, function() ns.FinishOrder(order) end)
        Second("Cancel order", function() if mine then ns.CancelOrder(order) else ns.RefuseOrder(order) end end)
    elseif mine then
        Second("Cancel order", function() ns.CancelOrder(order) end)
    end
end

local function Number(key) return math.max(0, math.floor(tonumber(fields[key]:GetText()) or 0)) end

--- What the boxes say, with a warning if the prices make no sense.
local function Advice()
    local sellLot, sellPrice, buyLot, buyPrice = Number("sellLot"), Number("sellPrice"), Number("buyLot"), Number("buyPrice")
    if sellPrice == 0 and buyPrice == 0 then return "Set a price for selling, buying or both. 0 turns that side off." end
    if (sellPrice > 0 and sellLot == 0) or (buyPrice > 0 and buyLot == 0) then return "The amount has to be at least 1." end
    if sellPrice > 0 and buyPrice > 0 and buyPrice / buyLot >= sellPrice / sellLot then
        return "Careful: the guild pays as much as it charges, so people can earn DKP by buying and selling back."
    end
    return nil
end

function DETAILS.manage(entry)
    local id, state = entry.key, ns.State()
    if loaded ~= id then
        loaded = id
        local item = state.items[id] or { sellLot = 1, sellPrice = 0, buyLot = 1, buyPrice = 0, most = 0 }
        for _, key in ipairs({ "sellLot", "sellPrice", "buyLot", "buyPrice", "most" }) do fields[key]:SetText(tostring(item[key])) end
        fields.stock:SetText(tostring(entry.count or state.vault[id] or 0))
    end
    local auction, lot = ns.AuctionPrice(id), math.max(1, Number("sellLot"))
    sheet.auction:SetText(auction and "Auction house: " .. Coins(auction) .. " each" .. (lot > 1 and ", " .. Coins(auction * lot) .. " for " .. lot or "")
        or Auctionator and "Auction house: not seen yet. Do a scan with Auctionator." or "Auction house: needs the addon Auctionator.")
    sheet.advice:SetText(Advice() or "")
    local fine = (Number("sellPrice") > 0 or Number("buyPrice") > 0)
        and not (Number("sellPrice") > 0 and Number("sellLot") == 0) and not (Number("buyPrice") > 0 and Number("buyLot") == 0)
    Main("Save", fine, function()
        ns.SaveItem(id, math.max(1, Number("sellLot")), Number("sellPrice"), math.max(1, Number("buyLot")), Number("buyPrice"), Number("most"), Number("stock"))
        for _, box in pairs(fields) do box:ClearFocus() end
        loaded = nil
        ns.Print(ns.ItemName(id) .. " is saved.")
        ns.Changed()
    end)
    if state.items[id] then
        Second("Remove", function() ns.RemoveItem(id) picked, loaded = nil, nil ns.Changed() end)
    end
end

function Draw()
    if not window:IsShown() then return end
    local admin, state = ns.Can("shop"), ns.State()
    if view == "manage" and not admin then view, picked = "buy", nil end
    for name, tab in pairs(tabs) do
        tab:Style(true, name == view, name ~= view)
        if name == "manage" then tab:SetShown(admin) end
    end
    local open = OpenOrders()
    tabs.orders.label:SetText(open > 0 and "Orders (" .. open .. ")" or "Orders")
    window.subtitle:SetText("You have " .. ns.Balance(ns.Me()) .. " DKP")

    local list, empty = LISTS[view]()
    DrawList(list, not ns.testing and not IsInGuild() and "You're not in a guild. Try it with /pact dev." or empty)
    local entry
    for _, candidate in ipairs(list) do
        if candidate.key == picked then entry = candidate end
    end
    sheet.main:Hide()
    sheet.second:Hide()
    sheet.stepper:Hide()
    -- Hiding a field takes the cursor out of it, so only do that when it has to go.
    sheet.form:SetShown(view == "manage" and entry ~= nil)
    sheet.body:SetText("")
    sheet.icon:SetItem(entry and "item:" .. entry.item or nil)
    sheet.name:SetText(entry and ns.ItemName(entry.item) or view == "manage" and "Add an item" or "Pick something")
    sheet.drop:SetShown(view == "manage" and not entry)
    if entry then DETAILS[view](entry) else loaded = nil end

    window.tabPicker:SetShown(view == "manage")
    window.tabValue:SetText(ns.ShopTab() == 0 and "Off" or ns.ShopTab())
    local counted = state.countedAt and "Vault counted " .. date("%d %b %H:%M", state.countedAt) .. " by " .. state.countedBy or "The vault hasn't been counted yet"
    window.foot:SetText(view == "manage" and "" or ns.testing and "Practice, only you see this" or counted)
end

--- Building ---------------------------------------------------------------------

local function Pick(key)
    picked, lots, loaded = key, 1, nil
    ns.Changed()
end

--- Officers: an item dragged from the bags or the vault.
local function DropItem()
    local kind, id = GetCursorInfo()
    if view ~= "manage" or kind ~= "item" or not id then return end
    ClearCursor()
    Pick(id)
end

function ns.AddShopItem(link)
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    if not ns.Need("shop") then return end
    view = "manage"
    ns.OpenPage("LootPactShop")
    Pick(id)
end

local function BuildRow(panel, index)
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(WIDTH - 28, 62)
    row:SetPoint("TOPLEFT", 14, -14 - (index - 1) * 68)
    ns.Fill(row, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
    row.Outline = ns.Border(row, 2, 0.36, 0.27, 0.12)
    row.icon = ns.ItemIcon(row, 46)
    row.icon:SetPoint("LEFT", 9, 0)
    row.name = ns.Text(row, 19)
    row.name:SetPoint("TOPLEFT", 68, -11)
    row.name:SetWidth(470)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.note = ns.Text(row, 14, ns.DIM)
    row.note:SetPoint("BOTTOMLEFT", 68, 10)
    row.right = ns.Text(row, 19, { 1, 0.91, 0.69 })
    row.right:SetPoint("TOPRIGHT", -16, -11)
    row.small = ns.Text(row, 14, ns.DIM)
    row.small:SetPoint("BOTTOMRIGHT", -16, 10)
    row:SetScript("OnClick", function(self) if self.entry then Pick(self.entry.key) end end)
    row.icon:SetScript("OnClick", function() if row.entry then Pick(row.entry.key) end end)
    return row
end

local function BuildField(key, label, x, y, width)
    local box = CreateFrame("EditBox", nil, sheet.form)
    box:SetSize(width, 32)
    box:SetPoint("TOPLEFT", x, y)
    box:SetFont(STANDARD_TEXT_FONT, 18, "")
    box:SetTextColor(0.95, 0.9, 0.78)
    box:SetJustifyH("CENTER")
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(5)
    ns.Fill(box, "BACKGROUND", 0.05, 0.03, 0.02, 0.92):SetAllPoints()
    ns.Border(box, 1, 0.55, 0.38, 0.14)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
    box:SetScript("OnTextChanged", function(_, typed) if typed then Draw() end end)
    if label then
        local text = ns.Text(sheet.form, 16, ns.INK)
        text:SetPoint("TOPLEFT", 32, y - 7)
        text:SetText(label)
    end
    fields[key] = box
end

local function BuildSheet()
    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    sheet:EnableMouse(true)
    sheet:SetScript("OnReceiveDrag", DropItem)
    sheet:SetScript("OnMouseUp", DropItem)
    sheet.icon = ns.ItemIcon(sheet, 84)
    sheet.icon:SetPoint("TOP", 0, -34)
    sheet.name = ns.Text(sheet, 20, ns.RED_INK, true)
    sheet.name:SetPoint("TOP", 0, -132)
    sheet.name:SetWidth(330)
    sheet.body = ns.Text(sheet, 17, ns.INK)
    sheet.body:SetPoint("TOPLEFT", 34, -262)
    sheet.body:SetWidth(326)
    sheet.body:SetJustifyH("LEFT")
    sheet.drop = ns.Text(sheet, 17, ns.INK)
    sheet.drop:SetPoint("TOP", 0, -190)
    sheet.drop:SetWidth(310)
    sheet.drop:SetText("Drag an item here from your bags or the vault, or type\n/pact shop [item link]\n\nThen set the amount and price for selling, buying or both.")

    sheet.stepper = CreateFrame("Frame", nil, sheet)
    sheet.stepper:SetSize(200, 36)
    sheet.stepper:SetPoint("TOP", 0, -204)
    local box = CreateFrame("Frame", nil, sheet.stepper)
    box:SetSize(90, 34)
    box:SetPoint("CENTER")
    ns.Fill(box, "BACKGROUND", 0.03, 0.02, 0.03):SetAllPoints()
    ns.Border(box, 1, 0.43, 0.32, 0.15)
    sheet.count = ns.Text(box, 20)
    sheet.count:SetPoint("CENTER")
    for side, sign in ipairs({ -1, 1 }) do
        local button = CreateFrame("Button", nil, sheet.stepper)
        button:SetSize(34, 34)
        button:SetPoint(side == 1 and "LEFT" or "RIGHT", side == 1 and 12 or -12, 0)
        ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
        ns.Border(button, 1, 0.69, 0.48, 0.17)
        local mark = ns.Text(button, 22, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign < 0 and "-" or "+")
        button:SetScript("OnClick", function() lots = math.max(1, lots + sign) ns.Changed() end)
    end

    sheet.form = CreateFrame("Frame", nil, sheet)
    sheet.form:SetAllPoints()
    for _, head in ipairs({ { "Amount", 172 }, { "DKP", 276 } }) do
        local text = ns.Text(sheet.form, 15, ns.RED_INK)
        text:SetPoint("TOPLEFT", head[2], -192)
        text:SetText(head[1])
    end
    BuildField("sellLot", "Guild sells", 162, -214, 90)
    BuildField("sellPrice", nil, 264, -214, 90)
    BuildField("buyLot", "Guild buys", 162, -258, 90)
    BuildField("buyPrice", nil, 264, -258, 90)
    BuildField("stock", "In stock now", 264, -314, 90)
    BuildField("most", "Stop buying at", 264, -358, 90)
    local hint = ns.Text(sheet.form, 14, ns.INK)
    hint:SetPoint("TOPLEFT", 32, -392)
    hint:SetText("0 = never stop. Tab or Enter: next field.")
    sheet.auction = ns.Text(sheet.form, 15, ns.INK)
    sheet.auction:SetPoint("TOPLEFT", 32, -414)
    sheet.auction:SetWidth(328)
    sheet.auction:SetJustifyH("LEFT")
    ns.TabThrough({ fields.sellLot, fields.sellPrice, fields.buyLot, fields.buyPrice, fields.stock, fields.most }, function()
        if sheet.main:IsEnabled() then sheet.main.action() end
    end)
    sheet.advice = ns.Text(sheet.form, 15, ns.RED_INK)
    sheet.advice:SetPoint("TOPLEFT", 32, -452)
    sheet.advice:SetWidth(328)
    sheet.advice:SetJustifyH("LEFT")

    sheet.main = ns.Button(sheet, 310, "", "bag", function() sheet.main.action() end)
    sheet.main:SetPoint("BOTTOM", 0, 94)
    sheet.second = ns.Button(sheet, 310, "", nil, function() sheet.second.action() end)
    sheet.second:SetPoint("BOTTOM", 0, 32)
end

function ns.CreateShopWindow()
    window = ns.Window("LootPactShop", "Guild shop")
    window.Where = function() return view, ({ buy = "Buy", sell = "Sell", orders = "Orders", manage = "Manage" })[view] end
    window.GoTo = function(name) if LISTS[name] then view, offset, picked, lots, loaded = name, 0, nil, 1, nil end end
    local x = LEFT
    for _, info in ipairs({ { "buy", 190, "Buy" }, { "sell", 190, "Sell" }, { "orders", 220, "Orders" }, { "manage", 200, "Manage" } }) do
        local name = info[1]
        tabs[name] = ns.Button(window, info[2], info[3], nil, function()
            view, offset, picked, lots, loaded = name, 0, nil, 1, nil
            ns.Changed()
        end)
        tabs[name]:SetPoint("TOPLEFT", x, -122)
        x = x + info[2] + 10
    end
    local panel = ns.Panel(window, WIDTH, 512)
    panel:SetPoint("TOPLEFT", LEFT, -190)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    for index = 1, ROWS do rows[index] = BuildRow(panel, index) end
    window.empty = ns.Text(panel, 19, ns.DIM)
    window.empty:SetPoint("CENTER")
    window.more = ns.Text(panel, 14, ns.DIM)
    window.more:SetPoint("BOTTOMLEFT", 16, 4)
    window.foot = ns.Text(window, 16, ns.CREAM)
    window.foot:SetPoint("TOPLEFT", LEFT + 6, -726)
    BuildSheet()

    window.tabPicker = CreateFrame("Frame", nil, window)
    window.tabPicker:SetSize(WIDTH, 40)
    window.tabPicker:SetPoint("TOPLEFT", LEFT, -718)
    local label = ns.Text(window.tabPicker, 16, ns.CREAM)
    label:SetPoint("LEFT", 6, 0)
    label:SetText("Vault tab used for the shop")
    window.tabValue = ns.Text(window.tabPicker, 19, ns.GOLD)
    window.tabValue:SetPoint("LEFT", 330, 0)
    local hint = ns.Text(window.tabPicker, 14, ns.DIM)
    hint:SetPoint("LEFT", 430, 0)
    hint:SetText("Stock counts itself when an officer opens it")
    for side, sign in ipairs({ -1, 1 }) do
        local button = CreateFrame("Button", nil, window.tabPicker)
        button:SetSize(30, 30)
        button:SetPoint("LEFT", side == 1 and 284 or 378, 0)
        ns.Fill(button, "BACKGROUND", 0.52, 0.12, 0.08):SetAllPoints()
        ns.Border(button, 1, 0.69, 0.48, 0.17)
        local mark = ns.Text(button, 20, { 1, 0.88, 0.54 })
        mark:SetPoint("CENTER")
        mark:SetText(sign < 0 and "-" or "+")
        button:SetScript("OnClick", function()
            local tab = math.max(0, math.min(8, ns.ShopTab() + sign))
            if tab ~= ns.ShopTab() then ns.SetShopTab(tab) end
        end)
    end
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
    ns.On("GET_ITEM_INFO_RECEIVED", Draw)
    ns.On("BAG_UPDATE_DELAYED", Draw)
end
