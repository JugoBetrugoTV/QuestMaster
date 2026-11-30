--[[
    QuestMaster Discovery
    ---------------------
    A quest database that teaches itself.

    The bundled database covers Vanilla, TBC, Wrath and Mists. It cannot cover a
    client that invents its own quests - WoW Forever adds whole quest lines that
    no offline database has ever seen, which is why they are tracked but get no
    arrow, no map pin and no guide step.

    The client itself knows where those quests are, and it will say so if asked:

      C_QuestLog.GetQuestsOnMap      where quests sit on a given map
      C_QuestLog.GetNextWaypoint     exact map and position of the next step
      C_QuestLine.*                  quest lines a zone offers, including ones
                                     the player has not accepted yet
      C_QuestLog.GetQuestObjectives  objective text, type and progress

    None of these exist on Classic Era, so this module simply stays asleep there
    and the bundled database does the work, as before. Every call is probed
    before use (see QM.QL.discovery, printed by /qm api) and wrapped, because a
    beta client may hand back values that are not safe to touch.

    What is learned is written to the account-wide saved variables and used as a
    fallback wherever a location is resolved, so the arrow, the map pins and the
    guide pick it up without knowing where it came from. Nothing is uploaded or
    shared - the data never leaves the player's own saved variables.
]]

local addonName, QM = ...
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end
local L = QM.L

QM.Discovery = QM.Discovery or {}
local Discovery = QM.Discovery

local STORE_VERSION = 1

-- Scans are cheap but not free; these keep them off the hot path
local LOG_SCAN_THROTTLE = 5
local MAP_SCAN_THROTTLE = 10

local lastLogScan, lastMapScan = 0, 0

-- ============================================================================
-- Storage
-- ============================================================================

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.discovery) or {}
end

-- Account-wide: a quest line discovered on one character is just as true on the
-- next one, and re-learning it per character would be pointless busywork.
local function Store()
    if not (QM.db and QM.db.global) then return nil end

    local global = QM.db.global
    if type(global.discovery) ~= "table" or global.discovery.version ~= STORE_VERSION then
        global.discovery = {version = STORE_VERSION, quests = {}}
    end
    global.discovery.quests = global.discovery.quests or {}
    return global.discovery.quests
end

local function Entry(questId, create)
    if type(questId) ~= "number" or questId <= 0 then return nil end

    local store = Store()
    if not store then return nil end

    local entry = store[questId]
    if not entry and create then
        entry = {id = questId, firstSeen = time()}
        store[questId] = entry
    end
    if entry then
        entry.lastSeen = time()
    end
    return entry
end

function Discovery:Count()
    local store = Store()
    if not store then return 0 end
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    return n
end

function Discovery:Clear()
    if QM.db and QM.db.global then
        QM.db.global.discovery = {version = STORE_VERSION, quests = {}}
    end
    if QM.InvalidateQuestLocationCache then
        QM:InvalidateQuestLocationCache()
    end
end

function Discovery:IsEnabled()
    return Settings().enabled ~= false
end

-- ============================================================================
-- Reading the client safely
-- ============================================================================

-- A beta client can return values that are not safe to compare or store
-- (Blizzard hides unit identities in some situations). Anything that is not a
-- plain scalar is dropped rather than written to disk.
local function Scalar(value)
    -- A secret value (instances, newest clients) cannot be read: unknown
    if issecretvalue and issecretvalue(value) then return nil end
    local ok, valueType = pcall(type, value)
    if not ok then return nil end
    if valueType == "string" or valueType == "number" or valueType == "boolean" then
        return value
    end
    return nil
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c
end

local function Has(path)
    return QM.QL and QM.QL.discovery and QM.QL.discovery[path]
end

-- Coordinates arrive as 0-1 on every API used here; anything else is a bug in
-- the caller, not something to guess about.
local function Coord(value)
    value = Scalar(value)
    if type(value) ~= "number" then return nil end
    if value <= 0 or value >= 1 then return nil end
    return value
end

local function PlayerPosition()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end

    local mapId = Scalar(Call(C_Map.GetBestMapForUnit, "player"))
    if type(mapId) ~= "number" or mapId <= 0 then return nil end

    if not C_Map.GetPlayerMapPosition then return mapId end

    local pos = Call(C_Map.GetPlayerMapPosition, mapId, "player")
    if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return mapId end

    local ok, x, y = pcall(pos.GetXY, pos)
    if not ok then return mapId end
    return mapId, Coord(x), Coord(y)
end

-- The NPC behind an open quest frame. Gives the quest giver an identity rather
-- than only a position, which is what makes the data useful on a second
-- character who has not walked there yet.
local function DialogNpc()
    for _, unit in ipairs({"npc", "questnpc", "target"}) do
        local guid = Scalar(Call(UnitGUID, unit))
        if type(guid) == "string" then
            local parts = {strsplit("-", guid)}
            if parts[1] == "Creature" or parts[1] == "Vehicle" then
                local npcId = tonumber(parts[6])
                if npcId then
                    return npcId, Scalar(Call(UnitName, unit))
                end
            end
        end
    end
    return nil
end

-- ============================================================================
-- Recording
-- ============================================================================

local function RememberPoint(entry, field, mapId, x, y, npcId, npcName)
    if not entry or not mapId then return end

    local point = entry[field]
    if type(point) ~= "table" then
        point = {}
        entry[field] = point
    end

    point.mapId = mapId
    if x and y then
        point.x, point.y = x, y
    end
    if npcId then point.npcId = npcId end
    if npcName then point.npcName = npcName end
    point.seenAt = time()
end

-- Accepting a quest is the one moment the player is guaranteed to be standing
-- at the quest giver, so it is the most reliable position this module can get.
function Discovery:NoteAccepted(questId)
    if not self:IsEnabled() then return end
    -- A quest the bundled database already covers needs no notes. Without this
    -- the store would grow by every quest ever accepted on Classic Era, where
    -- there is nothing to learn in the first place. Unless the player marked it
    -- "Not here" (the database has the NPC somewhere else): then where it was found.
    if self:IsInBundledDatabase(questId) and not self:WantsPlace(questId) then return end

    local entry = Entry(questId, true)
    if not entry then return end

    local mapId, x, y = PlayerPosition()
    local npcId, npcName = DialogNpc()
    RememberPoint(entry, "start", mapId, x, y, npcId, npcName)
    entry.source = entry.source or "accept"

    self:CaptureQuestInfo(questId, entry)
end

-- Same for handing it in - and that is a position no map API reports.
function Discovery:NoteTurnedIn(questId)
    if not self:IsEnabled() then return end
    if self:IsInBundledDatabase(questId) and not self:WantsPlace(questId) then return end

    local entry = Entry(questId, true)
    if not entry then return end

    local mapId, x, y = PlayerPosition()
    local npcId, npcName = DialogNpc()
    RememberPoint(entry, "turnIn", mapId, x, y, npcId, npcName)
    entry.completed = true

    if QM.InvalidateQuestLocationCache then
        QM:InvalidateQuestLocationCache(questId)
    end
end

-- Title, level and objectives, plus the next waypoint the client is willing to
-- name. Called for one quest, so it can run on a single event.
function Discovery:CaptureQuestInfo(questId, entry)
    -- Read first, store second. A client that has none of these calls (Classic
    -- Era) must not end up with an entry per quest in the log that holds
    -- nothing but an id - that is saved-variables bloat for no information.
    local title, level, objectives, waypoint

    if Has("C_QuestLog.GetTitleForQuestID") then
        title = Scalar(Call(C_QuestLog.GetTitleForQuestID, questId))
    end
    if Has("C_QuestLog.GetQuestDifficultyLevel") then
        local value = Scalar(Call(C_QuestLog.GetQuestDifficultyLevel, questId))
        if type(value) == "number" and value > 0 then
            level = math.floor(value)
        end
    end

    if Has("C_QuestLog.GetQuestObjectives") then
        local list = Call(C_QuestLog.GetQuestObjectives, questId)
        if type(list) == "table" then
            local saved = {}
            for index, objective in ipairs(list) do
                if type(objective) == "table" then
                    saved[index] = {
                        text = Scalar(objective.text),
                        type = Scalar(objective.type),
                    }
                end
            end
            if next(saved) then objectives = saved end
        end
    end

    -- The waypoint points at the next unfinished step, so it belongs to the
    -- objective that is currently open rather than to the quest as a whole.
    if Has("C_QuestLog.GetNextWaypoint") then
        local mapId, x, y = Call(C_QuestLog.GetNextWaypoint, questId)
        mapId, x, y = Scalar(mapId), Coord(x), Coord(y)
        if type(mapId) == "number" and mapId > 0 and x and y then
            -- Marked so a coarser map POI cannot overwrite it later
            waypoint = {mapId = mapId, x = x, y = y, seenAt = time(), fromWaypoint = true}
        end
    end

    if not (title or level or objectives or waypoint) then
        return false
    end

    entry = entry or Entry(questId, true)
    if not entry then return false end

    entry.title = title or entry.title
    entry.level = level or entry.level
    entry.objectives = objectives or entry.objectives
    if waypoint then
        local index = self:CurrentObjectiveIndex(questId)
        entry.objectivePoints = entry.objectivePoints or {}
        entry.objectivePoints[index] = waypoint
    end

    return true
end

-- Which objective the waypoint belongs to: the first one still unfinished.
function Discovery:CurrentObjectiveIndex(questId)
    local quest = QM.activeQuests and QM.activeQuests[questId]
    if quest and quest.objectives then
        for i, objective in ipairs(quest.objectives) do
            if not objective.finished then return i end
        end
    end
    return 1
end

-- ============================================================================
-- Scanning
-- ============================================================================

function Discovery:ScanQuestLog(force)
    if not self:IsEnabled() then return end

    local now = GetTime()
    if not force and (now - lastLogScan) < LOG_SCAN_THROTTLE then return end
    lastLogScan = now

    for questId in pairs(QM.activeQuests or {}) do
        -- Only worth storing for quests the bundled database does not have;
        -- everything else already resolves through the normal path.
        if not self:IsInBundledDatabase(questId) then
            self:CaptureQuestInfo(questId)
        end
    end
end

-- Quests the client places on a map. This is the only source that also covers
-- quests belonging to other players' levels or factions, so entries are marked
-- with where they came from.
function Discovery:ScanMap(mapId, force)
    if not self:IsEnabled() then return end
    if not Has("C_QuestLog.GetQuestsOnMap") then return end

    local now = GetTime()
    if not force and (now - lastMapScan) < MAP_SCAN_THROTTLE then return end
    lastMapScan = now

    mapId = mapId or select(1, PlayerPosition())
    if type(mapId) ~= "number" or mapId <= 0 then return end

    local quests = Call(C_QuestLog.GetQuestsOnMap, mapId)
    if type(quests) ~= "table" then return end

    for _, poi in ipairs(quests) do
        if type(poi) == "table" then
            local questId = Scalar(poi.questID or poi.questId)
            local x, y = Coord(poi.x), Coord(poi.y)
            if type(questId) == "number" and questId > 0 and x and y
                and not self:IsInBundledDatabase(questId) then
                local entry = Entry(questId, true)
                if entry then
                    -- What the POI means depends on the state of the quest:
                    -- not in the log it marks where to pick it up, complete it
                    -- marks where to hand it in, otherwise it is the next step.
                    -- Filed accordingly, it is immediately usable as an arrow
                    -- target instead of sitting there as an unsorted position.
                    local onQuest = QM.IsQuestActive and QM:IsQuestActive(questId)
                    local quest = QM.activeQuests and QM.activeQuests[questId]
                    -- Ready: complete, or every objective done (a failed
                    -- quest, isComplete -1, is not)
                    local ready
                    if QM.IsQuestReady then
                        ready = QM:IsQuestReady(questId)
                    else
                        ready = quest and (quest.isComplete == 1 or quest.isComplete == true)
                    end

                    if not onQuest then
                        RememberPoint(entry, "start", mapId, x, y)
                    elseif ready then
                        RememberPoint(entry, "turnIn", mapId, x, y)
                    else
                        local index = self:CurrentObjectiveIndex(questId)
                        entry.objectivePoints = entry.objectivePoints or {}
                        -- A waypoint from the client is more precise, so it wins
                        local existing = entry.objectivePoints[index]
                        if not (existing and existing.fromWaypoint) then
                            entry.objectivePoints[index] =
                                {mapId = mapId, x = x, y = y, seenAt = time()}
                        end
                    end

                    -- Kept as a zone-level fallback whatever the state was
                    RememberPoint(entry, "mapPoint", mapId, x, y)
                    entry.source = entry.source or "map"
                    if Has("C_QuestLog.GetTitleForQuestID") then
                        entry.title = Scalar(Call(C_QuestLog.GetTitleForQuestID, questId)) or entry.title
                    end
                    if QM.InvalidateQuestLocationCache then
                        QM:InvalidateQuestLocationCache(questId)
                    end
                end
            end
        end
    end
end

-- Quest lines a zone offers, including quests nobody has accepted yet. This is
-- what makes a self-taught database useful before the player walks into things.
-- Where the game itself marks a quest as offered, for every quest it lists - also those the
-- bundled database has (this session only; the learned places of unknown quests are kept below).
Discovery.gameStarts = Discovery.gameStarts or {}
function Discovery:GetGameStart(questId)
    return self.gameStarts[questId]
end

function Discovery:ScanQuestLines(mapId, force)
    if not self:IsEnabled() then return end
    if not Has("C_QuestLine.GetAvailableQuestLines") then return end

    mapId = mapId or select(1, PlayerPosition())
    if type(mapId) ~= "number" or mapId <= 0 then return end

    -- The client fetches quest line data from the server, so the first call in
    -- a zone usually returns nothing and the result arrives a moment later.
    if Has("C_QuestLine.RequestQuestLinesForMap") then
        Call(C_QuestLine.RequestQuestLinesForMap, mapId)
    end

    local lines = Call(C_QuestLine.GetAvailableQuestLines, mapId)
    if type(lines) ~= "table" then return end

    for _, info in ipairs(lines) do
        if type(info) == "table" then
            local questId = Scalar(info.questID or info.questId)
            local x, y = Coord(info.x), Coord(info.y)
            if type(questId) == "number" and questId > 0 and x and y then
                self.gameStarts[questId] = {x = x, y = y, mapId = mapId, fromGame = true}
            end
            if type(questId) == "number" and questId > 0
                and not self:IsInBundledDatabase(questId) then
                local entry = Entry(questId, true)
                if entry then
                    if x and y then
                        RememberPoint(entry, "start", mapId, x, y)
                    end
                    entry.title = Scalar(info.questName) or entry.title
                    entry.questLine = Scalar(info.questLineName) or entry.questLine
                    entry.source = entry.source or "questline"
                end
            end
        end
    end
end

function Discovery:OnZoneChanged()
    if not self:IsEnabled() then return end
    local mapId = select(1, PlayerPosition())
    self:ScanMap(mapId, true)
    self:ScanQuestLines(mapId, true)
end

-- ============================================================================
-- Reading it back
-- ============================================================================

function Discovery:IsInBundledDatabase(questId)
    return (QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)) and true or false
end

-- A quest of the database whose place the player said is wrong (Guide:MarkNotHere)
function Discovery:WantsPlace(questId)
    return QM.Guide and QM.Guide.IsNotHere and QM.Guide:IsNotHere(questId) or false
end

function Discovery:GetQuest(questId)
    local store = Store()
    return store and store[questId] or nil
end

local function AsLocation(point)
    if type(point) ~= "table" or not point.mapId or not point.x or not point.y then
        return nil
    end
    return {x = point.x, y = point.y, mapId = point.mapId}
end

function Discovery:GetStartLocation(questId)
    local entry = self:GetQuest(questId)
    return entry and AsLocation(entry.start) or nil
end

-- Where to hand in. Nothing else knows this for an unknown quest, because it is
-- only ever observed by watching the player do it once.
-- Where the quest is handed in - as seen, never the pickup instead: that
-- sent a letter back to the one who gave it (QuestMasterCompanion by
-- SushiCode: Leonid's Letter). Not known yet but the quest is ready: the
-- game shows the hand-in on the quest's own map, which may be another zone.
function Discovery:GetTurnInLocation(questId)
    local entry = self:GetQuest(questId)
    local loc = entry and AsLocation(entry.turnIn)
    if loc then return loc end
    if self:LearnTurnIn(questId) then
        entry = self:GetQuest(questId)
        return entry and AsLocation(entry.turnIn) or nil
    end
    return nil
end

-- Look at the quest's own map once it is ready (at most every few seconds
-- per quest): the game marks the hand-in there. True when it looked.
local LEARN_INTERVAL = 10
local learnTried = {}
function Discovery:LearnTurnIn(questId)
    if not self:IsEnabled() or not questId or self:IsInBundledDatabase(questId) then return false end
    if not (QM.IsQuestReady and QM:IsQuestReady(questId)) then return false end
    local now = GetTime()
    if learnTried[questId] and now - learnTried[questId] < LEARN_INTERVAL then return false end
    learnTried[questId] = now
    local mapId = Scalar(Call(_G.GetQuestUiMapID, questId))
    if type(mapId) ~= "number" or mapId <= 0 then return false end
    self:ScanMap(mapId, true)
    return true
end

-- Objective locations in the shape the rest of the addon expects:
-- locations[objectiveIndex] = { {x, y, mapId}, ... }
function Discovery:GetObjectiveLocations(questId, objectiveCount)
    local entry = self:GetQuest(questId)
    if not entry then return nil end

    local locations = {}
    local found = false

    for index, point in pairs(entry.objectivePoints or {}) do
        local loc = AsLocation(point)
        if loc then
            locations[index] = {loc}
            found = true
        end
    end

    -- No per-objective position yet: the quest's own map point, then the giver.
    -- Pointing at the right zone beats pointing nowhere.
    local fallback = AsLocation(entry.mapPoint) or AsLocation(entry.start)
    if fallback then
        for i = 1, (objectiveCount or 1) do
            if not locations[i] then
                locations[i] = {fallback}
                found = true
            end
        end
    end

    return found and locations or nil
end

-- ============================================================================
-- Diagnostics
-- ============================================================================

function Discovery:PrintSummary()
    local P = "|cFF00FF00QuestMaster:|r "
    local store = Store()

    if not store then
        Say(P .. "|cFFFF4444" .. L["DISCOVERY_UNAVAILABLE"] .. "|r")
        return
    end

    Say("|cFFFFD700--- " .. L["DISCOVERY_TITLE"] .. " ---|r")
    Say(string.format(P .. "%s: %s", L["ENABLED"],
        self:IsEnabled() and ("|cFF00FF00" .. L["YES"] .. "|r") or ("|cFFFF4444" .. L["NO"] .. "|r")))

    local function HasPoint(point)
        return type(point) == "table" and point.x and point.y and point.mapId
    end

    local total, withStart, withTurnIn, withObjective, withMap, usable = 0, 0, 0, 0, 0, 0
    for _, entry in pairs(store) do
        total = total + 1
        if HasPoint(entry.start) then withStart = withStart + 1 end
        if HasPoint(entry.turnIn) then withTurnIn = withTurnIn + 1 end
        if HasPoint(entry.mapPoint) then withMap = withMap + 1 end

        local hasObjective = false
        for _, point in pairs(entry.objectivePoints or {}) do
            if HasPoint(point) then hasObjective = true break end
        end
        if hasObjective then withObjective = withObjective + 1 end

        -- Anything with a position at all can already drive the arrow
        if hasObjective or HasPoint(entry.start) or HasPoint(entry.turnIn)
            or HasPoint(entry.mapPoint) then
            usable = usable + 1
        end
    end

    Say(string.format(P .. L["DISCOVERY_LEARNED"], total))
    Say(string.format(P .. L["DISCOVERY_USABLE"], usable))
    Say(string.format("  %s: %d   %s: %d   %s: %d   %s: %d",
        L["GUIDE_STEP_ACCEPT"], withStart,
        L["OBJECTIVE"], withObjective,
        L["GUIDE_STEP_TURNIN"], withTurnIn,
        L["TAB_MAP"], withMap))

    -- Most recent finds with what is known about each, so it is obvious both
    -- that the thing works and what it is still missing
    local recent = {}
    for questId, entry in pairs(store) do
        recent[#recent + 1] = {id = questId, entry = entry, seen = entry.lastSeen or 0}
    end
    table.sort(recent, function(a, b) return a.seen > b.seen end)

    for i = 1, math.min(5, #recent) do
        local entry = recent[i].entry
        local marks = {}
        local function Mark(label, point)
            marks[#marks + 1] = (HasPoint(point) and "|cFF00FF00" or "|cFF666666")
                .. label .. "|r"
        end
        Mark(L["GUIDE_STEP_ACCEPT"], entry.start)
        local objective
        for _, point in pairs(entry.objectivePoints or {}) do
            if HasPoint(point) then objective = point break end
        end
        Mark(L["OBJECTIVE"], objective)
        Mark(L["GUIDE_STEP_TURNIN"], entry.turnIn)

        Say(string.format("  |cFF888888[%d]|r %s  %s", recent[i].id,
            entry.title or "?", table.concat(marks, " ")))
    end
end

-- ============================================================================
-- Entry point
-- ============================================================================

function QM:InitializeDiscovery()
    if not QM.Discovery:IsEnabled() then return end

    -- The client needs a moment after login before it answers map questions
    if C_Timer and C_Timer.After then
        C_Timer.After(5, function()
            QM.Discovery:OnZoneChanged()
            QM.Discovery:ScanQuestLog(true)
        end)
    end
end
