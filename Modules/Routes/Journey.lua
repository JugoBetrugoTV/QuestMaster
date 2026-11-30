--[[
    QuestMaster Routes - Journey (2.95.0)
    -------------------------------------
    The way this character really went, written down in the background: every
    quest taken, every objective finished, every hand-in, every flight, the
    hearthstone and each new home - in the order it happened, with where it
    happened. A press of a button makes a route of it, puts that route in the
    library for the account's other characters, and gives the text to share: a
    friend or the community imports it under Routes > Import.

    It records what the game told, nothing typed: the same four things the
    route recorder (Author.lua) observes, plus the flights (FlightTimes.lua),
    the hearthstone and the inn. Unlike the recorder it needs no draft and no
    start button, and it survives a reload - it lives in db.char.journey.

    The route is built through Editor.lua (the drafts the Route Studio edits)
    and published like any draft, so it is checked by the same validator and
    travels in the same text format. A quest that was dropped and not taken
    again leaves no step behind. One route per five levels, so a friend can
    start at the part they need.

    Kept per character. No name and no realm: the package's author is
    "Recorded with QuestMaster". Settings > Advanced > Your journey;
    profile.routes.journey (on unless switched off).
]]

local addonName, QM = ...
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes

local Journey = {}
Routes.Journey = Journey

Journey.MAX_EVENTS = 8000          -- a whole levelling is about 2500
Journey.BRACKET = 5                -- levels per route
Journey.STEPS_PER_ROUTE = 1500     -- under the format's 2000
Journey.HEARTHSTONE = 8690         -- the spell the hearthstone casts

-- ============================================================================
-- What is kept
-- ============================================================================

function Journey:Enabled()
    local routes = QM.db and QM.db.profile and QM.db.profile.routes
    return not (routes and routes.journey == false)
end

-- The character's record; made when asked to (create), never otherwise
function Journey:Store(create)
    local char = QM.db and QM.db.char
    if not char then return nil end
    local store = char.journey
    if type(store) ~= "table" or type(store.events) ~= "table" then
        if not create then return nil end
        store = {version = 1, started = time and time() or 0, events = {}}
        char.journey = store
    end
    return store
end

-- Where the player stands, in the 0-100 the route format uses
local function Point()
    if not QM.GetPlayerPosition then return nil end
    local ok, x, y, mapId = pcall(QM.GetPlayerPosition, QM, true)
    if not (ok and x and y and mapId) then return nil end
    return mapId, math.floor(x * 10000 + 0.5) / 100, math.floor(y * 10000 + 0.5) / 100
end

local function Level()
    local ok, level = pcall(function() return UnitLevel and UnitLevel("player") end)
    return ok and type(level) == "number" and level > 0 and level or nil
end

-- One thing that happened: its kind (A accepted, O objective, T turned in,
-- X abandoned, F flight, H hearthstone, B new home), where, at which level
function Journey:Note(kind, fields)
    if not self:Enabled() then return nil end
    local store = self:Store(true)
    if not store then return nil end
    if #store.events >= self.MAX_EVENTS then
        store.full = true
        return nil
    end
    local entry = {k = kind}
    for key, value in pairs(fields or {}) do entry[key] = value end
    if kind ~= "X" then
        local mapId, x, y = Point()
        if mapId then entry.m, entry.x, entry.y = mapId, x, y end
    end
    entry.l = Level()
    store.events[#store.events + 1] = entry
    return entry
end

-- ------------------------------------------------------------------------
-- What the game tells (QuestMaster.lua, FlightTimes.lua and the events below)
-- ------------------------------------------------------------------------

function Journey:OnQuestAccepted(questId, title)
    if questId then self:Note("A", {q = questId, t = title}) end
end

-- Once per objective while the quest is in the log: the log repeats itself
function Journey:OnObjectiveFinished(questId, index, text)
    if not (questId and index) or not self:Enabled() then return end
    local store = self:Store(false)
    if store then
        for i = #store.events, 1, -1 do
            local e = store.events[i]
            if e.q == questId then
                if e.k == "O" and e.o == index then return end
                if e.k == "A" or e.k == "T" or e.k == "X" then break end
            end
        end
    end
    self:Note("O", {q = questId, o = index, t = text})
end

function Journey:OnQuestTurnedIn(questId, title)
    if questId then self:Note("T", {q = questId, t = title}) end
end

function Journey:OnQuestAbandoned(questId)
    if questId then self:Note("X", {q = questId}) end
end

-- At the flight master, as the flight begins
function Journey:OnFlight(destination)
    if type(destination) == "string" and destination ~= "" then self:Note("F", {d = destination}) end
end

local function BindLocation()
    if not _G.GetBindLocation then return nil end
    local ok, where = pcall(_G.GetBindLocation)
    return ok and type(where) == "string" and where ~= "" and where or nil
end

function Journey:OnHearth()
    self:Note("H", {b = BindLocation()})
end

-- A new home: once, not again for the same inn
function Journey:OnBound()
    local where = BindLocation()
    if not where then return end
    local store = self:Store(false)
    if store then
        for i = #store.events, 1, -1 do
            local e = store.events[i]
            if e.k == "B" then
                if e.b == where then return end
                break
            end
        end
    end
    self:Note("B", {b = where})
end

if CreateFrame then
    local events = CreateFrame("Frame")
    pcall(events.RegisterEvent, events, "HEARTHSTONE_BOUND")
    pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
    events:SetScript("OnEvent", function(_, event, unit, _, spellId)
        if event == "HEARTHSTONE_BOUND" then
            Journey:OnBound()
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" and spellId == Journey.HEARTHSTONE then
            Journey:OnHearth()
        end
    end)
end

-- ============================================================================
-- What it adds up to
-- ============================================================================

-- The events a route is made of: a quest dropped and not taken again leaves
-- nothing behind - its accept, its objectives and the drop itself
function Journey:Kept(events)
    local dropped, open = {}, {}
    for i, e in ipairs(events or {}) do
        if e.q and e.k == "A" then
            open[e.q] = {i}
        elseif e.q and e.k == "O" then
            if open[e.q] then table.insert(open[e.q], i) end
        elseif e.q and e.k == "X" then
            for _, index in ipairs(open[e.q] or {}) do dropped[index] = true end
            dropped[i] = true
            open[e.q] = nil
        elseif e.q and e.k == "T" then
            open[e.q] = nil
        end
    end
    local out = {}
    for i, e in ipairs(events or {}) do
        if not dropped[i] then out[#out + 1] = e end
    end
    return out
end

-- How much there is: quests handed in, steps, the levels it spans
function Journey:Summary()
    local store = self:Store(false)
    local summary = {quests = 0, steps = 0, started = store and store.started, full = store and store.full}
    if not store then return summary end
    for _, e in ipairs(self:Kept(store.events)) do
        summary.steps = summary.steps + 1
        if e.k == "T" then summary.quests = summary.quests + 1 end
        if e.l then
            summary.levelMin = math.min(summary.levelMin or e.l, e.l)
            summary.levelMax = math.max(summary.levelMax or e.l, e.l)
        end
    end
    return summary
end

function Journey:StatusText()
    if not self:Enabled() then return L["JOURNEY_STATUS_OFF"] end
    local s = self:Summary()
    if s.steps == 0 then return L["JOURNEY_STATUS_EMPTY"] end
    local since = s.started and date and date("%Y-%m-%d", s.started) or "?"
    local text = string.format(L["JOURNEY_STATUS"], since, s.quests, s.steps,
        tostring(s.levelMin or "?"), tostring(s.levelMax or "?"))
    if s.full then text = text .. " " .. L["JOURNEY_FULL"] end
    return text
end

-- A step of the route format for one event (nil: nothing to show for it)
function Journey:Step(e)
    local step
    if e.k == "A" then
        step = {kind = "ACCEPT", questId = e.q, text = e.t and (L["ROUTE_STEP_ACCEPT"] .. ": " .. e.t) or nil}
    elseif e.k == "O" then
        step = {kind = "OBJECTIVE", questId = e.q, objective = e.o, text = e.t}
    elseif e.k == "T" then
        step = {kind = "TURNIN", questId = e.q, text = e.t and (L["ROUTE_STEP_TURNIN"] .. ": " .. e.t) or nil}
    elseif e.k == "F" then
        step = {kind = "FLIGHT", destination = e.d, text = string.format(L["JOURNEY_STEP_FLY"], tostring(e.d))}
    elseif e.k == "H" then
        step = {kind = "HEARTH", text = e.b and string.format(L["JOURNEY_STEP_HEARTH_TO"], e.b) or L["JOURNEY_STEP_HEARTH"]}
    elseif e.k == "B" and e.b then
        step = {kind = "BIND", bindLocation = e.b, text = string.format(L["JOURNEY_STEP_BIND"], e.b)}
    end
    if not step then return nil end
    if step.text and #step.text > 400 then step.text = step.text:sub(1, 400) end
    if step.destination and #step.destination > 64 then step.destination = step.destination:sub(1, 64) end
    if step.bindLocation and #step.bindLocation > 64 then return nil end
    if e.m and e.x and e.y then step.map, step.x, step.y = e.m, e.x, e.y end
    return step
end

-- The routes: a new one at each five levels, or when one is full
-- -> { {levelMin, levelMax, steps = {...}}, ... }
function Journey:Chapters(events)
    local chapters, current, bracket, level = {}, nil, nil, 1
    for _, e in ipairs(self:Kept(events)) do
        local step = self:Step(e)
        if step then
            level = e.l or level
            local here = math.floor((level - 1) / self.BRACKET)
            if not current or (bracket and here > bracket) or #current.steps >= self.STEPS_PER_ROUTE then
                current = {levelMin = level, levelMax = level, steps = {}}
                chapters[#chapters + 1] = current
                bracket = here
            end
            current.levelMin = math.min(current.levelMin, level)
            current.levelMax = math.max(current.levelMax, level)
            current.steps[#current.steps + 1] = step
        end
    end
    return chapters
end

-- The package's id: the same for this character every time, so sharing again
-- is an update of the same route, not a second one
function Journey:PackageId()
    local store = self:Store(true)
    -- the second answer is the English token ("Scourge", "WARRIOR"): the same in every language
    local race, class
    if UnitRace then race = select(2, UnitRace("player")) end
    if UnitClass then class = select(2, UnitClass("player")) end
    local function Token(v) return (tostring(v or "x"):lower():gsub("[^%w]", "")) end
    return string.format("journey.%s.%s.%d", Token(race), Token(class), tonumber(store and store.started) or 0)
end

function Journey:PackageName(levelMin, levelMax)
    local race = UnitRace and UnitRace("player") or "?"
    local class = UnitClass and UnitClass("player") or "?"
    return string.format(L["JOURNEY_PACKAGE_NAME"], tostring(race), tostring(class), levelMin or 1, levelMax or 1)
end

-- Makes the route, puts it in the library and returns its text to share
-- -> text, steps, routes   or   nil, what went wrong
function Journey:MakeRoute()
    local Editor, Library = Routes.Editor, Routes.Library
    if not (Editor and Library) then return nil, L["JOURNEY_EMPTY"] end
    local store = self:Store(false)
    local chapters = self:Chapters(store and store.events)
    if #chapters == 0 then return nil, L["JOURNEY_EMPTY"] end
    if #chapters > Routes.Schema.LIMITS.maxRoutesPerPackage then
        while #chapters > Routes.Schema.LIMITS.maxRoutesPerPackage do table.remove(chapters, 1) end
    end

    local packageId = self:PackageId()
    if Editor:GetDraft(packageId) then Editor:DeleteDraft(packageId) end
    local first, last = chapters[1], chapters[#chapters]
    local draft, err = Editor:CreateDraft(packageId, self:PackageName(first.levelMin, last.levelMax))
    if not draft then return nil, err end
    -- Walked, not made up: not a demo. No name: the author is the addon.
    Editor:SetPackageField(packageId, "author", L["JOURNEY_AUTHOR"])
    Editor:SetPackageField(packageId, "origin", "QuestMaster journey")
    Editor:SetPackageField(packageId, "synthetic", false)

    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local steps = 0
    for n, chapter in ipairs(chapters) do
        local routeId = string.format("r%02d", n)
        local route, routeErr = Editor:CreateRoute(packageId, routeId,
            string.format(L["JOURNEY_ROUTE_NAME"], chapter.levelMin, chapter.levelMax))
        if not route then
            Editor:DeleteDraft(packageId)
            return nil, routeErr
        end
        route.levelMin, route.levelMax = chapter.levelMin, math.max(chapter.levelMin, chapter.levelMax)
        if faction == "Alliance" or faction == "Horde" then route.faction = faction end
        for _, step in ipairs(chapter.steps) do
            if Editor:AddStep(packageId, routeId, step) then steps = steps + 1 end
        end
    end

    local ok, errors = Editor:Publish(packageId)
    -- The draft was only the way in: the route is in the library now
    Editor:DeleteDraft(packageId)
    if not ok then return nil, type(errors) == "table" and tostring(errors[1]) or tostring(errors) end
    local text, exportErr = Library:Export(packageId)
    if not text then return nil, tostring(exportErr) end
    return text, steps, #chapters
end

-- The button: make it, show the text to copy
function Journey:Share()
    local text, steps, routes = self:MakeRoute()
    local prefix = (L["MSG_PREFIX"] or "QuestMaster:") .. " "
    if not text then
        print(prefix .. tostring(steps))
        return false
    end
    print(prefix .. string.format(L["JOURNEY_SHARED"], steps, routes))
    if Routes.ShowExportText then
        Routes.ShowExportText(L["JOURNEY_SHARE"], L["JOURNEY_EXPORT_HINT"], text)
    elseif QM.ShowCopyText then
        QM.ShowCopyText("JOURNEY_SHARE", text, steps)
    end
    return true
end

function Journey:Reset()
    local char = QM.db and QM.db.char
    if char then char.journey = nil end
end

local RESET_POPUP = "QUESTMASTER_JOURNEY_RESET"
function Journey:ConfirmReset(after)
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        self:Reset()
        if after then after() end
        return
    end
    StaticPopupDialogs[RESET_POPUP] = {
        text = L["JOURNEY_RESET_CONFIRM"],
        button1 = L["JOURNEY_RESET"],
        button2 = CANCEL or "Cancel",
        OnAccept = function()
            Journey:Reset()
            if after then after() end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show(RESET_POPUP)
end
