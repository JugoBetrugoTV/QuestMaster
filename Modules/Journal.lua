--[[
    QuestMaster Quest Journal
    -------------------------
    A window with three pages:

      My journey   every quest this character took, handed in or abandoned,
                   with the date, grouped by zone, newest first
      This zone    every quest of the zone you are in and where you stand
                   with it: done, in the log, can be taken, not yet
      Search       every quest of the database, by name or ID
      Session      this session's statistics: XP per hour, time to level,
                   quests, time on the level and played, rested, bags

    A quest in any list opens its details: level, who gives it and who takes
    it back, the objectives, what comes before and after, event, daily or
    breadcrumb - with "arrow to the quest giver" and "link in chat".

    The journey is recorded from now on (db.char.journal, per character);
    what was done before is not known. Questie's "My Journey" gave the idea;
    this is QuestMaster's own code.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local L = QM.L

QM.Journal = QM.Journal or {}
local Journal = QM.Journal

local WIDTH, HEIGHT = 640, 460
local LIST_WIDTH = 300
local ROW_HEIGHT = 18

local function UI() return QM.UI end
local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end
local function Gold()
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then return 1, 0.82, 0.32 end
    local accent = QM.currentTheme and QM.currentTheme.accent
    if accent then return accent[1], accent[2], accent[3] end
    return 1, 0.82, 0
end

-- ============================================================================
-- The record
-- ============================================================================

local function Store()
    local char = QM.db and QM.db.char
    if not char then return {} end
    char.journal = char.journal or {}
    return char.journal
end

local function Zone()
    return (GetRealZoneText and GetRealZoneText()) or ""
end

local function TitleOf(questId)
    local quest = QM.activeQuests and QM.activeQuests[questId]
    if quest and quest.title then return quest.title end
    local info = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
    return info and info.title or ("#" .. questId)
end

function Journal:NoteAccepted(questId)
    if not questId then return end
    local entry = Store()[questId] or {}
    entry.accepted = time and time() or 0
    entry.abandoned = nil
    entry.zone = entry.zone or Zone()
    entry.title = TitleOf(questId)
    local quest = QM.activeQuests and QM.activeQuests[questId]
    entry.level = entry.level or (quest and quest.level)
    Store()[questId] = entry
end

function Journal:NoteTurnedIn(questId)
    if not questId then return end
    local entry = Store()[questId] or {zone = Zone()}
    entry.done = time and time() or 0
    entry.abandoned = nil
    entry.title = entry.title or TitleOf(questId)
    Store()[questId] = entry
    self.lastTurnIn = {id = questId, at = GetTime and GetTime() or 0}
end

-- A quest left the log without being handed in a moment before: abandoned
function Journal:NoteRemoved(questId)
    if not questId then return end
    local last = self.lastTurnIn
    local now = GetTime and GetTime() or 0
    if last and last.id == questId and now - last.at < 5 then return end
    local entry = Store()[questId]
    if entry and not entry.done then entry.abandoned = time and time() or 0 end
end

-- Journey entries, newest first: {questId, entry, when, state}
function Journal:Journey()
    local list = {}
    for questId, entry in pairs(Store()) do
        local state, when = "accepted", entry.accepted or 0
        if entry.done then state, when = "done", entry.done
        elseif entry.abandoned then state, when = "abandoned", entry.abandoned end
        list[#list + 1] = {questId = questId, entry = entry, when = when, state = state}
    end
    table.sort(list, function(a, b) return a.when > b.when end)
    return list
end

-- ============================================================================
-- A quest's state for this character
-- ============================================================================

function Journal:State(questId)
    if QM.IsQuestActive and QM:IsQuestActive(questId) then return "active" end
    if QM.IsQuestCompleted and QM:IsQuestCompleted(questId) then return "done" end
    if QM.IsQuestHidden and QM:IsQuestHidden(questId) then return "hidden" end
    local DB = QM.DB
    local raw = DB and DB.questData and DB.questData[questId]
    if raw and QM.CanAcceptQuest then
        local _, race = UnitRace and UnitRace("player")
        local _, class = UnitClass and UnitClass("player")
        local ok, can = pcall(QM.CanAcceptQuest, QM, raw, (QM.PlayerLevel and QM:PlayerLevel()) or (UnitLevel and UnitLevel("player")) or 1,
            UnitFactionGroup and UnitFactionGroup("player"), race, class)
        if ok and can then return "available" end
    end
    return "later"
end

local STATE_COLOUR = {
    done = "|cFF5FD07A", active = "|cFFFFD700", available = "|cFFFFFFFF", later = "|cFF8A8A92",
    hidden = "|cFF5A5A60", accepted = "|cFFFFD700", abandoned = "|cFFE05A5A",
}
local STATE_WORD = {
    done = "JOURNAL_DONE", active = "JOURNAL_ACTIVE", available = "JOURNAL_AVAILABLE", later = "JOURNAL_LATER",
    hidden = "JOURNAL_HIDDEN", accepted = "JOURNAL_ACTIVE", abandoned = "JOURNAL_ABANDONED",
}
function Journal.StateText(state)
    return (STATE_COLOUR[state] or "") .. L[STATE_WORD[state] or "UNKNOWN"] .. "|r"
end

-- ============================================================================
-- Lists for the pages
-- ============================================================================

local function Readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- Inside an instance: the area it is, from the game's instance ID (Questie's
-- QuestiePlayer:GetCurrentZoneId with QuestieDB's instanceIdToAreaId; the
-- table is WoW Forever's, Database\Forever\Zones.lua), or nil
function Journal.InstanceArea()
    local list = QMData and QMData.instanceIdToAreaId
    if type(list) ~= "table" or not (IsInInstance and GetInstanceInfo) then return nil end
    local ok, inside = pcall(IsInInstance)
    if not (ok and Readable(inside)) then return nil end
    local got, _, _, _, _, _, _, _, instanceId = pcall(GetInstanceInfo)
    instanceId = got and Readable(instanceId) or nil
    return instanceId and list[instanceId] or nil
end

-- An area by its name (the client's language), once per name: a cave or a
-- dungeon's entrance area has no map of its own, so the game reports the
-- continent - but the zone text still names the place (as Questie does)
local areaByName = {}
function Journal.AreaByName(name)
    if type(name) ~= "string" or name == "" or not (C_Map and C_Map.GetAreaInfo) then return nil end
    if areaByName[name] ~= nil then return areaByName[name] or nil end
    local found = false
    for areaId in pairs(QM.DB and QM.DB.areaIdToUiMapId or {}) do
        local ok, areaName = pcall(C_Map.GetAreaInfo, areaId)
        if ok and areaName == name then found = areaId break end
    end
    areaByName[name] = found
    return found or nil
end

-- The zone's quests: the area ID behind this map, from the database's zone list;
-- inside a dungeon its own area and its quest areas, in a cave the zone it names
local function CurrentAreaIds()
    local DB = QM.DB
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local ids = {}
    for areaId, uiMapId in pairs(DB and DB.areaIdToUiMapId or {}) do
        if uiMapId == mapId then ids[areaId] = true end
    end
    local instanceArea = Journal.InstanceArea()
    if instanceArea then
        ids[instanceArea] = true
        local set = QM.DungeonEntrances and QM.DungeonEntrances[(DB and DB.dataFlavor) or "Classic"]
        local entry = type(set) == "table" and set[instanceArea]
        for _, alt in ipairs(type(entry) == "table" and entry[2] or {}) do ids[alt] = true end
    elseif mapId and C_Map and C_Map.GetMapInfo and Enum and Enum.UIMapType then
        local ok, info = pcall(C_Map.GetMapInfo, mapId)
        if ok and type(info) == "table" and type(info.mapType) == "number" and info.mapType <= Enum.UIMapType.Continent then
            local area = Journal.AreaByName(GetRealZoneText and GetRealZoneText())
            if area then ids[area] = true end
        end
    end
    return ids
end

function Journal:ZoneQuests(areaIds)
    local DB = QM.DB
    local list = {}
    if not (DB and DB.questData) then return list end
    areaIds = areaIds or CurrentAreaIds()
    local QS = DB.questSchema or {}
    for questId, raw in pairs(DB.questData) do
        if areaIds[raw[QS.qArea or 17]] then
            local state = self:State(questId)
            if state ~= "hidden" then
                local title = DB.QuestTitle and DB:QuestTitle(questId, raw[1]) or raw[1]
                list[#list + 1] = {questId = questId, title = title, level = raw[QS.qSuggestedLvl or 5], state = state}
            end
        end
    end
    local order = {active = 1, available = 2, later = 3, done = 4}
    table.sort(list, function(a, b)
        if a.state ~= b.state then return (order[a.state] or 9) < (order[b.state] or 9) end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return (a.title or "") < (b.title or "")
    end)
    return list
end

-- ============================================================================
-- Quests by faction (Questie: Journey\tabs\QuestsByFaction): every quest that gives reputation
-- with a faction, how each stands, and how much it gives
-- ============================================================================

-- The factions to choose from: those of the reputation window, in its order
function Journal:Factions()
    local list, seen = {}, {}
    local function Add(id, name, header)
        if type(id) == "number" and id > 0 and not header and name and not seen[id] then
            seen[id] = true
            list[#list + 1] = {id = id, name = name}
        end
    end
    if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        for i = 1, C_Reputation.GetNumFactions() do
            local data = C_Reputation.GetFactionDataByIndex(i)
            if data then Add(data.factionID, data.name, data.isHeader and not data.isHeaderWithRep) end
        end
    elseif GetNumFactions and GetFactionInfo then
        for i = 1, GetNumFactions() do
            local name, _, _, _, _, _, _, _, isHeader, _, hasRep, _, _, factionId = GetFactionInfo(i)
            Add(factionId, name, isHeader and not hasRep)
        end
    end
    return list
end

-- The faction shown: the one chosen, else the one watched, else the first
function Journal:CurrentFaction()
    if self.factionId then return self.factionId end
    if GetWatchedFactionInfo then
        local _, _, _, _, _, factionId = GetWatchedFactionInfo()
        if type(factionId) == "number" and factionId > 0 then return factionId end
    end
    local first = self:Factions()[1]
    return first and first.id or nil
end

function Journal:FactionName(factionId)
    for _, f in ipairs(self:Factions()) do if f.id == factionId then return f.name end end
    if GetFactionInfoByID then
        local name = GetFactionInfoByID(factionId)
        if name then return name end
    end
    return "#" .. tostring(factionId)
end

-- Forever made the Human racial a talent of the Legacy Tree every race can
-- take: Diplomat, 2% more reputation a rank (spell 1225485). Read from the
-- talent tree as Questie does (12.2), kept for a minute; elsewhere 1.
local diplomat = {at = nil, ranks = 0}
local function DiplomatRanks()
    local now = GetTime and GetTime() or 0
    if diplomat.at and now - diplomat.at < 60 then return diplomat.ranks end
    local ranks = 0
    local ok = pcall(function()
        local configId = C_Traits.GetConfigIDBySystemID(45)  -- 45: the Legacy Tree
        local info = configId and C_Traits.GetConfigInfo(configId)
        for _, treeId in ipairs(info and info.treeIDs or {}) do
            for _, nodeId in ipairs(C_Traits.GetTreeNodes(treeId) or {}) do
                local node = C_Traits.GetNodeInfo(configId, nodeId)
                for _, entryId in ipairs(node and node.entryIDs or {}) do
                    local entry = C_Traits.GetEntryInfo(configId, entryId)
                    local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                    if def and def.spellID == 1225485 then
                        ranks = node.currentRank or 0
                        return
                    end
                end
            end
        end
    end)
    diplomat.at, diplomat.ranks = now, ok and ranks or 0
    return diplomat.ranks
end

-- (Questie's QuestieReputation: Forever's Diplomat; elsewhere a human's
-- Diplomacy, a tenth more; and a buff - Modules/QuestieExtras.lua)
function Journal.RepMultiplier()
    local multiplier = 1
    if QM.isForever then
        if C_Traits and C_Traits.GetConfigIDBySystemID then multiplier = multiplier + DiplomatRanks() * 0.02 end
    elseif UnitRace then
        local _, raceFile = UnitRace("player")
        -- a human's Diplomacy; not on Titan Reforged (Questie)
        if raceFile == "Human" and not QM.isTitan then multiplier = multiplier + 0.1 end
    end
    local bonus = QM.QuestBuffBonus and QM:QuestBuffBonus("rep")
    if type(bonus) == "number" and bonus > 0 then multiplier = multiplier + bonus end
    return multiplier
end

-- A reputation reward as the player gets it (rounded as the game shows it)
function Journal.RepGain(gain)
    if type(gain) ~= "number" or gain <= 0 then return gain end
    return math.floor(gain * Journal.RepMultiplier() + 0.5)
end

function Journal:FactionQuests(factionId)
    local DB = QM.DB
    local list = {}
    if not (factionId and DB and DB.questData) then return list end
    local QS = DB.questSchema or {}
    local races = DB.questKeys and DB.questKeys.requiredRaces or 4
    for questId, raw in pairs(DB.questData) do
        local gain
        for _, reward in ipairs(type(raw[QS.qRepReward or 26]) == "table" and raw[QS.qRepReward or 26] or {}) do
            if type(reward) == "table" and reward[1] == factionId and (reward[2] or 0) > 0 then gain = reward[2] end
        end
        local raceMask = raw[races]
        local forUs = not (raceMask and raceMask > 0 and QM.RaceAllowed and not QM:RaceAllowed(raceMask))
        if gain and forUs then
            local state = self:State(questId)
            if state ~= "hidden" then
                local title = DB.QuestTitle and DB:QuestTitle(questId, raw[1]) or raw[1]
                list[#list + 1] = {questId = questId, title = title, level = raw[QS.qSuggestedLvl or 5], state = state, gain = gain}
            end
        end
    end
    local order = {active = 1, available = 2, later = 3, done = 4}
    table.sort(list, function(a, b)
        if a.state ~= b.state then return (order[a.state] or 9) < (order[b.state] or 9) end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return (a.title or "") < (b.title or "")
    end)
    return list
end

function Journal:Search(text, max)
    local list = {}
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" or not (QM.DB and QM.DB.questData) then return list end
    local id = tonumber(text)
    local DB = QM.DB
    for questId, raw in pairs(DB.questData) do
        -- The client's language first; the English title is searched too
        local english = raw[1]
        local title = DB.QuestTitle and DB:QuestTitle(questId, english) or english
        local function Matches(s) return type(s) == "string" and s:lower():find(text, 1, true) end
        if (id and questId == id) or Matches(title) or (english ~= title and Matches(english)) then
            list[#list + 1] = {questId = questId, title = title, level = raw[5], state = self:State(questId)}
        end
    end
    table.sort(list, function(a, b) return (a.title or "") < (b.title or "") end)
    while #list > (max or 200) do table.remove(list) end
    return list
end

-- ============================================================================
-- A quest's details, as lines
-- ============================================================================

local function NpcNames(list)
    local names = {}
    for _, npcId in ipairs(list or {}) do
        local npc = QM.DB and QM.DB.GetNPC and QM.DB:GetNPC(npcId)
        if npc and npc.name then names[#names + 1] = npc.name end
        if #names >= 3 then break end
    end
    return names
end

local function QuestNames(list)
    local names = {}
    for _, id in ipairs(type(list) == "table" and list or {list}) do
        if type(id) == "number" and id ~= 0 then names[#names + 1] = TitleOf(math.abs(id)) end
    end
    return names
end

function Journal:Details(questId)
    local DB = QM.DB
    local info = DB and DB.GetQuest and DB:GetQuest(questId)
    local raw = DB and DB.questData and DB.questData[questId]
    local lines = {}
    local function Add(label, value)
        if value and value ~= "" then lines[#lines + 1] = "|cFF8A8A92" .. label .. "|r  " .. value end
    end
    if not info then
        lines[1] = L["ROUTE_QUEST_UNKNOWN"]
        return TitleOf(questId), lines
    end
    local state = self:State(questId)
    Add(L["STATUS"], Journal.StateText(state))
    Add(L["SORT_LEVEL"], tostring(info.questLevel or "?") .. ((info.minLevel and info.minLevel > 0)
        and ("  |cFF8A8A92(" .. L["JOURNAL_FROM_LEVEL"] .. " " .. info.minLevel .. ")|r") or ""))
    local tag = QM.GetQuestTag and QM:GetQuestTag(questId)
    local notes = {}
    if tag then notes[#notes + 1] = tag end
    local repeats = QM.QuestRepeatText and QM:QuestRepeatText(questId)
    if repeats then notes[#notes + 1] = repeats end
    local event = QM.Events and QM.Events:EventName(questId)
    if event then notes[#notes + 1] = event end
    if QM.Guide and QM.Guide.IsBreadcrumb and QM.Guide.IsBreadcrumb(questId) then notes[#notes + 1] = L["GUIDE_BREADCRUMB"] end
    Add(L["NOTE"], table.concat(notes, ", "))
    Add(L["JOURNAL_GIVER"], table.concat(NpcNames(info.starters and info.starters.npcs), ", "))
    Add(L["TURN_IN_TO"], table.concat(NpcNames(info.enders and info.enders.npcs), ", "))
    local before = QuestNames(raw and raw[13])
    if #before == 0 then before = QuestNames(raw and raw[12]) end
    Add(L["CHAIN_PREVIOUS"], table.concat(before, ", "))
    Add(L["CHAIN_NEXT"], table.concat(QuestNames(raw and raw[22]), ", "))
    local entry = Store()[questId]
    if entry and entry.accepted and date then Add(L["JOURNAL_ACCEPTED"], date("%d.%m.%Y %H:%M", entry.accepted)) end
    if entry and entry.done and date then Add(L["JOURNAL_DONE"], date("%d.%m.%Y %H:%M", entry.done)) end
    if info.description and info.description ~= "" then
        lines[#lines + 1] = " "
        lines[#lines + 1] = "|cFFD8D8DC" .. info.description .. "|r"
    end
    return info.title or TitleOf(questId), lines
end

-- Arrow to the quest giver (its first known place)
function Journal:PointAtGiver(questId)
    local locs = QM.DB and QM.DB.GetQuestStartLocations and QM.DB:GetQuestStartLocations(questId)
    local loc = locs and locs[1]
    if not loc then return false end
    return QM:SetWaypoint(questId, 0, loc.x, loc.y, loc.mapId, TitleOf(questId), true, "journalGiver")
end

-- ============================================================================
-- Session statistics, as sections of label/value rows
-- ============================================================================

local function Num(n) return QM.FormatNumber and QM:FormatNumber(n or 0) or tostring(math.floor(n or 0)) end
local function Dur(s) return QM.FormatPlayTime and QM:FormatPlayTime(s or 0) or tostring(math.floor(s or 0)) end

function Journal:SessionSections()
    local sections = {}
    local function Section(title, rows) if #rows > 0 then sections[#sections + 1] = {title = title, rows = rows} end end

    -- Experience
    local xp, maxXP = UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 0
    local rows = {}
    if maxXP > 0 then
        rows[#rows + 1] = {L["CURRENT_XP"], string.format("%s / %s  |cFF8A8A92(%d%%)|r", Num(xp), Num(maxXP), math.floor(xp / maxXP * 100))}
        rows[#rows + 1] = {L["XP_REMAINING"], Num(maxXP - xp)}
    end
    local perHour = QM.GetXPPerHour and QM:GetXPPerHour() or 0
    rows[#rows + 1] = {L["XP_PER_HOUR_LABEL"], perHour > 0 and Num(perHour) or "-"}
    if QM.FormatTimeToLevel then rows[#rows + 1] = {L["TIME_TO_LEVEL"], QM:FormatTimeToLevel()} end
    local summary = QM.GetStatsSummary and QM:GetStatsSummary() or {}
    rows[#rows + 1] = {L["SESSION_XP"], Num(summary.sessionXP)}
    local sessionTime = (GetTime and GetTime() or 0) - (QM.sessionStartTime or (GetTime and GetTime() or 0))
    rows[#rows + 1] = {L["SESSION_TIME"], Dur(sessionTime)}
    Section(L["SESSION_STATISTICS"], rows)

    -- Quests
    rows = {
        {L["SESSION_QUESTS"], tostring(summary.sessionCompleted or 0)},
        {L["QUESTS_PER_HOUR"], string.format("%.1f", summary.questsPerHour or 0)},
        {L["QUESTS_COMPLETED"], tostring(summary.totalCompleted or 0)},
        {L["AVG_QUEST_TIME"], (summary.averageTime or 0) > 0 and Dur(summary.averageTime) or "-"},
    }
    Section(L["QUEST_STATISTICS"], rows)

    -- The quest log: what is ready to hand in and what all of it brings (the
    -- tracker's fold-out, 2.30.0)
    rows = {}
    if QM.ReadyTurnIns then
        local count, ready = QM:ReadyTurnIns()
        if (count or 0) > 0 then
            rows[#rows + 1] = {L["INFO_READY_QUESTS"], string.format("%d  |cFF55DD55+%s|r", count, Num(ready or 0))}
        end
    end
    if QM.LogQuestXP and maxXP > 0 then
        local logXP = QM:LogQuestXP() or 0
        if logXP > 0 then
            rows[#rows + 1] = {L["INFO_LOG_XP"], string.format("+%s  |cFF8A8A92(%d%%)|r", Num(logXP), math.floor(logXP / maxXP * 100))}
        end
    end
    Section(L["JOURNAL_IN_LOG"], rows)

    -- The reputations followed (Settings > Statistics > Reputation)
    rows = {}
    if QM.GetTrackedReputations and QM.FormatReputation then
        local ok, reps = pcall(QM.GetTrackedReputations, QM)
        for _, rep in ipairs(ok and reps or {}) do
            rows[#rows + 1] = {rep.name or "?", QM:FormatReputation(rep)}
        end
    end
    Section(L["REPUTATION"], rows)

    -- The level: game time from /played where the server has said
    rows = {}
    local onLevel = QM.GetCurrentLevelTime and QM:GetCurrentLevelTime()
    if onLevel and onLevel > 0 then rows[#rows + 1] = {L["CURRENT_LEVEL_LABEL"], Dur(onLevel)} end
    local average = QM.GetAverageLevelTime and QM:GetAverageLevelTime()
    if average then rows[#rows + 1] = {L["AVERAGE_PER_LEVEL"], Dur(average)} end
    local played = QM.Splits and QM.Splits.TotalTime and QM.Splits:TotalTime()
    if played then rows[#rows + 1] = {L["JOURNAL_PLAYED"], Dur(played)} end
    Section(L["LEVEL_TIME"], rows)

    -- Rested
    rows = {}
    local rested = QM.GetRestedXPInfo and QM:GetRestedXPInfo()
    if rested and rested.isRested then
        rows[#rows + 1] = {L["RESTED_AMOUNT"], string.format("%s  |cFF8A8A92(%d%%)|r", Num(rested.amount), math.floor((rested.percent or 0) + 0.5))}
        if rested.bubbles then rows[#rows + 1] = {L["RESTED_BUBBLES"], string.format("%.1f", rested.bubbles)} end
    end
    Section(L["RESTED_XP"], rows)

    -- Bags, durability, the zone
    rows = {}
    if QM.GetBagSpaceInfo then
        local free, total = QM:GetBagSpaceInfo()
        if free and total then rows[#rows + 1] = {L["BAG_SPACE"], string.format("%d / %d %s", free, total, L["FREE"])} end
    end
    if QM.GetDurabilityInfo then
        local lowest = QM:GetDurabilityInfo()
        if lowest then rows[#rows + 1] = {L["DURABILITY"], string.format("%d%%  |cFF8A8A92(%s)|r", lowest, L["LOWEST"])} end
    end
    if QM.GetZoneProgress then
        local zone = Zone()
        local done, total = QM:GetZoneProgress(zone)
        if total and total > 0 then rows[#rows + 1] = {zone, string.format("%d / %d", done, total)} end
    end
    Section(L["STATUS"], rows)
    return sections
end

-- ============================================================================
-- The window
-- ============================================================================

local function FontString(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(QM:GetFont(), size, "")
    fs:SetTextColor(r or 1, g or 1, b or 1)
    fs:SetJustifyH("LEFT")
    return fs
end

local function Pill(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(110, 22)
    if UI() and UI().ThreeSlice and Icon("pill") then
        b.pill = UI().ThreeSlice(b, Icon("pill"), "BACKGROUND")
        b.pill.mid:SetPoint("TOPLEFT", b, "TOPLEFT", 11, 0)
        b.pill.mid:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -11, 0)
        b.pill:SetCapWidth(11)
    end
    b.text = FontString(b, 11)
    b.text:SetPoint("CENTER")
    b.text:SetJustifyH("CENTER")
    b.text:SetText(text)
    function b:Paint(on, hover)
        local r, g, bl = Gold()
        if b.pill and QM.UI.IsAstral() then
            b.pill:SetTexture(Icon(on and "book_button" or "track_chapter"))
            b.pill:SetColor(1, 1, 1, (on or hover) and 1 or 0.78)
            b.text:SetTextColor(1, 0.86, on and 0.35 or 0.64)
            return
        end
        if b.pill then
            if on then b.pill:SetColor(r, g, bl, 0.9) else b.pill:SetColor(1, 1, 1, hover and 0.14 or 0.07) end
        end
        if on then b.text:SetTextColor(0.08, 0.07, 0.04) else b.text:SetTextColor(0.86, 0.87, 0.9) end
    end
    b:SetScript("OnEnter", function(s) s:Paint(s.on, true) end)
    b:SetScript("OnLeave", function(s) s:Paint(s.on, false) end)
    b:SetScript("OnClick", onClick)
    b:Paint(false)
    return b
end

function Journal:Build()
    -- 2.66.0: made anew when the theme or the skin changes (a Hub in its place stays closed here)
    if not self.restyleKnown and QM.UI and QM.UI.OnRestyle then
        self.restyleKnown = true
        QM.UI.OnRestyle(function()
            local f = self.frame
            if not f then return end
            local open = f:IsShown()
            f:Hide()
            self.frame = nil
            if open and self.Show then self:Show() end
        end)
    end
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "QuestMasterJournal", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end end)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterJournal") end

    if UI() and UI().NineSlice then
        f.surface = UI().NineSlice(f, Icon("card"), 10, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        f.surface:SetColor(r, g, b, 0.97)
        if UI().WindowSurface then UI().WindowSurface(f.surface, r, g, b, 0.97, nil, "card") end
        f.outline = UI().NineSlice(f, Icon("border"), 10, nil, nil, "BORDER", 0)
        f.outline:SetColor(1, 1, 1, QM.SkinOutline and QM:SkinOutline(0.1) or 0.1)
    end

    local classic = QM.UI.IsAstral()
    QM.UI.ClassicWindow(f, f, 40, 0.97)
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(20, 20)
    f.logo:SetPoint("TOPLEFT", 14, -12)
    f.logo:SetTexture(Icon(classic and "classic_seal" or "logo"))
    f.title = FontString(f, 13)
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 8, 0)

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(22, 22)
    f.close:SetPoint("TOPRIGHT", classic and -16 or -10, classic and -14 or -10)
    for n = 1, 2 do
        local bar = f.close:CreateTexture(nil, "ARTWORK")
        bar:SetSize(11, 1.6)
        bar:SetPoint("CENTER")
        if classic then bar:SetColorTexture(1, 0.85, 0.43) else bar:SetColorTexture(0.6, 0.6, 0.64, 1) end
        bar:SetRotation(math.rad(n == 1 and 45 or -45))
    end
    f.close:SetScript("OnClick", function() f:Hide() end)
    QM.UI.ClassicAction(f.close)

    -- The pages (QuestMaster's achievements since 2.24.0: six in the width of five)
    f.tabs = {}
    local x = 14
    for _, spec in ipairs({{"journey", "JOURNAL_JOURNEY"}, {"zone", "JOURNAL_ZONE"}, {"faction", "JOURNAL_FACTION"},
                           {"search", "SEARCH"}, {"session", "JOURNAL_SESSION"}, {"achievements", "ACH_PAGE"}}) do
        local key = spec[1]
        local tab = Pill(f, L[spec[2]], function() Journal:ShowPage(key) end)
        tab:SetPoint("TOPLEFT", x, -42)
        tab:SetWidth(96)
        tab.key = key
        f.tabs[key] = tab
        x = x + 101
    end

    -- The faction page: which faction (a menu of the reputation window's)
    f.factionPick = Pill(f, "", function(self)
        if not QM.ShowContextMenu then return end
        local items = {{text = L["JOURNAL_FACTION"], isTitle = true}}
        for _, faction in ipairs(Journal:Factions()) do
            items[#items + 1] = {text = faction.name, func = function()
                Journal.factionId = faction.id
                Journal:Refresh()
            end}
        end
        QM:ShowContextMenu(items, self)
    end)
    f.factionPick:SetSize(LIST_WIDTH - 20, 20)
    f.factionPick:SetPoint("TOPLEFT", 22, -72)
    f.factionPick:Hide()

    -- The session page: two columns of statistics and the two resets
    f.session = CreateFrame("Frame", nil, f)
    f.session:SetPoint("TOPLEFT", 18, -78)
    f.session:SetPoint("BOTTOMRIGHT", -18, 14)
    f.session.lines = {}
    f.session.resetXP = Pill(f.session, L["RESET_XP"], function()
        if QM.ResetXPTracker then QM:ResetXPTracker() end
        Journal:Refresh()
    end)
    f.session.resetXP:SetSize(130, 22)
    f.session.resetXP:SetPoint("BOTTOMLEFT", 0, 0)
    f.session.resetSession = Pill(f.session, L["RESET_SESSION"], function()
        if QM.ResetSessionStats then QM:ResetSessionStats() end
        Journal:Refresh()
    end)
    f.session.resetSession:SetSize(130, 22)
    f.session.resetSession:SetPoint("LEFT", f.session.resetXP, "RIGHT", 8, 0)
    f.session:Hide()

    f.search = QM.UI.InputBox(f, "book_field")
    f.search:SetSize(LIST_WIDTH - 20, 20)
    f.search:SetPoint("TOPLEFT", 22, -72)
    f.search:SetAutoFocus(false)
    f.search:SetScript("OnTextChanged", function(s, user) if user then Journal:Refresh() end end)
    f.search:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    f.search:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)

    -- The list, scrolling
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", 14, -98)
    -- as tall as the window (it can be resized, 2.30.0)
    scroll:SetPoint("BOTTOMLEFT", 14, 14)
    scroll:SetWidth(LIST_WIDTH)
    f.list = CreateFrame("Frame", nil, scroll)
    f.list:SetSize(LIST_WIDTH, 10)
    scroll:SetScrollChild(f.list)
    f.scroll = scroll
    if UI() and UI().AttachScrollBar then
        f.scrollBar = UI().AttachScrollBar(scroll, {width = 3, gap = 3, fade = true})
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange() or 0
        s:SetVerticalScroll(math.max(0, math.min(range, s:GetVerticalScroll() - delta * 40)))
        if f.scrollBar and f.scrollBar.Refresh then f.scrollBar:Refresh() end
    end)
    f.rows = {}

    -- The details
    f.detail = CreateFrame("Frame", nil, f)
    f.detail:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 18, 26)
    f.detail:SetPoint("BOTTOMRIGHT", -16, 14)
    f.detail.title = FontString(f.detail, 14)
    f.detail.title:SetPoint("TOPLEFT", 0, 0)
    f.detail.title:SetPoint("RIGHT", f.detail, "RIGHT", 0, 0)
    f.detail.text = FontString(f.detail, 11, 0.86, 0.87, 0.9)
    f.detail.text:SetPoint("TOPLEFT", f.detail.title, "BOTTOMLEFT", 0, -10)
    f.detail.text:SetPoint("RIGHT", f.detail, "RIGHT", 0, 0)
    f.detail.text:SetJustifyV("TOP")
    f.detail.text:SetSpacing(3)
    f.detail.arrow = Pill(f.detail, L["JOURNAL_ARROW"], function()
        if Journal.selected then Journal:PointAtGiver(Journal.selected) end
    end)
    f.detail.arrow:SetSize(150, 22)
    f.detail.arrow:SetPoint("BOTTOMLEFT", 0, 0)
    f.detail.link = Pill(f.detail, L["LINK_IN_CHAT"], function()
        if Journal.selected and QM.LinkQuestToChat then QM:LinkQuestToChat(Journal.selected) end
    end)
    f.detail.link:SetSize(130, 22)
    f.detail.link:SetPoint("LEFT", f.detail.arrow, "RIGHT", 8, 0)

    f.elapsed = 0
    f:SetScript("OnUpdate", function(s, dt)
        s.elapsed = s.elapsed + (dt or 0)
        if s.elapsed >= 2 and Journal.page == "session" then
            s.elapsed = 0
            Journal:DrawSession()
        end
    end)

    -- Bigger or smaller: the details and the session's columns take the width
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(f, {key = "journal", minW = WIDTH, minH = 360, onSize = function() Journal:Refresh() end})
    end
    f:Hide()
    self.frame = f
    return f
end

local function Row(f, n)
    local row = f.rows[n]
    if row then return row end
    row = CreateFrame("Button", nil, f.list)
    row:SetHeight(ROW_HEIGHT)
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.06)
    row.hover:Hide()
    row.text = FontString(row, 11)
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", -70, 0)
    row.text:SetWordWrap(false)
    row.right = FontString(row, 10, 0.55, 0.56, 0.6)
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(s)
        if s.questId then s.hover:Show() end
        -- an achievement says what it wants
        if s.tip and GameTooltip then
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetText(s.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(s)
        s.hover:Hide()
        if s.tip and GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(s) if s.questId then Journal:Select(s.questId) end end)
    f.rows[n] = row
    return row
end

-- Items for the page: {header = text} or {questId, text, right}; the search's
-- words from `searchText` (the all-in-one window, Modules/Hub.lua) or this window's box
function Journal:PageItems(page, searchText)
    if page == "achievements" then
        return QM.Achievements and QM.Achievements:PageItems() or {}
    end
    local items = {}
    if page == "journey" then
        local byZone, order = {}, {}
        for _, e in ipairs(self:Journey()) do
            local zone = (e.entry.zone and e.entry.zone ~= "") and e.entry.zone or L["OTHER"]
            if not byZone[zone] then byZone[zone] = {}; order[#order + 1] = zone end
            table.insert(byZone[zone], e)
        end
        for _, zone in ipairs(order) do
            items[#items + 1] = {header = zone}
            for _, e in ipairs(byZone[zone]) do
                items[#items + 1] = {questId = e.questId,
                    text = (STATE_COLOUR[e.state] or "") .. (e.entry.title or TitleOf(e.questId)) .. "|r",
                    right = (date and e.when > 0) and date("%d.%m.", e.when) or ""}
            end
        end
        if #items == 0 then items[1] = {header = L["JOURNAL_EMPTY"]} end
    elseif page == "faction" then
        local factionId = self:CurrentFaction()
        local lastState
        for _, q in ipairs(self:FactionQuests(factionId)) do
            if q.state ~= lastState then
                items[#items + 1] = {header = Journal.StateText(q.state)}
                lastState = q.state
            end
            items[#items + 1] = {questId = q.questId,
                text = (STATE_COLOUR[q.state] or "") .. (q.title or TitleOf(q.questId)) .. "|r",
                right = "+" .. tostring(Journal.RepGain(q.gain))}
        end
        if #items == 0 then items[1] = {header = L["JOURNAL_NO_FACTION"]} end
    else
        local list = page == "zone" and self:ZoneQuests() or self:Search(searchText or (self.frame and self.frame.search:GetText()))
        local lastState
        for _, q in ipairs(list) do
            if page == "zone" and q.state ~= lastState then
                items[#items + 1] = {header = Journal.StateText(q.state)}
                lastState = q.state
            end
            items[#items + 1] = {questId = q.questId,
                text = (STATE_COLOUR[q.state] or "") .. (q.title or TitleOf(q.questId)) .. "|r",
                right = q.level and q.level > 0 and ("[" .. q.level .. "]") or ""}
        end
        if #items == 0 then
            items[1] = {header = page == "search" and L["JOURNAL_SEARCH_HINT"] or L["JOURNAL_NO_ZONE"]}
        end
    end
    return items
end

local function SessionLine(f, n)
    local line = f.session.lines[n]
    if line then return line end
    line = {label = FontString(f.session, 11, 0.6, 0.61, 0.66), value = FontString(f.session, 11, 0.93, 0.93, 0.95)}
    line.value:SetJustifyH("RIGHT")
    f.session.lines[n] = line
    return line
end

-- Two columns: sections go to whichever column is shorter
function Journal:DrawSession()
    local f = self.frame
    local width = ((f:GetWidth() or WIDTH) - 36 - 24) / 2
    local heights = {0, 0}
    local n = 0
    for _, section in ipairs(self:SessionSections()) do
        local col = heights[1] <= heights[2] and 1 or 2
        local x, y = (col - 1) * (width + 24), heights[col]
        n = n + 1
        local head = SessionLine(f, n)
        head.label:ClearAllPoints()
        head.label:SetPoint("TOPLEFT", f.session, "TOPLEFT", x, -y)
        head.label:SetText(AccentCode() .. section.title .. "|r")
        head.value:SetText("")
        head.label:Show(); head.value:Show()
        y = y + 20
        for _, row in ipairs(section.rows) do
            n = n + 1
            local line = SessionLine(f, n)
            line.label:ClearAllPoints()
            line.label:SetPoint("TOPLEFT", f.session, "TOPLEFT", x + 8, -y)
            line.value:ClearAllPoints()
            line.value:SetPoint("TOPRIGHT", f.session, "TOPLEFT", x + width, -y)
            line.label:SetText(row[1])
            line.value:SetText(row[2])
            line.label:Show(); line.value:Show()
            y = y + 17
        end
        heights[col] = y + 12
    end
    for i = n + 1, #f.session.lines do
        f.session.lines[i].label:Hide()
        f.session.lines[i].value:Hide()
    end
    self.sessionLines = n
end

function Journal:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local page = self.page or "journey"
    for key, tab in pairs(f.tabs) do tab.on = key == page; tab:Paint(tab.on) end
    local session = page == "session"
    f.session:SetShown(session)
    f.scroll:SetShown(not session)
    if f.scrollBar then f.scrollBar:SetShown(not session) end
    f.detail:SetShown(not session and self.selected ~= nil)
    if session then
        f.search:Hide()
        if f.factionPick then f.factionPick:Hide() end
        self:DrawSession()
        return
    end
    f.search:SetShown(page == "search")
    if f.factionPick then
        f.factionPick:SetShown(page == "faction")
        if page == "faction" then
            local id = self:CurrentFaction()
            f.factionPick.text:SetText(id and (self:FactionName(id) .. "  v") or L["JOURNAL_NO_FACTION"])
        end
    end
    local items = self:PageItems(page)
    local y = 0
    for n, item in ipairs(items) do
        local row = Row(f, n)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -y)
        row.tip = item.tip
        if item.header then
            row.questId = nil
            row.text:SetText(AccentCode() .. item.header .. "|r")
            row.right:SetText("")
        else
            row.questId = item.questId
            row.text:SetText("   " .. item.text)
            row.right:SetText(item.right or "")
        end
        row:Show()
        y = y + ROW_HEIGHT
    end
    for n = #items + 1, #f.rows do f.rows[n]:Hide() end
    f.list:SetHeight(math.max(10, y))
    if f.scrollBar and f.scrollBar.Refresh then f.scrollBar:Refresh() end
    self:ShowDetails()
end

function Journal:Select(questId)
    self.selected = questId
    self:ShowDetails()
end

function Journal:ShowDetails()
    local f = self.frame
    if not f then return end
    local id = self.page ~= "achievements" and self.selected or nil
    f.detail:SetShown(id ~= nil)
    if not id then return end
    local title, lines = self:Details(id)
    f.detail.title:SetText(title)
    f.detail.text:SetText(table.concat(lines, "\n"))
end

function Journal:ShowPage(page)
    self.page = page
    self:Refresh()
    -- an old list is counted again, then shown
    if page == "achievements" and QM.Achievements then
        QM.Achievements:ScanIfStale(function() Journal:Refresh() end)
    end
end

function Journal:Toggle(page)
    -- The all-in-one window has the journal's pages (Modules/Hub.lua); this one
    -- opens while Settings > Statistics "All-in-one window" is off
    if QM.Hub and QM.Hub.IsEnabled and QM.Hub:IsEnabled() then return QM.Hub:Toggle(page) end
    local f = self:Build()
    if f:IsShown() and not page then f:Hide() return end
    f.title:SetText("Quest|cFFFFFFFFMaster|r  |cFF8A8A92" .. L["JOURNAL"] .. "|r")
    local r, g, b = Gold()
    f.title:SetTextColor(r, g, b)
    f:Show()
    self:ShowPage(page or self.page or "journey")
    if QM.UI and QM.UI.FadeIn then QM.UI.FadeIn(f, 0.18, 8) end
end

-- ============================================================================
-- Wiring
-- ============================================================================

function QM:InitializeJournal()
    if Journal.events or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, a1, a2)
        if event == "QUEST_ACCEPTED" then
            local _, questId = QM.QL and QM.QL.ResolveQuestEvent and QM.QL.ResolveQuestEvent(a1, a2)
            Journal:NoteAccepted(questId or (type(a2) == "number" and a2) or nil)
        elseif event == "QUEST_TURNED_IN" then
            Journal:NoteTurnedIn(a1)
        elseif event == "QUEST_REMOVED" then
            Journal:NoteRemoved(a1)
        end
        if Journal.frame and Journal.frame:IsShown() then Journal:Refresh() end
    end)
    Journal.events = frame
end
