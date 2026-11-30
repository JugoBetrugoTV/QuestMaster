--[[
    QuestMaster - the dungeon journal (2.64.0)
    ------------------------------------------
    Every dungeon the database knows, on one page of the hub (Modules/Hub.lua):
    the level, the way to the entrance, its quests and how far the character
    is with them, its important enemies. Nothing new is stored: all of it comes
    from the data QuestMaster already carries, so it is as right as that data.

      quests    the quests whose zone is the dungeon (Questie's zoneOrSort), for
                this character's race and class
      enemies   creatures of the dungeon ranked rare elite or boss, and the
                elite creatures its quests send the player after
      level     the meeting stone's range, else what the elites' levels say
]]

local addonName, QM = ...

QM.DungeonJournal = QM.DungeonJournal or {}
local D = QM.DungeonJournal

local MAX_ENEMIES = 24

-- The areas of each dungeon, from the entrances table
local function AreasOf(DB, dungeon)
    local areas = {[dungeon.areaId] = true}
    local flavor = DB.dataFlavor or (QMData and QMData.dataFlavor)
    local set = QM.DungeonEntrances and QM.DungeonEntrances[flavor]
    local entry = set and set[dungeon.areaId]
    for _, alt in ipairs(entry and entry[2] or {}) do areas[alt] = true end
    return areas
end

local function StoneRanges()
    local ranges = {}
    for _, stone in pairs(QM.MeetingStones or {}) do
        if stone[1] and stone[2] then ranges[stone[1]] = stone[2] end
    end
    return ranges
end

-- Built once: goes through all quests and creatures, a thing to do when the page
-- is first opened and not at login.
function D:Index()
    if self.index then return self.index end
    local DB = QM.DB
    local out = {list = {}, byArea = {}}
    if not (DB and DB.DungeonIndex) then return out end
    local ranges = StoneRanges()
    local index = DB:DungeonIndex()
    for _, source in ipairs(index.list or {}) do
        if #(source.places or {}) > 0 then
            local dungeon = {areaId = source.areaId, name = source.name, places = source.places,
                range = ranges[source.name], quests = {}, enemies = {}, elites = 0}
            out.list[#out.list + 1] = dungeon
            for area in pairs(AreasOf(DB, dungeon)) do out.byArea[area] = dungeon end
        end
    end

    local QS = DB.questSchema or {}
    for questId, raw in pairs(DB.questData or {}) do
        local dungeon = out.byArea[raw[QS.qArea or 17]]
        if dungeon then dungeon.quests[#dungeon.quests + 1] = questId end
    end

    -- The creatures: rank 1 elite, 2 rare elite, 3 boss
    local keys = DB.npcKeys or {}
    local rankKey, zoneKey, nameKey = keys.rank or 6, keys.zoneID or 9, keys.name or 1
    local minKey, maxKey = keys.minLevel or 4, keys.maxLevel or 5
    local wanted = {}
    for npcId, row in pairs(DB.npcData or {}) do
        local dungeon = out.byArea[row[zoneKey]]
        local rank = tonumber(row[rankKey]) or 0
        if dungeon and rank >= 1 and rank <= 3 then
            dungeon.elites = dungeon.elites + 1
            local low, high = tonumber(row[minKey]), tonumber(row[maxKey])
            if low and low > 0 then dungeon.low = math.min(dungeon.low or low, low) end
            if high and high > 0 then dungeon.high = math.max(dungeon.high or high, high) end
            wanted[npcId] = {dungeon = dungeon, rank = rank, row = row}
        end
    end
    -- what its quests send one after counts as important, whatever its rank
    local noted = {}
    for _, dungeon in ipairs(out.list) do
        for _, questId in ipairs(dungeon.quests) do
            local quest = DB.GetQuest and DB:GetQuest(questId)
            if quest and QM.QuestCreatureIds then
                for _, npcId in ipairs(QM:QuestCreatureIds(quest) or {}) do noted[npcId] = true end
            end
        end
    end
    for npcId, entry in pairs(wanted) do
        if entry.rank >= 2 or noted[npcId] then
            local name = DB.NPCName and DB:NPCName(npcId, entry.row[nameKey]) or entry.row[nameKey]
            local list = entry.dungeon.enemies
            list[#list + 1] = {id = npcId, name = name, rank = entry.rank, level = tonumber(entry.row[maxKey])}
        end
    end
    for _, dungeon in ipairs(out.list) do
        table.sort(dungeon.enemies, function(a, b)
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
            return tostring(a.name) < tostring(b.name)
        end)
        for i = #dungeon.enemies, MAX_ENEMIES + 1, -1 do dungeon.enemies[i] = nil end
        -- the lowest level for the order of the list
        dungeon.sortLevel = tonumber((dungeon.range or ""):match("(%d+)")) or dungeon.low or 999
    end
    table.sort(out.list, function(a, b)
        if a.sortLevel ~= b.sortLevel then return a.sortLevel < b.sortLevel end
        return tostring(a.name) < tostring(b.name)
    end)
    self.index = out
    return out
end

function D:List() return self:Index().list end

function D:LevelText(dungeon)
    if dungeon.range then return dungeon.range end
    if dungeon.low and dungeon.high then
        if dungeon.low == dungeon.high then return tostring(dungeon.low) end
        return dungeon.low .. "-" .. dungeon.high
    end
    return nil
end

-- The state of a quest for this character
function D:QuestState(questId, raw)
    if QM.IsQuestCompleted and QM:IsQuestCompleted(questId) then return "done" end
    if QM.activeQuests and QM.activeQuests[questId] then return "log" end
    local level = UnitLevel and UnitLevel("player") or 1
    local reason = QM.QuestLockReason and QM:QuestLockReason(raw, level)
    if reason == "level" then return "level" end
    if reason == "prerequisite" then return "prerequisite" end
    return "open"
end

-- This character's quests of a dungeon: {id, title, level, state}, and how many are done
function D:Quests(dungeon)
    local DB = QM.DB
    local list, done = {}, 0
    local QS = DB and DB.questSchema or {}
    local _, classFile = nil, nil
    if UnitClass then _, classFile = UnitClass("player") end
    for _, questId in ipairs(dungeon.quests or {}) do
        local raw = DB and DB.questData and DB.questData[questId]
        if raw and (not QM.QuestSuitsPlayer or QM:QuestSuitsPlayer(raw, classFile)) then
            local state = self:QuestState(questId, raw)
            if state == "done" then done = done + 1 end
            local title = DB.QuestTitle and DB:QuestTitle(questId, raw[1]) or raw[1]
            list[#list + 1] = {id = questId, title = title, level = raw[QS.qSuggestedLvl or 5], state = state}
        end
    end
    table.sort(list, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return tostring(a.title) < tostring(b.title)
    end)
    return list, done
end

-- The arrow to the nearest entrance
function D:GoToEntrance(dungeon)
    if not (dungeon and QM.SetWaypoint) then return false end
    local best, bestDist
    for _, place in ipairs(dungeon.places or {}) do
        local dist = QM.GetDistanceToPoint and QM:GetDistanceToPoint(place.x, place.y, place.mapId)
        if not best or (dist and (not bestDist or dist < bestDist)) then best, bestDist = place, dist end
    end
    if not best then return false end
    QM:SetWaypoint(0, 0, best.x, best.y, best.mapId, dungeon.name, true)
    return true
end

-- The arrow to a quest: in the log its next step, else who gives it
function D:GoToQuest(questId, title)
    if QM.activeQuests and QM.activeQuests[questId] and QM.SetWaypointForQuest then
        QM:SetWaypointForQuest(questId, true)
        return true
    end
    local DB = QM.DB
    local places = DB and DB.GetQuestStartLocations and DB:GetQuestStartLocations(questId)
    local first = type(places) == "table" and places[1]
    if first and first.x and first.mapId and QM.SetWaypoint then
        QM:SetWaypoint(questId, 0, first.x, first.y, first.mapId, title, true)
        return true
    end
    return false
end
