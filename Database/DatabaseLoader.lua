--[[
================================================================================
    QuestMaster - Database Access Layer
    Unified Version (All-in-One)

    This module provides the runtime interface for accessing quest, creature,
    object, and item data. It handles:
    - Lazy loading of serialized data repositories
    - Schema-based field access for compact data arrays
    - Location resolution for quest objectives
    - Cross-reference lookups between data types

    Architecture Overview:
    ---------------------
    Data flows: CoreData Files → ParseSerializedData → DB Tables → Access Functions

    The QMData global namespace holds raw serialized strings from CoreData files.
    This loader parses them into indexed tables for O(1) access by ID.

    Memory Optimization:
    -------------------
    Data is stored in compact arrays using schema-defined indices rather than
    named keys. This reduces memory footprint by ~40% compared to full tables.

    Thread Safety:
    -------------
    All operations are synchronous. WoW's single-threaded Lua environment
    ensures no race conditions during data access.

    Copyright (c) 2024 QuestMaster Team
    Licensed under the GNU General Public License v3.0 or later (see LICENSE)
================================================================================
]]

local addonName, QM = ...

-- Create database namespace
QM.DB = QM.DB or {}
local DB = QM.DB

-- Loaded data tables
DB.quests = {}
DB.creatures = {}
DB.objects = {}
DB.items = {}

-- Result caches (avoid creating tables on every lookup)
local questCache = {}
local npcCache = {}
local objectCache = {}
local itemCache = {}
local npcSpawnCache = {}
local objectSpawnCache = {}
local itemSourceCache = {}
local questObjLocCache = {}
local questStartLocCache = {}
local questTurnInLocCache = {}

-- Every lookup stores its result table forever, so over a long session these
-- grow toward the size of the whole database. Each cache tracks its entry
-- count and clears itself once it passes the cap; a lookup miss is cheap
-- compared to holding tens of thousands of result tables.
local CACHE_LIMIT = 2000
local cacheCounts = {}

-- Store a value and clear the cache if it grew past the limit
local function CacheStore(cache, key, value, name)
    if cache[key] == nil then
        local n = (cacheCounts[name] or 0) + 1
        if n > CACHE_LIMIT then
            wipe(cache)
            n = 1
        end
        cacheCounts[name] = n
    end
    cache[key] = value
    return value
end

-- Invalidate all caches (call when data is reloaded)
-- Only the places (a phase or the Faire's place changed): what was drawn from them
function DB:InvalidateSpawnCaches()
    wipe(npcSpawnCache)
    wipe(objectSpawnCache)
    wipe(questObjLocCache)
    wipe(questStartLocCache)
    wipe(questTurnInLocCache)
end

function DB:InvalidateCaches()
    wipe(questCache)
    wipe(npcCache)
    wipe(objectCache)
    wipe(itemCache)
    wipe(npcSpawnCache)
    wipe(objectSpawnCache)
    wipe(itemSourceCache)
    wipe(questObjLocCache)
    wipe(questStartLocCache)
    wipe(questTurnInLocCache)
    wipe(cacheCounts)
end

-- Objective type constants
DB.OBJ_KILL = 1
DB.OBJ_ITEM = 2
DB.OBJ_OBJECT = 3
DB.OBJ_EVENT = 4
DB.OBJ_EXPLORE = 5

-- Zone ID to UI Map ID mapping.
-- Provided by Database\ZoneData.lua, which picks the table matching the running
-- client. These IDs differ per flavor (Classic-line vs MoP), so a shared table
-- pointed the arrow at the wrong zone for Outland/TBC starting areas.
DB.areaIdToUiMapId = (QMData and QMData.areaIdToUiMapId) or {}

-- Only filled on WoW Forever, where the numbering is not verified yet.
DB.areaIdToUiMapIdAlt = QMData and QMData.areaIdToUiMapIdAlt or nil

-- ============================================================================
-- Data Loading Functions
-- ============================================================================

local function ParseSerializedData(dataString)
    if not dataString then return nil end
    local func, err = loadstring(dataString)
    if func then
        local success, data = pcall(func)
        if success then
            return data
        end
    end
    return nil
end

-- Load quest data from serialized string
function DB:LoadQuestData(dataString)
    local data = ParseSerializedData(dataString)
    if data then
        self.quests = data
        self.questData = data  -- Alias for MapPins compatibility
        return true
    end
    return false
end

-- Load NPC/creature data from serialized string
function DB:LoadNpcData(dataString)
    local data = ParseSerializedData(dataString)
    if data then
        self.creatures = data
        self.npcData = data  -- Alias for MapPins compatibility
        return true
    end
    return false
end

-- Load game object data from serialized string
function DB:LoadObjectData(dataString)
    local data = ParseSerializedData(dataString)
    if data then
        self.objects = data
        self.objectData = data  -- Alias for MapPins compatibility
        return true
    end
    return false
end

-- Load item source data from serialized string
function DB:LoadItemData(dataString)
    local data = ParseSerializedData(dataString)
    if data then
        self.items = data
        self.itemData = data  -- Alias for MapPins compatibility
        return true
    end
    return false
end

-- ============================================================================
-- QuestieDB's Dynamic Corrections
-- ============================================================================

-- Who plays: faction ("Alliance", "Horde", "Neutral"), class and race the way
-- the game names them in English (UnitClass/UnitRace's second value: "WARRIOR", "Scourge")
function DB:PlayerKind()
    local function Second(fn)
        if not fn then return nil end
        local ok, _, value = pcall(fn, "player")
        return ok and type(value) == "string" and value or nil
    end
    local faction
    if UnitFactionGroup then
        local ok, value = pcall(UnitFactionGroup, "player")
        faction = ok and type(value) == "string" and value or nil
    end
    return faction, Second(UnitClass), Second(UnitRace)
end

-- Puts QuestieDB's Dynamic Corrections for this player on the data
-- (Database\<flavor>\DynamicFixes.lua, Tools\generate_dynamic_fixes.lua): what
-- QuestieDB changes only in the game, by faction, class and race - and on
-- Season of Discovery its own quests, NPCs, objects and items. In this order:
-- both factions', the faction's, the class's (both factions', the faction's),
-- the race's. An empty table is QuestieDB's "take this away": a number becomes
-- 0 (as the import writes a number QuestieDB leaves out), anything else nil.
-- A new entity is only made from a row that names it. Returns the rows changed.
local FIX_TABLES = {quests = "quests", npcs = "creatures", objects = "objects", items = "items"}
function DB:ApplyDynamicFixes(fixes, faction, class, race)
    if type(fixes) ~= "table" then return 0 end
    local changed = 0
    local function Put(set)
        if type(set) ~= "table" then return end
        for kind, tableName in pairs(FIX_TABLES) do
            local data = self[tableName]
            local rows = type(data) == "table" and type(set[kind]) == "string" and ParseSerializedData(set[kind])
            if type(rows) == "table" then
                for id, fields in pairs(rows) do
                    local row = data[id]
                    if row == nil and type(fields) == "table" and fields[1] ~= nil then
                        row = {}
                        data[id] = row
                    end
                    if type(row) == "table" and type(fields) == "table" then
                        for field, value in pairs(fields) do
                            if type(value) == "table" and next(value) == nil then
                                if type(row[field]) == "number" then row[field] = 0 else row[field] = nil end
                            else
                                row[field] = value
                            end
                        end
                        changed = changed + 1
                    end
                end
            end
        end
    end
    local shared = type(fixes.shared) == "table" and fixes.shared or {}
    local mine = faction and type(fixes[faction]) == "table" and fixes[faction] or {}
    Put(shared.base)
    Put(mine.base)
    if class then
        Put(shared.byClass and shared.byClass[class])
        Put(mine.byClass and mine.byClass[class])
    end
    if race then Put(mine.byRace and mine.byRace[race]) end
    return changed
end

-- ============================================================================
-- Schema Index Definitions
-- ============================================================================
-- These local tables map attribute names to array indices for efficient
-- data access. Indices match the schema defined in CoreData files.

--[[
    Quest Schema Indices
    --------------------
    Maps quest attributes to their position in quest data arrays.
    Used by GetQuest() and related functions for field extraction.
]]
local QS = {
    -- Core attributes
    qTitle = 1,              -- Display name
    qOrigin = 2,             -- Quest givers {npcs, objects, items}
    qDestination = 3,        -- Turn-in targets {npcs, objects}
    qMinLvl = 4,             -- Minimum level
    qSuggestedLvl = 5,       -- Suggested level
    qRaceFilter = 6,         -- Race restriction bitmask
    qClassFilter = 7,        -- Class restriction bitmask

    -- Content
    qDescription = 8,        -- Objective text array
    qCompletionTrigger = 9,  -- Auto-complete data
    qGoals = 10,             -- Objectives data

    -- Quest items & chain
    qStartItem = 11,         -- Starting item ID
    qPrereqAll = 12,         -- Required quests (all)
    qPrereqAny = 13,         -- Required quests (any)
    qFollowUp = 14,          -- Child quests
    qRelated = 15,           -- Group quests
    qMutuallyExclusive = 16, -- Exclusive quests

    -- Location & requirements
    qArea = 17,              -- Zone/category ID
    qSkillReq = 18,          -- Skill requirement
    qMinReputation = 19,     -- Min reputation
    qMaxReputation = 20,     -- Max reputation
    qRequiredItems = 21,     -- Non-objective items

    -- Flags & chain
    qChainNext = 22,         -- Next in chain
    qFlags = 23,             -- Quest flags
    qSpecialFlags = 24,      -- Special flags
    qParentId = 25,          -- Parent quest

    -- Rewards
    qRepReward = 26,         -- Reputation rewards
    qBonusGoals = 27,        -- Hidden objectives

    -- From QuestieDB (imported 2026-10-03, Tools/import_questiedb.lua)
    qBreadcrumbFor = 28,     -- The quest this optional breadcrumb leads to
    qBreadcrumbs = 29,       -- Breadcrumb quests leading to this one
    qRequiredSpell = 30,     -- Spell the character must know
    qRequiredSpec = 31,      -- Profession or specialisation requirement
    qMaxLvl = 32,            -- Highest level at which it is offered
    qAvailableUntil = 33,    -- Offered until this quest is completed
    qAvailableWith = 34,     -- Offered once this quest is active or completed
    qRequiredRanks = 35,     -- Alternative profession ranks
    qDisabledBy = 36,        -- Not offered while this quest is active
}

--[[
    Creature Schema Indices
    -----------------------
    Maps creature/NPC attributes to array positions.
]]
local CS = {
    cName = 1,               -- Display name
    cHpMin = 2,              -- Min level health
    cHpMax = 3,              -- Max level health
    cLvlMin = 4,             -- Min level
    cLvlMax = 5,             -- Max level
    cRank = 6,               -- Creature rank
    cLocations = 7,          -- Spawn locations
    cPatrol = 8,             -- Patrol waypoints
    cPrimaryZone = 9,        -- Primary zone
    cQuestsOffered = 10,     -- Quests started
    cQuestsCompleted = 11,   -- Quests ended
    cFaction = 12,           -- Faction ID
    cFriendlyTo = 13,        -- Faction friendliness
    cTitle = 14,             -- NPC title
    cNpcType = 15,           -- NPC flags
}

--[[
    World Object Schema Indices
    ---------------------------
    Maps interactive object attributes to array positions.
]]
local OS = {
    oName = 1,               -- Display name
    oQuestsOffered = 2,      -- Quests started
    oQuestsCompleted = 3,    -- Quests ended
    oLocations = 4,          -- Spawn locations
    oPrimaryZone = 5,        -- Primary zone
    oFaction = 6,            -- Faction restriction
    oMovementPath = 7,       -- Mobile object path
}

--[[
    Item Source Schema Indices
    --------------------------
    Maps item source attributes to array positions.
]]
local IS = {
    iName = 1,               -- Display name
    iDroppedBy = 2,          -- NPC drop sources
    iGatheredFrom = 3,       -- Object sources
    iContainedIn = 4,        -- Container sources
    iStartsQuest = 5,        -- Quest started by item
    iRewardedFrom = 6,       -- Quest rewards
    iFlags = 7,              -- Item flags
    iFoodCategory = 8,       -- Food type
    iLevel = 9,              -- Item level
    iReqLevel = 10,          -- Required level
    iAmmoClass = 11,         -- Ammo type
    iCategory = 12,          -- Item class
    iSubCategory = 13,       -- Item subclass
    iSoldBy = 14,            -- Vendor NPCs
    iQuestRelation = 15,     -- Related quests
}

-- Export schema references for module compatibility
DB.questSchema = QS
DB.creatureSchema = CS
DB.objectSchema = OS
DB.itemSchema = IS

-- Legacy field name aliases for module compatibility
-- These map old field names to new schema indices
local legacyQuestKeys = {
    name = 1, startedBy = 2, finishedBy = 3, requiredLevel = 4, questLevel = 5,
    requiredRaces = 6, requiredClasses = 7, objectivesText = 8, triggerEnd = 9,
    objectives = 10, sourceItemId = 11, preQuestGroup = 12, preQuestSingle = 13,
    childQuests = 14, inGroupWith = 15, exclusiveTo = 16, zoneOrSort = 17,
    requiredSkill = 18, requiredMinRep = 19, requiredMaxRep = 20,
    requiredSourceItems = 21, nextQuestInChain = 22, questFlags = 23,
    specialFlags = 24, parentQuest = 25, reputationReward = 26, extraObjectives = 27,
}

local legacyCreatureKeys = {
    name = 1, minLevelHealth = 2, maxLevelHealth = 3, minLevel = 4, maxLevel = 5,
    rank = 6, spawns = 7, waypoints = 8, zoneID = 9, questStarts = 10,
    questEnds = 11, factionID = 12, friendlyToFaction = 13, subName = 14, npcFlags = 15,
}

local legacyObjectKeys = {
    name = 1, questStarts = 2, questEnds = 3, spawns = 4, zoneID = 5,
    factionID = 6, waypoints = 7,
}

local legacyItemKeys = {
    name = 1, npcDrops = 2, objectDrops = 3, itemDrops = 4, startQuest = 5,
    questRewards = 6, flags = 7, foodType = 8, itemLevel = 9, requiredLevel = 10,
    ammoType = 11, class = 12, subClass = 13, vendors = 14, relatedQuests = 15,
}

-- Merge legacy keys with new schema for full compatibility
for k, v in pairs(legacyQuestKeys) do QS[k] = v end
for k, v in pairs(legacyCreatureKeys) do CS[k] = v end
for k, v in pairs(legacyObjectKeys) do OS[k] = v end
for k, v in pairs(legacyItemKeys) do IS[k] = v end

-- Export for external module access
DB.questKeys = QS
DB.npcKeys = CS
DB.objectKeys = OS
DB.itemKeys = IS

-- Descriptive aliases for the schema indices.
-- The modules address these fields by plain names (questKeys.name,
-- npcKeys.spawns, ...) while the schema itself uses prefixed ones (qTitle,
-- cLocations, ...). Without these aliases every such lookup resolved to nil,
-- which silently disabled whole features - the available-quest ("!") scan for
-- example aborted immediately because npcKeys.questStarts was nil, so those
-- pins never appeared on the map at all.
QS.name = QS.qTitle
QS.title = QS.qTitle
QS.requiredLevel = QS.qMinLvl
QS.questLevel = QS.qSuggestedLvl
QS.requiredRaces = QS.qRaceFilter
QS.requiredClasses = QS.qClassFilter
QS.objectives = QS.qGoals
QS.zone = QS.qArea
QS.preQuestAll = QS.qPrereqAll
QS.preQuestAny = QS.qPrereqAny
QS.exclusiveTo = QS.qMutuallyExclusive
QS.requiredSkill = QS.qSkillReq
QS.requiredMinRep = QS.qMinReputation
QS.requiredMaxRep = QS.qMaxReputation
QS.nextQuest = QS.qChainNext
QS.startedBy = QS.qOrigin
QS.finishedBy = QS.qDestination

CS.name = CS.cName
CS.spawns = CS.cLocations
CS.questStarts = CS.cQuestsOffered
CS.questEnds = CS.cQuestsCompleted
CS.friendlyToFaction = CS.cFriendlyTo
CS.rank = CS.cRank
CS.minLevel = CS.cLvlMin
CS.maxLevel = CS.cLvlMax

OS.name = OS.oName
OS.spawns = OS.oLocations
OS.questStarts = OS.oQuestsOffered
OS.questEnds = OS.oQuestsCompleted

IS.name = IS.iName
IS.droppedBy = IS.iDroppedBy
IS.gatheredFrom = IS.iGatheredFrom

-- ============================================================================
-- Data Access Functions
-- ============================================================================

-- ============================================================================
-- Names in the client's language
-- ============================================================================
-- The database is English. A language pack (QuestMaster_L10n_<locale>,
-- loaded by Modules\DataLocale.lua on that client only) brings quest titles
-- and objective texts, NPC names and subtitles, item and object names in the
-- client's language; they take the place of the English ones wherever a name
-- is shown. The English ones stay at hand (englishTitle, englishName,
-- englishSubName): the services on the map tell a vendor from a trainer by
-- its English subtitle.

DB.l10n = nil

function DB:SetLocalization(data, locale)
    if type(data) ~= "table" then data, locale = nil, nil end
    self.l10n = data
    self.l10nLocale = locale
    self:InvalidateCaches()
end

-- True when names come in the client's language
function DB:IsLocalized()
    return self.l10n ~= nil
end

local function L10nRow(kind, id)
    local data = DB.l10n
    local rows = data and data[kind]
    return rows and id and rows[id]
end

function DB:QuestTitle(questId, english)
    local row = L10nRow("quests", questId)
    return (row and row[1]) or english
end

function DB:NPCName(npcId, english)
    local row = L10nRow("npcs", npcId)
    return (row and row[1]) or english
end

function DB:NPCSubName(npcId, english)
    local row = L10nRow("npcs", npcId)
    if row and row[1] ~= nil then return row[2] end   -- translated: its subtitle, or none
    return english
end

function DB:ItemName(itemId, english)
    return L10nRow("items", itemId) or english
end

function DB:ObjectName(objectId, english)
    return L10nRow("objects", objectId) or english
end

-- Items and NPCs by (part of) their name, for the Route Studio's pickers: the client's language
-- and the English name. {{id, name}, ...}, the shortest names first, at most `limit`.
local function SearchByName(self, rows, nameOf, term, limit)
    local results = {}
    if type(term) ~= "string" or not rows then return results end
    term = term:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #term < 2 then return results end
    local asId = tonumber(term)
    for id, row in pairs(rows) do
        local english = type(row) == "table" and row[1] or nil
        local shown = nameOf(self, id, english)
        local match = (asId and id == asId)
            or (type(shown) == "string" and shown:lower():find(term, 1, true))
            or (type(english) == "string" and english:lower():find(term, 1, true))
        if match then results[#results + 1] = {id = id, name = shown or english or ("#" .. id)} end
    end
    table.sort(results, function(a, b)
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.id < b.id
    end)
    while #results > (limit or 15) do table.remove(results) end
    return results
end

function DB:SearchItems(term, limit)
    return SearchByName(self, self.items, self.ItemName, term, limit)
end

function DB:SearchNPCs(term, limit)
    return SearchByName(self, self.creatures, self.NPCName, term, limit)
end

-- Objects by the name the client shows (a world object's tooltip carries no ID, Questie finds it
-- the same way). Built once, when first asked: name -> {objectId, ...}
function DB:ObjectIdsByName(name)
    if type(name) ~= "string" or name == "" or not self.objects then return nil end
    if not self.objectsByName then
        local index = {}
        for objectId, o in pairs(self.objects) do
            local shown = self:ObjectName(objectId, o[OS.oName])
            if type(shown) == "string" then
                index[shown] = index[shown] or {}
                table.insert(index[shown], objectId)
            end
        end
        for _, ids in pairs(index) do table.sort(ids) end
        self.objectsByName = index
    end
    return self.objectsByName[name]
end

--[[
    GetQuest(questId)
    -----------------
    Retrieves parsed quest data by ID. Returns nil if not found.
    Result includes resolved origin/destination structures for easy access.
]]
function DB:GetQuest(questId)
    if not questId or not self.quests then return nil end

    local cached = questCache[questId]
    if cached then return cached end

    local q = self.quests[questId]
    if not q then return nil end

    -- Parse quest origin (givers)
    local questOrigin = nil
    if q[QS.qOrigin] then
        questOrigin = {
            npcs = q[QS.qOrigin][1],
            objects = q[QS.qOrigin][2],
            items = q[QS.qOrigin][3],
        }
    end

    -- Parse quest destination (turn-in)
    local questDestination = nil
    if q[QS.qDestination] then
        questDestination = {
            npcs = q[QS.qDestination][1],
            objects = q[QS.qDestination][2],
        }
    end

    local goals = q[QS.qGoals]

    local local10n = L10nRow("quests", questId)
    local title = (local10n and local10n[1]) or q[QS.qTitle]
    local description = q[QS.qDescription] and q[QS.qDescription][1]
    if local10n and local10n[2] and local10n[2][1] then description = local10n[2][1] end

    local result = {
        id = questId,
        name = title,
        title = title,
        englishTitle = q[QS.qTitle],
        minLevel = q[QS.qMinLvl],
        questLevel = q[QS.qSuggestedLvl],
        zone = q[QS.qArea],
        description = description,
        objectives = goals,
        starters = questOrigin,
        enders = questDestination,
        preQuests = q[QS.qPrereqAny],
        chainQuest = q[QS.qChainNext],
        requiredRaces = q[QS.qRaceFilter],
        requiredClasses = q[QS.qClassFilter],
        triggerEnd = q[QS.qCompletionTrigger],
        -- The item the quest hands out (a sampling tube, a totem to plant...)
        -- and any other item it needs that is not an objective. The tracker
        -- uses them for the quest item button on clients whose quest log does
        -- not report one.
        startItem = q[QS.qStartItem],
        requiredItems = q[QS.qRequiredItems],
    }

    CacheStore(questCache, questId, result, "quest")
    return result
end

--[[
    GetNPC(npcId)
    -------------
    Retrieves parsed creature/NPC data by ID. Returns nil if not found.
    Includes spawn locations and quest associations.
]]
function DB:GetNPC(npcId)
    if not npcId or not self.creatures then return nil end

    local cached = npcCache[npcId]
    if cached then return cached end

    local c = self.creatures[npcId]
    if not c then return nil end

    local result = {
        id = npcId,
        name = self:NPCName(npcId, c[CS.cName]),
        englishName = c[CS.cName],
        englishSubName = c[CS.cTitle],
        minLevel = c[CS.cLvlMin],
        maxLevel = c[CS.cLvlMax],
        rank = c[CS.cRank],
        faction = c[CS.cFaction],
        -- a place corrected for this client (Database\Forever\NotHere.lua), the Darkmoon
        -- Faire's place this month (DB:DarkmoonSpawns), else the database's
        spawns = self:NpcSpawns(npcId, c[CS.cLocations]),
        waypoints = c[CS.cPatrol],
        zoneID = c[CS.cPrimaryZone],
        questsGiven = c[CS.cQuestsOffered],
        questsEnded = c[CS.cQuestsCompleted],
        friendlyTo = c[CS.cFriendlyTo],
        subName = self:NPCSubName(npcId, c[CS.cTitle]),
    }

    CacheStore(npcCache, npcId, result, "npc")
    return result
end

--[[
    GetObject(objectId)
    -------------------
    Retrieves parsed world object data by ID. Returns nil if not found.
    Used for quest-related objects, gathering nodes, etc.
]]
function DB:GetObject(objectId)
    if not objectId or not self.objects then return nil end

    local cached = objectCache[objectId]
    if cached then return cached end

    local o = self.objects[objectId]
    if not o then return nil end

    local result = {
        id = objectId,
        name = self:ObjectName(objectId, o[OS.oName]),
        englishName = o[OS.oName],
        spawns = o[OS.oLocations],
        zoneID = o[OS.oPrimaryZone],
        questsStarted = o[OS.oQuestsOffered],
        questsEnded = o[OS.oQuestsCompleted],
    }

    CacheStore(objectCache, objectId, result, "object")
    return result
end

--[[
    GetItem(itemId)
    ---------------
    Retrieves item source data by ID. Returns nil if not found.
    Includes drop sources, vendors, and quest associations.
]]
function DB:GetItem(itemId)
    if not itemId or not self.items then return nil end

    local cached = itemCache[itemId]
    if cached then return cached end

    local i = self.items[itemId]
    if not i then return nil end

    local result = {
        id = itemId,
        name = self:ItemName(itemId, i[IS.iName]),
        englishName = i[IS.iName],
        droppedBy = i[IS.iDroppedBy],
        gatheredFrom = i[IS.iGatheredFrom],
        vendors = i[IS.iSoldBy],
        relatedQuests = i[IS.iQuestRelation],
        startQuest = i[IS.iStartsQuest],
    }

    CacheStore(itemCache, itemId, result, "item")
    return result
end

-- Resolve a spawn AreaID to a UiMapID.
-- Returns nil when unknown (Questie does the same): callers skip those spawns.
-- The old "or areaId" fallback handed an AreaID to HereBeDragons as if it were
-- a UiMapID, which silently produced coordinates for a completely different
-- map - the arrow then pointed into the void.
-- WoW Forever is a client line that cannot be verified offline. It is built on
-- the Vanilla branch, so its UiMapIDs are expected to match Classic Era - but if
-- a zone did not line up, every waypoint in it would silently vanish. On that
-- client only, each ID is checked against the client's own map list once and the
-- alternate (retail-numbered) table is tried before giving up. The outcome is
-- cached per AreaID, so this costs one lookup per zone and nothing at all on the
-- clients whose numbering we do know.
local foreverMapCache = QM.isForever and {} or nil

local function ClientKnowsMap(uiMapId)
    if not (uiMapId and uiMapId > 0) then return false end
    if not (C_Map and C_Map.GetMapInfo) then return true end
    local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
    return ok and info ~= nil
end

function DB:GetZoneMapId(areaId)
    if not areaId then return nil end

    -- Never index this blind: it is filled from Database\ZoneData.lua, and this
    -- runs inside the tracker update loop, so a missing file would spam
    -- thousands of errors instead of failing once.
    local map = self.areaIdToUiMapId
    if type(map) ~= "table" then
        self.areaIdToUiMapId = {}
        self.zoneDataMissing = true
        return nil
    end

    local uiMapId = map[areaId]

    if foreverMapCache then
        local cached = foreverMapCache[areaId]
        if cached ~= nil then
            return cached or nil
        end

        local resolved
        if ClientKnowsMap(uiMapId) then
            resolved = uiMapId
        else
            local alt = self.areaIdToUiMapIdAlt
            alt = (type(alt) == "table") and alt[areaId] or nil
            if ClientKnowsMap(alt) then
                resolved = alt
            elseif ClientKnowsMap(areaId) then
                resolved = areaId
            end
        end

        foreverMapCache[areaId] = resolved or false
        return resolved
    end

    if uiMapId and uiMapId > 0 then
        return uiMapId
    end

    -- Some entries already store a real UiMapID. Accept that only when the
    -- client confirms the map exists, never blindly.
    if C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(areaId) then
        return areaId
    end

    return nil
end

-- ============================================================================
-- Location Helper Functions
-- ============================================================================

-- WoW Forever redrew four zone maps: the same place has other map
-- percentages there than in Classic Era, whose coordinates this database
-- holds. Mulgore, for one, would put every quest giver and mob noticeably off.
-- AreaID -> scaleX, offsetX, scaleY, offsetY (percent in, percent out).
-- The numbers are facts about the two clients' map bounds (DBC 1.15.9.69722
-- -> 1.60.1.69893), as measured by the Questie project's dbc-coordinates
-- tool and published in QuestieDB's eraToForever.lua. Every other zone
-- is unchanged.
DB.FOREVER_MAP_TRANSFORMS = {
    [215]  = {0.8348002068275978, 7.007453108736848, 0.8349418225477033, 13.15387327724201},     -- Mulgore
    [139]  = {0.8997577709204458, -1.6464926382438023, 0.9004358590984077, -3.7790494664060477}, -- Eastern Plaguelands
    [44]   = {0.9999996626080551, -5.086374584221827, 1.0, 0.0},                                 -- Redridge Mountains
    [1519] = {0.7736792385183993, 19.680449646264936, 0.773826866980289, 24.433287807510073},   -- Stormwind City
}

-- A database point (percent) as a 0-1 map fraction on this client's map.
-- Only Classic Era percentages are turned: WoW Forever's own data
-- (Database\Forever, QuestieDB's Forever store) is in Forever's percentages
-- already - QuestieDB turned it, 744 of the 746 NPCs of these four zones
-- equal the Classic point turned - so turning it again put quest givers and
-- mobs there off. Turned are the Classic data, when Forever's is not loaded,
-- and the dungeon entrances (era = true: Database\DungeonEntrances.lua holds
-- Classic Era percent). Instance sentinels (-1, -1) pass through.
function DB:MapPoint(zoneId, x, y, era)
    if QM.isForever and x ~= -1 and (era or not (QMData and QMData.hasForeverData)) then
        local t = self.FOREVER_MAP_TRANSFORMS[zoneId]
        if t then x, y = x * t[1] + t[2], y * t[3] + t[4] end
    end
    return x / 100, y / 100
end

-- ============================================================================
-- Dungeon entrances
-- ============================================================================
-- A creature or object inside a dungeon has no place on the map outside: its
-- zone is the dungeon (or one of the quest areas of it), its coordinates are
-- the instance sentinel (-1, -1) or lie on the dungeon's own map. The arrow
-- and the world map can only use what is on a map they can see, so such a
-- spawn stands at the dungeon's entrance instead (as the Questie project
-- places them). The entrances are in Database\DungeonEntrances.lua, from
-- Questie's data; this code is QuestMaster's own.

-- The dungeons of this data flavor, by area and by quest area
function DB:DungeonIndex()
    if self.dungeonIndex then return self.dungeonIndex end
    local index = {byArea = {}, list = {}}
    local flavor = self.dataFlavor or (QMData and QMData.dataFlavor)
    local set = QM.DungeonEntrances and QM.DungeonEntrances[flavor]
    if type(set) == "table" then
        local letter = (UnitFactionGroup and UnitFactionGroup("player") == "Horde") and "H" or "A"
        for areaId, entry in pairs(set) do
            local places = {}
            for _, loc in ipairs(entry[4] or {}) do
                if not loc[4] or loc[4] == letter then
                    local mapId = self:GetZoneMapId(loc[1])
                    if mapId then
                        local x, y = self:MapPoint(loc[1], loc[2], loc[3], true)
                        places[#places + 1] = {x = x, y = y, mapId = mapId, zoneId = loc[1]}
                    end
                end
            end
            local dungeon = {areaId = areaId, name = entry[1], places = places}
            index.list[#index.list + 1] = dungeon
            index.byArea[areaId] = dungeon
        end
        for areaId, entry in pairs(set) do
            for _, alt in ipairs(entry[2] or {}) do
                if not index.byArea[alt] then index.byArea[alt] = index.byArea[areaId] end
            end
        end
        table.sort(index.list, function(a, b) return a.areaId < b.areaId end)
    end
    self.dungeonIndex = index
    return index
end

-- The dungeon with entrances on a visible map that an area belongs to, or nil
function DB:DungeonOfArea(areaId)
    local dungeon = areaId and self:DungeonIndex().byArea[areaId]
    if dungeon and #dungeon.places > 0 then return dungeon end
    return nil
end

-- Add the entrance(s) of a dungeon to a list of places
local function AddEntrances(locations, dungeon, extra)
    for _, place in ipairs(dungeon.places) do
        local loc = {
            x = place.x, y = place.y, mapId = place.mapId, zoneId = place.zoneId,
            inDungeon = dungeon.name, dungeonAreaId = dungeon.areaId,
        }
        for k, v in pairs(extra or {}) do loc[k] = v end
        locations[#locations + 1] = loc
    end
end

-- ============================================================================
-- Darkmoon Faire places, phases
-- ============================================================================

-- The Faire's people where the Faire is this month (Questie's policy rows,
-- Database\<version>\Darkmoon.lua); nil outside the Faire, for anyone else,
-- and on WoW Forever (Questie keeps them off there too)
function DB:DarkmoonSpawns(npcId)
    local sets = QMData and QMData.darkmoonSpawns
    if type(sets) ~= "table" or QM.isForever then return nil end
    local known = false
    for _, set in pairs(sets) do if set[npcId] then known = true break end end
    if not known then return nil end
    local place = QM.Events and QM.Events.DarkmoonFaire and date and QM.Events:DarkmoonFaire(date("*t"))
    if place ~= self.darkmoonPlace then
        self.darkmoonPlace = place
        self:InvalidateSpawnCaches()
    end
    local set = place and sets[place]
    return set and set[npcId] or nil
end

-- An NPC's places: a fix for this client, the Faire's place, the database's
function DB:NpcSpawns(npcId, raw)
    return (self.spawnFixes and self.spawnFixes[npcId]) or self:DarkmoonSpawns(npcId) or raw
end

-- The MoP data's phases ({x, y, phase}): is the phase one this character sees?
-- Questie's rules (Database\MoP\Phasing.lua) with QuestMaster's quest log and
-- completed quests. No phase, no rules, switched off (Settings > Map): seen.
local completedProxy = setmetatable({}, {__index = function(_, id)
    return (QM.IsQuestCompleted and QM:IsQuestCompleted(id)) or nil
end})
local logProxy = setmetatable({}, {__index = function(_, id)
    local quest = QM.activeQuests and QM.activeQuests[id]
    if not quest then return nil end
    return {isComplete = (quest.isComplete == 1 or quest.isComplete == true) and 1 or 0}
end})
DB.phaseCompleted, DB.phaseLog = completedProxy, logProxy

function DB:PhaseVisible(phase)
    if phase == nil then return true end
    local P = QMData and QMData.phasing
    if type(P) ~= "table" or type(P.IsSpawnVisible) ~= "function" then return true end
    local map = QM.db and QM.db.profile and QM.db.profile.map
    if map and map.phasing == false then return true end
    if not P.qmReady then
        P.QuestLog = function() return logProxy end
        P.Complete = function() return completedProxy end
        if P.Initialize then pcall(P.Initialize) end
        P.qmReady = true
    end
    local ok, visible = pcall(P.IsSpawnVisible, phase)
    return (not ok) or visible ~= false
end

-- A quest taken, handed in or finished: phases may change - the places drawn
-- from them are worked out again (at most twice a second)
if QMData and QMData.phasing and CreateFrame then
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    -- The quest log's state that phases read: which quests, which finished. The
    -- log updates often; only a change of that is worth new places.
    local function LogState()
        local ids = {}
        for id, quest in pairs(QM.activeQuests or {}) do
            ids[#ids + 1] = tostring(id) .. ((quest.isComplete == 1 or quest.isComplete == true) and "+" or "")
        end
        table.sort(ids)
        return table.concat(ids, ",")
    end
    DB.PhaseLogState = LogState
    frame:SetScript("OnEvent", function(_, event)
        if event == "QUEST_LOG_UPDATE" then
            local state = LogState()
            if state == DB.phaseLogState then return end
            DB.phaseLogState = state
        end
        if DB.phaseWait then return end
        DB.phaseWait = true
        local function Settle()
            DB.phaseWait = false
            DB:InvalidateSpawnCaches()
        end
        if C_Timer and C_Timer.After then C_Timer.After(0.5, Settle) else Settle() end
    end)
end

-- The places of one spawn zone: an ordinary map point, or - inside a dungeon
-- - its entrance. Without an entrance nothing changes. A point of a phase the
-- character does not see is left out (DB:PhaseVisible).
function DB:SpawnZonePlaces(locations, zoneId, coords, extra)
    local mapId = self:GetZoneMapId(zoneId)
    local dungeon = self:DungeonOfArea(zoneId)
    local entrancesAdded = false
    for _, coord in ipairs(coords) do
        if coord[1] and coord[2] and self:PhaseVisible(coord[3]) then
            local inside = dungeon and (coord[1] == -1 or not mapId)
            if inside then
                if not entrancesAdded then
                    AddEntrances(locations, dungeon, extra)
                    entrancesAdded = true
                end
            elseif mapId then
                local px, py = self:MapPoint(zoneId, coord[1], coord[2])
                local loc = {x = px, y = py, mapId = mapId, zoneId = zoneId}
                for k, v in pairs(extra or {}) do loc[k] = v end
                locations[#locations + 1] = loc
            end
        end
    end
end

function DB:GetNPCSpawnLocations(npcId)
    local cached = npcSpawnCache[npcId]
    if cached ~= nil then return cached end

    local npc = self:GetNPC(npcId)
    -- Not in the game (any more): nothing points there
    if not npc or not npc.spawns or (self.blacklist and self.blacklist.npcs[npcId]) then
        CacheStore(npcSpawnCache, npcId, false, "npcSpawn")
        return nil
    end

    local locations = {}
    for zoneId, coords in pairs(npc.spawns) do
        if coords then self:SpawnZonePlaces(locations, zoneId, coords, {npcId = npcId}) end
    end

    local result = #locations > 0 and locations or nil
    CacheStore(npcSpawnCache, npcId, result or false, "npcSpawn")
    return result
end

function DB:GetObjectSpawnLocations(objectId)
    local cached = objectSpawnCache[objectId]
    if cached ~= nil then return cached end

    local obj = self:GetObject(objectId)
    if not obj or not obj.spawns then
        CacheStore(objectSpawnCache, objectId, false, "objSpawn")
        return nil
    end

    local locations = {}
    for zoneId, coords in pairs(obj.spawns) do
        if coords then self:SpawnZonePlaces(locations, zoneId, coords) end
    end

    local result = #locations > 0 and locations or nil
    CacheStore(objectSpawnCache, objectId, result or false, "objSpawn")
    return result
end

function DB:GetItemSourceLocations(itemId)
    local cached = itemSourceCache[itemId]
    if cached ~= nil then return cached end

    local item = self:GetItem(itemId)
    if not item then
        CacheStore(itemSourceCache, itemId, false, "itemSrc")
        return nil
    end

    local locations = {}

    -- From NPC drops - unless half the world drops it (light leather, a
    -- healing potion): then the map would fill with every beast in the zone
    if item.droppedBy and not (self.blacklist and self.blacklist.items[itemId]) then
        -- Not the ones that drop it far less often than the best (Gnoll
        -- Paw: 50% from one gnoll, 2.9% from another)
        for _, npcId in ipairs(self:WorthwhileDroppers(itemId, item.droppedBy)) do
            local npcLocations = self:GetNPCSpawnLocations(npcId)
            if npcLocations then
                for _, loc in ipairs(npcLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    -- From object gathering
    if item.gatheredFrom then
        for _, objectId in ipairs(item.gatheredFrom) do
            local objLocations = self:GetObjectSpawnLocations(objectId)
            if objLocations then
                for _, loc in ipairs(objLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    local result = #locations > 0 and locations or nil
    CacheStore(itemSourceCache, itemId, result or false, "itemSrc")
    return result
end

-- ============================================================================
-- Quest Location Functions
-- ============================================================================

function DB:GetQuestObjectiveLocations(questId)
    local cached = questObjLocCache[questId]
    if cached then return cached end

    local quest = self:GetQuest(questId)
    if not quest then
        CacheStore(questObjLocCache, questId, {}, "questObjLoc")
        return {}
    end

    local locations = {}
    local objIndex = 1
    local objectives = quest.objectives

    if objectives then
        -- Process creature objectives (objectives[1])
        if objectives[1] then
            for _, obj in ipairs(objectives[1]) do
                local creatureId = obj[1]
                if creatureId then
                    locations[objIndex] = self:GetNPCSpawnLocations(creatureId) or {}
                    objIndex = objIndex + 1
                end
            end
        end

        -- Process object objectives (objectives[2])
        if objectives[2] then
            for _, obj in ipairs(objectives[2]) do
                local objectId = obj[1]
                if objectId then
                    locations[objIndex] = self:GetObjectSpawnLocations(objectId) or {}
                    objIndex = objIndex + 1
                end
            end
        end

        -- Process item objectives (objectives[3])
        if objectives[3] then
            for _, obj in ipairs(objectives[3]) do
                local itemId = obj[1]
                if itemId then
                    local places = self:GetItemSourceLocations(itemId) or {}
                    -- 3.15.0: an item no one drops, made from others (Elemental Bracers: the Divined
                    -- Scroll from the Intact Elemental Bracers - Wraith12: the focus would not hold, the
                    -- arrow had nowhere to go): where the quest's other required items come from
                    if #places == 0 then
                        local raw = self.quests and self.quests[questId]
                        local needed = raw and raw[QS.qRequiredItems]
                        if type(needed) == "table" then
                            local merged = {}
                            for _, other in ipairs(needed) do
                                if type(other) == "number" and other ~= itemId then
                                    for _, loc in ipairs(self:GetItemSourceLocations(other) or {}) do merged[#merged + 1] = loc end
                                end
                            end
                            if #merged > 0 then places = merged end
                        end
                    end
                    locations[objIndex] = places
                    objIndex = objIndex + 1
                end
            end
        end
    end

    -- Fallback: check triggerEnd/completionTrigger for exploration quests
    -- Format: {triggerText, {[zoneId] = {{x,y}, ...}}}
    if objIndex == 1 then
        local rawQuest = self.quests[questId]
        local trigger = rawQuest and rawQuest[QS.qCompletionTrigger]
        if trigger and trigger[2] then
            local triggerLocs = {}
            for zoneId, coords in pairs(trigger[2]) do
                local mapId = self:GetZoneMapId(zoneId)
                if mapId and coords then
                    for _, coord in ipairs(coords) do
                        if coord[1] and coord[2] then
                            local px, py = self:MapPoint(zoneId, coord[1], coord[2])
                            triggerLocs[#triggerLocs + 1] = {
                                x = px,
                                y = py,
                                mapId = mapId,
                                zoneId = zoneId,
                            }
                        end
                    end
                end
            end
            if #triggerLocs > 0 then
                locations[1] = triggerLocs
            end
        end
    end

    CacheStore(questObjLocCache, questId, locations, "questObjLoc")
    return locations
end

function DB:GetQuestStartLocations(questId)
    local cached = questStartLocCache[questId]
    if cached ~= nil then return cached end

    local quest = self:GetQuest(questId)
    if not quest or not quest.starters then
        CacheStore(questStartLocCache, questId, false, "questStart")
        return nil
    end

    local locations = {}

    if quest.starters.npcs then
        for _, npcId in ipairs(quest.starters.npcs) do
            local npcLocations = self:GetNPCSpawnLocations(npcId)
            if npcLocations then
                for _, loc in ipairs(npcLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    if quest.starters.objects then
        for _, objectId in ipairs(quest.starters.objects) do
            local objLocations = self:GetObjectSpawnLocations(objectId)
            if objLocations then
                for _, loc in ipairs(objLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    local result = #locations > 0 and locations or nil
    CacheStore(questStartLocCache, questId, result or false, "questStart")
    return result
end

function DB:GetQuestTurnInLocations(questId)
    local cached = questTurnInLocCache[questId]
    if cached ~= nil then return cached end

    local quest = self:GetQuest(questId)
    if not quest or not quest.enders then
        CacheStore(questTurnInLocCache, questId, false, "questTurnIn")
        return nil
    end

    local locations = {}

    if quest.enders.npcs then
        for _, npcId in ipairs(quest.enders.npcs) do
            local npcLocations = self:GetNPCSpawnLocations(npcId)
            if npcLocations then
                for _, loc in ipairs(npcLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    if quest.enders.objects then
        for _, objectId in ipairs(quest.enders.objects) do
            local objLocations = self:GetObjectSpawnLocations(objectId)
            if objLocations then
                for _, loc in ipairs(objLocations) do
                    table.insert(locations, loc)
                end
            end
        end
    end

    local result = #locations > 0 and locations or nil
    CacheStore(questTurnInLocCache, questId, result or false, "questTurnIn")
    return result
end

-- ============================================================================
-- Statistics
-- ============================================================================

function DB:GetStats()
    local questCount = 0
    local npcCount = 0
    local objectCount = 0
    local itemCount = 0

    if self.quests then
        for _ in pairs(self.quests) do questCount = questCount + 1 end
    end
    if self.creatures then
        for _ in pairs(self.creatures) do npcCount = npcCount + 1 end
    end
    if self.objects then
        for _ in pairs(self.objects) do objectCount = objectCount + 1 end
    end
    if self.items then
        for _ in pairs(self.items) do itemCount = itemCount + 1 end
    end

    return {
        quests = questCount,
        npcs = npcCount,
        objects = objectCount,
        items = itemCount,
    }
end

-- Compatibility function
function QM:GetQuestObjectiveLocationsFixed(questId)
    return DB:GetQuestObjectiveLocations(questId)
end

-- ============================================================================
-- Quest Browser Functions
-- ============================================================================

--[[
    GetAllQuests()
    --------------
    Returns a table of all quests in the database for browsing purposes.
    Each entry contains basic quest info: id, name, level, zone.
]]
function DB:GetAllQuests()
    if not self.quests then return {} end

    local allQuests = {}
    for questId, questData in pairs(self.quests) do
        if questData and questData[QS.qTitle] then
            allQuests[questId] = {
                id = questId,
                name = questData[QS.qTitle],
                level = questData[QS.qSuggestedLvl],
                minLevel = questData[QS.qMinLvl],
                zone = questData[QS.qArea],
            }
        end
    end
    return allQuests
end

--[[
    GetZoneQuestCount(zoneName)
    ---------------------------
    Returns the total number of quests available in a specific zone.
    Used for zone progress tracking.
]]
function DB:GetZoneQuestCount(zoneName)
    if not self.quests or not zoneName then return 0 end

    -- Map zone names to zone IDs (reverse lookup)
    local zoneNameToId = {}
    for id, name in pairs(self.areaIdToUiMapId) do
        -- This maps area IDs to UI map IDs, we need zone names
    end

    -- Common zone name to area ID mapping
    local zoneIds = {
        ["Elwynn Forest"] = 12,
        ["Westfall"] = 40,
        ["Duskwood"] = 10,
        ["Redridge Mountains"] = 44,
        ["Loch Modan"] = 38,
        ["Dun Morogh"] = 1,
        ["Wetlands"] = 11,
        ["Darkshore"] = 148,
        ["Teldrassil"] = 141,
        ["Ashenvale"] = 331,
        ["Stonetalon Mountains"] = 406,
        ["Thousand Needles"] = 400,
        ["Desolace"] = 405,
        ["Feralas"] = 357,
        ["Tanaris"] = 440,
        ["Un'Goro Crater"] = 490,
        ["Silithus"] = 1377,
        ["Winterspring"] = 618,
        ["Azshara"] = 16,
        ["Felwood"] = 361,
        ["Durotar"] = 14,
        ["Mulgore"] = 215,
        ["The Barrens"] = 17,
        ["Stranglethorn Vale"] = 33,
        ["Tirisfal Glades"] = 85,
        ["Silverpine Forest"] = 130,
        ["Hillsbrad Foothills"] = 267,
        ["Arathi Highlands"] = 45,
        ["The Hinterlands"] = 47,
        ["Western Plaguelands"] = 28,
        ["Eastern Plaguelands"] = 139,
        ["Badlands"] = 3,
        ["Searing Gorge"] = 51,
        ["Burning Steppes"] = 46,
        ["Swamp of Sorrows"] = 8,
        ["Blasted Lands"] = 4,
        ["Dustwallow Marsh"] = 15,
        ["Alterac Mountains"] = 36,
    }

    local zoneId = zoneIds[zoneName]
    if not zoneId then return 0 end

    -- Count quests for this zone
    local count = 0
    for questId, questData in pairs(self.quests) do
        if questData and questData[QS.qArea] == zoneId then
            count = count + 1
        end
    end

    return count
end

-- ============================================================================
-- Initialize Database from QMData
-- ============================================================================

-- Load data from global QMData table (populated by CoreData files).
--
-- Each source field is a multi-megabyte serialized string (27 MB in total on
-- MoP Classic). Once parsed we only need the resulting tables, but the strings
-- stayed referenced by QMData for the whole session, so the addon kept both
-- copies in memory. Release each string as soon as it parsed successfully.
if QMData then
    if QMData.questData then
        if DB:LoadQuestData(QMData.questData) then
            QMData.questData = nil
        end
    end
    if QMData.creatureData then
        if DB:LoadNpcData(QMData.creatureData) then
            QMData.creatureData = nil
        end
    end
    if QMData.objectData then
        if DB:LoadObjectData(QMData.objectData) then
            QMData.objectData = nil
        end
    end
    if QMData.itemData then
        if DB:LoadItemData(QMData.itemData) then
            QMData.itemData = nil
        end
    end

    -- QuestieDB's corrections for this faction, class and race (and Season of
    -- Discovery's own data); only this player's are ever turned into tables
    if QMData.dynamicFixes then
        DB.dynamicFixCount = DB:ApplyDynamicFixes(QMData.dynamicFixes, DB:PlayerKind())
        QMData.dynamicFixes = nil
    end

    -- Hand the freed strings back to the collector now rather than letting
    -- them linger until the next incremental GC step.
    collectgarbage("collect")

    -- Which of the four databases actually loaded (Database\<flavor>\Flavor.lua)
    DB.dataFlavor = QMData.dataFlavor
end

-- What to leave out, and what quests really are (Database\<flavor>\Corrections.lua,
-- generated from Questie's blacklists and quest tag corrections), and the
-- world event calendar (Events.lua, read by Modules\Events.lua)
DB.blacklist = (QMData and QMData.blacklist) or {}
DB.blacklist.quests = DB.blacklist.quests or {}
DB.blacklist.hardcore = DB.blacklist.hardcore or {}
DB.blacklist.npcs = DB.blacklist.npcs or {}
DB.blacklist.items = DB.blacklist.items or {}
DB.questTags = (QMData and QMData.questTags) or {}
-- NPCs standing somewhere else than the database says, on this client (Database\Forever\NotHere.lua)
DB.spawnFixes = (QMData and QMData.spawnFixes) or {}
-- Mailboxes only one faction can use (Database\<flavor>\Mailboxes.lua): objectId -> "A" | "H"
DB.mailboxFaction = (QMData and QMData.mailboxFaction) or {}
DB.events = (QMData and QMData.events) or nil

-- What automatic questing leaves alone (Database\AutoBlock.lua, from Questie)
DB.autoBlock = (QMData and QMData.autoBlock) or {npcs = {}, accept = {}, turnIn = {}}

-- Drop chances (Database\<flavor>\DropRates.lua, from QuestieDB): percent
-- per item and creature, already chosen the way Questie does
DB.dropRates = (QMData and QMData.dropRates) or {}

-- The chance (0-100) that this creature drops this item; nil when unknown
function DB:GetDropRate(itemId, npcId)
    local rates = itemId and self.dropRates[itemId]
    return rates and npcId and rates[npcId] or nil
end

-- A creature that drops the item this much less often than the best one is
-- not worth walking to: no pins, no arrow there
DB.WEAK_DROP_SHARE = 0.2

-- Which droppers are worth it: all of them, unless the drop table knows a
-- far better one. A creature the table does not know stays - unknown is
-- not "rarely".
function DB:WorthwhileDroppers(itemId, droppers)
    local rates = itemId and self.dropRates[itemId]
    if not rates then return droppers end
    local best = 0
    for _, npcId in ipairs(droppers) do
        local rate = rates[npcId]
        if rate and rate > best then best = rate end
    end
    if best <= 0 then return droppers end
    local kept = {}
    for _, npcId in ipairs(droppers) do
        local rate = rates[npcId]
        if not rate or rate >= best * self.WEAK_DROP_SHARE then kept[#kept + 1] = npcId end
    end
    return kept
end

-- Quest XP (Database\<flavor>\QuestXP.lua, from QuestieDB): {questLevel, baseXP}
DB.questXP = (QMData and QMData.questXP) or {}

-- The XP a quest gives at the player's level: the base XP scaled by the gap
-- to the quest's level and rounded like the server does. Formula as in
-- Questie's QuestXP (from cmangos). 0 when not known, for event quests
-- (level -1) and at the level cap. An estimate: XP buffs are not counted.
-- pastCap: at the highest level, what it would give one level below (Questie's "quest XP at max level")
function DB:GetQuestXP(questId, playerLevel, pastCap)
    local row = self.questXP[questId]
    if not row then return 0 end
    local questLevel, xp = row[1], row[2]
    if questLevel <= 0 or xp <= 0 then return 0 end
    playerLevel = playerLevel or (UnitLevel and UnitLevel("player")) or questLevel
    local cap = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if cap and playerLevel >= cap then
        if not pastCap then return 0 end
        playerLevel = cap - 1
    end

    local factor = math.max(1, math.min(10, 2 * (questLevel - playerLevel) + 20))
    xp = xp * factor / 10
    if xp <= 100 then
        xp = 5 * math.floor((xp + 2) / 5)
    elseif xp <= 500 then
        xp = 10 * math.floor((xp + 5) / 10)
    elseif xp <= 1000 then
        xp = 25 * math.floor((xp + 12) / 25)
    else
        xp = 50 * math.floor((xp + 25) / 50)
    end
    -- With a buff on (Joyous Journeys, the Darkmoon Faire, Hallow's End): as
    -- Questie counts it (Modules/QuestieExtras.lua)
    local bonus = QM and QM.QuestBuffBonus and QM:QuestBuffBonus("xp")
    if type(bonus) == "number" and bonus > 0 then xp = xp * (1 + bonus) end
    return math.floor(xp)
end

-- The database folder each client is supposed to load. WoW Forever is Vanilla
-- based, so it shares the Classic data with Era, SoD and Hardcore.
function DB:GetExpectedDataFlavor()
    if QM.isMoP or QM.isCata then return "MoP" end
    if QM.isWrath then return "Wrath" end
    if QM.isTBC then return "TBC" end
    return "Classic"
end

-- True when the client loaded a manifest meant for another flavor. That happens
-- when a client's TOC suffix is not one of the ones shipped here, so it falls
-- back to plain QuestMaster.toc and pulls in the MoP data: quest locations would
-- silently belong to a different version of the world, and the database is 28 MB
-- instead of 6 MB. Worth saying out loud rather than letting people guess.
function DB:HasFlavorMismatch()
    return self.dataFlavor ~= nil and self.dataFlavor ~= self:GetExpectedDataFlavor()
end
