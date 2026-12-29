--[[
    QuestMaster Guide
    -----------------
    A step-by-step levelling guide that is generated from the bundled database
    instead of shipping a written route. Nothing is copied from another guide
    addon: every step comes from data this addon already has - quest givers,
    objective spawns, turn-in NPCs, pre-quest chains and the race/class/faction
    filters the map pins already use.

    How a route is built (BuildRoute):
      1. Collect the steps that are possible in the current zone right now:
         ACCEPT for every quest available from an NPC here, OBJECTIVE for every
         unfinished objective of a quest in the log, TURNIN for the ones that
         are ready to hand in.
      2. Order them by walking distance, greedily: from where the player stands,
         repeatedly take the nearest step whose prerequisites are already placed.
         A quest's objectives can only follow its ACCEPT, and its TURNIN can only
         follow its objectives - so the route reads like a guide (pick up at the
         hub, clear the objectives nearby, hand in on the way back) instead of
         sending the player across the zone and back for every single quest.
      3. Steps completed in the meantime are skipped automatically; the current
         step advances on quest log events, not on a timer.

    What it deliberately does not do: invent a hand-optimised route, cover
    quests missing from the database (WoW Forever's own quests, for instance),
    or decide when to grind. Those need written content, which is exactly what
    this is meant to avoid.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end

-- The outline the tracker's writing has (QuestTracker.lua); none where the
-- tracker is not loaded
local function TextFlags()
    return QM.TrackerTextFlags and QM:TrackerTextFlags() or ""
end
local L = QM.L

QM.Guide = QM.Guide or {}
local Guide = QM.Guide

local DESIGN = QM.UI.Palette(true)

-- Step kinds
local ACCEPT, OBJECTIVE, TURNIN = "ACCEPT", "OBJECTIVE", "TURNIN"
local ZONE = "ZONE"   -- the walk to the next zone, once this one is done
local PARTY = "PARTY" -- where a group member is heading (Modules\PartySync.lua)

-- Scanning every NPC for available quests is expensive, so a zone's result is
-- reused for this long. Quest state is re-checked per step regardless, so a
-- stale scan can only mean a newly available quest shows up a little late.
local SCAN_TTL = 45

-- A full rebuild never runs more often than this, however many events arrive
local REBUILD_THROTTLE = 2

local scanCache, scanCacheTime = {}, {}
local nextZoneCache = {}
local lastBuild = 0
local pendingBuild = false

Guide.steps = Guide.steps or {}
Guide.index = 1
Guide.mapId = nil

-- ============================================================================
-- Settings and per-character state
-- ============================================================================

local function Settings()
    if QM.GuideSettings then
        local settings = QM:GuideSettings()
        if settings then return settings end
    end
    return (QM.db and QM.db.profile and QM.db.profile.guide) or {}
end

-- The block drawn inside the tracker (built further down). Declared here
-- because Guide:Hide() refers to it before that point in the file - as a
-- global it was always nil there, and hiding left the block standing.
local TrackerBlock = nil

-- Skipped quests live per character: "I am not doing this one" is a decision
-- about that character, not about the account.
local function SkipList()
    if not (QM.db and QM.db.char) then return {} end
    QM.db.char.guideSkipped = QM.db.char.guideSkipped or {}
    return QM.db.char.guideSkipped
end

function Guide:IsSkipped(questId)
    return SkipList()[questId] and true or false
end

-- Skipping records the title and the time, not just a flag: without them a
-- skipped quest is an anonymous number that can never be found again, and
-- taking a skip back would mean remembering an id by heart.
function Guide:SetSkipped(questId, skipped, title)
    if not questId then return end

    local list = SkipList()
    -- 2.69.0: the arrow was sent to this quest by the player (Navigate, a click in the tracker).
    -- A target the player chose holds until it is done, so the guide - which steers on after a
    -- skip - was refused, and the arrow stayed on the quest that was just given up until
    -- "Navigate" was pressed. Skipping lets that choice go.
    local wp = QM.currentWaypoint
    local letGo = skipped and wp and wp.questId == questId and QM.manualWaypoint and true or false
    if letGo then QM.manualWaypoint = false end
    if skipped then
        list[questId] = {
            title = title or (list[questId] and list[questId].title),
            at = time(),
        }
    else
        list[questId] = nil
    end
    self:Rebuild(true)
    -- The guide did not move the arrow (paused, or steering switched off): on to the next
    -- step all the same, as "Navigate" would - else to the arrow's own nearest quest
    if letGo and QM.currentWaypoint == wp then
        local target = self:TargetStep()
        if not (target and target.questId ~= questId and self:SetWaypointToCurrent(true, true))
            and QM.AutoSelectBestWaypoint then
            QM:AutoSelectBestWaypoint(true)
        end
    end
    self:MapChanged()
end

-- The skip list also keeps quest givers off the map: the pins are drawn anew
function Guide:MapChanged()
    if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
    if QM.UpdateMapPins then QM:UpdateMapPins() end
end

function Guide:Restore(questId)
    self:SetSkipped(questId, false)
end

-- Skipped quests, newest first. Entries saved by an older version are plain
-- booleans, so they are carried along without a title rather than dropped.
function Guide:GetSkipped()
    local out = {}
    for questId, value in pairs(SkipList()) do
        out[#out + 1] = {
            questId = questId,
            title = (type(value) == "table") and value.title or nil,
            at = (type(value) == "table") and value.at or 0,
            notHere = (type(value) == "table") and value.notHere ~= nil or nil,
        }
    end
    table.sort(out, function(a, b)
        if a.at == b.at then return a.questId < b.questId end
        return a.at > b.at
    end)
    return out
end

-- Undo the most recent skip. Returns what was restored, so the caller can say.
function Guide:UndoLastSkip()
    local skipped = self:GetSkipped()
    local last = skipped[1]
    if not last then return nil end

    self:Restore(last.questId)
    return last
end

function Guide:ClearSkipped()
    local list = SkipList()
    wipe(list)
    self:Rebuild(true)
    self:MapChanged()
end

function Guide:CountSkipped()
    local n = 0
    for _ in pairs(SkipList()) do n = n + 1 end
    return n
end

-- "Not here" (SilentCipherX on the Forever beta): a step that leads to nobody - no quest
-- giver where the pin is, a quest the game does not offer, an NPC in another room. The
-- quest is skipped as with Skip, and the place is kept with the skip, so Settings > Guide
-- can give a report of all of them to paste for us: the database is from another version
-- of the game there, and the players see where it is wrong. Restore takes it back as any skip.
local KIND_WORDS = {ACCEPT = "pick-up", OBJECTIVE = "objective", TURNIN = "hand-in"}

function Guide:MarkNotHere(step)
    if not (step and step.questId) then return nil end
    self:SetSkipped(step.questId, true, step.title)
    local entry = SkipList()[step.questId]
    if type(entry) == "table" then
        entry.notHere = {kind = step.kind, npcId = step.npcId, mapId = step.mapId,
            x = step.x, y = step.y, version = QM.version, build = QM.buildVersion}
    end
    return step
end

function Guide:NotHere()
    return self:MarkNotHere(self:CurrentStep())
end

-- Marked "Not here" (and not taken back)
function Guide:IsNotHere(questId)
    local value = questId and SkipList()[questId]
    return type(value) == "table" and value.notHere ~= nil
end

-- Settings > Guide: the button in the big row under the tracker. Unset: on WoW Forever only
-- (its database is the one that is out of date); the step's right-click menu has it everywhere
function Guide.ShowsNotHere()
    local guide = QM.db and QM.db.profile and QM.db.profile.guide
    local value = guide and guide.notHereButton
    if value == nil then return QM.isForever and true or false end
    return value and true or false
end

function Guide:CountNotHere()
    local n = 0
    for _, value in pairs(SkipList()) do
        if type(value) == "table" and value.notHere then n = n + 1 end
    end
    return n
end

-- One line per place: quest, what the step was, the NPC, the map and where on it
function Guide:NotHereReport()
    local ids = {}
    for questId, value in pairs(SkipList()) do
        if type(value) == "table" and value.notHere then ids[#ids + 1] = questId end
    end
    table.sort(ids)
    local lines = {string.format("QuestMaster %s, game %s - not here: %d",
        tostring(QM.version or "?"), tostring(QM.buildVersion or "?"), #ids)}
    for _, questId in ipairs(ids) do
        local value = SkipList()[questId]
        local where = value.notHere
        local parts = {string.format("#%d %s", questId, value.title or "?"), KIND_WORDS[where.kind] or tostring(where.kind or "?")}
        if where.npcId then
            local name = Guide.NpcName and Guide.NpcName(where.npcId)
            parts[#parts + 1] = string.format("%s (%d)", name or "NPC", where.npcId)
        end
        if where.mapId then
            parts[#parts + 1] = string.format("map %d at %.1f, %.1f", where.mapId, (where.x or 0) * 100, (where.y or 0) * 100)
        end
        if where.version and where.version ~= QM.version then parts[#parts + 1] = "v" .. tostring(where.version) end
        -- Where the player found the NPC after all (Discovery notes it for a quest marked here)
        local seen = QM.Discovery and QM.Discovery.GetQuest and QM.Discovery:GetQuest(questId)
        local point = seen and ((where.kind == "TURNIN" and seen.turnIn) or seen.start or seen.turnIn)
        if type(point) == "table" and point.mapId and point.x and point.y then
            parts[#parts + 1] = string.format("seen: map %d at %.1f, %.1f%s", point.mapId, point.x * 100, point.y * 100,
                point.npcId and string.format(" npc %d", point.npcId) or "")
        end
        lines[#lines + 1] = table.concat(parts, " | ")
    end
    return table.concat(lines, "\n"), #ids
end

-- Said in the chat when a step is marked
function Guide.SayNotHere(step)
    if not step then return end
    print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
        string.format(L["GUIDE_NOT_HERE_DONE"], step.title or "?"), L["GUIDE_NOT_HERE_WHERE"]))
end

-- ============================================================================
-- Collecting possible steps
-- ============================================================================

-- A breadcrumb only leads to another quest (Questie's field, our 28): the
-- guide says so, and the game stops offering it once that quest is known
-- (QM:CanAcceptQuest)
-- The small grey words after a step: a breadcrumb, a daily or repeatable quest
function Guide.StepNote(step)
    if not step then return nil end
    local parts = {}
    if step.breadcrumb then parts[#parts + 1] = L["GUIDE_BREADCRUMB"] end
    if step.kind == ACCEPT and step.questId and QM.QuestRepeatText then
        local repeats = QM:QuestRepeatText(step.questId)
        if repeats then parts[#parts + 1] = repeats end
    end
    return #parts > 0 and table.concat(parts, " \194\183 ") or nil
end

function Guide.IsBreadcrumb(questId)
    local raw = QM.DB and QM.DB.questData and QM.DB.questData[questId]
    local target = raw and raw[(QM.DB.questSchema and QM.DB.questSchema.qBreadcrumbFor) or 28]
    return type(target) == "number" and target > 0
end

local function AvailableQuests(mapId)
    local now = GetTime()
    local cached = scanCache[mapId]
    if cached and scanCacheTime[mapId] and (now - scanCacheTime[mapId]) < SCAN_TTL then
        return cached
    end

    local ok, result = pcall(QM.ScanAvailableQuestsForMap, QM, mapId)
    result = (ok and result) or {}
    scanCache[mapId] = result
    scanCacheTime[mapId] = now
    return result
end

function Guide:InvalidateScan()
    wipe(scanCache)
    wipe(scanCacheTime)
    nextZoneCache.time = nil
end

-- Closest of several spawn points to where the player stands, so a route is
-- planned against the one the player would actually walk to.
local function ClosestLocation(locations, mapId, fromX, fromY)
    local best, bestDist
    for _, loc in ipairs(locations or {}) do
        if loc.mapId == mapId and loc.x and loc.y then
            local dx, dy = loc.x - (fromX or 0.5), loc.y - (fromY or 0.5)
            local dist = dx * dx + dy * dy
            if not bestDist or dist < bestDist then
                best, bestDist = loc, dist
            end
        end
    end
    return best
end

-- The quest's title as this client shows it at the NPC, where it knows the
-- quest (the availability check asks the client about each one); the
-- database's English title otherwise. A German player read "A New Plague"
-- in the guide and "Eine neue Seuche" at the quest giver.
-- A quest in the log: its title, in the language chosen (see QM:QuestDisplayTitle)
local function LogTitle(questId, title)
    return (QM.QuestDisplayTitle and QM:QuestDisplayTitle(questId, title)) or title
end

local function ClientQuestTitle(questId, fallback)
    -- Names in another language than the client's: the database's (fallback)
    if QM.DataLocale and QM.DataLocale.OwnNames and QM.DataLocale:OwnNames() then return fallback end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok and type(title) == "string" and title ~= "" then return title end
    end
    return fallback
end

local function CollectSteps(mapId, playerLevel, px, py)
    local steps = {}
    -- Quests in the log that produced no step here: no place known on this
    -- map. Shown as one line under the guide instead of silently missing.
    local unplaced = {}

    local function Ender(questId)
        local q = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
        local npcs = q and q.enders and q.enders.npcs
        return npcs and npcs[1]
    end

    -- Quests already in the log: what is left to do, and where to hand it in.
    -- The turn-in is part of the same route even while the quest is unfinished -
    -- the ordering puts it behind the objectives anyway, and a guide that only
    -- reveals where to hand in after the last kill is half a guide.
    -- The three kinds of quest the guide lists, each can be left out (the
    -- tracker's guide block has a switch for each): ready to hand in, in
    -- progress, and to be picked up. What is left out is still counted.
    local filter = Settings()
    local showReady = filter.filterReady ~= false
    local showProgress = filter.filterProgress ~= false
    local showAccept = filter.filterAccept ~= false
    local counts = {ready = 0, progress = 0, accept = 0}

    -- Quests with a timer the game is running: their steps are marked, and
    -- the planner takes them before any other (Greedy)
    local timers
    local timerSetting = QM.db and QM.db.profile and QM.db.profile.questTimer
    if timerSetting and timerSetting.enabled ~= false and timerSetting.priority ~= false
            and QM.QL and QM.QL.GetTimedQuests then
        timers = QM.QL.GetTimedQuests(QM.activeQuests)
    end

    for questId, quest in pairs(QM.activeQuests or {}) do
        if not Guide:IsSkipped(questId) then
            local ready = quest.isComplete and true or false
            if ready then counts.ready = counts.ready + 1 else counts.progress = counts.progress + 1 end
            local listed = (ready and showReady) or (not ready and showProgress)
            -- A quest left out is not "without a known place" either
            local placedHere = not listed
            -- A failed quest (the game says so) has nothing left to do and
            -- nothing to hand in: no step, and not "without a known place"
            if quest.isFailed then placedHere = true end
            if listed and not quest.isComplete and not quest.isFailed then
                local locs = QM:GetQuestObjectiveLocationsFixed(questId)
                for i, obj in ipairs(quest.objectives or {}) do
                    if not Guide.ObjectiveDone(obj) then
                        local loc = ClosestLocation(locs and locs[i], mapId, px, py)
                        if loc then
                            -- Every place on this map it can be done: the route
                            -- takes the one nearest to where it has got to
                            local places = {}
                            for _, place in ipairs(locs and locs[i] or {}) do
                                if place.mapId == mapId and place.x and place.y then places[#places + 1] = place end
                            end
                            steps[#steps + 1] = {
                                kind = OBJECTIVE, questId = questId, title = LogTitle(questId, quest.title),
                                level = quest.level, objIndex = i, objText = obj.text,
                                objType = obj.type, description = obj.description,
                                current = obj.current, required = obj.required,
                                x = loc.x, y = loc.y, mapId = loc.mapId,
                                places = #places > 1 and places or nil,
                                timed = (timers and timers[questId] ~= nil) or nil,
                            }
                            placedHere = true
                        end
                    end
                end
            end

            local loc = listed and not quest.isFailed and QM:GetQuestTurnInLocation(questId)
            if loc and loc.mapId == mapId then
                steps[#steps + 1] = {
                    kind = TURNIN, questId = questId, title = LogTitle(questId, quest.title),
                    level = quest.level, x = loc.x, y = loc.y, mapId = loc.mapId,
                    npcId = loc.npcId or Ender(questId),
                    timed = (timers and timers[questId] ~= nil) or nil,
                }
                placedHere = true
            end
            if not placedHere then
                -- Where it is to be done instead - another zone (2.43.0): the guide
                -- lists those zones under its own stops (Guide:AwayLines)
                local away
                if listed and not quest.isFailed then
                    if not quest.isComplete then
                        local locs = QM:GetQuestObjectiveLocationsFixed(questId)
                        for i, obj in ipairs(quest.objectives or {}) do
                            if not away and not Guide.ObjectiveDone(obj) then
                                for _, place in ipairs(locs and locs[i] or {}) do
                                    if place.mapId and place.x and place.y then
                                        away = {x = place.x, y = place.y, mapId = place.mapId, objIndex = i}
                                        break
                                    end
                                end
                            end
                        end
                    end
                    if not away then
                        local turnIn = QM:GetQuestTurnInLocation(questId)
                        if turnIn and turnIn.mapId and turnIn.x and turnIn.y then
                            away = {x = turnIn.x, y = turnIn.y, mapId = turnIn.mapId}
                        end
                    end
                end
                unplaced[#unplaced + 1] = {questId = questId, title = LogTitle(questId, quest.title), level = quest.level,
                    away = away}
            end
        end
    end

    -- Quests that can be picked up here. The scan already applies level, race,
    -- class, faction, pre-quest and reputation rules (the same check the
    -- available-quest map pins use), so only trivial quests are dropped here.
    local greenRange = (QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()) or 8
    local hideTrivial = Settings().hideTrivial ~= false

    for _, entry in ipairs(AvailableQuests(mapId)) do
        local questId = entry.questId
        if not Guide:IsSkipped(questId)
            and not QM:IsQuestActive(questId) and not QM:IsQuestCompleted(questId) then
            local trivial = hideTrivial and entry.level and entry.level > 0
                and entry.level < (playerLevel - greenRange)
            if not trivial then
                counts.accept = counts.accept + 1
                if showAccept then
                    steps[#steps + 1] = {
                        kind = ACCEPT, questId = questId, title = ClientQuestTitle(questId, entry.title),
                        level = entry.level, x = entry.x, y = entry.y, mapId = entry.mapId,
                        npcId = entry.npcId, breadcrumb = Guide.IsBreadcrumb(questId),
                    }
                end
            end
        end
    end

    table.sort(unplaced, function(a, b) return (a.title or "") < (b.title or "") end)
    return steps, unplaced, counts
end

-- The filters: key -> setting. A missing setting is "shown".
Guide.FILTERS = {
    {key = "ready",    setting = "filterReady",    label = "GUIDE_FILTER_READY",    desc = "GUIDE_FILTER_READY_DESC"},
    {key = "progress", setting = "filterProgress", label = "GUIDE_FILTER_PROGRESS", desc = "GUIDE_FILTER_PROGRESS_DESC"},
    {key = "accept",   setting = "filterAccept",   label = "GUIDE_FILTER_ACCEPT",   desc = "GUIDE_FILTER_ACCEPT_DESC"},
}

function Guide:IsKindShown(key)
    for _, f in ipairs(self.FILTERS) do
        if f.key == key then return Settings()[f.setting] ~= false end
    end
    return true
end

-- Is anything left out?
function Guide:FilterActive()
    for _, f in ipairs(self.FILTERS) do
        if Settings()[f.setting] == false then return true end
    end
    return false
end

function Guide:SetKindShown(key, shown)
    for _, f in ipairs(self.FILTERS) do
        if f.key == key then
            local settings = QM.db and QM.db.profile and QM.db.profile.guide
            if settings then settings[f.setting] = shown and true or false end
            self:Rebuild(true)
            if QM.UpdateTracker then QM:UpdateTracker() end
            return true
        end
    end
    return false
end

-- ============================================================================
-- Ordering
-- ============================================================================
-- A route is a walk: start where the player stands, visit every step once,
-- never hand a quest in before it is accepted and its objectives are done.
-- Always the nearest step that is allowed next. Nearness above all: the
-- shortest walk over all steps (2-opt, turning stretches of the route round)
-- put quests far away before ones close by, and players found the guide
-- passing nearby quests by.

local function Distance2(ax, ay, bx, by)
    local dx, dy = (ax or 0.5) - (bx or 0.5), (ay or 0.5) - (by or 0.5)
    return dx * dx + dy * dy
end

local function Dist(ax, ay, bx, by)
    return math.sqrt(Distance2(ax, ay, bx, by))
end

-- Does this order keep every quest's steps in a legal sequence?
local function OrderIsValid(route)
    local accepted, needsAccept, objectivesLeft = {}, {}, {}
    for _, step in ipairs(route) do
        if step.kind == ACCEPT then needsAccept[step.questId] = true end
        if step.kind == OBJECTIVE then
            objectivesLeft[step.questId] = (objectivesLeft[step.questId] or 0) + 1
        end
    end
    for _, step in ipairs(route) do
        local q = step.questId
        if step.kind == ACCEPT then
            accepted[q] = true
        else
            if needsAccept[q] and not accepted[q] then return false end
            if step.kind == OBJECTIVE then
                objectivesLeft[q] = objectivesLeft[q] - 1
            elseif step.kind == TURNIN and (objectivesLeft[q] or 0) > 0 then
                return false
            end
        end
    end
    return true
end
Guide.OrderIsValid = OrderIsValid

local function RouteLength(route, px, py)
    local total, cx, cy = 0, px, py
    for _, step in ipairs(route) do
        total = total + Dist(cx, cy, step.x, step.y)
        cx, cy = step.x, step.y
    end
    return total
end
Guide.RouteLength = RouteLength

local function Greedy(steps, px, py)
    local objectivesLeft, hasAccept = {}, {}
    for _, step in ipairs(steps) do
        if step.kind == OBJECTIVE then
            objectivesLeft[step.questId] = (objectivesLeft[step.questId] or 0) + 1
        elseif step.kind == ACCEPT then
            hasAccept[step.questId] = true
        end
    end

    local placedAccept, placedObjectives = {}, {}
    local function Ready(step)
        if step.kind == ACCEPT then return true end
        if hasAccept[step.questId] and not placedAccept[step.questId] then return false end
        if step.kind == TURNIN then
            return (placedObjectives[step.questId] or 0) >= (objectivesLeft[step.questId] or 0)
        end
        return true
    end

    -- How far a step is from the route's last point, and where: an
    -- objective that can be done in several places is done at the one
    -- nearest to where the route has got to - not at the one nearest to
    -- where the player stood when planning. Walking from A to B, an
    -- objective whose creatures live at A and at B is done at B, instead of
    -- sending the player back to A.
    local function Reach(step, x, y)
        if not step.places then return Distance2(x, y, step.x, step.y), nil end
        local best, bestDist
        for _, place in ipairs(step.places) do
            local d = Distance2(x, y, place.x, place.y)
            if not bestDist or d < bestDist then best, bestDist = place, d end
        end
        return bestDist, best
    end

    local route, used = {}, {}
    local cx, cy = px, py
    for _ = 1, #steps do
        local bestIndex, bestDist, bestPlace
        -- A step of a quest with a running timer goes before the others, the
        -- nearest of those first. Only among steps that are Ready, so a
        -- quest's own order (accept, objectives, hand-in) is kept.
        local timedIndex, timedDist, timedPlace
        for i, step in ipairs(steps) do
            if not used[i] and Ready(step) then
                local dist, place = Reach(step, cx, cy)
                if not bestDist or dist < bestDist then bestIndex, bestDist, bestPlace = i, dist, place end
                if step.timed and (not timedDist or dist < timedDist) then
                    timedIndex, timedDist, timedPlace = i, dist, place
                end
            end
        end
        if timedIndex then bestIndex, bestDist, bestPlace = timedIndex, timedDist, timedPlace end
        if not bestIndex then break end
        local step = steps[bestIndex]
        if bestPlace then step.x, step.y, step.mapId = bestPlace.x, bestPlace.y, bestPlace.mapId end
        used[bestIndex] = true
        route[#route + 1] = step
        cx, cy = step.x, step.y
        if step.kind == ACCEPT then
            placedAccept[step.questId] = true
        elseif step.kind == OBJECTIVE then
            placedObjectives[step.questId] = (placedObjectives[step.questId] or 0) + 1
        end
    end
    return route
end

local function PlanRoute(steps, px, py)
    -- A hand-in whose quest is not ready and has nothing left to do on this
    -- map (its objectives are elsewhere, or not known yet) is not a stop on
    -- this walk: it goes last, where the guide shows it without pointing at it
    local hasObjective = {}
    for _, step in ipairs(steps) do
        if step.kind == OBJECTIVE then hasObjective[step.questId] = true end
    end
    local walk, waiting = {}, {}
    for _, step in ipairs(steps) do
        if Guide:IsWaiting(step) and not hasObjective[step.questId] then
            waiting[#waiting + 1] = step
        else
            walk[#walk + 1] = step
        end
    end
    local route = Greedy(walk, px, py)
    for _, step in ipairs(waiting) do route[#route + 1] = step end
    return route
end
Guide.PlanRoute = PlanRoute

-- ============================================================================
-- Stops: steps at one place become one step of the guide
-- ============================================================================
-- Map units, 0-1 across the zone: about 20-40 yards in a levelling zone.
local STOP_RADIUS = 0.012

local function BuildStops(steps)
    local stops = {}
    local current
    for i, step in ipairs(steps) do
        local sameNpc = current and step.npcId and current.npcId == step.npcId
        local near = current and step.mapId == current.mapId
            and Dist(step.x, step.y, current.x, current.y) <= STOP_RADIUS
        if current and (sameNpc or near) then
            current.last = i
            current.npcId = current.npcId or step.npcId
        else
            current = {first = i, last = i, x = step.x, y = step.y, mapId = step.mapId, npcId = step.npcId}
            stops[#stops + 1] = current
        end
    end
    return stops
end
Guide.BuildStops = BuildStops

-- ============================================================================
-- Step state
-- ============================================================================

-- ============================================================================
-- The next zone: where to go once this one has nothing left
-- ============================================================================
-- No hand-written level table: the quest database says where the quests for
-- this level are. The zones on this continent are ranked by how many quests
-- the player could pick up there, and the arrow points at the quest giver
-- with the most of them (the zone's hub). Only the best few zones are checked
-- against the client (does the quest exist here?): asking about every quest
-- on a continent would flood the server, see QM:ScanAvailableQuestsByMap.

local NEXT_ZONE_CANDIDATES = 3
local MAP_TYPE = (Enum and Enum.UIMapType) or {}
local MAP_CONTINENT = MAP_TYPE.Continent or 2
local MAP_ZONE = MAP_TYPE.Zone or 3

local function MapInfo(mapId)
    if not (mapId and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapId)
    return (ok and type(info) == "table") and info or nil
end

local function ContinentOf(mapId)
    local id = mapId
    for _ = 1, 8 do
        local info = MapInfo(id)
        if not info then return nil end
        if info.mapType == MAP_CONTINENT then return id end
        if not info.parentMapId or info.parentMapId == 0 then return nil end
        id = info.parentMapId
    end
    return nil
end

-- A quest at the player's level counts in full, an easier one by half: a
-- zone of green leftovers should not win over one with quests on level.
local function QuestWeight(entry, playerLevel)
    return ((entry.level or 0) >= playerLevel - 3) and 1 or 0.5
end

-- The quest giver with the most of the zone's quests; on a tie the lower NPC
-- id, so the choice does not change from one scan to the next.
local function FindHub(quests)
    local byNpc = {}
    for _, e in ipairs(quests) do
        local key = e.npcId or string.format("%.3f:%.3f", e.x or 0, e.y or 0)
        local hub = byNpc[key]
        if not hub then
            hub = {kind = ZONE, npcId = e.npcId, questId = e.questId, x = e.x, y = e.y, mapId = e.mapId, count = 0}
            byNpc[key] = hub
        end
        hub.count = hub.count + 1
    end
    local best
    for _, hub in pairs(byNpc) do
        if not best or hub.count > best.count
            or (hub.count == best.count and (hub.npcId or math.huge) < (best.npcId or math.huge)) then
            best = hub
        end
    end
    return best
end

function Guide:FindNextZone(mapId, playerLevel)
    if not QM.ScanAvailableQuestsByMap then return nil end
    local key = tostring(mapId) .. ":" .. tostring(playerLevel)
    local now = GetTime()
    if nextZoneCache.key == key and nextZoneCache.time and (now - nextZoneCache.time) < SCAN_TTL then
        return nextZoneCache.result
    end

    local ok, byMap = pcall(QM.ScanAvailableQuestsByMap, QM)
    if not ok or type(byMap) ~= "table" then byMap = {} end

    local continent = ContinentOf(mapId)
    local greenRange = (QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()) or 8
    local hideTrivial = Settings().hideTrivial ~= false

    local candidates = {}
    for zoneId, entries in pairs(byMap) do
        local info = MapInfo(zoneId)
        local isZone = not info or not info.mapType or info.mapType == MAP_ZONE
        if zoneId ~= mapId and isZone and (not continent or ContinentOf(zoneId) == continent) then
            local list, score = {}, 0
            for _, e in ipairs(entries) do
                local trivial = hideTrivial and e.level and e.level > 0 and e.level < (playerLevel - greenRange)
                if not trivial and not Guide:IsSkipped(e.questId) then
                    list[#list + 1] = e
                    score = score + QuestWeight(e, playerLevel)
                end
            end
            if #list > 0 then
                candidates[#candidates + 1] = {mapId = zoneId, name = info and info.name, quests = list, score = score}
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.mapId < b.mapId
    end)

    -- Ask the client about the best few only, and rank them again by what it
    -- confirmed. Answers arrive later and rebuild the guide (MapPins).
    local checked = {}
    for n = 1, math.min(NEXT_ZONE_CANDIDATES, #candidates) do
        local c = candidates[n]
        local confirmed, pending, score = {}, 0, 0
        for _, e in ipairs(c.quests) do
            local exists = true
            if QM.QuestExistsOnClient then exists = QM:QuestExistsOnClient(e.questId) end
            if exists == true then
                confirmed[#confirmed + 1] = e
                score = score + QuestWeight(e, playerLevel)
            elseif exists == nil then
                pending = pending + 1
            end
        end
        if #confirmed > 0 then
            checked[#checked + 1] = {mapId = c.mapId, name = c.name, quests = confirmed, score = score, pending = pending}
        end
    end
    table.sort(checked, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.mapId < b.mapId
    end)

    local result
    local best = checked[1]
    if best then
        local minLevel, maxLevel
        for _, e in ipairs(best.quests) do
            local lv = e.level or 0
            if lv > 0 then
                minLevel = math.min(minLevel or lv, lv)
                maxLevel = math.max(maxLevel or lv, lv)
            end
        end
        local hub = FindHub(best.quests)
        hub.title = best.name
        result = {
            mapId = best.mapId, name = best.name, count = #best.quests, pending = best.pending,
            minLevel = minLevel, maxLevel = maxLevel, step = hub, alternatives = {},
        }
        for n = 2, #checked do
            result.alternatives[#result.alternatives + 1] = {name = checked[n].name, count = #checked[n].quests}
        end
    end

    nextZoneCache.key, nextZoneCache.time, nextZoneCache.result = key, now, result
    return result
end

-- What the arrow follows: the current step, or the next zone's hub once this
-- zone has nothing left.
function Guide:TargetStep()
    local step = self:CurrentStep()
    if step then return step end
    return self.nextZone and self.nextZone.step or nil
end

-- Can this quest in the log be handed in? Only on the client's word: complete,
-- or every objective it lists finished. A quest that lists none is ready only
-- when the database knows it has none - right after accepting, the client may
-- not have sent the objectives yet, and missing data is never "done"
-- (report: "it wants me to turn in a quest I just picked up").
-- An objective is done when the game says so, or when its count is full: the log's "finished"
-- comes a moment after the count on some clients (RestedXP counts it the same way: finished, or
-- fulfilled >= required). A count of 1/1 the game has not finished is already read as 0 (QM:ObjectiveCount).
function Guide.ObjectiveDone(obj)
    if not obj then return false end
    if obj.finished then return true end
    local current, required = tonumber(obj.current), tonumber(obj.required)
    return current ~= nil and required ~= nil and required > 0 and current >= required
end

local function DatabaseSaysNoObjectives(questId)
    local q = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
    if not q or q.triggerEnd then return false end
    if type(q.objectives) ~= "table" then return true end
    for _, part in pairs(q.objectives) do
        if type(part) == "table" and next(part) ~= nil then return false end
    end
    return true
end

-- (QM:GetQuestState in QuestMaster.lua names the whole state of a quest, and
-- asks this for "ready".)
function Guide.QuestReady(questId)
    local quest = QM.activeQuests and QM.activeQuests[questId]
    if not quest then return false end
    if quest.isComplete == 1 or quest.isComplete == true then return true end
    if quest.isComplete == -1 or quest.isFailed then return false end   -- failed
    local objectives = quest.objectives or {}
    if #objectives == 0 then return DatabaseSaysNoObjectives(questId) end
    for _, obj in ipairs(objectives) do
        if not Guide.ObjectiveDone(obj) then return false end
    end
    return true
end
function QM:IsQuestReady(questId) return Guide.QuestReady(questId) end

-- A hand-in that cannot be done yet: listed, but not where to go
function Guide:IsWaiting(step)
    return step ~= nil and step.kind == TURNIN and QM.activeQuests ~= nil
        and QM.activeQuests[step.questId] ~= nil and not Guide.QuestReady(step.questId)
end

function Guide:IsStepDone(step)
    if not step then return true end

    if step.kind == ACCEPT then
        return QM:IsQuestActive(step.questId) or QM:IsQuestCompleted(step.questId)
    elseif step.kind == TURNIN then
        return QM:IsQuestCompleted(step.questId)
    end

    -- OBJECTIVE
    if QM:IsQuestCompleted(step.questId) then return true end
    local quest = QM.activeQuests and QM.activeQuests[step.questId]
    if not quest then
        -- Abandoned again: the objective cannot be worked on, so it is not
        -- "done", but the ACCEPT step in front of it will come back instead.
        return false
    end
    if quest.isComplete then return true end
    local obj = quest.objectives and quest.objectives[step.objIndex]
    return Guide.ObjectiveDone(obj)
end

-- Standing at a hub while the guide points at an objective elsewhere: the
-- quests to pick up right here come first, nearest first, rather than a walk
-- off and back. Only the steps already planned are moved, nothing is
-- scanned (an idea from QuestMasterCompanion by SushiCode; levelling guides
-- group their pickups the same way). True when the order changed.
Guide.PICKUP_RADIUS = 120   -- yards
function Guide:PickupsFirst()
    local current = self.steps[self.index]
    if not current or current.kind == ACCEPT or current.kind == TURNIN then return false end
    if not QM.GetDistanceToPoint then return false end
    local near = {}
    for i = self.index + 1, #self.steps do
        local step = self.steps[i]
        if step.kind == ACCEPT and step.x and step.mapId and not self:IsStepDone(step) then
            local dist = QM:GetDistanceToPoint(step.x, step.y, step.mapId)
            if dist and dist <= self.PICKUP_RADIUS then near[#near + 1] = {index = i, dist = dist} end
        end
    end
    if #near == 0 then return false end
    table.sort(near, function(a, b) return a.dist < b.dist end)
    local taken, route = {}, {}
    for i = 1, self.index - 1 do route[#route + 1] = self.steps[i] end
    for _, entry in ipairs(near) do
        taken[entry.index] = true
        route[#route + 1] = self.steps[entry.index]
    end
    for i = self.index, #self.steps do
        if not taken[i] then route[#route + 1] = self.steps[i] end
    end
    if not OrderIsValid(route) then return false end
    self.steps = route
    self.stops = BuildStops(route)
    self:Refresh()
    return true
end

function Guide:CurrentStep()
    local manual = self.manualStop
    local stop = manual and self.stops and self.stops[manual]
    if stop then return self.steps[stop.first] end
    return self.steps[self.index]
end

-- Move to the first step that still has to be done. Returns true when the
-- current step changed, so callers know whether to move the waypoint.
function Guide:Advance()
    local before = self.index
    if self:IsPaused() and self.steps[self.index] then return false end

    while self.steps[self.index] do
        local step = self.steps[self.index]
        if self:IsStepDone(step) then
            -- done
        elseif self:IsWaiting(step) then
            step.passedWaiting = true
        else
            break
        end
        self.index = self.index + 1
    end

    -- Everything behind us is done and nothing is left: the zone is finished
    if not self.steps[self.index] and #self.steps > 0 then
        self.index = #self.steps + 1
    end

    return self.index ~= before
end

function Guide:Skip()
    local step = self:CurrentStep()
    if not step then return end
    -- Skipping means "not this quest", not "not this one step" - otherwise the
    -- next step of the same quest simply takes its place.
    self:SetSkipped(step.questId, true, step.title)
    return step
end

-- ============================================================================
-- Building
-- ============================================================================

function Guide:PlayerPosition()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local mapId = C_Map.GetBestMapForUnit("player")
    if not mapId then
        -- 2.80.2 (the author: "in a group / dungeon the guide can't be used"): in a dungeon
        -- the Classic client gives no map at all. The guide emptied its plan and showed
        -- nothing but the group's lines. It stays on the zone the player came from (kept
        -- per character, also over a reload inside), without a position.
        local char = QM.db and QM.db.char
        local zone = self.zoneMapId or (char and tonumber(char.guideZoneMapId))
        if zone then return zone, nil, nil end
        return nil
    end

    local x, y
    if C_Map.GetPlayerMapPosition then
        local pos = C_Map.GetPlayerMapPosition(mapId, "player")
        if pos and pos.GetXY then x, y = pos:GetXY() end
    end

    -- In a cave or a dungeon entrance before Cataclysm the client names the
    -- continent, not the zone (Questie: they "have no map of their own").
    -- The guide had no steps on a continent and sent the player to the next
    -- zone from inside a quest cave. It stays on the zone the player was in,
    -- the position carried over onto that map.
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    local types = Enum and Enum.UIMapType
    local mapType = info and info.mapType
    if mapType and types and types.Continent and types.Zone then
        if mapType <= types.Continent then
            if self.zoneMapId then
                local hbd = QM.HBD
                if hbd and x and y then
                    local wx, wy = hbd:GetWorldCoordinatesFromZone(x, y, mapId)
                    local zx, zy
                    if wx then zx, zy = hbd:GetZoneCoordinatesFromWorld(wx, wy, self.zoneMapId, true) end
                    if zx then return self.zoneMapId, zx, zy end
                end
                return self.zoneMapId, nil, nil
            end
        elseif mapType == types.Zone then
            self.zoneMapId = mapId
            local char = QM.db and QM.db.char
            if char then char.guideZoneMapId = mapId end
        end
    end
    return mapId, x, y
end

function Guide:Rebuild(force)
    local now = GetTime()
    if not force and (now - lastBuild) < REBUILD_THROTTLE then
        -- Collapse a burst of quest log events into one build shortly after
        if not pendingBuild then
            pendingBuild = true
            if C_Timer and C_Timer.After then
                C_Timer.After(REBUILD_THROTTLE, function()
                    pendingBuild = false
                    Guide:Rebuild(true)
                end)
            end
        end
        return
    end

    lastBuild = now
    -- Paused: the plan stays as it is
    if self:IsPaused() and #self.steps > 0 then
        self:Refresh()
        return
    end
    self.manualStop = nil

    local mapId, px, py = self:PlayerPosition()
    if not mapId then
        wipe(self.steps)
        self.stops, self.unplaced = {}, {}
        -- (the switches' numbers went with it: they counted a plan no longer shown)
        self.counts = nil
        self.nextZone = nil
        self.index = 1
        self:Refresh()
        return
    end

    local playerLevel = (QM.PlayerLevel and QM:PlayerLevel()) or UnitLevel("player") or 1
    local steps, unplaced, counts = CollectSteps(mapId, playerLevel, px, py)
    self.counts = counts

    self.steps = PlanRoute(steps, px or 0.5, py or 0.5)
    self.plannedAt = {mapId = mapId, x = px, y = py}
    self.stops = BuildStops(self.steps)
    self.unplaced = unplaced
    self.mapId = mapId
    self.index = 1
    self:Advance()
    -- Nothing left here: find where to go next
    -- Nothing left here: where to go next - unless the list is empty only
    -- because the player left kinds of quest out
    self.nextZone = (not self:CurrentStep() and not self:FilterActive())
        and self:FindNextZone(mapId, playerLevel) or nil
    self:Refresh()

    if Settings().autoWaypoint then
        self:SetWaypointToCurrent(true)
    end
end

-- Cheap re-check after a quest log event: only move the pointer, do not plan a
-- new route. A route is only rebuilt when the set of possible steps changed.
function Guide:OnQuestLogChanged()
    if not Settings().enabled then return end
    -- Paused: the guide stays where it is
    if self:IsPaused() then
        self:Refresh()
        return
    end

    local step = self:CurrentStep()
    local changed = self:Advance()
    -- A hand-in passed over while its quest was not ready: back to it
    for i, s in ipairs(self.steps) do
        if i >= self.index then break end
        if s.passedWaiting and not self:IsStepDone(s) and not self:IsWaiting(s) then
            s.passedWaiting = nil
            self.index = i
            changed = true
            break
        end
    end

    if changed or not step then
        self:Refresh()
        if Settings().autoWaypoint then
            self:SetWaypointToCurrent(true)
        end
    else
        self:Refresh()
    end
    -- Planned anew from where the player is now, after every change (at most
    -- every few seconds): walked from A to B and done there, the guide went
    -- on with the plan made at A - and sent the player back to A
    self:Rebuild()
end

function Guide:OnZoneChanged()
    if not Settings().enabled then return end
    self:Rebuild(true)
end

-- ============================================================================
-- Waypoint
-- ============================================================================

-- The step the arrow should point at: the current one, while the guide is
-- on and allowed to steer the arrow, and no imported route is playing (the
-- guide stands down for a route). nil otherwise.
function Guide:ArrowStep()
    local s = Settings()
    if not s.enabled or s.autoWaypoint == false or s.paused == true then return nil end
    if QM.Routes and QM.Routes.Engine and QM.Routes.Engine.IsActive and QM.Routes.Engine:IsActive() then
        return nil
    end
    -- Asked in the middle of a quest log scan (an objective just finished),
    -- before the guide has heard of it: past the steps that are done now,
    -- or the arrow went back to the full "8/8"
    self:Advance()
    local step = self:TargetStep()
    if step and step.x and step.mapId then return step end
    return nil
end

function Guide:SetWaypointToCurrent(silent, manual)
    -- Paused, the guide steers nothing by itself
    if not manual and self:IsPaused() then return false end
    -- The guide steering by itself (after a rebuild, a quest log change)
    -- leaves a waypoint the player chose alone: a rebuild used to take a
    -- clicked quest away again (QuestMasterCompanion by SushiCode)
    if not manual and QM.ManualWaypointHolds and QM:ManualWaypointHolds() then return false end
    local step = self:TargetStep()
    if not step or not step.x or not step.mapId then return false end
    if not QM.SetWaypoint then return false end

    local label = step.title or ""
    if step.kind == ACCEPT then
        label = L["GUIDE_STEP_ACCEPT"] .. ": " .. label
    elseif step.kind == TURNIN then
        label = L["GUIDE_STEP_TURNIN"] .. ": " .. label
    elseif step.kind == ZONE then
        label = string.format(L["GUIDE_NEXT_ZONE"], step.title or "?")
    end

    -- manual: the player pressed "Arrow" or clicked a step - the arrow keeps
    -- that. Otherwise it is the guide steering (see QM:AutoSelectBestWaypoint).
    QM:SetWaypoint(step.questId, step.objIndex or 0, step.x, step.y, step.mapId, label, manual and true or false)
    if QM.currentWaypoint then
        QM.currentWaypoint.fromGuide = true
        QM.currentWaypoint.guideKind = step.kind
    end

    if not silent then
        print(L["MSG_PREFIX"] .. " " .. label)
    end
    return true
end

-- ============================================================================
-- User interface
-- ============================================================================

local GuideFrame = nil

-- A step in parts: the main text, the live count ("3/10", for objectives
-- that count more than one) and the quest level (accept and turn-in).
local function StepParts(step)
    if not step then return "", nil, nil end
    if step.kind == ACCEPT or step.kind == TURNIN then
        return step.title or "?", nil, step.level
    end

    -- The objective as it stands NOW. The step keeps a copy from when the
    -- route was planned, and showing that copy froze the count at whatever
    -- it was then ("0/12" while the tracker already said 5/12). The copy's
    -- text also still carried its count, so the count appeared twice.
    local quest = QM.activeQuests and QM.activeQuests[step.questId]
    local obj = quest and quest.objectives and quest.objectives[step.objIndex]
    local current = obj and obj.current or step.current
    local required = obj and obj.required or step.required
    local text = (obj and obj.description) or (obj and obj.text) or step.objText or step.title or "?"
    if not (obj and obj.description) then
        text = text:gsub("%s*:%s*%d+/%d+$", ""):gsub("^%d+/%d+%s+", "")
    end
    if obj and QM.ObjectiveDisplayText then text = QM:ObjectiveDisplayText(step.questId, step.objIndex, text) or text end
    local count
    if current and required and required > 1 then
        count = string.format("%d/%d", math.min(current, required), required)
    end
    return text, count, nil
end
Guide.StepParts = StepParts
Guide.Kinds = {ACCEPT = ACCEPT, OBJECTIVE = OBJECTIVE, TURNIN = TURNIN, ZONE = ZONE, PARTY = PARTY}

local function StepText(step)
    if not step then return "" end

    if step.kind == ACCEPT then
        return L["GUIDE_STEP_ACCEPT"] .. ": |cFFFFFFFF" .. (step.title or "?") .. "|r"
    elseif step.kind == TURNIN then
        return L["GUIDE_STEP_TURNIN"] .. ": |cFFFFFFFF" .. (step.title or "?") .. "|r"
    end

    local text, count = StepParts(step)
    if count then text = string.format("%s  " .. AccentCode() .. "%s|r", text, count) end
    return text
end

Guide.StepText = StepText

-- ============================================================================
-- What the guide shows: the current stop in full, the next ones in brief
-- ============================================================================

local ICON_DONE = "|TInterface\\AddOns\\QuestMaster\\Media\\Icons\\done:12:12:0:0:64:64:0:64:0:64:89:217:115|t"
local ICON_OPEN = "|cFF777777" .. "\194\183" .. "|r"   -- a middle dot

-- The stop the current step belongs to, and its number
function Guide:CurrentStop()
    -- A stop the player stepped to by hand (Back / Next in the stage layout)
    -- stands in for the one the plan is at, until the plan is made anew
    local manual = self.manualStop
    if manual and self.stops and self.stops[manual] then return self.stops[manual], manual end
    for n, stop in ipairs(self.stops or {}) do
        if self.index >= stop.first and self.index <= stop.last then return stop, n end
    end
    return nil
end

-- The stop the plan itself is at, whatever the player stepped to
function Guide:NaturalStop()
    for n, stop in ipairs(self.stops or {}) do
        if self.index >= stop.first and self.index <= stop.last then return stop, n end
    end
    return nil
end

-- Is there a stop before / after the one shown?
function Guide:CanStep(direction)
    local _, n = self:CurrentStop()
    if not n then return false end
    local target = n + direction
    return self.stops ~= nil and self.stops[target] ~= nil and target >= 1
end

-- Step to the stop before (-1) or after (+1) the one shown, and point the
-- arrow there. The plan stays as it is; the next time it is made anew (a quest
-- changed, the player walked on) the guide is back at its own stop.
function Guide:StepBy(direction)
    local _, n = self:CurrentStop()
    if not n or not self:CanStep(direction) then return false end
    self.manualStop = n + direction
    self:SetWaypointToCurrent(true, true)
    self:Refresh()
    return true
end

-- Paused, the guide no longer moves on by itself: it neither plans again nor
-- advances nor steers the arrow. Resuming plans from where the player is.
function Guide:IsPaused()
    return Settings().paused == true
end

function Guide:SetPaused(paused)
    local settings = QM.db and QM.db.profile and QM.db.profile.guide
    if not settings then return end
    settings.paused = paused and true or false
    self.manualStop = nil
    if not paused then self:Rebuild(true) else self:Refresh() end
end

-- An NPC's name in the language QuestMaster shows: the database's when that
-- is not the client's language (the client's names would mix the two);
-- otherwise the client's (learned, or from the language data); nil when not
-- known. A stop without a name shows its coordinates - it showed them for
-- every NPC never targeted once the interface was English on a German client.
local function NpcName(npcId)
    if not npcId then return nil end
    local DL = QM.DataLocale
    if DL and DL.OwnNames and DL:OwnNames() and QM.DB and QM.DB.GetNPC then
        local npc = QM.DB:GetNPC(npcId)
        if npc and type(npc.name) == "string" then return npc.name end
    end
    if QM.Targeting and QM.Targeting.NameFor then
        local name = QM.Targeting:NameFor(npcId)
        if name then return name end
    end
    -- The language data of this client
    if DL and DL.dataLanguage and DL.dataLanguage == (DL.Client and DL:Client()) and QM.DB and QM.DB.NPCName then
        return QM.DB:NPCName(npcId, nil)
    end
    return nil
end

local function Coords(x, y)
    return string.format("%.1f, %.1f", (x or 0) * 100, (y or 0) * 100)
end
Guide.Coords = Coords
Guide.NpcName = NpcName

local function DistanceText(x, y, mapId)
    local d = QM.GetDistanceToPoint and QM:GetDistanceToPoint(x, y, mapId)
    if not d or d >= 99999 then return nil end
    if QM.FormatDistance then return QM:FormatDistance(d, true) end
    return string.format("%d yd", math.floor(d + 0.5))
end

-- One action, as a line: "Accept  A Rogue's Deal  Lv 5", "Turn in  ...",
-- or the objective with its live count.
local function ActionText(step)
    if step.kind == ACCEPT then
        local lv = (step.level and step.level > 0) and ("  |cFF777777" .. L["LVL_PREFIX"] .. " " .. step.level .. "|r") or ""
        return AccentCode() .. L["GUIDE_STEP_ACCEPT"] .. "|r  " .. (step.title or "?") .. lv
    elseif step.kind == TURNIN then
        return "|cFF66DD77" .. L["GUIDE_STEP_TURNIN"] .. "|r  " .. (step.title or "?")
    end
    return StepText(step)
end
Guide.ActionText = ActionText

-- The step behind a row: its own, or the first of the stop it heads
local function RowStep(row)
    return row.step or (row.stepIndex and Guide.steps[row.stepIndex])
end

-- What to do at a step, where, and what the mouse buttons do
local function StepTooltip(owner, step)
    if not step then return end
    if QM.TrackerFrame and QM.TrackerFrame.combatHidden then return end
    GameTooltip:SetOwner(owner, QM.UI.TooltipAnchor(owner))
    local lv = (step.level and step.level > 0) and ("  |cFF888888[" .. step.level .. "]|r") or ""
    GameTooltip:AddLine((step.title or "?") .. lv, 1, 0.82, 0.27, true)
    if step.kind == ACCEPT then
        local npc = NpcName(step.npcId)
        GameTooltip:AddLine(L["GUIDE_STEP_ACCEPT"] .. (npc and ("  |cFFFFFFFF" .. npc .. "|r") or ""), 1, 0.85, 0.3)
    end
    -- 2.78.1: a quest with a running timer says how long is left
    if step.questId and QM.TrackerCountdownText then
        local quest = QM.activeQuests and QM.activeQuests[step.questId]
        local countdown = quest and not quest.isFailed
            and QM.TrackerCountdownText(step.questId, quest.logIndex or quest.index)
        if countdown then GameTooltip:AddLine(countdown, 1, 1, 1) end
    end
    if QM.AddQuestTaskLines then QM:AddQuestTaskLines(step.questId, step.objIndex) end
    GameTooltip:AddLine(" ")
    local dist = DistanceText(step.x, step.y, step.mapId)
    GameTooltip:AddLine(Coords(step.x, step.y) .. (dist and ("   " .. dist) or ""), 0.6, 0.6, 0.62)
    GameTooltip:AddLine(L["GUIDE_CLICK_WAYPOINT"], 0.5, 0.75, 1)
    GameTooltip:AddLine("|cFF888888" .. L["CLICK_LINK_QUEST"] .. "|r")
    GameTooltip:AddLine("|cFF888888" .. L["CLICK_MORE_OPTIONS"] .. "|r")
    GameTooltip:Show()
end
Guide.StepTooltip = StepTooltip

-- Right-click on a step: what the tracker offers for its quest, and the
-- guide's own - arrow here, skip.
function Guide:ShowStepMenu(step, index)
    if not (step and QM.ShowContextMenu) then return end
    local items = {{text = step.title or "?", isTitle = true}}
    items[#items + 1] = {text = L["GUIDE_WAYPOINT"], icon = "navigate", func = function()
        if index then Guide.index = index end
        Guide:PointArrowHere()
        Guide:Refresh()
    end}
    if step.questId then
        items[#items + 1] = {text = L["LINK_IN_CHAT"], icon = "chain", func = function() QM:LinkQuestToChat(step.questId) end}
        items[#items + 1] = {text = L["GUIDE_SKIP"], icon = "skip", func = function()
            Guide:SetSkipped(step.questId, true, step.title)
            print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                string.format(L["GUIDE_SKIPPED_ONE"], step.title or "?"), L["GUIDE_UNDO"]))
        end}
        items[#items + 1] = {text = L["GUIDE_NOT_HERE"], icon = "flag", func = function()
            Guide.SayNotHere(Guide:MarkNotHere(step))
        end}
    end
    -- The quest is in the log: the tracker's entries for it as well
    local quest = step.questId and QM.activeQuests and QM.activeQuests[step.questId]
    if quest and QM.QuestMenuItems then
        for _, item in ipairs(QM:QuestMenuItems(quest)) do
            if not (item.isTitle or item.isWaypoint or item.isLink) then items[#items + 1] = item end
        end
    end
    QM:ShowContextMenu(items)
end

-- One click handler for every step row: right button, shift, plain click
local StepRowClick
function Guide.RowClick(row, button) return StepRowClick(row, button) end
StepRowClick = function(row, button)
    local step = RowStep(row)
    if not step then return end
    if button == "RightButton" then
        if step.kind == ACCEPT or step.kind == OBJECTIVE or step.kind == TURNIN then
            Guide:ShowStepMenu(step, row.stepIndex)
        end
        return
    end
    if IsShiftKeyDown() and step.questId and step.kind ~= ZONE and step.kind ~= PARTY then
        QM:LinkQuestToChat(step.questId)
        return
    end
    if step.kind == PARTY then
        Guide:GoToPartyStep(step)
        return
    end
    -- a zone further on (Guide:AwayLines): the arrow to its nearest quest
    if step.kind == "away" then
        if QM.SetWaypoint then
            QM:SetWaypoint(step.questId, step.objIndex or 0, step.x, step.y, step.mapId, step.title, true)
        end
        return
    end
    if row.stepIndex then
        Guide.index = row.stepIndex
    elseif step.kind ~= ZONE then
        return
    end
    Guide:PointArrowHere()
    Guide:Refresh()
end

-- The lines to draw, top to bottom. Each: {kind, text, right, index, done}
--   stop      where to go now (NPC or coordinates) and how far
--   action    one thing to do there, ticked once done
--   next      a later stop, its first action and "+N" more
--   unplaced  quests in the log with no known place on this map
-- Quests of the log to be done in other zones (Guide.unplaced with a place,
-- CollectSteps): a line per zone, the nearest first, at most `room`. Each names
-- the zone and its nearest quest; a click points the arrow there. The quests
-- it covers are left out of the "+N elsewhere" line (self.awayShown).
function Guide:AwayLines(room)
    self.awayShown = {}
    local out = {}
    if not room or room < 1 then return out end
    local byMap, order = {}, {}
    for _, q in ipairs(self.unplaced or {}) do
        local a = q.away
        if a and a.mapId then
            local group = byMap[a.mapId]
            if not group then
                group = {mapId = a.mapId, quests = {}}
                byMap[a.mapId] = group
                order[#order + 1] = group
            end
            local d = QM.GetDistanceToPoint and QM:GetDistanceToPoint(a.x, a.y, a.mapId) or nil
            q.awayDist = d or math.huge
            group.quests[#group.quests + 1] = q
        end
    end
    for _, group in ipairs(order) do
        table.sort(group.quests, function(a, b)
            if a.awayDist ~= b.awayDist then return a.awayDist < b.awayDist end
            return (a.title or "") < (b.title or "")
        end)
        group.dist = group.quests[1].awayDist
    end
    table.sort(order, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        return #a.quests > #b.quests
    end)
    for i = 1, math.min(room, #order) do
        local group = order[i]
        local first = group.quests[1]
        local info = MapInfo(group.mapId)
        local zone = info and info.name or "?"
        for _, q in ipairs(group.quests) do self.awayShown[q.questId] = true end
        local more = #group.quests - 1
        local place = {x = first.away.x, y = first.away.y, mapId = group.mapId}
        out[#out + 1] = {
            kind = "away", icon = "zone",
            title = zone .. ":  " .. (first.title or "?"), more = more,
            text = zone .. ":  " .. (first.title or "?") .. (more > 0 and ("  |cFF777777+" .. more .. "|r") or ""),
            right = DistanceText(place.x, place.y, place.mapId)
                or string.format(L["GUIDE_ZONE_QUESTS"], #group.quests),
            place = place,
            step = {kind = "away", questId = first.questId, objIndex = first.away.objIndex, title = first.title,
                x = place.x, y = place.y, mapId = place.mapId, zone = zone, quests = group.quests},
        }
    end
    return out
end

-- Where the stop is: the arrow's target when the arrow points at one of
-- its objectives - it may have gone on round the objective's area, or the
-- player picked a place in the tracker - else where the route planned it.
-- Guide, arrow and world marker showed three places and three distances.
function Guide:StopPlace(stop)
    local wp = QM.currentWaypoint
    if wp and wp.x and wp.mapId and (wp.objectiveIndex or 0) > 0 then
        for i = stop.first, stop.last do
            local step = self.steps[i]
            if step and step.kind == OBJECTIVE and step.questId == wp.questId and step.objIndex == wp.objectiveIndex then
                return wp.x, wp.y, wp.mapId
            end
        end
    end
    return stop.x, stop.y, stop.mapId
end

function Guide.DistanceOf(x, y, mapId) return DistanceText(x, y, mapId) end

-- A hand-in of a quest that cannot be handed in yet is planned (it goes last,
-- and the arrow never points at it) but not listed: it looked like something
-- to do now, while the game's own tracker says the quest is not done. The
-- switch in the guide's settings (showWaiting) lists them again.
local function Hidden(self, step)
    return Settings().showWaiting ~= true and self:IsWaiting(step)
end

function Guide:DisplayLines()
    local lines = {}
    self.awayShown = nil   -- the zones further on are worked out again below (Guide:AwayLines)
    local stop, n = self:CurrentStop()
    if stop then
        local npc = NpcName(stop.npcId)
        local sx, sy, smap = self:StopPlace(stop)
        -- Named after who stands there, else after the quest it is for -
        -- an objective stop (creatures, a thing to use) has no NPC, and
        -- showed bare coordinates ("59.4, 55.0") where a name belongs
        local name, more = npc, 0
        if not name then
            local seen = {}
            for i = stop.first, stop.last do
                local step = self.steps[i]
                if step and step.questId and not seen[step.questId] then
                    seen[step.questId] = true
                    if not name then name = step.title else more = more + 1 end
                end
            end
        end
        local stopLine
        stopLine = {
            kind = "stop", index = stop.first, icon = "stop",
            -- with a name, the coordinates are in the tooltip only (2.33.0)
            text = name or Coords(sx, sy),
            title = name or Coords(sx, sy), sub = nil,
            more = (not npc and more > 0) and more or nil,
            right = DistanceText(sx, sy, smap),
            place = {x = sx, y = sy, mapId = smap},
            stop = stop,
        }
        lines[#lines + 1] = stopLine
        local actions = {}
        for i = stop.first, stop.last do
            local step = self.steps[i]
            if not Hidden(self, step) then
                local done = self:IsStepDone(step)
                local title, count, level = StepParts(step)
                local line = {
                    kind = "action", index = i, done = done, step = step,
                    text = (done and ICON_DONE or ICON_OPEN) .. "  " .. ActionText(step),
                    icon = done and "done" or step.kind, title = title, count = count, level = level,
                    sub = Guide.StepNote(step),
                }
                lines[#lines + 1] = line
                actions[#actions + 1] = line
            end
        end
        -- A stop with no NPC is named after its quest; with that quest its only
        -- step, the line under it said the same name again ("Candy Bucket" twice):
        -- it says what to do instead (2.32.0)
        local only = actions[1]
        if not npc and #actions == 1 and only.title == stopLine.title and only.step then
            local verb = only.step.kind == ACCEPT and L["GUIDE_STEP_ACCEPT"]
                or only.step.kind == TURNIN and L["GUIDE_STEP_TURNIN"] or nil
            if verb then
                only.title = verb
                only.text = (only.done and ICON_DONE or ICON_OPEN) .. "  " .. verb
            end
        end
        -- Settings: how many stops in all, the current one included
        local stopsShown = math.max(1, tonumber(Settings().stepsShown) or 4)
        local shown, k = 0, 1
        while shown < stopsShown - 1 do
            local later = self.stops[n + k]
            if not later then break end
            k = k + 1
            -- Only the steps that are listed: a stop of nothing but hand-ins
            -- that cannot be done yet is left out altogether
            local visible = {}
            for i = later.first, later.last do
                if not Hidden(self, self.steps[i]) then visible[#visible + 1] = self.steps[i] end
            end
            if #visible > 0 then
                shown = shown + 1
                local more = #visible - 1
                local first = visible[1]
                local title, count, level = StepParts(first)
                lines[#lines + 1] = {
                    kind = "next", index = later.first,
                    text = ActionText(first) .. (more > 0 and ("  |cFF777777+" .. more .. "|r") or ""),
                    icon = first.kind, title = title, count = count, level = level, more = more,
                    sub = Guide.StepNote(first),
                    right = DistanceText(later.x, later.y, later.mapId),
                    place = {x = later.x, y = later.y, mapId = later.mapId},
                }
            end
        end
        -- Room left in the steps shown: the zones where the rest of the log is to be
        -- done (2.43.0 - it was one grey "+8 quests elsewhere" under a single step)
        for _, line in ipairs(self:AwayLines(stopsShown - 1 - shown)) do lines[#lines + 1] = line end
    elseif self.nextZone and self.nextZone.step then
        -- This zone is done: where next, and whom to see there first
        local z, hub = self.nextZone, self.nextZone.step
        lines[#lines + 1] = {kind = "done", text = #self.steps > 0 and L["GUIDE_ZONE_DONE"] or L["GUIDE_NO_STEPS"]}
        local lv = ""
        if z.minLevel then
            lv = "  |cFF777777" .. L["LVL_PREFIX"] .. " " .. z.minLevel
                .. (z.maxLevel ~= z.minLevel and ("-" .. z.maxLevel) or "") .. "|r"
        end
        lines[#lines + 1] = {
            kind = "zone", step = hub, icon = "zone",
            text = string.format(L["GUIDE_NEXT_ZONE"], z.name or "?") .. lv,
            title = string.format(L["GUIDE_NEXT_ZONE"], z.name or "?"),
            sub = z.minLevel and (z.minLevel .. (z.maxLevel ~= z.minLevel and ("-" .. z.maxLevel) or "")) or nil,
            right = string.format(L["GUIDE_ZONE_QUESTS"], z.count),
        }
        local npc = NpcName(hub.npcId)
        lines[#lines + 1] = {
            kind = "hub", step = hub,
            text = (npc and (npc .. "  ") or "") .. "|cFF666666" .. Coords(hub.x, hub.y) .. "|r"
                .. (hub.count > 1 and ("  |cFF777777" .. string.format(L["GUIDE_HUB_QUESTS"], hub.count) .. "|r") or ""),
            right = DistanceText(hub.x, hub.y, hub.mapId),
            place = {x = hub.x, y = hub.y, mapId = hub.mapId},
        }
    end
    -- the rest: no place known at all, or no room left for its zone
    local rest = 0
    for _, q in ipairs(self.unplaced or {}) do
        if not (self.awayShown and self.awayShown[q.questId]) then rest = rest + 1 end
    end
    if rest > 0 then
        lines[#lines + 1] = {kind = "unplaced", icon = "info", text = string.format(L["GUIDE_UNPLACED"], rest)}
    end
    -- Where the rest of the group is heading, as their QuestMaster shares it
    if QM.GetPartyWaypoints then
        for _, member in ipairs(QM:GetPartyWaypoints()) do
            local text = (member.text and member.text ~= "") and member.text or Coords(member.x, member.y)
            lines[#lines + 1] = {
                kind = "party", icon = "party",
                step = {kind = PARTY, questId = member.questId, x = member.x, y = member.y, mapId = member.mapId,
                        title = member.text, member = member.name},
                text = "|cFF88AAFF" .. member.name .. "|r  " .. text,
                right = DistanceText(member.x, member.y, member.mapId),
                place = {x = member.x, y = member.y, mapId = member.mapId},
            }
        end
    end
    return lines, n, self.stops and #self.stops or 0
end

-- A click on a group member's line: the arrow goes where they are heading,
-- as the player's own choice. Kept like a guide step, although the quest may
-- not be in this player's log.
function Guide:GoToPartyStep(step)
    if not (step and step.x and step.mapId and QM.SetWaypoint) then return false end
    local label = string.format(L["GUIDE_PARTY_TARGET"], step.member or "?")
    if step.title and step.title ~= "" then label = label .. ": " .. step.title end
    if not QM:SetWaypoint(step.questId, 0, step.x, step.y, step.mapId, label, true) then return false end
    if QM.currentWaypoint then QM.currentWaypoint.fromGuide = true end
    print(L["MSG_PREFIX"] .. " " .. label)
    return true
end

-- The player walked off from where the plan was made (somewhere else to
-- quest, a detour): planned anew from here, nearest step first. It used to
-- take the "Re-plan" button; now the guide keeps up by itself.
Guide.FOLLOW_DISTANCE = 150   -- yards
function Guide:FollowPlayer()
    local at = self.plannedAt
    if not (at and at.x and at.mapId and QM.GetDistanceToPoint) then return false end
    local moved = QM:GetDistanceToPoint(at.x, at.y, at.mapId)
    if moved and moved < self.FOLLOW_DISTANCE then return false end
    self:Rebuild()
    return true
end

-- Rebuild on request (/qm guide rebuild), and say what came out
function Guide:RebuildNow()
    self:InvalidateScan()
    self:Rebuild(true)
    print(string.format("%s %s", L["MSG_PREFIX"],
        string.format(L["GUIDE_REBUILT"], self.stops and #self.stops or 0, #self.steps)))
end

-- The "Arrow" button: the player's own choice, kept by the arrow.
function Guide:PointArrowHere()
    if not self:SetWaypointToCurrent(false, true) then
        print(L["MSG_PREFIX"] .. " " .. L["GUIDE_NO_STEPS"])
    end
end


local function StepColor(step, isCurrent)
    if isCurrent then
        return DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]
    end
    if step and step.kind == TURNIN then
        return DESIGN.success[1], DESIGN.success[2], DESIGN.success[3]
    end
    return DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3]
end

local function CreateGuideFrame()
    if GuideFrame then return GuideFrame end

    local f = CreateFrame("Frame", "QuestMasterGuideFrame", UIParent, "BackdropTemplate")
    f:SetSize(300, 140)
    f:SetPoint("CENTER", UIParent, "CENTER", 320, 0)
    f:SetBackdrop(QM:GetBackdrop("panel"))
    f:SetBackdropColor(DESIGN.bgDark[1], DESIGN.bgDark[2], DESIGN.bgDark[3], 0.95)
    f:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 1)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", function(self)
        if not (QM.db.profile.lockFrames) then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end
        local point, _, relPoint, x, y = self:GetPoint()
        local s = Settings()
        s.point, s.relPoint, s.x, s.y = point, relPoint, x, y
    end)

    -- Header
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(QM:GetFont(), 13, "")
    QM.UI.WindowTrim(f, 11)
    QM.UI.GuildBand(f, 23, 4)
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])

    f.counter = f:CreateFontString(nil, "OVERLAY")
    f.counter:SetFont(QM:GetFont(), 11, "")
    f.counter:SetPoint("TOPRIGHT", -28, -11)
    f.counter:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])

    local close = CreateFrame("Button", nil, f)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", -8, -8)
    close.text = close:CreateFontString(nil, "OVERLAY")
    close.text:SetFont(QM:GetFont(), 13, "")
    close.text:SetAllPoints()
    close.text:SetText("x")
    close.text:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])
    close:SetScript("OnEnter", function(self)
        self.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
    end)
    close:SetScript("OnLeave", function(self)
        self.text:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])
    end)
    close:SetScript("OnClick", function() QM.Guide:Hide() end)

    -- Step rows: the first one is the current step, the rest are what follows
    f.rows = {}
    for i = 1, 6 do
        local row = CreateFrame("Button", nil, f)
        row:SetHeight(16)
        row:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 17)
        row:SetPoint("TOPRIGHT", -12, -30 - (i - 1) * 17)

        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetFont(QM:GetFont(), 11, "")
        row.text:SetPoint("LEFT", 0, 0)
        row.text:SetPoint("RIGHT", 0, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)

        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", StepRowClick)
        row:SetScript("OnEnter", function(self)
            StepTooltip(self, RowStep(self))
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        f.rows[i] = row
    end

    -- Buttons
    local function SmallButton(label, anchorX, onClick, tooltip)
        local b = CreateFrame("Button", nil, f, "BackdropTemplate")
        b:SetSize(84, 20)
        QM.UI.NineSlice(b, QM.UI.ArtRef("classic_tool"), 7, nil, nil, "BACKGROUND", 2)
        b:HookScript("OnEnter", function() QM.UI.ClassicGleam(b) end)
        b:SetPoint("BOTTOMLEFT", anchorX, 8)
        b:SetBackdrop(QM:GetBackdrop("card"))
        b:SetBackdropColor(DESIGN.bgLight[1], DESIGN.bgLight[2], DESIGN.bgLight[3], 1)
        b:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 1)
        b.text = b:CreateFontString(nil, "OVERLAY")
        b.text:SetFont(QM:GetFont(), 11, "")
        b.text:SetPoint("CENTER")
        b.text:SetText(label)
        b.text:SetTextColor(DESIGN.textWhite[1], DESIGN.textWhite[2], DESIGN.textWhite[3])
        b:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 1)
            if tooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(tooltip, 1, 1, 1)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 1)
            GameTooltip:Hide()
        end)
        b:SetScript("OnClick", onClick)
        return b
    end

    f.skipButton = SmallButton(L["GUIDE_SKIP"], 12, function()
        QM.Guide:Skip()
    end, L["GUIDE_SKIP_DESC"])

    f.navigateButton = SmallButton(L["GUIDE_BTN_NAVIGATE"], 104, function()
        QM:NavigateNext()
    end, L["NAVIGATE_NEXT_DESC"])

    -- Wider with the grip (2.30.0); its height follows the steps shown
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(f, {key = "guideWindow", minW = 260, minH = 80})
    end
    f:Hide()
    GuideFrame = f
    return f
end

local refreshing = false

function Guide:Refresh()
    -- Attached, the block is part of the tracker's layout, so refreshing means
    -- letting the tracker redraw. Guarded because that path calls back in here.
    if self:IsAttached() then
        if refreshing or not Settings().enabled then return end
        refreshing = true
        if QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
        refreshing = false
        return
    end

    if not GuideFrame or not GuideFrame:IsShown() then return end

    local f = GuideFrame
    f.title:SetText(L["GUIDE_TITLE"])

    -- The same lines as the tracker block, as many as the window has rows
    local lines, stopNumber, stopCount = self:DisplayLines()
    if stopCount > 0 then
        f.counter:SetText(string.format("%d/%d", math.min(stopNumber or stopCount, stopCount), stopCount))
    else
        f.counter:SetText("")
    end
    local shownRows = 0
    for i, row in ipairs(f.rows) do
        local line = lines[i]
        if line then
            local big = line.kind == "stop" or line.kind == "zone"
            local prefix = (big and AccentCode() .. ">|r ") or ((line.kind == "action" or line.kind == "hub") and "   ") or ""
            local right = line.right and ("  |cFF777777" .. line.right .. "|r") or ""
            row.text:SetFont(QM:GetFont(), big and 12 or 11, "")
            row.text:SetText(prefix .. line.text .. right)
            row.text:SetTextColor(0.9, 0.9, 0.92)
            row.step, row.stepIndex = line.step, line.index
            row:Show()
            shownRows = i
        else
            row.step, row.stepIndex = nil, nil
            row:Hide()
        end
    end
    if shownRows == 0 then
        local row = f.rows[1]
        row.text:SetFont(QM:GetFont(), 11, "")
        row.text:SetText(#self.steps > 0 and L["GUIDE_ZONE_DONE"] or L["GUIDE_NO_STEPS"])
        row.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
        row.step, row.stepIndex = nil, nil
        row:Show()
        shownRows = 1
    end
    f:SetHeight(30 + shownRows * 17 + 34)
end

-- Attached to the tracker (the default) the guide has no window of its own: it
-- is the last block of the tracker's content and is drawn by UpdateTracker.
function Guide:IsAttached()
    return Settings().attachToTracker ~= false
end

function Guide:Show()
    local s = Settings()
    s.enabled = true

    if self:IsAttached() then
        if GuideFrame then GuideFrame:Hide() end
        self:Rebuild(true)
        if QM.UpdateTracker then QM:UpdateTracker() end
        return
    end

    CreateGuideFrame()
    if s.point then
        GuideFrame:ClearAllPoints()
        GuideFrame:SetPoint(s.point, UIParent, s.relPoint or s.point, s.x or 0, s.y or 0)
    end
    GuideFrame:Show()
    self:Rebuild(true)
end

function Guide:Hide()
    Settings().enabled = false
    if GuideFrame then GuideFrame:Hide() end
    if TrackerBlock then TrackerBlock:Hide() end
    if QM.UpdateTracker then QM:UpdateTracker() end
end

function Guide:Toggle()
    if self:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

function Guide:IsShown()
    if self:IsAttached() then
        return Settings().enabled and true or false
    end
    return GuideFrame and GuideFrame:IsShown() or false
end

-- ============================================================================
-- Rendering inside the quest tracker
-- ============================================================================
-- The guide belongs where the quests are. Drawn as the last block of the
-- tracker's content, it scrolls with them and inherits the tracker's width,
-- skin and font size instead of being a second window to arrange.

local BLOCK_ROW_HEIGHT = 16
local BLOCK_HEADER_HEIGHT = 20
-- The symbol in front of a line, from QuestMaster's own icon set (white,
-- tinted here): "!" and "?" as at a quest giver, a tick once done, a pin for
-- "go here", a map for the next zone
local Icon = (QM.UI and QM.UI.Icon) or function() return nil end
local ICON_NAMES = {
    [ACCEPT] = "accept",
    [TURNIN] = "turnin",
    [OBJECTIVE] = "objective",
    done = "done",
    stop = "go",
    zone = "zone",
    party = "party",
    info = "info",
}
-- Asked for when drawn: a design may bring its own symbols (UI.Art)
local function IconTexture(kind)
    local name = ICON_NAMES[kind]
    if not name then return nil end
    if QM.UI and QM.UI.Art then return QM.UI.Art(name) end
    return Icon(name)
end
Guide.IconTexture = IconTexture

-- Quest yellow for what a quest giver offers, the accent (the player's
-- colour theme) for where to go, green for done
local function IconColour(kind)
    local UI = QM.UI
    local function T(r, g, b) if UI and UI.Tone then return UI.Tone(r, g, b) end return r, g, b end
    if kind == ACCEPT or kind == TURNIN then return T(Themed(1, 0.82, 0.2)) end
    if kind == "done" then return DESIGN.success[1], DESIGN.success[2], DESIGN.success[3] end
    if kind == "stop" or kind == "zone" then return DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3] end
    if kind == "party" then return T(0.53, 0.67, 1) end
    if kind == "info" then return T(0.5, 0.5, 0.54) end
    return T(0.62, 0.63, 0.68)
end

-- Text of a line: the main part, then its count, "+N" more and a muted note
local function LineText(line)
    if not line.title then return line.text or "" end
    local text = line.title
    if line.count then text = text .. "  " .. AccentCode() .. line.count .. "|r" end
    if line.more and line.more > 0 then text = text .. "  |cFF777777+" .. line.more .. "|r" end
    if line.sub and line.sub ~= "" then text = text .. (QM.UI.IsAstral() and "  |cFFD1BD98" or "  |cFF6E6E74") .. line.sub .. "|r" end
    return text
end

local LevelColour
function Guide.LevelColourOf(level) return LevelColour(level) end
LevelColour = function(level)
    if QM.GetQuestDifficultyColor then
        local c = QM:GetQuestDifficultyColor(tonumber(level))
        if c and c.r then
            if QM.UI and QM.UI.Tone then return QM.UI.Tone(c.r, c.g, c.b) end
            return c.r, c.g, c.b
        end
    end
    return 0.7, 0.71, 0.75
end

-- What a row of the guide says under the mouse (also used by the stage
-- layout's rows, Modules\TrackerStage.lua)
local function RowEnter(r)
    if QM.TrackerFrame and QM.TrackerFrame.combatHidden then return end
    if r.kind == "unplaced" then
        GameTooltip:SetOwner(r, QM.UI.TooltipAnchor(r))
        GameTooltip:AddLine(L["GUIDE_UNPLACED_TITLE"], 1, 0.82, 0.27)
        for _, q in ipairs(QM.Guide.unplaced or {}) do
            GameTooltip:AddLine(q.title or ("[" .. q.questId .. "]"), 0.8, 0.8, 0.82)
        end
        GameTooltip:Show()
        return
    end
    if r.kind == "away" and r.step then
        GameTooltip:SetOwner(r, QM.UI.TooltipAnchor(r))
        GameTooltip:AddLine(r.step.zone or "?", 1, 0.82, 0.27)
        for _, q in ipairs(r.step.quests or {}) do
            GameTooltip:AddLine(q.title or ("[" .. q.questId .. "]"), 0.8, 0.8, 0.82)
        end
        GameTooltip:AddLine(L["GUIDE_AWAY_CLICK"], 0.55, 0.55, 0.6, true)
        GameTooltip:Show()
        return
    end
    if r.kind == "party" and r.step then
        GameTooltip:SetOwner(r, QM.UI.TooltipAnchor(r))
        GameTooltip:AddLine(string.format(L["GUIDE_PARTY_TARGET"], r.step.member or "?"), 0.53, 0.67, 1)
        if r.step.title and r.step.title ~= "" then
            GameTooltip:AddLine(r.step.title, 0.9, 0.9, 0.92)
        end
        GameTooltip:AddLine(string.format("%.1f, %.1f", (r.step.x or 0) * 100, (r.step.y or 0) * 100), 0.6, 0.6, 0.62)
        GameTooltip:AddLine(L["GUIDE_PARTY_CLICK"], 0.5, 0.75, 1)
        GameTooltip:Show()
        return
    end
    local z = QM.Guide.nextZone
    if (r.kind == "zone" or r.kind == "hub") and z then
        GameTooltip:SetOwner(r, QM.UI.TooltipAnchor(r))
        GameTooltip:AddLine(string.format(L["GUIDE_NEXT_ZONE"], z.name or "?"), 1, 0.82, 0.27)
        GameTooltip:AddLine(string.format(L["GUIDE_ZONE_QUESTS"], z.count), 0.8, 0.8, 0.82)
        if z.pending and z.pending > 0 then
            GameTooltip:AddLine(string.format(L["GUIDE_ZONE_PENDING"], z.pending), 0.6, 0.6, 0.62)
        end
        if #z.alternatives > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["GUIDE_ZONE_ALSO"], 0.7, 0.71, 0.75)
            for _, alt in ipairs(z.alternatives) do
                GameTooltip:AddDoubleLine(alt.name or "?", string.format(L["GUIDE_ZONE_QUESTS"], alt.count),
                    0.8, 0.8, 0.82, 0.6, 0.6, 0.62)
            end
        end
        GameTooltip:AddLine(L["GUIDE_CLICK_WAYPOINT"], 0.5, 0.75, 1)
        GameTooltip:Show()
        return
    end
    StepTooltip(r, RowStep(r))
end
Guide.RowEnter = RowEnter

local function BuildTrackerBlock(parent)
    if TrackerBlock then
        TrackerBlock:SetParent(parent)
        return TrackerBlock
    end

    local block = CreateFrame("Frame", "QuestMasterGuideBlock", parent)
    block:SetHeight(BLOCK_HEADER_HEIGHT)

    -- A card, like the quests below it: surface and a gold stripe
    block.surface = QM.UI.NineSlice(block, QM.UI.ArtRef("card"), 6, nil, nil, "BACKGROUND", 0)
    block.surface:SetColor(1, 1, 1, 0.045)
    block.stripe = block:CreateTexture(nil, "ARTWORK")
    block.stripe:SetWidth(2)
    block.stripe:SetPoint("TOPLEFT", 1, -6)
    block.stripe:SetPoint("BOTTOMLEFT", 1, 6)
    block.stripe:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.9)
    -- A soft wash of gold behind the header, as the tracker's sections have
    -- (2.46.0); the picture turned to fade from left to right
    block.wash = block:CreateTexture(nil, "BACKGROUND", nil, 1)
    block.wash:SetTexture(QM.UI.Icon("gradient"))
    block.wash:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
    block.wash:SetPoint("TOPLEFT", 3, -1)
    block.wash:SetPoint("TOPRIGHT", -3, -1)
    block.wash:SetHeight(BLOCK_HEADER_HEIGHT - 2)

    local font = QM:GetFont()
    block.title = block:CreateFontString(nil, "OVERLAY")
    block.title:SetFont(font, 10, TextFlags())
    block.title:SetTextColor(0.78, 0.79, 0.83)

    block.counter = block:CreateFontString(nil, "OVERLAY")
    block.counter:SetFont(font, 9, TextFlags())
    block.counter:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])

    -- How far through the zone: a thin line under the header
    block.track = block:CreateTexture(nil, "ARTWORK")
    block.track:SetHeight(2)
    block.fill = block:CreateTexture(nil, "OVERLAY")
    block.fill:SetHeight(2)

    -- The current stop - where to go and what to do there - on a soft band
    block.hero = block:CreateTexture(nil, "BACKGROUND", nil, 1)
    block.hero:SetColorTexture(0, 0, 0, 0)
    block.hero:Hide()
    block.heroSlice = QM.UI.NineSlice(block, QM.UI.ArtRef("destination"), 5, nil, nil, "BACKGROUND", 1, block.hero)
    block.heroSlice:Hide()
    -- Print the compass under the destination text. It never needs a frame
    -- of its own or any mouse handling.
    block.rose = block:CreateTexture(nil, "BACKGROUND", nil, 2)
    QM.UI.SetArt(block.rose, "track_rose")
    block.rose:SetVertexColor(1, 1, 1, 0.14)
    block.rose:SetPoint("CENTER", block.hero, "CENTER")
    block.rose:Hide()
    block.rollers = {}
    for _, side in ipairs({"LEFT", "RIGHT"}) do
        local roller = block:CreateTexture(nil, "BACKGROUND", nil, 2)
        QM.UI.SetArt(roller, "classic_scroll")
        roller:SetWidth(10)
        roller:SetPoint("TOP" .. side, block.hero, "TOP" .. side, 0, 2)
        roller:SetPoint("BOTTOM" .. side, block.hero, "BOTTOM" .. side, 0, -2)
        roller:Hide()
        block.rollers[#block.rollers + 1] = roller
    end

    -- Between "here" and "later": a small "Then" and a plain hairline after it
    -- (2.46.0: a line with an ornament in its middle, which looked like a
    -- stray mark under the buttons, and nothing said the rest was a preview)
    block.divider = block:CreateTexture(nil, "ARTWORK")
    block.divider:SetColorTexture(1, 1, 1, 1)
    block.divider:SetHeight(1)
    block.divider:Hide()
    block.laterLabel = block:CreateFontString(nil, "OVERLAY")
    block.laterLabel:SetFont(font, 9, TextFlags())
    block.laterLabel:Hide()

    local preview = CreateFrame("Button", nil, block)
    block.preview = preview
    preview.label = preview:CreateFontString(nil, "OVERLAY")
    preview.label:SetPoint("LEFT", 20, 0)
    preview.label:SetPoint("RIGHT", -8, 0)
    preview.label:SetJustifyH("LEFT")
    preview.label:SetWordWrap(false)
    preview.arrow = preview:CreateTexture(nil, "ARTWORK")
    preview.arrow:SetSize(8, 8)
    preview.arrow:SetPoint("LEFT", 5, 0)
    preview.chevron = QM.Tracker.MakeChevron(preview, preview.arrow)
    preview:SetScript("OnClick", function(self)
        self.open = not self.open
        self.reveal = self.open
        QM:UpdateTracker()
    end)
    preview:SetScript("OnEnter", function(self) self.label:SetAlpha(1) end)
    preview:SetScript("OnLeave", function(self) self.label:SetAlpha(0.8) end)
    preview:Hide()

    block.rows = {}
    block.GetRow = function(self, i)
        local row = self.rows[i]
        if row then return row end
        row = CreateFrame("Button", nil, self)
        row.hl = row:CreateTexture(nil, "HIGHLIGHT")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(1, 1, 1, 0.05)
        row.glow = row:CreateTexture(nil, "BACKGROUND", nil, 2)
        row.glow:SetTexture(Icon("glow"))
        row.glow:Hide()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.level = row:CreateFontString(nil, "OVERLAY")
        row.level:SetFont(font, 10, TextFlags())
        row.level:SetJustifyH("LEFT")
        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetFont(font, 10, TextFlags())
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.chip = QM.UI.ThreeSlice(row, QM.UI.ArtRef("pill"), "BACKGROUND", 1)
        row.right = row:CreateFontString(nil, "OVERLAY")
        row.right:SetFont(font, 9, TextFlags())
        row.right:SetJustifyH("RIGHT")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", StepRowClick)
        row:SetScript("OnEnter", RowEnter)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.rows[i] = row
        return row
    end

    -- The actions sit in the header as quiet text links: a row of grey boxes
    -- at the foot of the block took a whole line and looked like a form
    -- The actions sit in the header as small icon buttons; their names are
    -- in the tooltip. Without the icon file a text link takes the place.
    local function LinkButton(label, onClick, tooltip, iconName, word)
        local button = CreateFrame("Button", nil, block)
        if QM.UI and QM.UI.ThreeSlice and Icon("pill") then
            button.pill = QM.UI.ThreeSlice(button, QM.UI.ArtRef("pill"), "BACKGROUND")
        end
        button.text = button:CreateFontString(nil, "OVERLAY")
        button.text:SetFont(font, 9, TextFlags())
        button.text:SetPoint("CENTER")
        local path = iconName and Icon(iconName)
        if path then
            button.icon = button:CreateTexture(nil, "ARTWORK")
            button.icon:SetSize(12, 12)
            button.icon:SetPoint("CENTER")
            QM.UI.SetArt(button.icon, iconName)
        end
        button.word = word   -- the visible word (locale key); label: the tooltip's name
        local function Tint(r, g, b, hover)
            button.text:SetTextColor(r, g, b)
            if button.icon then button.icon:SetVertexColor(r, g, b) end
            if button.pill then
                if hover then
                    button.pill:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.2)
                else
                    local ir, ig, ib = QM.UI.Ink()
                    button.pill:SetColor(ir, ig, ib, 0.07)
                end
            end
        end
        button.Tint = Tint
        -- The resting tint of a link: toned on a light window (asked for
        -- again whenever it is drawn back to rest)
        local function Rest() return QM.UI.Tone(0.78, 0.78, 0.82) end
        Tint(Rest())
        button:SetScript("OnEnter", function(self)
            Tint(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], true)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(L[label], DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
            if tooltip then GameTooltip:AddLine(tooltip(), 0.85, 0.85, 0.88, true) end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(self)
            Tint(Rest())
            GameTooltip:Hide()
        end)
        button:SetScript("OnClick", onClick)
        button.label = label
        return button
    end

    -- The header folds the guide: a chevron before the title, the whole
    -- left part of the header clickable
    block.foldAnchor = block:CreateTexture(nil, "ARTWORK")
    block.foldAnchor:SetSize(1, 1)
    block.chevron = QM.Tracker.MakeChevron(block, block.foldAnchor)
    block.headerHit = CreateFrame("Button", nil, block)
    block.headerHit.hl = block.headerHit:CreateTexture(nil, "HIGHLIGHT")
    block.headerHit.hl:SetAllPoints()
    block.headerHit.hl:SetColorTexture(1, 1, 1, 0.04)
    block.headerHit:SetScript("OnClick", function()
        local settings = Settings()
        settings.collapsed = not settings.collapsed
        if QM.UpdateTracker then QM:UpdateTracker() end
    end)
    block.headerHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["GUIDE_TITLE"], DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        GameTooltip:AddLine(Settings().collapsed and L["GUIDE_EXPAND_HINT"] or L["GUIDE_COLLAPSE_HINT"],
            0.85, 0.85, 0.88, true)
        GameTooltip:Show()
    end)
    block.headerHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    block.skipButton = LinkButton("GUIDE_SKIP", function()
        local step = QM.Guide:Skip()
        if step then
            print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                string.format(L["GUIDE_SKIPPED_ONE"], step.title or "?"), L["GUIDE_UNDO"]))
        end
    end, function() return L["GUIDE_SKIP_DESC"] end, "skip", "GUIDE_BTN_SKIP")

    -- Only shown when there is something to take back
    block.undoButton = LinkButton("GUIDE_UNDO", function()
        local restored = QM.Guide:UndoLastSkip()
        if restored then
            print(string.format("%s %s", L["MSG_PREFIX"],
                string.format(L["GUIDE_RESTORED_ONE"], restored.title or ("[" .. restored.questId .. "]"))))
        end
    end, function()
        local skipped = QM.Guide:GetSkipped()
        local last = skipped[1]
        if last then
            return string.format(L["GUIDE_UNDO_DESC"], last.title or ("[" .. last.questId .. "]"))
        end
        return L["GUIDE_UNDO"]
    end, "undo", "GUIDE_BTN_UNDO")

    -- "Navigate": the arrow to the next step, planned from where the player
    -- stands (QM:NavigateNext). One button, here beside the steps it goes
    -- to - it sat in the tracker's header, and "Re-plan" is gone: the plan
    -- follows the player by itself (Guide:FollowPlayer).
    block.navigateButton = LinkButton("NAVIGATE_NEXT", function()
        QM:NavigateNext()
    end, function() return L["NAVIGATE_NEXT_DESC"] end, "navigate", "GUIDE_BTN_NAVIGATE")

    -- The three switches under the header: which kinds of quest the guide
    -- lists. A chip lit is shown, dim is left out; the number is how many
    -- there are of that kind (also of a kind left out).
    block.filters = {}
    local colours = {ready = {0.35, 0.85, 0.5}, progress = {Themed(0.95, 0.78, 0.25)}, accept = {0.45, 0.7, 1}}
    for _, filter in ipairs(Guide.FILTERS) do
        local chip = CreateFrame("Button", nil, block)
        chip.key, chip.filter = filter.key, filter
        if QM.UI and QM.UI.ThreeSlice and Icon("pill") then
            chip.pill = QM.UI.ThreeSlice(chip, QM.UI.ArtRef("pill"), "BACKGROUND")
        end
        chip.dot = chip:CreateTexture(nil, "ARTWORK")
        chip.dot:SetSize(5, 5)
        chip.dot:SetPoint("LEFT", 6, 0)
        chip.text = chip:CreateFontString(nil, "OVERLAY")
        chip.text:SetFont(font, 9, TextFlags())
        chip.text:SetPoint("LEFT", chip.dot, "RIGHT", 4, 0)
        chip.colour = colours[filter.key]
        chip:SetScript("OnClick", function(self)
            QM.Guide:SetKindShown(self.key, not QM.Guide:IsKindShown(self.key))
        end)
        chip:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(L[self.filter.label], DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
            GameTooltip:AddLine(L[self.filter.desc], 0.85, 0.85, 0.88, true)
            GameTooltip:Show()
        end)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        block.filters[#block.filters + 1] = chip
    end

    TrackerBlock = block
    Guide.trackerBlock = block   -- for the tests (Tools\test_stage.lua)
    return block
end

-- How each kind of line looks: indent, text size offset, colour, icon
local function LineStyle(line, size)
    local s = {indent = 16, size = math.max(8, size - 1), r = 0.9, g = 0.9, b = 0.92}
    local kind = line.kind
    if kind == "stop" or kind == "zone" then
        s.indent, s.size = 8, size
        if QM.UI.IsAstral() then s.indent, s.size = 14, size + 2 end
        if kind == "zone" then s.r, s.g, s.b = DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]
        else s.r, s.g, s.b = 0.97, 0.97, 0.99 end
        s.accent = true
    elseif kind == "action" then
        if QM.UI.IsAstral() then s.indent = 20 end
        if line.done then s.r, s.g, s.b = 0.5, 0.7, 0.54 end
    elseif kind == "next" or kind == "away" then
        if QM.UI.IsAstral() then
            s.r, s.g, s.b = unpack(DESIGN.textGray)
        else
            s.r, s.g, s.b = 0.62, 0.63, 0.68
        end
        s.dim = true
    elseif kind == "unplaced" then
        s.size = math.max(8, size - 2)
        if QM.UI.IsAstral() then
            s.r, s.g, s.b = unpack(DESIGN.textMuted)
        else
            s.r, s.g, s.b = 0.5, 0.5, 0.54
        end
    elseif kind == "done" then
        s.indent = 8
        s.r, s.g, s.b = DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3]
        return s
    elseif kind == "hub" then
        s.r, s.g, s.b = 0.85, 0.85, 0.88
    elseif kind == "party" then
        s.r, s.g, s.b = 0.8, 0.82, 0.88
    end
    -- Dark on a light window: the zone's name is the accent (already dark)
    if kind ~= "zone" then s.r, s.g, s.b = QM.UI.Tone(s.r, s.g, s.b) end
    return s
end

-- One line of the block: icon, level, text, distance chip
local function DrawRow(row, line, style, used, rowHeight, font, size, inset, paper)
    -- Only current instructions are printed on parchment. Keep the other
    -- rows, the text-only mode and the other skins on their normal palette.
    local flags = paper and "" or TextFlags()
    if paper then
        style.indent = style.accent and 18 or 22
        style.r, style.g, style.b = 0.21, 0.12, 0.05
        if line.done then style.r, style.g, style.b = 0.12, 0.30, 0.12 end
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", style.indent, -used)
    row:SetPoint("TOPRIGHT", -(inset or 6), -used)
    row:SetHeight(rowHeight)

    -- Icon
    local leftAnchor, leftPoint, leftGap = row, "LEFT", 0
    local texture = paper and style.accent and Icon("classic_seal") or (line.icon and IconTexture(line.icon))
    row.icon:ClearAllPoints()
    if texture then
        -- Objectives and notes a size smaller: the "!" and "?" lead
        local small = line.icon == OBJECTIVE or line.icon == "info"
        local iconSize = small and style.size or (style.size + 2)
        row.icon:SetTexture(texture)
        if paper and style.accent then row.icon:SetVertexColor(1, 1, 1)
        elseif paper then row.icon:SetVertexColor(0.39, 0.15, 0.04)
        else row.icon:SetVertexColor(IconColour(line.icon)) end
        row.icon:SetSize(iconSize, iconSize)
        row.icon:SetAlpha(style.dim and 0.6 or 1)
        row.icon:SetPoint("LEFT", row, "LEFT", small and 1 or 0, 0)
        row.icon:Show()
        -- Where to go: a soft glow behind the pin. No ring spreading out
        -- from it: it grew past the guide over the window (player report)
        if not paper and (line.kind == "stop" or line.kind == "zone") and QM.UI then
            local r, g, b = IconColour(line.icon)
            row.glow:ClearAllPoints()
            row.glow:SetPoint("CENTER", row.icon, "CENTER", 0, 0)
            row.glow:SetSize(iconSize * 2.6, iconSize * 2.6)
            row.glow:SetVertexColor(r, g, b, 0.35)
            row.glow:Show()
        else
            row.glow:Hide()
        end
        leftAnchor, leftPoint, leftGap = row.icon, "RIGHT", small and 6 or 5
    else
        row.icon:Hide()
        row.glow:Hide()
    end

    -- Level, coloured by difficulty like the quest list below
    row.level:ClearAllPoints()
    if line.level and line.level > 0 then
        row.level:SetFont(font, style.size, flags)
        row.level:SetText(tostring(line.level))
        local r, g, b = LevelColour(line.level)
        if style.dim then r, g, b = r * 0.75, g * 0.75, b * 0.75 end
        if paper then row.level:SetTextColor(0.50, 0.15, 0.04) else row.level:SetTextColor(r, g, b) end
        row.level:SetPoint("LEFT", leftAnchor, leftPoint, leftGap, 0)
        row.level:Show()
        leftAnchor, leftPoint, leftGap = row.level, "RIGHT", 5
    else
        row.level:SetText("")
        row.level:Hide()
    end

    -- Distance as a chip on the right
    local right = line.right or ""
    row.place, row.stop, row.chipHeight = line.place, line.stop, math.max(10, rowHeight - 4)
    row.right:SetFont(font, math.max(8, size - 2), flags)
    row.right:SetText(right)
    row.right:ClearAllPoints()
    row.right:SetPoint("RIGHT", row, "RIGHT", -5, 0)
    local rightAnchor, rightPoint = row, "RIGHT"
    if right ~= "" then
        local w = math.ceil((row.right:GetStringWidth() or 30) + 12)
        row.chip:PlaceRight(row, 0, w, math.max(10, rowHeight - 4))
        if style.accent then
            row.chip:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.16)
            row.right:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        else
            local ir, ig, ib = QM.UI.Ink()
            row.chip:SetColor(ir, ig, ib, 0.06)
            row.right:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])
        end
        if paper then row.right:SetTextColor(0.37, 0.19, 0.04) end
        row.chip:SetShown(not QM.UI.IsAstral())
        rightAnchor, rightPoint = row.chip.left, "LEFT"
    else
        row.chip:Hide()
    end

    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", leftAnchor, leftPoint, leftGap, 0)
    row.text:SetPoint("RIGHT", rightAnchor, rightPoint, -6, 0)
    row.text:SetFont(paper and style.accent and QM:GetHeaderFont() or font, style.size, flags)
    local label = LineText(line)
    if paper then label = label:gsub("|c%x%x%x%x%x%x%x%x", "|cFF563216") end
    row.text:SetText(QM.UI.ToneText(label))
    row.text:SetTextColor(style.r, style.g, style.b)

    row.kind, row.step, row.stepIndex = line.kind, line.step, line.index
    row:Show()
end

-- Draw the block at the given offset inside the tracker content and report how
-- much vertical space it used, so the tracker can size itself.
-- The distances as the player walks: only the chips' texts, every second
-- (the tracker's clock). They were worked out when the tracker was laid out
-- and then stood still - "40 m" beside an arrow saying 20.
function Guide:RefreshDistances()
    if not (TrackerBlock and TrackerBlock.IsShown and TrackerBlock:IsShown()) then return end
    for _, row in ipairs(TrackerBlock.rows or {}) do
        local place = row.place
        local visible = row.shown ~= false and (not row.IsShown or row:IsShown())
        -- The arrow went on round the area: the stop itself moved - drawn anew
        if visible and row.stop and place then
            local x, y, mapId = self:StopPlace(row.stop)
            if x ~= place.x or y ~= place.y or mapId ~= place.mapId then
                self:Refresh()
                return
            end
        end
        if visible and place then
            local text = DistanceText(place.x, place.y, place.mapId) or ""
            if text ~= (row.right:GetText() or "") then
                row.right:SetText(text)
                if text ~= "" and row.chip and row.chip.PlaceRight then
                    row.chip:PlaceRight(row, 0, math.ceil((row.right:GetStringWidth() or 30) + 12), row.chipHeight or 14)
                end
            end
        end
    end
end

-- The tracker shows something else in its place (the stage layout's quest log)
function Guide:HideTrackerBlock()
    self.blockShown = false
    if TrackerBlock then TrackerBlock:Hide() end
end

-- Keep the collapse target separate from the filters, including after a resize.
function Guide.LayoutFilters(block, width, titleWidth, linksWidth, headerHeight, chipHeight, used)
    local total = -4
    for _, chip in ipairs(block.filters) do total = total + chip:GetWidth() + 4 end
    local left = width - linksWidth - total - 10
    local inline = QM.UI.IsAstral() and left >= titleWidth + 8 and chipHeight <= headerHeight
    local x = inline and left or 10
    local top = inline and (headerHeight - chipHeight) / 2 or used
    if inline then block.headerHit:SetWidth(left - 4) end
    for _, chip in ipairs(block.filters) do
        if not inline and x > 10 and x + chip:GetWidth() > width - 10 then
            x, top = 10, top + chipHeight + 4
        end
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", block, "TOPLEFT", x, -top)
        x = x + chip:GetWidth() + 4
    end
    return inline and used or top + chipHeight + 4
end

function Guide:RenderInTracker(parent, yOffset)
    local settings = Settings()
    self.blockShown = false
    if not (settings.enabled and settings.attachToTracker ~= false) then
        if TrackerBlock then TrackerBlock:Hide() end
        return 0
    end

    -- An imported route is playing and shown: it draws in this same place
    -- and it is the one the player chose, so the generated guide stands down
    -- rather than offering a second, different next step beside it.
    --
    -- Only when the route block really is on screen: a route that is active
    -- but set not to show in the tracker drew nothing, the guide stood down
    -- anyway, and the tracker had no "what next" at all. The tracker draws
    -- the route block first and says whether it did.
    if self.routeBlockShown then
        if TrackerBlock then TrackerBlock:Hide() end
        return 0
    end

    local block = BuildTrackerBlock(parent)
    local astral = QM.UI.IsAstral()
    block.stripe:SetShown(not astral)
    self.blockShown = true
    local g = DESIGN.gold
    -- Every draw: the theme may have changed since the block was built
    block.stripe:SetColorTexture(g[1], g[2], g[3], 0.9)
    do
        -- The card's tint and the title's colour: the design's, else as built
        local tint = QM.UI.Look("cardTint", nil)
        if tint then
            block.surface:SetColor(tint[1], tint[2], tint[3], QM.UI.Look("guideCardAlpha", 0.08))
        else
            block.surface:SetColor(1, 1, 1, 0.045)
        end
        -- the design's colour for the name, else a light gold (2.46.0: grey)
        local name = QM.UI.Look("sectionName", nil)
        if not name then
            local lr, lg, lb = QM.UI.Tone(g[1] + (1 - g[1]) * 0.25, g[2] + (1 - g[2]) * 0.25, g[3] + (1 - g[3]) * 0.25)
            name = {lr, lg, lb}
        end
        block.title:SetTextColor(name[1], name[2], name[3])
        block.wash:SetVertexColor(g[1], g[2], g[3], 0.16)
        block.wash:SetShown(not astral and QM.UI.Look("sectionStyle", nil) ~= "band")
        local ir, ig, ib = QM.UI.Ink()
        block.headerHit.hl:SetColorTexture(ir, ig, ib, 0.04)
    end
    local font = QM:GetFont()
    local trackerSettings = QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker
    local paper = astral and not (trackerSettings and trackerSettings.windowStyle == "minimal")
    local size = tonumber(trackerSettings and trackerSettings.fontSize) or 11
    local small = math.max(8, size - 2)
    local rowHeight = math.max(BLOCK_ROW_HEIGHT, size + 7)
    local width = parent:GetWidth() - 4

    -- Both edges: the block follows the tracker's width between two draws
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", 2, -(yOffset + 2))
    block:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, -(yOffset + 2))

    local lines, stopNumber, stopCount = self:DisplayLines()

    -- Header: title and stop count on the left, the actions on the right
    local headerHeight = math.max(BLOCK_HEADER_HEIGHT, size + 9)
    block.wash:SetHeight(headerHeight - 2)
    block.title:SetFont(astral and QM:GetHeaderFont() or font, math.max(9, size), TextFlags())
    block.title:SetText(astral and L["GUIDE_TITLE"] or string.upper(L["GUIDE_TITLE"]))
    -- Folded by the player, or by the tracker while it is minimised
    local collapsed = (Settings().collapsed or self.forceFolded) and true or false
    block.foldAnchor:ClearAllPoints()
    block.foldAnchor:SetPoint("CENTER", block, "TOPLEFT", 12, -headerHeight / 2)
    QM.Tracker.SetChevron(block.chevron, collapsed, 7)
    block.title:ClearAllPoints()
    block.title:SetPoint("LEFT", block, "TOPLEFT", 22, -headerHeight / 2)
    block.counter:SetFont(font, small, TextFlags())
    block.counter:SetText(stopCount > 0 and string.format("%d/%d", math.min(stopNumber or stopCount, stopCount), stopCount) or "")
    block.counter:ClearAllPoints()
    block.counter:SetPoint("LEFT", block.title, "RIGHT", 6, 0)

    local hasSkipped = self:CountSkipped() > 0
    local links = {block.navigateButton}
    if hasSkipped then links[#links + 1] = block.undoButton else block.undoButton:Hide() end
    links[#links + 1] = block.skipButton
    -- The big Navigate and Skip at the foot of the tracker are there: the
    -- header keeps its room for the title, the count and the filters. Or
    -- they are in this block, under the stop (2.43.0, the default)
    local Stage = QM.Stage
    local place = Stage and Stage.ActionPlace and Stage.ActionPlace() or "header"
    local inBlock = place == "guide" and Stage.MakeActionRow ~= nil and not (Stage.Wanted and Stage:Wanted())
    local bigBar = Stage and Stage.bar and Stage.bar:IsShown()
    if bigBar or inBlock then
        for _, button in ipairs(links) do button:Hide() end
        links = {}
    end
    -- Each button an icon and a word ("Skip", "Navigate") so a
    -- player sees what it does; on a tracker too narrow for the words,
    -- the icons alone (the tooltips still name them)
    local iconSize = math.max(11, size)
    local buttonHeight = math.max(16, headerHeight - 5)
    local titleWidth = (block.title:GetStringWidth() or 40) + (block.counter:GetStringWidth() or 0) + 34
    local function Measure(withWords)
        local total = 0
        for _, button in ipairs(links) do
            local w = iconSize + 14
            if withWords and button.icon then
                button.text:SetFont(font, small, TextFlags())
                button.text:SetText(L[button.word or button.label])
                w = w + math.ceil(button.text:GetStringWidth() or 30) + 4
            end
            button.measured = w
            total = total + w + 4
        end
        return total
    end
    local withWords = titleWidth + Measure(true) <= width
    if not withWords then Measure(false) end

    local x, linksWidth = -6, 0
    for _, button in ipairs(links) do
        local w = button.measured
        button:SetSize(w, buttonHeight)
        if button.pill then
            local cap = buttonHeight / 2
            button.pill.mid:ClearAllPoints()
            button.pill.mid:SetPoint("TOPLEFT", button, "TOPLEFT", cap, 0)
            button.pill.mid:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -cap, 0)
            button.pill:SetCapWidth(cap)
        end
        if button.icon then
            button.icon:SetSize(iconSize, iconSize)
            button.icon:ClearAllPoints()
            button.text:ClearAllPoints()
            if withWords then
                button.icon:SetPoint("LEFT", button, "LEFT", 7, 0)
                button.text:SetFont(font, small, TextFlags())
                button.text:SetText(L[button.word or button.label])
                button.text:SetPoint("LEFT", button.icon, "RIGHT", 4, 0)
            else
                button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
                button.text:SetText("")
            end
        else
            button.text:SetFont(font, small, TextFlags())
            button.text:SetText(L[button.label])
        end
        button:ClearAllPoints()
        button:SetPoint("RIGHT", block, "TOPRIGHT", x, -headerHeight / 2)
        button:Show()
        x = x - w - 4
        linksWidth = linksWidth + w + 4
    end
    -- A narrow tracker: the count gives way to the actions
    block.counter:SetShown(titleWidth + linksWidth <= width)
    block.withWords = withWords

    -- The clickable part of the header: everything left of the buttons
    block.headerHit:ClearAllPoints()
    block.headerHit:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
    block.headerHit:SetSize(math.max(40, width - linksWidth - 8), headerHeight)
    block.headerHit:Show()

    if collapsed then
        -- Where to go and the first thing to do there: the stop's line (NPC
        -- or place, distance) and its first open action
        local pick, stop, current
        for _, line in ipairs(lines) do
            if line.kind == "stop" or line.kind == "zone" then current = line end
            if line.kind == "action" and not line.done then pick, stop = line, current break end
        end
        if pick then
            lines = stop and {stop, pick} or {pick}
        else
            lines = lines[1] and {lines[1]} or {}
        end
    end

    local used = headerHeight
    block.track:ClearAllPoints()
    block.track:SetPoint("TOPLEFT", 9, -used)
    block.track:SetPoint("TOPRIGHT", -8, -used)
    do
        local ir, ig, ib = QM.UI.Ink()
        block.track:SetColorTexture(ir, ig, ib, 0.06)
    end
    if stopCount > 0 and not collapsed then
        local done = math.max(0, math.min(1, ((stopNumber or stopCount + 1) - 1) / stopCount))
        block.fill:ClearAllPoints()
        block.fill:SetPoint("TOPLEFT", block.track, "TOPLEFT", 0, 0)
        block.fill:SetWidth(math.max(1, (width - 17) * done))
        block.fill:SetColorTexture(g[1], g[2], g[3], 0.8)
        block.fill:SetShown(done > 0)
        block.track:Show()
    else
        block.track:Hide()
        block.fill:Hide()
    end
    used = used + 6

    -- The switches: not while the guide is folded
    do
        local chipHeight = math.max(15, small + 7)
        if collapsed then
            for _, chip in ipairs(block.filters) do chip:Hide() end
        else
            local counts = self.counts or {}
            for _, chip in ipairs(block.filters) do
                local on = self:IsKindShown(chip.key)
                local n = counts[chip.key]
                chip.text:SetFont(font, small, TextFlags())
                chip.text:SetText(L[chip.filter.label] .. (n and (" " .. n) or ""))
                local w = math.ceil((chip.text:GetStringWidth() or 40)) + 20
                chip:SetSize(w, chipHeight)
                local c = chip.colour
                -- nothing of the kind (2.32.0): dimmed, so the eye goes to what there is
                local empty = (n or 0) == 0
                local lit = on and not empty
                chip.dot:SetColorTexture(c[1], c[2], c[3], lit and 1 or 0.35)
                chip.text:SetTextColor(QM.UI.Tone(lit and 0.92 or 0.5, lit and 0.92 or 0.5, lit and 0.95 or 0.55))
                chip.empty = empty
                if chip.pill then
                    chip.pill:SetShown(not astral)
                    local cap = chipHeight / 2
                    chip.pill.mid:ClearAllPoints()
                    chip.pill.mid:SetPoint("TOPLEFT", chip, "TOPLEFT", cap, 0)
                    chip.pill.mid:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", -cap, 0)
                    chip.pill:SetCapWidth(cap)
                    if on and not empty then
                        chip.pill:SetColor(c[1], c[2], c[3], 0.16)
                    elseif on then
                        chip.pill:SetColor(c[1], c[2], c[3], 0.06)
                    else
                        local ir, ig, ib = QM.UI.Ink()
                        chip.pill:SetColor(ir, ig, ib, 0.05)
                    end
                end
                chip:Show()
            end
            used = Guide.LayoutFilters(block, width, titleWidth, linksWidth, headerHeight, chipHeight, used)
        end
    end

    local count, divided = 0, false
    local heroTop, heroBottom
    block.divider:Hide()
    block.laterLabel:Hide()
    local preview = block.preview
    preview:Hide()
    local inset, actionsPlaced
    local function BeginStop(line)
        if inBlock then
            if not block.actions then block.actions = Stage.MakeActionRow(block, nil) end
            block.actions.alwaysBack = not astral
            -- Allow the destination to claim its actual width before
            -- deciding whether the navigation actions fit beside it.
            local required
            if astral then
                if not block.measure then
                    block.measure = block:CreateFontString(nil, "OVERLAY")
                    block.measure:Hide()
                end
                local probe = block.measure
                probe:SetFont(paper and QM:GetHeaderFont() or font, size + 2, paper and "" or TextFlags())
                probe:SetText(LineText(line))
                required = math.ceil(probe:GetStringWidth() or 0) + size + 44
                if line.right and line.right ~= "" then
                    probe:SetFont(font, small, paper and "" or TextFlags())
                    probe:SetText(line.right)
                    required = required + math.ceil(probe:GetStringWidth() or 0) + 12
                end
            end
            inset = Stage.RefreshActionRow(block.actions, size, astral and width or nil, required)
        end
        if astral then used = used + (paper and 9 or 6) end
        heroTop = used
    end
    local function PlaceActions()
        if actionsPlaced or not heroTop then return end
        actionsPlaced = true
        if inBlock then
            local frame = block.actions.frame
            local height = Stage.ACTION_HEIGHT or 30
            frame:ClearAllPoints()
            if inset then
                used = math.max(used, heroTop + height)
                frame:SetPoint("RIGHT", block, "TOPRIGHT", paper and -18 or -14, -(heroTop + used) / 2)
            else
                used = used + (paper and 7 or 4)
                frame:SetPoint("TOP", block, "TOP", 0, -used)
                used = used + height + 2
            end
            frame:Show()
        end
        if astral then used = used + (paper and 9 or 6) end
        heroBottom = used
    end

    -- The preview folds only upcoming stops. Keep party waypoints and
    -- current actions visible and preserve their own click handlers.
    local previewAt, nextLine
    if astral then
        for i, line in ipairs(lines) do
            if line.kind == "next" or line.kind == "away" then
                previewAt, nextLine = i, line
                break
            end
        end
        if previewAt and not preview.open then
            local visible = {}
            for i, line in ipairs(lines) do
                if i < previewAt or line.kind == "party" then visible[#visible + 1] = line end
            end
            lines = visible
        end
    end
    local function PlacePreview()
        PlaceActions()
        preview:ClearAllPoints()
        preview:SetPoint("TOPLEFT", block, "TOPLEFT", 3, -used - 4)
        preview:SetSize(width - 6, rowHeight)
        preview.label:SetFont(font, small, TextFlags())
        preview.label:SetTextColor(0.89, 0.82, 0.68)
        preview.label:SetAlpha(0.8)
        local title = nextLine.title or nextLine.text or ""
        preview.label:SetText("|cFFD7AA64" .. L["DESIGN_SECTION_THEN"] .. "|r" .. (preview.open and "" or "   " .. title))
        QM.Tracker.SetChevron(preview.chevron, not preview.open, 6)
        preview:Show()
        used = used + rowHeight + 4
        divided = true
    end
    for i, line in ipairs(lines) do
        if i == previewAt then PlacePreview() end
        local current = line.kind == "stop" or line.kind == "action" or line.kind == "zone" or line.kind == "hub"
        if not current then PlaceActions() end
        if line.kind == "next" and not divided then
            used = used + 5
            local label = block.laterLabel
            local labelSize = math.max(8, small - 1)
            label:SetFont(font, labelSize, TextFlags())
            label:SetText(string.upper(L["DESIGN_SECTION_THEN"]))
            label:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])
            label:ClearAllPoints()
            label:SetPoint("TOPLEFT", block, "TOPLEFT", 12, -used)
            label:Show()
            block.divider:ClearAllPoints()
            block.divider:SetPoint("LEFT", label, "RIGHT", 6, 0)
            block.divider:SetWidth(math.max(10, width - 12 - math.ceil(label:GetStringWidth() or 30) - 6 - 10))
            do
                local ir, ig, ib = QM.UI.Ink()
                block.divider:SetVertexColor(ir, ig, ib, 0.18)
            end
            block.divider:Show()
            used = used + labelSize + 4
            divided = true
        end
        if (line.kind == "stop" or line.kind == "zone") and not heroTop then BeginStop(line) end
        local onSheet = paper and heroTop and current and not actionsPlaced
        DrawRow(block:GetRow(i), line, LineStyle(line, size), used, rowHeight, font, size, current and inset, onSheet)
        if preview.reveal and previewAt and i >= previewAt and line.kind ~= "party" then
            QM.UI.FadeIn(block.rows[i], 0.16, 4, math.min(4, i - previewAt) * 0.025)
        end
        used = used + rowHeight
        count = i
    end
    preview.reveal = nil
    if previewAt == #lines + 1 then PlacePreview() end
    PlaceActions()
    if block.actions and not (inBlock and actionsPlaced) then block.actions.frame:Hide() end
    -- A new current stop: its rows slide in one after another. Not on the
    -- first draw (a login is not news) and not while the stop stays the same.
    local first = lines[1]
    local stopKey = first and (first.kind .. ":" .. tostring(first.index or "") .. ":" .. tostring(first.title or first.text))
    local changedStop = stopKey and block.lastStopKey and block.lastStopKey ~= stopKey
    if changedStop and QM.UI and QM.UI.FadeIn then
        local k = 0
        for n, line in ipairs(lines) do
            if line.kind == "stop" or line.kind == "action" or line.kind == "zone" or line.kind == "hub" then
                QM.UI.FadeIn(block.rows[n], 0.22, 10, k * 0.05)
                k = k + 1
            else
                break
            end
        end
    end
    if not paper or not heroTop or not heroBottom or not QM.UI.AnimationsOn() then
        QM.UI.TrackerSpark(block, nil)
    elseif changedStop then
        local row = block.rows[1]
        QM.UI.TrackerSpark(block, row and row.icon:IsShown() and row.icon or nil)
    end
    block.lastStopKey = stopKey

    for _, roller in ipairs(block.rollers) do
        roller:SetShown(paper and heroTop ~= nil and heroBottom ~= nil or false)
    end
    local showRose = paper and heroTop and heroBottom and width >= 300
    block.rose:SetShown(not not showRose)
    if showRose then
        local size = math.min(76, heroBottom - heroTop - 4)
        block.rose:SetSize(size, size)
        if changedStop then QM.UI.FadeIn(block.rose, 0.36, 6) end
    end
    if heroTop and heroBottom then
        block.hero:ClearAllPoints()
        block.hero:SetPoint("TOPLEFT", block, "TOPLEFT", 4, -(heroTop - 2))
        block.hero:SetPoint("TOPRIGHT", block, "TOPRIGHT", -4, -(heroTop - 2))
        block.hero:SetHeight(heroBottom - heroTop + 4)
        block.hero:Show()
        local path = paper and Icon("track_vellum") or QM.UI.Art("destination")
        if block.heroSlice.path ~= path then block.heroSlice:SetTexture(path) end
        local corner = paper and 14 or 5
        if block.heroSlice.corner ~= corner then block.heroSlice:SetCorner(corner) end
        if paper then block.heroSlice:SetColor(1, 1, 1, 1)
        else block.heroSlice:SetColor(g[1], g[2], g[3], 0.08) end
        block.heroSlice:SetShown(paper or not astral)
    else
        block.hero:Hide()
        block.heroSlice:Hide()
    end
    for i = count + 1, #block.rows do block.rows[i]:Hide() end

    if (#lines == 0 and not nextLine) or (#lines == 1 and lines[1].kind == "unplaced") then
        local row = block:GetRow(count + 1)
        local line = {kind = "done", text = #self.steps > 0 and L["GUIDE_ZONE_DONE"]
            or (self:FilterActive() and L["GUIDE_FILTERED_EMPTY"]) or L["GUIDE_NO_STEPS"]}
        DrawRow(row, line, LineStyle(line, size), used, rowHeight, font, size)
        row.kind = nil
        used = used + rowHeight
    end

    used = used + 5
    block:SetHeight(used)
    block:Show()

    -- The first time: what the guide is (and, once a zone is done, what the
    -- next-zone line does; and a group member's line)
    if QM.ShowTip then
        if stopCount > 0 then QM:ShowTip("guide", block.headerHit) end
        for n, line in ipairs(lines) do
            local row = block.rows[n]
            if row and row.shown ~= false then
                if line.kind == "zone" then QM:ShowTip("nextzone", row) end
                if line.kind == "party" then QM:ShowTip("party", row) end
            end
        end
    end

    return used + 2
end


-- ============================================================================
-- Entry point
-- ============================================================================

function QM:InitializeGuide()
    -- A pause is for the moment: a new session starts with the guide running
    if QM.db and QM.db.profile and QM.db.profile.guide then QM.db.profile.guide.paused = false end
    if Settings().enabled then
        QM.Guide:Show()
    end
end

-- Chat summary of the planned route (/qm guide list)
function Guide:PrintRoute(count)
    local P = "|cFF00FF00QuestMaster:|r "
    if #self.steps == 0 then
        Say(P .. L["GUIDE_NO_STEPS"])
        return
    end

    Say("|cFFFFD700--- " .. L["GUIDE_TITLE"] .. " ---|r")
    local last = math.min(self.index + (count or 10) - 1, #self.steps)
    for i = self.index, last do
        local step = self.steps[i]
        Say(string.format("  %s%d.|r %s", (i == self.index) and "|cFFFFD700" or "|cFF888888",
            i, StepText(step)))
    end
    Say(string.format(P .. "%d/%d", math.min(self.index, #self.steps), #self.steps))
end
