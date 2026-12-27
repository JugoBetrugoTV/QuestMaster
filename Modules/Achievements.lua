--[[
    QuestMaster Achievements
    ------------------------
    QuestMaster's own achievements, made from what it knows and counts: a
    hundred and more, on every client (WoW Forever has none of Blizzard's; on
    Wrath and Mists these stand beside the game's own). Per character, with
    the best character of the account shown beside.

    Most are counted from the game's completed flags and the database, so they
    are there from the first scan - a character that did 800 quests before
    QuestMaster has them at once:
      quests       10 ... 2500 quests (tiers the character can reach)
      zones        a zone's quests the character can take, most of them
                   (ZONE_SHARE): one per zone with MIN_ZONE quests or more
      continents   half, and every one, of a continent's zone achievements
      dungeons     a dungeon's quests (MIN_DUNGEON or more)
      levels       every tenth level, and the highest
      kinds        elite, dungeon, raid, PvP, class and profession quests
      factions     quests for one faction; many factions
      chains       quest chains of three or more finished
      forever      WoW Forever's own quests (Database/Forever/ForeverQuests.lua)
      events       each world event's quests: a few, and most of them
                   (they are on the blacklist, which lets them through only
                   while the event runs - counted here before it)
    The records are QuestMaster's statistics, counted since it was installed:
      records      experience from quests, a quest done within a minute or
                   half a minute, quests in one session; flights and hours in
                   the air (Modules/FlightTimes.lua tells), quests handed in in
                   a group, gold from quest rewards (QUEST_TURNED_IN)
      meta         achievements earned

    "Can take": race and class allow it, not repeatable, not a world event's,
    not left out by the blacklist. Most, not all, of a zone: the data knows
    quests a character can never have all of (one of two, the other faction's
    breadcrumbs), so a zone wants ZONE_SHARE of them.

    The scan reads the quests in parts (CHUNK a frame) after login, after a
    hand-in and a new level; what is earned is kept (never taken back) with
    the time. The first scan of a character announces nothing but a count.
    Settings > Statistics, Achievements; the journal's Achievements page.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

QM.Achievements = QM.Achievements or {}
local A = QM.Achievements

A.ZONE_SHARE = 0.8
A.MIN_ZONE = 10
A.MIN_DUNGEON = 3
A.CHUNK = 700
A.POINTS = 10
A.BIG_POINTS = 25
A.SMALL_POINTS = 5
-- 2.76.0: the list's edition. A character scanned with an older one earns what the new
-- achievements already give in silence, with one line saying how many (not a chat line,
-- a toast and a sound for each of dozens at once)
A.CATALOG = 2
A.CATEGORIES = {"quests", "zones", "continents", "dungeons", "levels", "kinds", "factions", "chains",
    "forever", "events", "records", "meta"}
A.CATEGORY_NAMES = {
    quests = "ACH_CAT_QUESTS", zones = "ACH_CAT_ZONES", continents = "ACH_CAT_CONTINENTS",
    dungeons = "ACH_CAT_DUNGEONS", levels = "ACH_CAT_LEVELS", kinds = "ACH_CAT_KINDS",
    factions = "ACH_CAT_FACTIONS", chains = "ACH_CAT_CHAINS", forever = "ACH_CAT_FOREVER", events = "ACH_CAT_EVENTS",
    records = "ACH_CAT_RECORDS", meta = "ACH_CAT_META",
}
local DONE_MARK = "|TInterface\\AddOns\\QuestMaster\\Media\\Icons\\done:12:12:0:0:64:64:0:64:0:64:89:217:115|t "
A.ICON = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\trophy"

-- The world events' names in the client's language (the data has them in English)
A.EVENT_KEYS = {
    ["Children's Week"] = "ACH_EVENT_CHILDRENS_WEEK", ["Hallow's End"] = "ACH_EVENT_HALLOWS_END",
    ["Midsummer"] = "ACH_EVENT_MIDSUMMER", ["Darkmoon Faire"] = "ACH_EVENT_DARKMOON_FAIRE",
    ["Lunar Festival"] = "ACH_EVENT_LUNAR_FESTIVAL", ["Love is in the Air"] = "ACH_EVENT_LOVE",
    ["Winter Veil"] = "ACH_EVENT_WINTER_VEIL", ["Day of the Dead"] = "ACH_EVENT_DAY_OF_THE_DEAD",
    ["Noblegarden"] = "ACH_EVENT_NOBLEGARDEN", ["Harvest Festival"] = "ACH_EVENT_HARVEST_FESTIVAL",
    ["Brewfest"] = "ACH_EVENT_BREWFEST", ["Pilgrim's Bounty"] = "ACH_EVENT_PILGRIMS_BOUNTY",
    ["Pirates' Day"] = "ACH_EVENT_PIRATES_DAY",
}
function A.EventName(name)
    local key = A.EVENT_KEYS[name]
    local text = key and L[key]
    if type(text) == "string" and text ~= key then return text end
    return tostring(name)
end

-- ============================================================================
-- Settings and the record
-- ============================================================================

local function Settings()
    local profile = QM.db and QM.db.profile
    if not profile then return {} end
    profile.achievements = profile.achievements or {}
    return profile.achievements
end

function A:IsEnabled() return Settings().enabled ~= false end
function A:Announces() return Settings().announce ~= false end

-- This character's: what is earned ({[id] = time}), whether it was scanned once, the best session
function A:Store()
    local char = QM.db and QM.db.char
    if not char then
        self.loose = self.loose or {earned = {}}
        return self.loose
    end
    char.achievements = char.achievements or {}
    local store = char.achievements
    store.earned = store.earned or {}
    return store
end

local function After(delay, fn)
    if C_Timer and C_Timer.After then C_Timer.After(delay, fn) else fn() end
end

local function Now() return (time and time()) or 0 end

local function HasBit(value, flag)
    if type(value) ~= "number" then return false end
    return math.floor(value / flag) % 2 == 1
end

local function Thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function F(key, ...)
    local text = L[key]
    if type(text) ~= "string" then return tostring(key) end
    local ok, result = pcall(string.format, text, ...)
    return ok and result or text
end

-- ============================================================================
-- What the game says is done
-- ============================================================================

-- Every completed quest at once where the client can say so; nil = ask per quest
local function CompletedSet()
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local ok, list = pcall(C_QuestLog.GetAllCompletedQuestIDs)
        if ok and type(list) == "table" then
            local set = {}
            for _, id in ipairs(list) do set[id] = true end
            return set
        end
    end
    if GetQuestsCompleted then
        local ok, set = pcall(GetQuestsCompleted, {})
        if ok and type(set) == "table" then return set end
    end
    return nil
end

-- ============================================================================
-- Counting
-- ============================================================================

local function NewTally()
    return {
        total = 0, eligible = 0, zones = {}, dungeons = {}, factions = {},
        kinds = {elite = {0, 0}, dungeon = {0, 0}, raid = {0, 0}, pvp = {0, 0}, class = {0, 0}, profession = {0, 0}},
        prevOf = {}, nextOf = {}, done = {}, eligibleSet = {}, forever = {0, 0}, events = {},
    }
end

local RAID_TAGS = {[62] = true, [88] = true, [89] = true}

-- The quests of world events (Database/<version>/Events.lua): {[questId] = event name}.
-- Seasonal: not in the zones and the totals, but in the events' own achievements.
function A:EventQuests()
    if self.eventQuests then return self.eventQuests end
    local set = {}
    local events = QM.DB and QM.DB.events
    for _, q in ipairs(type(events) == "table" and events.quests or {}) do
        if type(q) == "table" and q[2] then set[q[2]] = q[1] or true end
    end
    self.eventQuests = set
    return set
end

-- Race, class and not repeatable: the character can have it at all
function A:Allowed(raw)
    local DB = QM.DB
    local keys = DB.questKeys or {}
    local QS = DB.questSchema or {}
    local races = raw[keys.requiredRaces or 6]
    if type(races) == "number" and races > 0 and QM.RaceAllowed and not QM:RaceAllowed(races) then return false end
    local classes = raw[keys.requiredClasses or 7]
    if type(classes) == "number" and classes > 0 and QM.GetClassMask then
        local classFile = UnitClass and select(2, UnitClass("player"))
        local mask = QM:GetClassMask(classFile)
        if mask and not HasBit(classes, mask) then return false end   -- another class's quest
    end
    if HasBit(raw[QS.qSpecialFlags or 24], 1) then return false end   -- repeatable
    -- daily and weekly: the game says "done" only until the reset
    local flags = raw[QS.qFlags or 23]
    if HasBit(flags, 0x1000) or HasBit(flags, 0x8000) then return false end
    return true
end

-- ... and not a world event's: counted in the zones and the totals
function A:Eligible(raw, id)
    if self:EventQuests()[id] then return false end
    return self:Allowed(raw)
end

function A:Count(tally, id, completed)
    local DB = QM.DB
    local raw = DB.questData[id]
    if type(raw) ~= "table" then return end
    local QS = DB.questSchema or {}
    local keys = DB.questKeys or {}
    local function Done()
        if completed then return completed[id] == true end
        return QM.IsQuestCompleted and QM:IsQuestCompleted(id) or false
    end
    -- A world event's quest: its own count (the blacklist only holds it back outside the event)
    local event = self:EventQuests()[id]
    if event then
        if type(event) == "string" and self:Allowed(raw) then
            local e = tally.events[event]
            if not e then e = {total = 0, done = 0}; tally.events[event] = e end
            e.total = e.total + 1
            if Done() then e.done = e.done + 1 end
        end
        return
    end
    local black = DB.blacklist and DB.blacklist.quests and DB.blacklist.quests[id]
    if black then return end
    local done = Done()

    local nxt = raw[QS.qChainNext or 22]
    if type(nxt) == "number" and nxt > 0 then tally.prevOf[nxt] = id; tally.nextOf[id] = nxt end
    if done then tally.done[id] = true end
    if not self:Eligible(raw, id) then return end
    tally.eligible = tally.eligible + 1
    -- the total: quests this character can have, done (a daily is "done" only until the reset)
    if done then tally.total = tally.total + 1 end
    tally.eligibleSet[id] = true
    local function Kind(kind) local k = tally.kinds[kind]; k[2] = k[2] + 1; if done then k[1] = k[1] + 1 end end

    -- Where: a dungeon's own area, or a zone's map
    local area = raw[QS.qArea or 17]
    local inDungeon = false
    if type(area) == "number" and area > 0 then
        local index = DB.DungeonIndex and DB:DungeonIndex()
        local dungeon = index and index.byArea and index.byArea[area]
        if dungeon then
            inDungeon = true
            local d = tally.dungeons[dungeon.areaId]
            if not d then d = {total = 0, done = 0, name = dungeon.name}; tally.dungeons[dungeon.areaId] = d end
            d.total = d.total + 1
            if done then d.done = d.done + 1 end
        else
            local map = DB.GetZoneMapId and DB:GetZoneMapId(area)
            if map then
                local z = tally.zones[map]
                if not z then z = {total = 0, done = 0}; tally.zones[map] = z end
                z.total = z.total + 1
                if done then z.done = z.done + 1 end
            end
        end
    end

    -- What kind
    local tag = DB.questTags and DB.questTags[id]
    if tag == 1 then Kind("elite") end
    if tag == 81 or tag == 85 or inDungeon then Kind("dungeon") end
    if RAID_TAGS[tag] then Kind("raid") end
    if tag == 41 then Kind("pvp") end
    local classes = raw[keys.requiredClasses or 7]
    if type(classes) == "number" and classes > 0 then Kind("class") end
    local skill = raw[keys.requiredSkill or 18]
    if (type(skill) == "number" and skill > 0) or (type(skill) == "table" and next(skill) ~= nil) then Kind("profession") end

    -- For whom
    if done then
        for _, reward in ipairs(type(raw[QS.qRepReward or 26]) == "table" and raw[QS.qRepReward or 26] or {}) do
            if type(reward) == "table" and type(reward[1]) == "number" and (reward[2] or 0) > 0 then
                tally.factions[reward[1]] = (tally.factions[reward[1]] or 0) + 1
            end
        end
    end
    local forever = QMData and QMData.foreverQuestIds
    if type(forever) == "table" and forever[id] then
        tally.forever[2] = tally.forever[2] + 1
        if done then tally.forever[1] = tally.forever[1] + 1 end
    end
end

-- ============================================================================
-- The list
-- ============================================================================

-- Most of a list: ZONE_SHARE of it, rounded (8 of 10, 3 of 4, 2 of 3)
function A.Share(total)
    return math.max(1, math.floor(total * A.ZONE_SHARE + 0.5))
end

local function MapInfo(mapId)
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapId)
    return ok and type(info) == "table" and info or nil
end

local ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
local CONTINENT_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2

local function ContinentOf(mapId)
    local id = mapId
    for _ = 1, 4 do
        local info = MapInfo(id)
        if not info or not info.parentMapID or info.parentMapID == 0 then return nil end
        local parent = MapInfo(info.parentMapID)
        if parent and parent.mapType == CONTINENT_TYPE then return info.parentMapID, parent.name end
        id = info.parentMapID
    end
    return nil
end

local function AreaName(areaId, fallback)
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, areaId)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return fallback or ("#" .. tostring(areaId))
end

function A:Build(tally)
    local defs = {}
    local earned = self:Store().earned
    local function Add(def)
        def.points = def.points or A.POINTS
        defs[#defs + 1] = def
        return def
    end
    local function Tiers(cat, key, list, have, limit, nameKey, descKey, big)
        for _, n in ipairs(list) do
            if not limit or n <= limit then
                Add({id = key .. ":" .. n, cat = cat, have = have, need = n,
                    name = F(nameKey, n), desc = F(descKey, n), points = (big and n >= big) and A.BIG_POINTS or nil})
            end
        end
    end

    -- Quests
    -- 2.76.0: more tiers in every list (the old ones keep their IDs, so what is earned stays)
    Add({id = "quests:first", cat = "quests", have = tally.total, need = 1,
        name = L["ACH_FIRST_QUEST_N"], desc = L["ACH_FIRST_QUEST_D"], points = A.SMALL_POINTS})
    Tiers("quests", "quests", {5, 10, 25, 50, 75, 100, 150, 200, 250, 300, 400, 500, 600, 750, 900, 1000,
        1250, 1500, 1750, 2000, 2500, 3000, 3500, 4000, 5000}, tally.total,
        math.max(10, math.floor(tally.eligible * A.ZONE_SHARE)), "ACH_QUESTS_N", "ACH_QUESTS_D", 1000)

    -- Zones, and their continents
    local continents = {}
    local zoneList = {}
    for map, z in pairs(tally.zones) do
        if z.total >= A.MIN_ZONE then
            local info = MapInfo(map)
            if info and info.mapType == ZONE_TYPE and type(info.name) == "string" then
                zoneList[#zoneList + 1] = {map = map, z = z, name = info.name}
            end
        end
    end
    table.sort(zoneList, function(a, b) return a.name < b.name end)
    for _, entry in ipairs(zoneList) do
        -- 2.76.0: on the way there - a quarter and half of the zone
        local quarter = math.max(1, math.floor(entry.z.total / 4 + 0.5))
        local halfZone = math.max(1, math.floor(entry.z.total / 2 + 0.5))
        Add({id = "zone:" .. entry.map .. ":start", cat = "zones", have = entry.z.done, need = quarter,
            name = F("ACH_ZONE_START_N", entry.name), desc = F("ACH_ZONE_D", quarter, entry.z.total, entry.name),
            points = A.SMALL_POINTS})
        Add({id = "zone:" .. entry.map .. ":half", cat = "zones", have = entry.z.done, need = halfZone,
            name = F("ACH_ZONE_HALF_N", entry.name), desc = F("ACH_ZONE_D", halfZone, entry.z.total, entry.name)})
        local need = A.Share(entry.z.total)
        local def = Add({id = "zone:" .. entry.map, cat = "zones", have = entry.z.done, need = need,
            name = F("ACH_ZONE_N", entry.name), desc = F("ACH_ZONE_D", need, entry.z.total, entry.name)})
        local cont, contName = ContinentOf(entry.map)
        if cont then
            local c = continents[cont]
            if not c then c = {name = contName or ("#" .. cont), zones = 0, done = 0}; continents[cont] = c end
            c.zones = c.zones + 1
            if def.have >= def.need or earned[def.id] then c.done = c.done + 1 end
        end
    end
    local contList = {}
    for id, c in pairs(continents) do if c.zones >= 3 then contList[#contList + 1] = {id = id, c = c} end end
    table.sort(contList, function(a, b) return a.c.name < b.c.name end)
    for _, entry in ipairs(contList) do
        local c = entry.c
        local half = math.ceil(c.zones / 2)
        Add({id = "continent:" .. entry.id .. ":first", cat = "continents", have = c.done, need = 1,
            name = F("ACH_CONT_FIRST_N", c.name), desc = F("ACH_CONT_FIRST_D", c.name)})
        Add({id = "continent:" .. entry.id .. ":half", cat = "continents", have = c.done, need = half,
            name = F("ACH_CONT_HALF_N", c.name), desc = F("ACH_CONT_HALF_D", half, c.name)})
        Add({id = "continent:" .. entry.id .. ":all", cat = "continents", have = c.done, need = c.zones,
            name = F("ACH_CONT_ALL_N", c.name), desc = F("ACH_CONT_ALL_D", c.zones, c.name), points = A.BIG_POINTS})
    end

    -- Dungeons
    local dungeonList = {}
    for areaId, d in pairs(tally.dungeons) do
        if d.total >= 1 then dungeonList[#dungeonList + 1] = {id = areaId, d = d, name = AreaName(areaId, d.name)} end
    end
    table.sort(dungeonList, function(a, b) return a.name < b.name end)
    local delved, delvable = 0, 0
    for _, entry in ipairs(dungeonList) do
        -- 2.76.0: the first quest of a dungeon, and every one of it
        Add({id = "dungeon:" .. entry.id .. ":first", cat = "dungeons", have = entry.d.done, need = 1,
            name = F("ACH_DUNGEON_FIRST_N", entry.name), desc = F("ACH_DUNGEON_FIRST_D", entry.name),
            points = A.SMALL_POINTS})
        if entry.d.total >= A.MIN_DUNGEON then
            local need = A.Share(entry.d.total)
            local def = Add({id = "dungeon:" .. entry.id, cat = "dungeons", have = entry.d.done, need = need,
                name = F("ACH_DUNGEON_N", entry.name), desc = F("ACH_DUNGEON_D", need, entry.d.total, entry.name)})
            delvable = delvable + 1
            if def.have >= def.need or earned[def.id] then delved = delved + 1 end
            if entry.d.total > need then
                Add({id = "dungeon:" .. entry.id .. ":all", cat = "dungeons", have = entry.d.done, need = entry.d.total,
                    name = F("ACH_DUNGEON_ALL_N", entry.name), desc = F("ACH_DUNGEON_ALL_D", entry.d.total, entry.name)})
            end
        end
    end
    Tiers("dungeons", "dungeons", {3, 5, 10, 15, 20, 25}, delved, delvable, "ACH_DUNGEONS_MANY_N", "ACH_DUNGEONS_MANY_D", 20)

    -- Levels
    local level = (UnitLevel and UnitLevel("player")) or 1
    local cap = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
    -- 2.76.0: every fifth level too (the tenth ones keep their IDs)
    for n = 5, cap, 10 do
        Add({id = "level:" .. n, cat = "levels", have = level, need = n, name = F("ACH_LEVEL_N", n), desc = F("ACH_LEVEL_D", n),
            points = n == cap and A.BIG_POINTS or nil})
    end
    for n = 10, cap, 10 do
        Add({id = "level:" .. n, cat = "levels", have = level, need = n, name = F("ACH_LEVEL_N", n), desc = F("ACH_LEVEL_D", n),
            points = n == cap and A.BIG_POINTS or nil})
    end
    if cap % 5 ~= 0 then
        Add({id = "level:" .. cap, cat = "levels", have = level, need = cap, name = F("ACH_LEVEL_N", cap),
            desc = F("ACH_LEVEL_D", cap), points = A.BIG_POINTS})
    end

    -- Kinds of quests (only tiers the character can reach)
    local k = tally.kinds
    Tiers("kinds", "elite", {5, 10, 25, 50, 75, 100, 150}, k.elite[1], k.elite[2], "ACH_ELITE_N", "ACH_ELITE_D")
    Tiers("kinds", "dungeonq", {5, 10, 25, 50, 75, 100, 150}, k.dungeon[1], k.dungeon[2], "ACH_DUNGEONQ_N", "ACH_DUNGEONQ_D")
    Tiers("kinds", "raidq", {1, 5, 10, 25}, k.raid[1], k.raid[2], "ACH_RAIDQ_N", "ACH_RAIDQ_D")
    Tiers("kinds", "pvpq", {5, 10, 25, 50}, k.pvp[1], k.pvp[2], "ACH_PVPQ_N", "ACH_PVPQ_D")
    Tiers("kinds", "classq", {5, 10, 15, 25}, k.class[1], k.class[2], "ACH_CLASSQ_N", "ACH_CLASSQ_D")
    Tiers("kinds", "profq", {5, 10, 20, 40, 60}, k.profession[1], k.profession[2], "ACH_PROFQ_N", "ACH_PROFQ_D")

    -- Factions
    local best, many = 0, 0
    for _, n in pairs(tally.factions) do
        if n > best then best = n end
        if n >= 10 then many = many + 1 end
    end
    Tiers("factions", "faction", {10, 25, 50, 100, 150, 250}, best, nil, "ACH_FACTION_ONE_N", "ACH_FACTION_ONE_D")
    Tiers("factions", "factions", {3, 5, 10, 15, 20}, many, nil, "ACH_FACTION_MANY_N", "ACH_FACTION_MANY_D")

    -- Chains of three or more, finished: the last quest done
    local chains, chainsDone = 0, 0
    for id in pairs(tally.eligibleSet) do
        local prev = tally.prevOf[id]
        if prev and not tally.nextOf[id] and tally.prevOf[prev] then
            chains = chains + 1
            if tally.done[id] then chainsDone = chainsDone + 1 end
        end
    end
    self.chainCount = {chains, chainsDone}
    Tiers("chains", "chains", {3, 5, 10, 15, 25, 50, 75, 100, 150}, chainsDone, chains, "ACH_CHAIN_N", "ACH_CHAIN_D")

    -- WoW Forever's own quests
    if QM.isForever and tally.forever[2] > 0 then
        Tiers("forever", "forever", {5, 10, 25, 50, 100, 150, 250, 400, 500, 750}, tally.forever[1],
            math.floor(tally.forever[2] * 0.9), "ACH_FOREVER_N", "ACH_FOREVER_D", 250)
    end

    -- World events: a few of each one's quests, and most of them
    local eventList = {}
    for name, e in pairs(tally.events) do
        if e.total >= 3 then eventList[#eventList + 1] = {name = name, e = e, shown = A.EventName(name)} end
    end
    table.sort(eventList, function(a, b) return a.name < b.name end)
    for _, entry in ipairs(eventList) do
        local key = entry.name:gsub("[^%w]", "")
        -- 2.76.0: the first quest of the event
        Add({id = "event:" .. key .. ":first", cat = "events", have = entry.e.done, need = 1,
            name = F("ACH_EVENT_FIRST_N", entry.shown), desc = F("ACH_EVENT_FIRST_D", entry.shown),
            points = A.SMALL_POINTS})
        Add({id = "event:" .. key .. ":visit", cat = "events", have = entry.e.done, need = 3,
            name = F("ACH_EVENT_VISIT_N", entry.shown), desc = F("ACH_EVENT_VISIT_D", 3, entry.shown)})
        if entry.e.total >= 6 then
            local need = A.Share(entry.e.total)
            Add({id = "event:" .. key .. ":all", cat = "events", have = entry.e.done, need = need,
                name = F("ACH_EVENT_ALL_N", entry.shown), desc = F("ACH_EVENT_ALL_D", need, entry.e.total, entry.shown),
                points = A.BIG_POINTS})
        end
    end

    -- Records (QuestMaster's statistics, since it was installed)
    local stats = QM.GetQuestStats and QM:GetQuestStats()
    stats = type(stats) == "table" and stats or {}
    local xp = tonumber(stats.totalXPFromQuests) or 0
    for _, n in ipairs({1000, 10000, 50000, 100000, 250000, 500000, 1000000, 2500000, 5000000}) do
        Add({id = "xp:" .. n, cat = "records", have = xp, need = n, name = F("ACH_XP_N", Thousands(n)),
            desc = F("ACH_XP_D", Thousands(n)), points = n >= 1000000 and A.BIG_POINTS or nil})
    end
    local fastest = type(stats.fastestQuests) == "table" and stats.fastestQuests[1]
    local seconds = type(fastest) == "table" and tonumber(fastest.duration) or nil
    for _, limit in ipairs({120, 60, 30, 15}) do
        Add({id = "fast:" .. limit, cat = "records", have = (seconds and seconds <= limit) and 1 or 0, need = 1,
            name = F("ACH_FAST_N", limit), desc = F("ACH_FAST_D", limit)})
    end
    local store = self:Store()
    local session = type(stats.sessionStats) == "table" and tonumber(stats.sessionStats.completed) or 0
    store.bestSession = math.max(tonumber(store.bestSession) or 0, session)
    for _, n in ipairs({10, 25, 50, 75, 100}) do
        Add({id = "session:" .. n, cat = "records", have = store.bestSession, need = n,
            name = F("ACH_SESSION_N", n), desc = F("ACH_SESSION_D", n)})
    end
    local flights, airSeconds = tonumber(store.flights) or 0, tonumber(store.airSeconds) or 0
    for _, n in ipairs({5, 10, 25, 50, 100, 200, 500}) do
        Add({id = "flights:" .. n, cat = "records", have = flights, need = n,
            name = F("ACH_FLIGHT_N", n), desc = F("ACH_FLIGHT_D", n)})
    end
    for _, hours in ipairs({1, 5, 10, 25}) do
        Add({id = "air:" .. hours, cat = "records", have = math.floor(airSeconds / 3600), need = hours,
            name = F("ACH_AIRTIME_N", hours), desc = F("ACH_AIRTIME_D", hours)})
    end
    local grouped = tonumber(store.groupQuests) or 0
    for _, n in ipairs({10, 25, 50, 100, 250, 500}) do
        Add({id = "group:" .. n, cat = "records", have = grouped, need = n,
            name = F("ACH_GROUPQ_N", n), desc = F("ACH_GROUPQ_D", n)})
    end
    local gold = math.floor((tonumber(store.questMoney) or 0) / 10000)
    for _, n in ipairs({1, 10, 50, 100, 500, 1000, 5000}) do
        Add({id = "gold:" .. n, cat = "records", have = gold, need = n,
            name = F("ACH_GOLD_N", Thousands(n)), desc = F("ACH_GOLD_D", Thousands(n)),
            points = n >= 1000 and A.BIG_POINTS or nil})
    end

    -- Achievements earned (counted after the others are settled, in Evaluate)
    local others = #defs
    for _, n in ipairs({10, 25, 50, 75, 100, 150, 200, 250, 300}) do
        if n <= others then
            Add({id = "meta:" .. n, cat = "meta", have = 0, need = n, name = F("ACH_META_N", n), desc = F("ACH_META_D", n),
                meta = true, points = n >= 100 and A.BIG_POINTS or nil})
        end
    end
    return defs
end

-- Earned what is reached; the first scan of a character only counts
function A:Evaluate(defs)
    local store = self:Store()
    local earned = store.earned
    local first = not store.scanned
    local grown = not first and (tonumber(store.catalog) or 1) < A.CATALOG
    local new, quiet = {}, 0
    local function Settle(def)
        if def.have >= def.need and not earned[def.id] then
            earned[def.id] = Now()
            if grown then quiet = quiet + 1
            elseif not first then new[#new + 1] = def end
        end
    end
    local count = 0
    for _, def in ipairs(defs) do
        if not def.meta then
            Settle(def)
            if earned[def.id] then count = count + 1 end
        end
    end
    for _, def in ipairs(defs) do
        if def.meta then def.have = count; Settle(def) end
    end
    store.scanned = true
    store.catalog = A.CATALOG
    self.defs = defs
    self.lastNew = new
    self.scannedAt = GetTime and GetTime() or 0
    self:RememberCharacter()
    if first then
        local summary = self:Summary()
        if summary.count > 0 and print then print(L["MSG_PREFIX"] .. " " .. F("ACH_FIRST_SCAN", summary.count)) end
    elseif grown then
        if quiet > 0 and print then print(L["MSG_PREFIX"] .. " " .. F("ACH_CATALOG_GROWN", quiet)) end
    elseif self:Announces() then
        for _, def in ipairs(new) do self:Announce(def) end
    end
    return new
end

function A:Announce(def)
    if print then print(L["MSG_PREFIX"] .. " " .. F("ACH_EARNED", def.name, def.points)) end
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE then pcall(PlaySound, SOUNDKIT.IG_QUEST_LIST_COMPLETE) end
    pcall(self.Toast, self, def)
end

-- ============================================================================
-- The toast: a small window at the top, one after the other, a click opens the page
-- ============================================================================

A.TOAST_SECONDS = 5
A.toastQueue = A.toastQueue or {}

local function ToastFrame()
    if A.toast then return A.toast end
    if not (CreateFrame and UIParent) then return nil end
    local f = CreateFrame("Button", "QuestMasterAchievementToast", UIParent, "BackdropTemplate")
    f:SetSize(320, 62)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("HIGH")
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1, insets = {left = 1, right = 1, top = 1, bottom = 1}})
        do
            local sr, sg, sb = 0.035, 0.038, 0.048
            if QM.SkinColor then sr, sg, sb = QM:SkinColor("bgDarkest") end
            f:SetBackdropColor(sr, sg, sb, 0.95)
        end
        f:SetBackdropBorderColor(Themed(0.95, 0.78, 0.25, 0.9))
    end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(40, 40)
    f.icon:SetPoint("LEFT", 11, 0)
    QM.UI.GuildCase(f, 14)
    f.icon:SetTexture(A.ICON)
    local font = (QM.GetFont and QM:GetFont()) or "Fonts\\FRIZQT__.TTF"
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(font, 11, "")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
    f.title:SetTextColor(Themed(0.95, 0.78, 0.25))
    f.name = f:CreateFontString(nil, "OVERLAY")
    f.name:SetFont(font, 13, "")
    f.name:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.name:SetPoint("RIGHT", f, "RIGHT", -44, 0)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)
    f.points = f:CreateFontString(nil, "OVERLAY")
    f.points:SetFont(font, 14, "OUTLINE")
    f.points:SetPoint("RIGHT", -12, 0)
    f.points:SetTextColor(Themed(0.95, 0.78, 0.25))
    f:SetScript("OnClick", function(self)
        self:Hide()
        if QM.Hub and QM.Hub.IsEnabled and QM.Hub:IsEnabled() and self.achievementId and A.defs then
            for _, def in ipairs(A.defs) do
                if def.id == self.achievementId then QM.Hub:Show("ach:" .. def.cat) return end
            end
        end
        if QM.Journal then QM.Journal:Toggle("achievements") end
    end)
    QM.UI.Notice(f, 140)
    f:Hide()
    A.toast = f
    return f
end

function A:Toast(def)
    if not def then return end
    local queue = self.toastQueue
    queue[#queue + 1] = def
    if self.toastShowing then return end
    self:NextToast()
end

function A:NextToast()
    local def = table.remove(self.toastQueue, 1)
    local f = ToastFrame()
    if not (def and f) then
        self.toastShowing = false
        if f then f:Hide() end
        return
    end
    self.toastShowing = true
    f.title:SetText(L["ACH_TOAST"])
    f.name:SetText(def.name)
    f.points:SetText(tostring(def.points))
    f.achievementId = def.id
    f.icon:SetTexture(QM.UI.Icon("guild_laurel") or A.ICON)
    f:Show()
    QM.UI.GuildFlash(f, f.icon)
    if C_Timer and C_Timer.After then
        C_Timer.After(A.TOAST_SECONDS, function() A:NextToast() end)
    end
end

-- ============================================================================
-- The scan
-- ============================================================================

function A:Scan(onDone)
    if not self:IsEnabled() then return false end
    local DB = QM.DB
    if not (DB and DB.questData) then return false end
    if self.scanning then
        self.again = true
        return false
    end
    self.scanning = true
    local ids = self.ids
    if not ids then
        ids = {}
        for id in pairs(DB.questData) do ids[#ids + 1] = id end
        table.sort(ids)
        self.ids = ids
    end
    local completed = CompletedSet()
    local tally = NewTally()
    local i = 1
    local function Step()
        local last = math.min(#ids, i + A.CHUNK - 1)
        for n = i, last do
            local ok = pcall(A.Count, A, tally, ids[n], completed)
            if not ok then self.countErrors = (self.countErrors or 0) + 1 end
        end
        i = last + 1
        if i <= #ids then
            After(0, Step)
        else
            self.tally = tally
            local ok, err = pcall(function() A:Evaluate(A:Build(tally)) end)
            if not ok then self.lastError = err end
            self.scanning = false
            if onDone then pcall(onDone) end
            if self.again then
                self.again = false
                After(1, function() A:Scan() end)
            end
        end
    end
    Step()
    return true
end

-- A scan later, once however often it is asked for meanwhile
function A:ScanSoon(delay)
    if self.soon then return end
    self.soon = true
    After(delay or 3, function()
        A.soon = false
        A:Scan(function()
            if QM.Journal and QM.Journal.page == "achievements" then QM.Journal:Refresh() end
            if QM.Hub and QM.Hub.IsShown and QM.Hub:IsShown() then QM.Hub:Refresh() end
        end)
    end)
end

-- For the journal: a scan when the list is old
function A:ScanIfStale(onDone)
    local now = GetTime and GetTime() or 0
    if not self.defs or now - (self.scannedAt or 0) > 30 then return self:Scan(onDone) end
    return false
end

-- ============================================================================
-- What is shown
-- ============================================================================

function A:Defs() return self.defs or {} end

function A:IsEarned(id) return self:Store().earned[id] ~= nil end

function A:Summary()
    local count, points, total, possible = 0, 0, 0, 0
    for _, def in ipairs(self:Defs()) do
        total = total + 1
        possible = possible + def.points
        if self:IsEarned(def.id) then count = count + 1; points = points + def.points end
    end
    return {count = count, total = total, points = points, possible = possible}
end

-- The closest ones not earned yet
function A:Nearest(n)
    local list = {}
    for _, def in ipairs(self:Defs()) do
        if not self:IsEarned(def.id) and def.need > 0 then list[#list + 1] = def end
    end
    table.sort(list, function(a, b)
        local pa, pb = a.have / a.need, b.have / b.need
        if pa ~= pb then return pa > pb end
        return a.id < b.id
    end)
    local out = {}
    for i = 1, math.min(n or 3, #list) do out[i] = list[i] end
    return out
end

-- The account: this character's count and points, for the others to see
function A:RememberCharacter()
    local global = QM.db and QM.db.global
    if not global then return end
    local key = QM.db.keys and QM.db.keys.char or ((UnitName and UnitName("player")) or "?")
    global.achievementChars = global.achievementChars or {}
    local s = self:Summary()
    global.achievementChars[key] = {count = s.count, points = s.points, total = s.total, at = Now()}
end

-- The best character of the account (by points), or nil
function A:Best()
    local global = QM.db and QM.db.global
    local best, bestKey
    for key, entry in pairs(type(global) == "table" and global.achievementChars or {}) do
        if type(entry) == "table" and (not best or (entry.points or 0) > (best.points or 0)) then best, bestKey = entry, key end
    end
    return bestKey, best
end

local function Progress(def)
    return string.format("%s/%s", Thousands(math.min(def.have, def.need)), Thousands(def.need))
end
A.Progress = Progress

-- The journal's page: the summary, then each category
function A:PageItems()
    local items = {}
    if not self:IsEnabled() then
        items[1] = {header = L["ACH_OFF"]}
        return items
    end
    if not self.defs then
        items[1] = {header = L["ACH_COUNTING"]}
        return items
    end
    local s = self:Summary()
    items[#items + 1] = {header = F("ACH_SUMMARY", s.count, s.total, s.points)}
    local bestKey, best = self:Best()
    if bestKey and best then items[#items + 1] = {header = F("ACH_BEST", bestKey, best.points or 0)} end
    local byCat = {}
    for _, def in ipairs(self.defs) do
        byCat[def.cat] = byCat[def.cat] or {}
        table.insert(byCat[def.cat], def)
    end
    for _, cat in ipairs(A.CATEGORIES) do
        local list = byCat[cat]
        if list then
            local done = 0
            for _, def in ipairs(list) do if self:IsEarned(def.id) then done = done + 1 end end
            items[#items + 1] = {header = string.format("%s  (%d/%d)", L[A.CATEGORY_NAMES[cat]], done, #list)}
            for _, def in ipairs(list) do
                local text
                if self:IsEarned(def.id) then
                    text = DONE_MARK .. "|cFF55DD55" .. def.name .. "|r"
                else
                    text = def.name .. "  |cFF8A8A92" .. Progress(def) .. "|r"
                end
                local tip = def.desc
                local at = self:Store().earned[def.id]
                if type(at) == "number" and at > 0 and date then
                    tip = tip .. "|n|cFF55DD55" .. F("ACH_EARNED_ON", date("%Y-%m-%d", at)) .. "|r"
                end
                items[#items + 1] = {text = text, right = tostring(def.points), tip = tip, achievement = def.id}
            end
        end
    end
    return items
end

-- A flight landed (Modules/FlightTimes.lua): one more, and its time in the air
function A:NoteFlight(seconds)
    local store = self:Store()
    store.flights = (tonumber(store.flights) or 0) + 1
    seconds = tonumber(seconds)
    if seconds and seconds > 0 then store.airSeconds = (tonumber(store.airSeconds) or 0) + seconds end
    if self:IsEnabled() then self:ScanSoon(2) end
end

-- A quest handed in: in a group or not, and the gold it gave (QUEST_TURNED_IN)
function A:NoteTurnIn(questId, xpReward, moneyReward)
    local store = self:Store()
    if IsInGroup then
        local ok, grouped = pcall(IsInGroup)
        if ok and grouped == true then store.groupQuests = (tonumber(store.groupQuests) or 0) + 1 end
    end
    local money = tonumber(moneyReward)
    if money and money > 0 then store.questMoney = (tonumber(store.questMoney) or 0) + money end
end

-- ============================================================================
-- Zone progress (2.75.0): the tracker's, the journal's and the statistics' counts
-- ============================================================================

-- These counted only quests handed in while QuestMaster ran, filed under the quest log's
-- zone header, against a total from a list of 38 English zone names - 0 or a wrong number
-- for most zones, for every zone on a client in another language (akimtda).
-- Now as the zone achievements count: the zone's quests this character can take
-- (A:Eligible, not a dungeon's), done by the game's completed flags - the ones done
-- before QuestMaster too. Not switched off with the achievements.

-- The zone's quests, by map: made once, in parts like the scan; nil while it is made
function A:ZoneQuests()
    if self.zoneQuests then return self.zoneQuests end
    if self.zoneQuestsBuilding then return nil end
    local DB = QM.DB
    if not (DB and type(DB.questData) == "table") then return nil end
    self.zoneQuestsBuilding = true
    local ids = {}
    for id in pairs(DB.questData) do ids[#ids + 1] = id end
    local QS = DB.questSchema or {}
    local dungeons = DB.DungeonIndex and DB:DungeonIndex()
    local byArea = dungeons and dungeons.byArea or {}
    local zones = {}
    local i = 1
    local function Add(id)
        local raw = DB.questData[id]
        if type(raw) ~= "table" then return end
        local black = DB.blacklist and DB.blacklist.quests and DB.blacklist.quests[id]
        if black or not A:Eligible(raw, id) then return end
        local area = raw[QS.qArea or 17]
        if type(area) ~= "number" or area <= 0 or byArea[area] then return end
        local map = DB.GetZoneMapId and DB:GetZoneMapId(area)
        if not map then return end
        local list = zones[map]
        if not list then list = {}; zones[map] = list end
        list[#list + 1] = id
    end
    local function Step()
        local last = math.min(#ids, i + A.CHUNK - 1)
        for n = i, last do pcall(Add, ids[n]) end
        i = last + 1
        if i <= #ids then
            After(0, Step)
        else
            A.zoneQuests = zones
            A.zoneQuestsBuilding = false
            -- made later than asked for: the counts there now
            if A.zoneQuestsAsked and QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
        end
    end
    Step()
    if not self.zoneQuests then self.zoneQuestsAsked = true end
    return self.zoneQuests
end

-- The zone the player is in: the map with quests of its own, or else the zone it is part of
function A:CurrentZoneMap()
    local zones = self.zoneQuests or {}
    local ok, map = false, nil
    if C_Map and C_Map.GetBestMapForUnit then ok, map = pcall(C_Map.GetBestMapForUnit, "player") end
    if not ok then return nil end
    for _ = 1, 6 do
        if type(map) ~= "number" then return nil end
        if zones[map] then return map end
        local info = MapInfo(map)
        if not info then return nil end
        if info.mapType == ZONE_TYPE then return map end
        if type(info.mapType) == "number" and info.mapType < ZONE_TYPE then return nil end
        map = info.parentMapID
    end
    return nil
end

-- A map's name, in the client's language
function A:ZoneName(map)
    local info = MapInfo(map)
    return info and type(info.name) == "string" and info.name or nil
end

-- Done and total of one zone's map; 0, 0 while the list is made
function A:ZoneCount(map)
    local zones = self:ZoneQuests()
    local list = zones and map and zones[map]
    if not list then return 0, 0 end
    local done = 0
    for _, id in ipairs(list) do
        if QM.IsQuestCompleted and QM:IsQuestCompleted(id) then done = done + 1 end
    end
    return done, #list
end

-- The map of a zone's name: the player's zone (asked by GetRealZoneText's name or by
-- none), or the zone of the list with that name
function A:ZoneMapByName(name)
    local zones = self:ZoneQuests()
    local here = self:CurrentZoneMap()
    if here and (name == nil or name == self:ZoneName(here)
        or (GetRealZoneText and name == GetRealZoneText())) then
        return here
    end
    if name == nil or not zones then return nil end
    -- looked up once per name (in a dungeon the tracker asks with its name each time)
    self.zoneByName = self.zoneByName or {}
    local known = self.zoneByName[name]
    if known ~= nil then return known or nil end
    local found = false
    for map in pairs(zones) do
        if self:ZoneName(map) == name then found = map break end
    end
    self.zoneByName[name] = found
    return found or nil
end

-- Every zone with a quest done: {map, name, done, total}, the furthest first
function A:ZoneProgressList()
    local list = {}
    for map in pairs(self:ZoneQuests() or {}) do
        local name = self:ZoneName(map)
        if name then
            local done, total = self:ZoneCount(map)
            if done > 0 and total > 0 then
                list[#list + 1] = {map = map, name = name, done = done, total = total}
            end
        end
    end
    table.sort(list, function(a, b)
        local sa, sb = a.done / a.total, b.done / b.total
        if sa ~= sb then return sa > sb end
        return a.name < b.name
    end)
    return list
end

-- ============================================================================
-- Events
-- ============================================================================

if CreateFrame then
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, isLogin, isReload, ...)
        if not A:IsEnabled() then return end
        if event == "PLAYER_ENTERING_WORLD" then
            if not A.started then
                A.started = true
                A:ScanSoon(8)
            end
        elseif event == "QUEST_TURNED_IN" then
            A:NoteTurnIn(isLogin, isReload, select(1, ...))
            A:ScanSoon(3)
        else
            A:ScanSoon(2)
        end
    end)
    A.events = frame
end
