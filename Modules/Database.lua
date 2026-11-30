--[[
    QuestMaster Database Module
    Provides quest objective location data from built-in database
]]

local addonName, QM = ...
local L = QM.L

-- Reference to database
local DB = QM.DB

-- Caches
local questLocationCache = {}
local questLocationCacheTime = {}
local npcLocationCache = {}
local objectLocationCache = {}

-- Cache expiry time in seconds (5 minutes for database lookups)
local CACHE_EXPIRY = 300

-- ============================================================================
-- Database Initialization
-- ============================================================================

function QM:InitializeDatabase()
    -- Clear caches
    questLocationCache = {}
    questLocationCacheTime = {}
    npcLocationCache = {}
    objectLocationCache = {}

    -- Initialize the database loader
    if QM.DB then
        -- Load quest data
        if QMData and QMData.quests then
            local success = QM.DB:LoadQuestData(QMData.quests)
            if success then
                print("|cFF00FF00QuestMaster:|r Quest database loaded")
            end
        end

        -- Load creature data
        if QMData and QMData.creatures then
            local success = QM.DB:LoadNpcData(QMData.creatures)
            if success then
                print("|cFF00FF00QuestMaster:|r Creature database loaded")
            end
        end

        -- Load game object data
        if QMData and QMData.gameObjects then
            local success = QM.DB:LoadObjectData(QMData.gameObjects)
            if success then
                print("|cFF00FF00QuestMaster:|r GameObject database loaded")
            end
        end

        -- Load item source data
        if QMData and QMData.itemSources then
            local success = QM.DB:LoadItemData(QMData.itemSources)
            if success and QM.db and QM.db.profile.debug then
                print("|cFF00FF00QuestMaster:|r Item source database loaded")
            end
        end

        -- The counts: in debug mode only (/qm db shows them any time)
        if QM.db and QM.db.profile.debug then
            local stats = QM.DB:GetStats()
            print(string.format("|cFF00FF00QuestMaster:|r Loaded %d quests, %d creatures, %d objects, %d items",
                stats.quests, stats.npcs, stats.objects, stats.items))
        end
    end

    self.databaseReady = true
end

-- ============================================================================
-- Quest Location Retrieval
-- ============================================================================

function QM:GetQuestObjectiveLocations(questId)
    if not questId then return nil end
    if not self.databaseReady then return nil end

    local now = GetTime()

    -- Check cache with expiry
    if questLocationCache[questId] and questLocationCacheTime[questId] then
        if now - questLocationCacheTime[questId] < CACHE_EXPIRY then
            return questLocationCache[questId]
        end
    end

    -- Get from database
    local locations = QM.DB:GetQuestObjectiveLocations(questId)

    if locations and next(locations) then
        questLocationCache[questId] = locations
        questLocationCacheTime[questId] = now
    end

    return locations
end

-- Every place a quest can be handed in: the bundled database, else what
-- this client taught us (Modules\Discovery.lua) - a learned turn-in only,
-- never the pickup. Everything that needs a turn-in asks here: several
-- modules read the database directly and never saw a learned one, and
-- QuestTracker.lua had a second QM:GetQuestTurnInLocation without it that
-- replaced this one (QuestMasterCompanion by SushiCode found both).
function QM:GetQuestTurnInLocations(questId)
    if not questId or not QM.DB then return nil end
    -- Marked "Not here" and since handed in where the player found the NPC: there
    local found = self.FoundAfterNotHere and self:FoundAfterNotHere(questId, "turnIn")
    if found then return {found} end
    local locations = QM.DB:GetQuestTurnInLocations(questId)
    if not (locations and locations[1]) then
        local learned = QM.Discovery and QM.Discovery:GetTurnInLocation(questId)
        locations = learned and {learned} or nil
    end
    -- A quest ready to hand in: where the game says it is handed in, when
    -- that is nowhere near any place of ours (the database is from another
    -- version of the game; see QM:BlizzardQuestPoint)
    local quest = self.activeQuests and self.activeQuests[questId]
    local ready = quest and (quest.isComplete == 1 or quest.isComplete == true)
    if ready and self.BlizzardQuestPoint then
        local live = self:BlizzardQuestPoint(questId)
        -- The game's marker for the hand-in is where the NPC is: with it (Settings > Map > Follow the
        -- game's own markers) any place of ours more than 60 yards off is not followed
        local limit = self.FollowsGameMarkers and self:FollowsGameMarkers() and self.GAME_MARKER_DISAGREES or nil
        if live then return self:WithGamePoint(locations, live, limit) end
    end
    return locations
end

-- The game's own marker for a quest's NPC in place of ours. Following the game's markers
-- (Settings > Map) it wins on its own map however near ours is: ours was 10-20 yards off on
-- the Undercity stairs, and the world marker, the arrow and the tracker's distance went
-- there, not to the NPC the game's marker stands on (screenshots). Our places on other maps
-- stay. Otherwise ours stays unless every one is further from it than the limit.
function QM:WithGamePoint(places, live, limit)
    if not live then return places end
    if type(places) == "table" and self.FollowsGameMarkers and self:FollowsGameMarkers() then
        local point = {x = live.x, y = live.y, mapId = live.mapId, fromBlizzard = true}
        local merged, sameMap = {point}, false
        for _, place in ipairs(places) do
            if place.mapId == live.mapId then
                sameMap = true
                point.npcId = point.npcId or place.npcId
                point.objectId = point.objectId or place.objectId
                point.zoneId = point.zoneId or place.zoneId
            else
                merged[#merged + 1] = place
            end
        end
        if sameMap then return merged end
    end
    if self.PlacesAgreeWith and not self:PlacesAgreeWith(places, live, limit) then return {live} end
    return places
end

-- The one to go to: one on the player's map if there is one (a Tirisfal
-- quest handed in inside Undercity), else the nearest, else the first
function QM:GetQuestTurnInLocation(questId)
    local locations = self:GetQuestTurnInLocations(questId)
    if not locations then return nil end
    if #locations == 1 then return locations[1] end
    local playerMap = self.GetPlayerPosition and select(3, self:GetPlayerPosition())
    local best, bestDist, bestHere
    for _, loc in ipairs(locations) do
        local here = playerMap ~= nil and loc.mapId == playerMap
        local dist = self.GetDistanceToPoint and self:GetDistanceToPoint(loc.x, loc.y, loc.mapId) or math.huge
        if not best or (here and not bestHere) or (here == bestHere and dist < bestDist) then
            best, bestDist, bestHere = loc, dist, here
        end
    end
    return best
end

-- Where the player found a quest's NPC after marking the database's place "Not here"
-- (Guide:MarkNotHere, Discovery:WantsPlace). which: "start" or "turnIn".
function QM:FoundAfterNotHere(questId, which)
    if not (self.Guide and self.Guide.IsNotHere and self.Guide:IsNotHere(questId)) then return nil end
    local entry = self.Discovery and self.Discovery.GetQuest and self.Discovery:GetQuest(questId)
    local point = entry and entry[which]
    if type(point) ~= "table" or not (point.mapId and point.x and point.y) then return nil end
    return {x = point.x, y = point.y, mapId = point.mapId, npcId = point.npcId, learned = true}
end

function QM:GetQuestStartLocations(questId)
    if not questId then return nil end
    if not self.databaseReady then return nil end
    local found = self.FoundAfterNotHere and self:FoundAfterNotHere(questId, "start")
    if found then return {found} end

    local locations = QM.DB:GetQuestStartLocations(questId)
    if locations and #locations > 0 then
        -- Where the game's own marker says the quest is offered, when ours is not near it (the
        -- quest lines of the map the player was on: Discovery:ScanQuestLines)
        local live = QM.Discovery and QM.Discovery.GetGameStart and QM.Discovery:GetGameStart(questId)
        if live and QM.FollowsGameMarkers and QM:FollowsGameMarkers() and QM.PlacesAgreeWith then
            return QM:WithGamePoint(locations, live, QM.GAME_MARKER_DISAGREES)
        end
        return locations
    end

    -- Where the client said this quest can be picked up, or where it was picked
    -- up last time (see Modules\Discovery.lua)
    if QM.Discovery then
        local learned = QM.Discovery:GetStartLocation(questId)
        if learned then return {learned} end
    end

    return locations
end

function QM:GetNPCLocations(npcId)
    if not npcId then return nil end
    if not self.databaseReady then return nil end

    -- Check cache
    if npcLocationCache[npcId] then
        return npcLocationCache[npcId]
    end

    local locations = QM.DB:GetNPCSpawnLocations(npcId)

    if locations and #locations > 0 then
        npcLocationCache[npcId] = locations
    end

    return locations
end

function QM:GetObjectLocations(objectId)
    if not objectId then return nil end
    if not self.databaseReady then return nil end

    -- Check cache
    if objectLocationCache[objectId] then
        return objectLocationCache[objectId]
    end

    local locations = QM.DB:GetObjectSpawnLocations(objectId)

    if locations and #locations > 0 then
        objectLocationCache[objectId] = locations
    end

    return locations
end

function QM:GetItemSourceLocations(itemId)
    if not itemId then return nil end
    if not self.databaseReady then return nil end

    return QM.DB:GetItemSourceLocations(itemId)
end

-- ============================================================================
-- Quest Info Retrieval
-- ============================================================================

function QM:GetQuestInfo(questId)
    if not questId then return nil end
    if not self.databaseReady then return nil end

    return QM.DB:GetQuest(questId)
end

function QM:GetNPCInfo(npcId)
    if not npcId then return nil end
    if not self.databaseReady then return nil end

    return QM.DB:GetNPC(npcId)
end

function QM:GetObjectInfo(objectId)
    if not objectId then return nil end
    if not self.databaseReady then return nil end

    return QM.DB:GetObject(objectId)
end

function QM:GetItemInfo(itemId)
    if not itemId then return nil end
    if not self.databaseReady then return nil end

    return QM.DB:GetItem(itemId)
end

-- ============================================================================
-- Quest Chains
-- ============================================================================

-- Walk a quest chain to find where this quest sits in it.
-- Returns position, total, previousTitle, nextTitle - or nil when the quest is
-- not part of a chain. Depth is capped and visited quests are tracked so a
-- malformed database cannot spin forever.
local MAX_CHAIN_DEPTH = 25

function QM:GetQuestChainInfo(questId)
    if not questId or not self.databaseReady or not QM.DB then return nil end

    local quest = QM.DB:GetQuest(questId)
    if not quest then return nil end

    local visited = {[questId] = true}

    -- Walk backwards over prerequisites
    local before, prevTitle = 0, nil
    local cursor = quest
    for _ = 1, MAX_CHAIN_DEPTH do
        local pre = cursor.preQuests
        local preId = type(pre) == "table" and pre[1] or nil
        if not preId or visited[preId] then break end

        local preQuest = QM.DB:GetQuest(preId)
        if not preQuest then break end

        visited[preId] = true
        before = before + 1
        if before == 1 then prevTitle = preQuest.title end
        cursor = preQuest
    end

    -- Walk forwards over follow-ups
    local after, nextTitle = 0, nil
    cursor = quest
    for _ = 1, MAX_CHAIN_DEPTH do
        local nextId = cursor.chainQuest
        if type(nextId) == "table" then nextId = nextId[1] end
        if not nextId or visited[nextId] then break end

        local nextQuest = QM.DB:GetQuest(nextId)
        if not nextQuest then break end

        visited[nextId] = true
        after = after + 1
        if after == 1 then nextTitle = nextQuest.title end
        cursor = nextQuest
    end

    if before == 0 and after == 0 then return nil end

    return before + 1, before + after + 1, prevTitle, nextTitle
end

-- One line for a quest giver's tooltip (Questie's "next in chain"): where the quest stands in
-- its chain and what it leads to. nil for a quest of its own.
function QM:NextInChainText(questId)
    local pos, total, _, nextTitle = self:GetQuestChainInfo(questId)
    if not (pos and total and total > 1) then return nil end
    local L = self.L
    local text = string.format("%s %d / %d", L["QUEST_CHAIN"], pos, total)
    if nextTitle then text = text .. "  -  " .. L["CHAIN_NEXT"] .. ": " .. nextTitle end
    return text
end

-- ============================================================================
-- Zone Conversion
-- ============================================================================

function QM:ZoneToMapId(zoneId)
    if not zoneId then return nil end
    if not self.databaseReady then return zoneId end

    return QM.DB:GetZoneMapId(zoneId)
end

-- ============================================================================
-- Cache Management
-- ============================================================================

function QM:ClearLocationCache()
    wipe(questLocationCache)
    wipe(questLocationCacheTime)
    wipe(npcLocationCache)
    wipe(objectLocationCache)
end

function QM:ClearQuestCache(questId)
    questLocationCache[questId] = nil
    questLocationCacheTime[questId] = nil
end
