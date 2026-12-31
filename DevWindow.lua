-- The small window for writing feedback, and the developer's page for reading it.

local _, ns = ...

--- Writing ------------------------------------------------------------------------

local form, target, kind = nil, nil, "bug"

local function DrawForm()
    form.bug:Style(true, kind == "bug", kind ~= "bug")
    form.idea:Style(true, kind == "idea", kind ~= "idea")
    local text = form.box:GetText() or ""
    form.send:Style(#text:gsub("%s", "") > 2 and not form.copying)
    form.hint:SetShown(text == "")
    form.left:SetText(form.copying and "Press Ctrl+C to copy" or #text .. " of " .. ns.FEEDBACK_LETTERS)
end

local function Report()
    return ns.NewReport(kind, target.page, target.view, target.place, form.box:GetText())
end

--- Open the form for one page. It remembers exactly where you were.
function ns.OpenFeedback(window)
    local view, name
    if window.Where then view, name = window.Where() end
    target = { page = window:GetName(), view = view, place = window.pageTitle .. (name and ", " .. name or "") }
    form.copying = nil
    form.place:SetText("About: " .. target.place)
    form.box:SetText("")
    form:Show()
    form.box:SetFocus()
    DrawForm()
end

local function CreateForm()
    form = CreateFrame("Frame", "LootPactFeedback", UIParent)
    form:SetSize(640, 470)
    form:SetScale(ns.db.scale)
    form:SetPoint("CENTER")
    form:SetFrameStrata("DIALOG")
    form:EnableMouse(true)
    form:Hide()
    table.insert(UISpecialFrames, "LootPactFeedback")
    ns.Fill(form, "BACKGROUND", 0.07, 0.05, 0.05, 0.98):SetAllPoints()
    ns.Border(form, 3, 0.75, 0.55, 0.2)
    local title = ns.Text(form, 24, ns.GOLD, true)
    title:SetPoint("TOP", 0, -20)
    title:SetText("Feedback")
    form.place = ns.Text(form, 17)
    form.place:SetPoint("TOP", 0, -54)
    form.bug = ns.Button(form, 220, "Something's wrong", nil, function() kind = "bug" DrawForm() end)
    form.bug:SetPoint("TOPLEFT", 84, -82)
    form.idea = ns.Button(form, 220, "I have an idea", nil, function() kind = "idea" DrawForm() end)
    form.idea:SetPoint("TOPRIGHT", -84, -82)

    local well = ns.Panel(form, 584, 190)
    well:SetPoint("TOP", 0, -150)
    form.box = CreateFrame("EditBox", nil, well)
    form.box:SetPoint("TOPLEFT", 12, -10)
    form.box:SetPoint("BOTTOMRIGHT", -12, 10)
    form.box:SetFont(STANDARD_TEXT_FONT, 16, "")
    form.box:SetTextColor(0.95, 0.9, 0.78)
    form.box:SetMultiLine(true)
    form.box:SetAutoFocus(false)
    form.box:SetMaxLetters(ns.FEEDBACK_LETTERS)
    form.box:SetScript("OnTextChanged", function() DrawForm() end)
    form.box:SetScript("OnEscapePressed", function() form:Hide() end)
    well:EnableMouse(true)
    well:SetScript("OnMouseDown", function() form.box:SetFocus() end)
    form.hint = ns.Text(well, 16, ns.DIM)
    form.hint:SetPoint("TOPLEFT", 14, -12)
    form.hint:SetText("What did you do, what happened, and what did you expect?")
    form.left = ns.Text(form, 14, ns.DIM)
    form.left:SetPoint("TOPRIGHT", -30, -346)
    local note = ns.Text(form, 14, ns.DIM)
    note:SetPoint("TOPLEFT", 30, -346)
    note:SetWidth(400)
    note:SetJustifyH("LEFT")
    note:SetText("Your name, rank, addon version and the latest LootPact error are sent along.")

    form.send = ns.Button(form, 180, "Send", "scroll", function()
        ns.SendReport(Report())
        form:Hide()
    end)
    form.send:SetPoint("BOTTOMLEFT", 28, 18)
    form.copy = ns.Button(form, 200, "Copy as text", nil, function()
        local text = ns.ReportText(Report())
        form.copying = true
        form.box:SetMaxLetters(0)
        form.box:SetText(text)
        form.box:SetMaxLetters(ns.FEEDBACK_LETTERS)
        form.box:SetFocus()
        form.box:HighlightText()
        DrawForm()
    end)
    form.copy:Style(true, false, true)
    form.copy:SetPoint("BOTTOM", 0, 18)
    form.cancel = ns.Button(form, 160, "Cancel", nil, function() form:Hide() end)
    form.cancel:Style(true, false, true)
    form.cancel:SetPoint("BOTTOMRIGHT", -28, 18)
end

--- Reading ------------------------------------------------------------------------

local ROWS, LEFT, WIDTH = 7, 62, 830
local window, sheet, rows, tabs = nil, nil, {}, {}
local view, offset, picked = "new", 0, nil
local VIEWS = {
    new = { "New", function(r) return not r.done and not r.read end },
    bug = { "Bugs", function(r) return not r.done and r.kind == "bug" end },
    idea = { "Ideas", function(r) return not r.done and r.kind ~= "bug" end },
    done = { "Done", function(r) return r.done end },
}

local function Draw()
    if not window:IsShown() then return end
    if not ns.IsDev() then return window:Hide() end
    local list = {}
    for index = #ns.db.feedback, 1, -1 do
        local report = ns.db.feedback[index]
        -- What you are reading stays in the list, even though it's no longer new.
        if VIEWS[view][2](report) or (report == picked and view == "new" and not report.done) then table.insert(list, report) end
    end
    for name, tab in pairs(tabs) do
        local count = 0
        for _, report in ipairs(ns.db.feedback) do if VIEWS[name][2](report) then count = count + 1 end end
        tab.label:SetText(VIEWS[name][1] .. (count > 0 and " (" .. count .. ")" or ""))
        tab:Style(true, name == view, name ~= view)
    end
    offset = math.max(0, math.min(offset, #list - ROWS))
    for index, row in ipairs(rows) do
        local report = list[index + offset]
        row:SetShown(report ~= nil)
        row.report = report
        if report then
            row.kind:SetText(report.kind == "bug" and "Bug" or "Idea")
            row.kind:SetTextColor(unpack(report.kind == "bug" and ns.BAD or ns.GOOD))
            row.text:SetText((report.text:gsub("\n", " ")))
            row.text:SetTextColor(unpack(report.read and ns.DIM or ns.CREAM))
            row.note:SetText(report.place .. ", from " .. report.from .. ", " .. date("%d %b %H:%M", report.at))
            if report == picked then row.Outline(0.94, 0.72, 0.24, 1) else row.Outline(0.36, 0.27, 0.12, 1) end
        end
    end
    window.empty:SetText(#list == 0 and (view == "new" and "Nothing new." or "Nothing here.") or "")
    window.more:SetText(#list > ROWS and (offset + 1) .. " to " .. math.min(#list, offset + ROWS) .. " of " .. #list .. ". Scroll for more." or "")
    window.subtitle:SetText(#ns.db.feedback .. (#ns.db.feedback == 1 and " report so far" or " reports so far"))

    local open = picked ~= nil
    sheet.title:SetText(open and picked.place or "Feedback")
    sheet.body:SetText(open and picked.text .. "\n\nFrom: " .. picked.from .. " (" .. picked.rank .. ")\nVersion " .. picked.version
        .. ", game " .. picked.game .. (picked.practice == "yes" and "\nIn practice mode" or "")
        .. (picked.error ~= "" and "\n\nLatest error:\n" .. picked.error or "") or "Click a report to read it.")
    for _, button in ipairs({ sheet.done, sheet.go, sheet.delete }) do button:SetShown(open) end
    if open then sheet.done.label:SetText(picked.done and "Not done" or "Done") end
end

local function CreatePage()
    window = ns.Window("LootPactDev", "Developer")
    window.Where = function() return view, VIEWS[view][1] end
    window.GoTo = function(name) if VIEWS[name] then view, offset, picked = name, 0, nil end end
    local x = LEFT
    for _, info in ipairs({ { "new", 200 }, { "bug", 200 }, { "idea", 200 }, { "done", 200 } }) do
        local name = info[1]
        tabs[name] = ns.Button(window, info[2], VIEWS[name][1], nil, function()
            window.GoTo(name)
            Draw()
        end)
        tabs[name]:SetPoint("TOPLEFT", x, -122)
        x = x + info[2] + 10
    end
    local panel = ns.Panel(window, WIDTH, 536)
    panel:SetPoint("TOPLEFT", LEFT, -190)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta Draw() end)
    window.empty = ns.Text(panel, 19, ns.DIM)
    window.empty:SetPoint("CENTER")
    window.more = ns.Text(panel, 14, ns.DIM)
    window.more:SetPoint("BOTTOMLEFT", 16, 14)
    for index = 1, ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(WIDTH - 28, 62)
        row:SetPoint("TOPLEFT", 14, -14 - (index - 1) * 69)
        ns.Fill(row, "BACKGROUND", 0.09, 0.075, 0.09):SetAllPoints()
        row.Outline = ns.Border(row, 2, 0.36, 0.27, 0.12)
        row.kind = ns.Text(row, 17)
        row.kind:SetPoint("LEFT", 18, 0)
        row.text = ns.Text(row, 18)
        row.text:SetPoint("TOPLEFT", 86, -10)
        row.text:SetWidth(WIDTH - 136)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.note = ns.Text(row, 14, ns.DIM)
        row.note:SetPoint("BOTTOMLEFT", 86, 9)
        row:SetScript("OnClick", function(self)
            if not self.report then return end
            picked = self.report
            picked.read = true
            ns.Changed()
        end)
        rows[index] = row
    end

    sheet = ns.Parchment(window)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPRIGHT", -62, -126)
    sheet.title = ns.Text(sheet, 20, ns.RED_INK, true)
    sheet.title:SetPoint("TOP", 0, -34)
    sheet.title:SetWidth(330)
    sheet.body = ns.Text(sheet, 15, ns.INK)
    sheet.body:SetPoint("TOPLEFT", 34, -88)
    sheet.body:SetWidth(326)
    sheet.body:SetJustifyH("LEFT")
    sheet.done = ns.Button(sheet, 160, "Done", nil, function()
        picked.done = not picked.done or nil
        picked = nil
        ns.Changed()
    end)
    sheet.done:SetPoint("BOTTOMLEFT", 32, 92)
    sheet.go = ns.Button(sheet, 160, "Go there", nil, function()
        local page = _G[picked.page]
        if not page or not ns.IsPage(picked.page) then return end
        if page.GoTo and picked.view ~= "" then page.GoTo(picked.view) end
        ns.OpenPage(picked.page)
    end)
    sheet.go:SetPoint("BOTTOMRIGHT", -32, 92)
    sheet.delete = ns.Button(sheet, 200, "Delete", nil, function()
        ns.DeleteReport(picked)
        picked = nil
        ns.Changed()
    end)
    sheet.delete:Style(true, false, true)
    sheet.delete:SetPoint("BOTTOM", 0, 32)
    window:SetScript("OnShow", Draw)
    ns.Watch(Draw)
end

function ns.CreateDevWindows()
    CreateForm()
    CreatePage()
end
