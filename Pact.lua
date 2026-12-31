-- The rules everyone agrees to before the raid. They are posted in chat, and the
-- answer is the game's ready check, so it works the same without the addon.
-- Writing "yes" in chat or in a whisper counts too.

local _, ns = ...

local YES = { yes = true, y = true, ok = true, okay = true, sure = true, ja = true, japp = true, yep = true, accept = true }

ns.asked = {}      -- [name] = true once the rules were posted for them
ns.declined = {}   -- [name] = true if they pressed Not Ready
ns.pactCheck = 0   -- until when a ready check counts as an answer
ns.offer = nil     -- rules sent to you by someone else's addon

--- The rules in force: the leader's own, or the ones the leader sent.
function ns.Rules()
    if not ns.IsLeader() and ns.offer then return ns.offer end
    return ns.MyRules()
end

--- Your own rules, as you would post them.
function ns.MyRules()
    local weights, guild = ns.Weights(), ns.testing or IsInGuild()
    return { penalty = ns.db.penalty, seconds = ns.db.seconds, reserved = ns.db.reserved, history = ns.HistoryLimit(),
        debtRule = guild and weights.debtRule or 0, debtLimit = weights.debtLimit, debtMinus = weights.debtMinus,
        debtCap = guild and weights.debtCap or 0 }
end

local function SendRules()
    local rules = ns.MyRules()
    ns.Send("PACT", rules.penalty, rules.seconds, rules.reserved, rules.history, rules.debtRule, rules.debtLimit, rules.debtMinus, rules.debtCap)
end

--- Changes whenever a rule changes, so an old "yes" stops counting.
function ns.RulesVersion(rules)
    return table.concat({ rules.penalty, rules.seconds, rules.reserved, rules.history or 0, rules.debtRule or 0,
        rules.debtLimit or 0, rules.debtMinus or 0, rules.debtCap or 0 }, "/")
end

function ns.HasAccepted(name)
    return (ns.testAccepted or ns.db.accepted)[name] == ns.RulesVersion(ns.Rules())
end

function ns.Accept(name)
    (ns.testAccepted or ns.db.accepted)[name] = ns.RulesVersion(ns.Rules())
    ns.Changed()
end

--- Leader: put the rules in chat.
function ns.PostRules()
    ns.Accept(ns.Me())
    for index, line in ipairs(ns.RuleLines(ns.MyRules())) do ns.Say(line, index == 1) end
    SendRules()
    for _, member in ipairs(ns.Group()) do ns.asked[member.name] = true end
    ns.posted = true
    ns.Changed()
end

--- Leader: the game's own ready check, which everyone gets with or without the
--- addon. Ready means yes. Has to come straight from a click.
function ns.AskEveryone()
    if not ns.Solo() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        return ns.Print("Only the raid leader or an assistant can do a ready check. Ask to be made assistant.")
    end
    ns.pactCheck, ns.declined = GetTime() + 60, {}
    if ns.Solo() then return ns.PretendAnswers() end
    SendRules()
    C_PartyInfo.DoReadyCheck()
end

--- Leader: someone said yes out loud, or changed their mind.
function ns.ToggleAccepted(name)
    if not ns.IsLeader() or not ns.Can("loot") then return end
    if ns.HasAccepted(name) then
        (ns.testAccepted or ns.db.accepted)[name] = nil
        ns.Changed()
    else
        ns.Accept(name)
    end
end

--- Somebody answered a ready check that was about the rules.
function ns.AnswerPact(name, ready)
    if ready then
        ns.declined[name] = nil
        ns.Accept(name)
    elseif not ns.HasAccepted(name) then
        ns.declined[name] = true
        ns.Changed()
    end
end

--- You: agree to the rules the leader sent.
function ns.AcceptOffer()
    if not ns.offer then return end
    ns.Sound("pen")
    ns.Accept(ns.Me())
    ns.Send("ACCEPT", ns.RulesVersion(ns.offer))
end

function ns.StartPact()
    local function Answer(text, sender)
        if not ns.Known(text) then return end
        sender = ns.Name(sender)
        if not sender or not ns.asked[sender] or not ns.IsLeader() then return end
        local word = text:lower():match("^%s*(%a+)")
        if word and YES[word] and #text < 25 and ns.Member(sender) then ns.Accept(sender) end
    end
    ns.On("CHAT_MSG_WHISPER", Answer)
    for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
        ns.On(event, Answer)
    end

    ns.On("READY_CHECK_CONFIRM", function(unit, ready)
        if ns.Solo() or GetTime() > ns.pactCheck then return end
        for _, member in ipairs(ns.Group()) do
            if UnitIsUnit(member.unit, unit) then return ns.AnswerPact(member.name, ready) end
        end
    end)
    ns.On("READY_CHECK_FINISHED", function() ns.pactCheck = 0 end)

    ns.Receive("PACT", function(sender, penalty, seconds, reserved, history, debtRule, debtLimit, debtMinus, debtCap)
        if sender ~= ns.Leader() or (ns.guild[sender] and not ns.RealCan(sender, "loot")) then return end
        ns.offer = { penalty = tonumber(penalty) or 0, seconds = tonumber(seconds) or 30, reserved = reserved or "", history = tonumber(history) or 0,
            debtRule = tonumber(debtRule) or 0, debtLimit = tonumber(debtLimit) or 0, debtMinus = tonumber(debtMinus) or 0, debtCap = tonumber(debtCap) or 0, from = sender }
        ns.pactCheck = GetTime() + 60
        if not ns.HasAccepted(ns.Me()) then ns.ShowPactWindow() else ns.Send("ACCEPT", ns.RulesVersion(ns.offer)) end
        ns.Changed()
    end)
    ns.Receive("ACCEPT", function(sender, version)
        (ns.testAccepted or ns.db.accepted)[sender] = version
        ns.Changed()
    end)
end
