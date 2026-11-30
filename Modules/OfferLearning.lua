--[[
    QuestMaster offer learning
    --------------------------
    The bundled database knows which quests an NPC gives, and which levels,
    races, skills and earlier quests they ask for - from Classic Era. WoW
    Forever differs here and there: a quest the database says is available is
    not on offer (CurseForge: "Root Samples" is not given in Ratchet with
    herbalism 12). The pin and the guide step were then there for nothing.

    Whoever talks to the NPC sees what is really on offer. When the window
    opens, the quests the database expects from this NPC for this character
    are compared with the list the game shows; one that is missing is
    remembered as "not on offer at this level (and at this skill rank)" and
    left off the map and out of the guide until the character is further on.
    One that is on offer again is forgotten.

    Careful where it matters: a window that shows no quests at all is only
    believed when it has no gossip options either (a sub-page of a menu shows
    none), and a list given by titles only counts when at least one title of
    it is one of this NPC's quests in the database (otherwise the language
    does not line up and nothing is learned). Daily and repeatable quests are
    left out: they are off and on by the clock.

    Switched by Options -> Guide -> Learned quests; switching it off forgets
    what was learned.

    Dailies of the day (Questie's AvailableQuests, unavailableDailyQuestsByNpc):
    an NPC with a pool of dailies offers some of them today. A daily this
    character could take that the window does not show is left off the map
    and out of the guide until the daily reset (GetQuestResetTime), for every
    character of the realm (db.global.dailyNotToday). One shown again is
    forgotten. Switched by Options -> Guide -> "Dailies of the day".

    Daily quest groups (Mists; Questie's DailyQuests, Database\MoP\
    DailyHubs.lua): a group offers so many of its dailies a day. Once the
    day's are taken or done the rest are left off the map and out of the
    guide; so are groups another one shuts out, groups whose earlier group is
    not done, and groups of a story's other stage. Switched by Options ->
    Guide -> "Daily quest groups".
]]

local addonName, QM = ...

QM.OfferLearning = QM.OfferLearning or {}
local OL = QM.OfferLearning

-- ============================================================================
-- What is remembered
-- ============================================================================

local function Store()
    local char = QM.db and QM.db.char
    if not char then return {} end
    char.notOffered = char.notOffered or {}
    return char.notOffered
end

function OL:Enabled()
    local discovery = QM.db and QM.db.profile and QM.db.profile.discovery
    return not (discovery and discovery.learnNotOffered == false)
end

function OL:Forget()
    if QM.db and QM.db.char then QM.db.char.notOffered = {} end
    if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
end

local function PlayerLevel()
    if QM.PlayerLevel then return QM:PlayerLevel() end
    return (UnitLevel and UnitLevel("player")) or 1
end

-- Left off the map and the guide? Until the character has gone past what it
-- was when the quest was found missing: a level higher, or a higher rank of
-- the skill the quest asks for.
function OL:IsKnownNotOffered(questId)
    if not self:Enabled() then return false end
    local store = Store()
    local entry = store[questId]
    if not entry then return false end
    if QM.activeQuests and QM.activeQuests[questId] then
        store[questId] = nil
        return false
    end
    if PlayerLevel() > (entry.level or 0) then
        store[questId] = nil
        return false
    end
    if entry.skillId and entry.rank and QM.GetPlayerSkillRank then
        local rank = QM:GetPlayerSkillRank(entry.skillId)
        if type(rank) == "number" and rank > entry.rank then
            store[questId] = nil
            return false
        end
    end
    return true
end

-- ============================================================================
-- Dailies of the day
-- ============================================================================

function OL:DailiesEnabled()
    local discovery = QM.db and QM.db.profile and QM.db.profile.discovery
    return not (discovery and discovery.learnDailies == false)
end

-- This realm's: {quests = {[questId] = true}, resetAt = time}; a new one after the reset
function OL:DailyStore()
    local global = QM.db and QM.db.global
    if not global then
        self.looseDaily = self.looseDaily or {quests = {}}
        return self.looseDaily
    end
    global.dailyNotToday = global.dailyNotToday or {}
    local realm = (GetRealmName and GetRealmName()) or "?"
    local store = global.dailyNotToday[realm]
    local now = (time and time()) or 0
    if type(store) ~= "table" or (store.resetAt and now >= store.resetAt) then
        store = {quests = {}}
        global.dailyNotToday[realm] = store
    end
    store.quests = store.quests or {}
    return store
end

function OL:IsDailyNotToday(questId)
    if not self:DailiesEnabled() then return false end
    if QM.activeQuests and QM.activeQuests[questId] then return false end
    return self:DailyStore().quests[questId] == true
end

function OL:ForgetDailies()
    if QM.db and QM.db.global then QM.db.global.dailyNotToday = {} end
    self.looseDaily = nil
    if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
end

-- The NPC's dailies this character could take now (none of them done today)
function OL:ExpectedDailies(npcId)
    local DB = QM.DB
    if not (DB and DB.npcData and DB.questData and DB.npcKeys and DB.questKeys and QM.GetQuestRepeat) then return {} end
    local npc = DB.npcData[npcId]
    local starts = npc and npc[DB.npcKeys.questStarts]
    if type(starts) ~= "table" then return {} end
    local level = PlayerLevel()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local race = UnitRace and select(2, UnitRace("player"))
    local class = UnitClass and select(2, UnitClass("player"))
    local list = {}
    for _, questId in ipairs(starts) do
        local questData = DB.questData[questId]
        if questData and QM:GetQuestRepeat(questId) == "daily"
            and not (QM.activeQuests and QM.activeQuests[questId])
            and not (QM.IsQuestCompleted and QM:IsQuestCompleted(questId))
            and not (QM.IsQuestHidden and QM:IsQuestHidden(questId))
            and QM:CanAcceptQuest(questData, level, faction, race, class) then
            list[#list + 1] = {id = questId, data = questData}
        end
    end
    return list
end

-- After a window was read and believed: today's dailies, shown or not
function OL:CheckDailies(npcId, offered)
    if not self:DailiesEnabled() then return 0 end
    local DB = QM.DB
    local dailies = self:ExpectedDailies(npcId)
    if #dailies == 0 then return 0 end
    local store = self:DailyStore()
    if not store.resetAt and GetQuestResetTime then
        local ok, seconds = pcall(GetQuestResetTime)
        if ok and type(seconds) == "number" and seconds > 0 then store.resetAt = ((time and time()) or 0) + seconds end
    end
    local hidden = 0
    for _, quest in ipairs(dailies) do
        local here
        if offered.byTitle then
            for _, name in ipairs(OL.TitlesOf(DB, quest.id, quest.data)) do
                if offered.titles[name] then here = true break end
            end
        else
            here = offered.ids[quest.id] == true
        end
        if here then
            store.quests[quest.id] = nil
        else
            store.quests[quest.id] = true
            hidden = hidden + 1
        end
    end
    return hidden
end

-- ============================================================================
-- Daily quest groups (Mists)
-- ============================================================================

function OL:HubsEnabled()
    local discovery = QM.db and QM.db.profile and QM.db.profile.discovery
    return not (discovery and discovery.dailyHubs == false)
end

-- The groups a quest is in (Questie's hubQuestLookup), worked out once
local hubLookup, hubLookupOf
function OL:HubsOf(questId)
    local hubs = QMData and QMData.dailyHubs
    if type(hubs) ~= "table" then return nil end
    if hubLookupOf ~= hubs then
        hubLookup, hubLookupOf = {}, hubs
        for _, hub in pairs(hubs) do
            for _, id in ipairs(hub.quests or {}) do
                hubLookup[id] = hubLookup[id] or {}
                table.insert(hubLookup[id], hub)
            end
        end
    end
    return hubLookup[questId]
end

-- What the groups' rules read, asked of the game each time: handed in (a
-- daily: today) and in the log
local handedIn = setmetatable({}, {__index = function(_, id)
    return QM.IsQuestCompleted ~= nil and QM:IsQuestCompleted(id) == true
end})
local inLog = setmetatable({}, {__index = function(_, id)
    return QM.activeQuests ~= nil and QM.activeQuests[id] ~= nil
end})

local function Taken(hub, orInLog)
    local n = 0
    for _, id in ipairs(hub.quests or {}) do
        if handedIn[id] or (orInLog and inLog[id]) then n = n + 1 end
    end
    return n
end

-- Questie's _ShouldBeHidden: a group that offers nothing more now
function OL.HubClosed(hub)
    local hubs = QMData and QMData.dailyHubs or {}
    if hub.IsActive then
        local ok, active = pcall(hub.IsActive, handedIn, inLog)
        if ok and not active then return true end
    end
    for hubId in pairs(hub.exclusiveHubs or {}) do
        local other = hubs[hubId]
        if other and Taken(other, true) > 0 then return true end
    end
    if Taken(hub, true) >= (hub.limit or math.huge) then return true end
    local single = hub.preQuestHubsSingle or {}
    if next(single) then
        local open = false
        for hubId in pairs(single) do
            local pre = hubs[hubId]
            if pre and Taken(pre, false) >= (pre.limit or math.huge) then open = true break end
        end
        if not open then return true end
    end
    for hubId in pairs(hub.preQuestHubsGroup or {}) do
        local pre = hubs[hubId]
        if pre and Taken(pre, false) < (pre.limit or math.huge) then return true end
    end
    return false
end

-- Left out: every group the quest is in offers nothing more now. Worked out
-- once a frame - a map update asks for each quest of each quest giver.
local closedAt, closed = nil, {}
function OL:IsHubClosed(questId)
    if not self:HubsEnabled() then return false end
    local list = self:HubsOf(questId)
    if not list then return false end
    if QM.activeQuests and QM.activeQuests[questId] then return false end
    local now = GetTime and GetTime() or 0
    if closedAt ~= now then closedAt, closed = now, {} end
    for _, hub in ipairs(list) do
        local shut = closed[hub]
        if shut == nil then
            shut = OL.HubClosed(hub)
            closed[hub] = shut
        end
        if not shut then return false end
    end
    return true
end

function QM:IsKnownNotOffered(questId)
    return OL:IsKnownNotOffered(questId) or OL:IsDailyNotToday(questId) or OL:IsHubClosed(questId)
end

-- ============================================================================
-- Reading the window
-- ============================================================================

local function Norm(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    return text:lower()
end
OL.Norm = Norm

function OL.NpcIdFromGUID(guid)
    if type(guid) ~= "string" then return nil end
    local unitType, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if unitType ~= "Creature" and unitType ~= "Vehicle" then return nil end
    return tonumber(id)
end

local UNITS = {"npc", "questnpc", "target"}
local function InteractingNpc()
    for _, unit in ipairs(UNITS) do
        local guid = UnitGUID and UnitGUID(unit)
        local id = OL.NpcIdFromGUID(guid)
        if id then return id end
    end
    return nil
end

-- What the window offers: {ids = {[questId] = true}, titles = {[title] = true},
-- byTitle = bool, count = n, hasOptions = bool}; nil where the client says
-- nothing we can read. Gossip by ID where the client gives IDs, the quest
-- greeting by title; the old gossip list has no fixed layout and is not read.
function OL:ReadWindow(kind)
    local offered = {ids = {}, titles = {}, count = 0, byTitle = false, hasOptions = false}
    if kind == "gossip" then
        if not (C_GossipInfo and C_GossipInfo.GetAvailableQuests) then return nil end
        local ok, list = pcall(C_GossipInfo.GetAvailableQuests)
        if not ok or type(list) ~= "table" then return nil end
        for _, quest in ipairs(list) do
            if type(quest.questID) == "number" then offered.ids[quest.questID] = true end
            local title = Norm(quest.title)
            if title then offered.titles[title] = true end
            offered.count = offered.count + 1
        end
        if C_GossipInfo.GetOptions then
            local okOptions, options = pcall(C_GossipInfo.GetOptions)
            offered.hasOptions = okOptions and type(options) == "table" and #options > 0
        else
            offered.hasOptions = true      -- cannot tell: do not believe an empty list
        end
        return offered
    elseif kind == "greeting" then
        if not (GetNumAvailableQuests and GetAvailableTitle) then return nil end
        local okCount, n = pcall(GetNumAvailableQuests)
        if not okCount or type(n) ~= "number" then return nil end
        offered.byTitle = true
        for i = 1, n do
            local okTitle, title = pcall(GetAvailableTitle, i)
            title = okTitle and Norm(title) or nil
            if title then offered.titles[title] = true end
            offered.count = offered.count + 1
        end
        return offered
    end
    return nil
end

-- The titles a quest goes by: the client's language and the English one
local function TitlesOf(DB, questId, questData)
    local names = {}
    local raw = questData[DB.questKeys.name]
    if raw then names[#names + 1] = Norm(raw) end
    if DB.QuestTitle then
        local ok, localized = pcall(DB.QuestTitle, DB, questId, raw)
        if ok and localized then names[#names + 1] = Norm(localized) end
    end
    return names
end

OL.TitlesOf = TitlesOf

-- ============================================================================
-- Learning
-- ============================================================================

-- The quests this character should be offered by the NPC, by the database
function OL:Expected(npcId)
    local DB = QM.DB
    if not (DB and DB.npcData and DB.questData and DB.npcKeys and DB.questKeys) then return nil end
    local npc = DB.npcData[npcId]
    local starts = npc and npc[DB.npcKeys.questStarts]
    if type(starts) ~= "table" then return nil end

    local level = PlayerLevel()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local race = UnitRace and select(2, UnitRace("player"))
    local class = UnitClass and select(2, UnitClass("player"))
    local expected = {}
    for _, questId in ipairs(starts) do
        local questData = DB.questData[questId]
        if questData
            and not (QM.activeQuests and QM.activeQuests[questId])
            and not (QM.IsQuestCompleted and QM:IsQuestCompleted(questId))
            and not (QM.IsQuestHidden and QM:IsQuestHidden(questId))
            and not (QM.GetQuestRepeat and QM:GetQuestRepeat(questId))
            and QM:CanAcceptQuest(questData, level, faction, race, class) then
            expected[#expected + 1] = {id = questId, data = questData}
        end
    end
    return expected, starts
end

-- Compare, remember, forget. Returns the number of quests found missing.
function OL:Check(kind)
    if not self:Enabled() then return 0 end
    local npcId = InteractingNpc()
    if not npcId then return 0 end
    local offered = self:ReadWindow(kind)
    if not offered then return 0 end
    local DB = QM.DB
    local expected, starts = self:Expected(npcId)
    if not expected then return 0 end

    -- A window with no quests in it: only a plain one (no menu of options)
    if offered.count == 0 and offered.hasOptions then return 0 end

    -- By title: only when some title of the window is one of this NPC's
    -- quests in the database - then the language lines up
    if offered.byTitle and offered.count > 0 then
        local aligned = false
        for _, questId in ipairs(starts) do
            local questData = DB.questData[questId]
            if questData then
                for _, name in ipairs(TitlesOf(DB, questId, questData)) do
                    if offered.titles[name] then aligned = true break end
                end
            end
            if aligned then break end
        end
        if not aligned then return 0 end
    end

    local store, missing = Store(), 0
    local level = PlayerLevel()
    for _, quest in ipairs(expected) do
        local here
        if offered.byTitle then
            for _, name in ipairs(TitlesOf(DB, quest.id, quest.data)) do
                if offered.titles[name] then here = true break end
            end
        else
            here = offered.ids[quest.id] == true
        end
        if here then
            store[quest.id] = nil
        else
            local skill = quest.data[DB.questKeys.requiredSkill]
            local entry = {level = level}
            if type(skill) == "table" and skill[1] then
                entry.skillId = skill[1]
                if QM.GetPlayerSkillRank then
                    local rank = QM:GetPlayerSkillRank(skill[1])
                    if type(rank) == "number" then entry.rank = rank end
                end
            end
            store[quest.id] = entry
            missing = missing + 1
        end
    end
    -- Quests that are on offer again, among those remembered for this NPC
    for _, questId in ipairs(starts) do
        if offered.ids[questId] then store[questId] = nil end
    end
    local notToday = self:CheckDailies(npcId, offered)
    if missing > 0 or notToday > 0 or next(offered.ids) then
        if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
        if QM.UpdateMapPins then QM:UpdateMapPins() end
    end
    return missing
end

-- The game's windows: called when one opens
function OL:OnGossipShow() return self:Check("gossip") end
function OL:OnQuestGreeting() return self:Check("greeting") end
