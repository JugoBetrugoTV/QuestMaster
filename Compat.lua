--[[
    QuestMaster API Compatibility Layer
    -----------------------------------
    The quest log API exists twice in WoW: the original globals
    (GetNumQuestLogEntries, GetQuestLogTitle, SelectQuestLogEntry, ...) and the
    modern C_QuestLog namespace. Classic Era, TBC Anniversary and MoP Classic
    still ship the globals. WoW Forever (1.60.1) does not - it only has
    C_QuestLog, which is why the very first quest log scan died there with
    "attempt to call a nil value".

    This file provides one legacy-shaped wrapper per call the addon makes. Each
    wrapper uses the real global when the client has it, so nothing changes on
    the clients that already worked, and rebuilds the same return values from
    C_QuestLog otherwise. Where neither exists it degrades quietly instead of
    erroring, and says so in /qm api.

    The call sites stay untouched: each file that needs them pulls the wrappers
    in as file-local upvalues right after its header, e.g.

        local GetNumQuestLogEntries = QM.QL.GetNumQuestLogEntries

    so the name resolves to the wrapper inside that file and nowhere else. No
    Blizzard global is ever overwritten - other addons check for these to detect
    the client they are running on.

    This file must load directly after VersionDetect.lua.
]]

local addonName, QM = ...

local QL = {}
QM.QL = QL

-- Where each wrapper ended up: "legacy" (client global), "modern" (C_QuestLog)
-- or "missing". Printed by /qm api, which is the quickest way to find out what
-- a new client actually offers.
QL.status = {}

local CQL = C_QuestLog

local function Mark(name, legacy, modern)
    QL.status[name] = legacy and "legacy" or (modern and "modern" or "missing")
end

-- ============================================================================
-- Reading the quest log
-- ============================================================================

local L_GetNumQuestLogEntries = _G.GetNumQuestLogEntries
local M_GetNumQuestLogEntries = CQL and CQL.GetNumQuestLogEntries
Mark("GetNumQuestLogEntries", L_GetNumQuestLogEntries, M_GetNumQuestLogEntries)

-- Returns numEntries (headers included), numQuests - same as both originals.
function QL.GetNumQuestLogEntries()
    if L_GetNumQuestLogEntries then return L_GetNumQuestLogEntries() end
    if M_GetNumQuestLogEntries then return M_GetNumQuestLogEntries() end
    return 0, 0
end

local L_GetQuestLogTitle = _G.GetQuestLogTitle
local M_GetInfo = CQL and CQL.GetInfo
Mark("GetQuestLogTitle", L_GetQuestLogTitle, M_GetInfo)

-- Returns the eight values this addon reads:
-- title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questID
function QL.GetQuestLogTitle(index)
    if L_GetQuestLogTitle then return L_GetQuestLogTitle(index) end
    if not M_GetInfo then return nil end

    local info = M_GetInfo(index)
    if not info then return nil end

    -- The modern info table has no isComplete field - completion lives on the
    -- quest, not on the log entry. Rebuild the legacy tri-state: 1 complete,
    -- -1 failed, nil still running.
    local isComplete
    local questID = info.questID
    if not info.isHeader and questID then
        if CQL.IsComplete and CQL.IsComplete(questID) then
            isComplete = 1
        elseif CQL.IsFailed and CQL.IsFailed(questID) then
            isComplete = -1
        end
    end

    -- The numbering of `frequency`: the legacy call says 1 normal, 2 daily,
    -- 3 weekly, which is what the rest of the addon reads (a repeatable quest
    -- is `> 1`). C_QuestLog.GetInfo uses Enum.QuestFrequency: 0 default, 1
    -- daily, 2 weekly, 3 reset by the scheduler. Passed on as it came, a
    -- daily quest read as a normal one on WoW Forever - and so was handed
    -- over to the route engine as "done once".
    local frequency = (tonumber(info.frequency) or 0) + 1

    return info.title, info.level, info.suggestedGroup, info.isHeader,
        info.isCollapsed, isComplete, frequency, questID
end

-- The modern objective and selection calls are keyed by quest ID, the legacy
-- ones by log index, so the shims have to translate.
local function QuestIdForIndex(index)
    if not index then return nil end
    local _, _, _, isHeader, _, _, _, questID = QL.GetQuestLogTitle(index)
    if isHeader then return nil end
    return questID
end
QL.QuestIdForIndex = QuestIdForIndex

local L_GetNumQuestLeaderBoards = _G.GetNumQuestLeaderBoards
local M_GetNumQuestObjectives = CQL and CQL.GetNumQuestObjectives
Mark("GetNumQuestLeaderBoards", L_GetNumQuestLeaderBoards, M_GetNumQuestObjectives)

function QL.GetNumQuestLeaderBoards(index)
    if L_GetNumQuestLeaderBoards then return L_GetNumQuestLeaderBoards(index) end
    local questID = QuestIdForIndex(index)
    if questID and M_GetNumQuestObjectives then
        return M_GetNumQuestObjectives(questID) or 0
    end
    return 0
end

local L_GetQuestLogLeaderBoard = _G.GetQuestLogLeaderBoard
local M_GetQuestObjectiveInfo = _G.GetQuestObjectiveInfo
local M_GetQuestObjectives = CQL and CQL.GetQuestObjectives
Mark("GetQuestLogLeaderBoard", L_GetQuestLogLeaderBoard,
    M_GetQuestObjectiveInfo or M_GetQuestObjectives)

-- Returns text, objectiveType, finished for one objective of one quest.
function QL.GetQuestLogLeaderBoard(objIndex, questIndex)
    if L_GetQuestLogLeaderBoard then return L_GetQuestLogLeaderBoard(objIndex, questIndex) end

    local questID = QuestIdForIndex(questIndex)
    if not questID then return nil end

    if M_GetQuestObjectiveInfo then
        return M_GetQuestObjectiveInfo(questID, objIndex, false)
    end
    if M_GetQuestObjectives then
        local objectives = M_GetQuestObjectives(questID)
        local objective = objectives and objectives[objIndex]
        if objective then
            return objective.text, objective.type, objective.finished
        end
    end
    return nil
end

-- ============================================================================
-- Selecting a quest
-- ============================================================================

local L_SelectQuestLogEntry = _G.SelectQuestLogEntry
local M_SetSelectedQuest = CQL and CQL.SetSelectedQuest
Mark("SelectQuestLogEntry", L_SelectQuestLogEntry, M_SetSelectedQuest)

-- Remembered so GetQuestID still has an answer on a client that has neither
-- the legacy selection nor C_QuestLog.GetSelectedQuest.
local selectedIndex = nil

function QL.SelectQuestLogEntry(index)
    selectedIndex = index
    if L_SelectQuestLogEntry then return L_SelectQuestLogEntry(index) end
    local questID = QuestIdForIndex(index)
    if questID and M_SetSelectedQuest then
        M_SetSelectedQuest(questID)
    end
end

local L_GetQuestID = _G.GetQuestID
local M_GetSelectedQuest = CQL and CQL.GetSelectedQuest
Mark("GetQuestID", L_GetQuestID, M_GetSelectedQuest or M_GetInfo)

function QL.GetQuestID()
    if L_GetQuestID then return L_GetQuestID() end
    if M_GetSelectedQuest then
        local questID = M_GetSelectedQuest()
        if questID and questID ~= 0 then return questID end
    end
    return QuestIdForIndex(selectedIndex)
end

local L_GetQuestLogSelection = _G.GetQuestLogSelection

-- The quest at a log index, on clients whose GetQuestLogTitle has no ID: by
-- selecting it, then giving the player's own selection back - otherwise the
-- open quest log jumped to another quest.
function QL.QuestIDAtIndex(index)
    local before = L_GetQuestLogSelection and L_GetQuestLogSelection()
    QL.SelectQuestLogEntry(index)
    local questID = QL.GetQuestID()
    if type(before) == "number" and before > 0 and before ~= index then
        QL.SelectQuestLogEntry(before)
    end
    return questID
end

local L_GetQuestLogQuestText = _G.GetQuestLogQuestText
Mark("GetQuestLogQuestText", L_GetQuestLogQuestText, nil)

-- The quest's own text at a log index (what the quest log shows under its
-- title): the story, then the objective sentence. The call answers for the
-- selected entry, so the entry is selected for the moment and the player's
-- own selection given back. nil on a client without the call.
function QL.GetQuestText(index)
    if type(L_GetQuestLogQuestText) ~= "function" or type(index) ~= "number" then return nil end
    local before = L_GetQuestLogSelection and L_GetQuestLogSelection()
    QL.SelectQuestLogEntry(index)
    local ok, description, objectives = pcall(L_GetQuestLogQuestText)
    if type(before) == "number" and before > 0 and before ~= index then
        QL.SelectQuestLogEntry(before)
    end
    if not ok then return nil end
    if type(description) ~= "string" then description = nil end
    if type(objectives) ~= "string" then objectives = nil end
    return description, objectives
end

local L_GetQuestLogRewardXP = _G.GetQuestLogRewardXP
Mark("GetQuestLogRewardXP", L_GetQuestLogRewardXP, nil)

-- 2.79.5 (Martinfort): the XP a quest in the log gives, as the game says it -
-- at this level, with the realm's rates and the buffs on. Like the money: for
-- the selected entry, selected for the moment and the player's own selection
-- given back (a quest ID as argument is not taken by every client: the
-- selected entry's XP came back for any quest). nil without the call.
function QL.GetQuestRewardXP(index)
    if type(L_GetQuestLogRewardXP) ~= "function" or type(index) ~= "number" then return nil end
    local before = L_GetQuestLogSelection and L_GetQuestLogSelection()
    QL.SelectQuestLogEntry(index)
    local ok, xp = pcall(L_GetQuestLogRewardXP)
    if type(before) == "number" and before > 0 and before ~= index then
        QL.SelectQuestLogEntry(before)
    end
    if not ok or (issecretvalue and issecretvalue(xp)) or type(xp) ~= "number" or xp < 0 then return nil end
    return xp
end

local L_GetQuestLogRewardMoney = _G.GetQuestLogRewardMoney
Mark("GetQuestLogRewardMoney", L_GetQuestLogRewardMoney, nil)

-- The money a quest in the log gives, in copper (2.31.0). The call answers
-- for the selected entry, like the text: selected for the moment and the
-- player's own selection given back. nil on a client without the call.
function QL.GetQuestRewardMoney(index)
    if type(L_GetQuestLogRewardMoney) ~= "function" or type(index) ~= "number" then return nil end
    local before = L_GetQuestLogSelection and L_GetQuestLogSelection()
    QL.SelectQuestLogEntry(index)
    local ok, money = pcall(L_GetQuestLogRewardMoney)
    if type(before) == "number" and before > 0 and before ~= index then
        QL.SelectQuestLogEntry(before)
    end
    if not ok or type(money) ~= "number" or money < 0 then return nil end
    return money
end

-- ============================================================================
-- Headers
-- ============================================================================

local L_ExpandQuestHeader = _G.ExpandQuestHeader
local M_ExpandQuestHeader = CQL and CQL.ExpandQuestHeader
Mark("ExpandQuestHeader", L_ExpandQuestHeader, M_ExpandQuestHeader)

-- Index 0 means "expand everything". Quests under a collapsed header are
-- invisible to the API, so this runs before every scan.
function QL.ExpandQuestHeader(index)
    if L_ExpandQuestHeader then return L_ExpandQuestHeader(index) end
    if M_ExpandQuestHeader then return M_ExpandQuestHeader(index) end
    -- Nothing to expand with: quests below a collapsed header stay hidden from
    -- the scan. That is a gap in coverage, not an error, so stay quiet.
end

local L_CollapseQuestHeader = _G.CollapseQuestHeader
local M_CollapseQuestHeader = CQL and CQL.CollapseQuestHeader
Mark("CollapseQuestHeader", L_CollapseQuestHeader, M_CollapseQuestHeader)

function QL.CollapseQuestHeader(index)
    if L_CollapseQuestHeader then return L_CollapseQuestHeader(index) end
    if M_CollapseQuestHeader then return M_CollapseQuestHeader(index) end
    -- Without this the player's collapsed headers stay expanded after a scan.
end

-- ============================================================================
-- Watching, abandoning, sharing
-- ============================================================================

local L_IsQuestWatched = _G.IsQuestWatched
local M_GetQuestWatchType = CQL and CQL.GetQuestWatchType
Mark("IsQuestWatched", L_IsQuestWatched, M_GetQuestWatchType)

function QL.IsQuestWatched(index)
    if L_IsQuestWatched then return L_IsQuestWatched(index) end
    local questID = QuestIdForIndex(index)
    if questID and M_GetQuestWatchType then
        return M_GetQuestWatchType(questID) ~= nil
    end
    -- Unknown means "do not filter": the same rule the availability checks use.
    -- Answering false here would empty the tracker in watched-only mode.
    return true
end

local L_SetAbandonQuest = _G.SetAbandonQuest
local M_SetAbandonQuest = CQL and CQL.SetAbandonQuest
Mark("SetAbandonQuest", L_SetAbandonQuest, M_SetAbandonQuest)

function QL.SetAbandonQuest()
    if L_SetAbandonQuest then return L_SetAbandonQuest() end
    if M_SetAbandonQuest then return M_SetAbandonQuest() end
end

local L_AbandonQuest = _G.AbandonQuest
local M_AbandonQuest = CQL and CQL.AbandonQuest
Mark("AbandonQuest", L_AbandonQuest, M_AbandonQuest)

function QL.AbandonQuest()
    if L_AbandonQuest then return L_AbandonQuest() end
    if M_AbandonQuest then return M_AbandonQuest() end
end

local L_GetQuestLogPushable = _G.GetQuestLogPushable
local M_IsPushableQuest = CQL and CQL.IsPushableQuest
Mark("GetQuestLogPushable", L_GetQuestLogPushable, M_IsPushableQuest)

function QL.GetQuestLogPushable()
    if L_GetQuestLogPushable then return L_GetQuestLogPushable() end
    if M_IsPushableQuest then
        local questID = QL.GetQuestID()
        if questID then return M_IsPushableQuest(questID) end
    end
    return false
end

local L_QuestLogPushQuest = _G.QuestLogPushQuest
Mark("QuestLogPushQuest", L_QuestLogPushQuest, nil)

-- 3.12.2: on WoW Forever (the new engine) the game keeps sharing a quest to its own quest log: an
-- addon's call is blocked (a player's report: ADDON_ACTION_BLOCKED L_QuestLogPushQuest)
function QL.PushRefused()
    if QM.isForever then return true end
    return (tonumber(QM.interfaceVersion) or 0) >= 120000
end

function QL.QuestLogPushQuest()
    if QL.PushRefused() then return false end
    if L_QuestLogPushQuest then return L_QuestLogPushQuest() end
    -- No equivalent: quest sharing is simply unavailable on such a client.
    return false
end

-- ============================================================================
-- Misc
-- ============================================================================

local L_GetQuestLogSpecialItemInfo = _G.GetQuestLogSpecialItemInfo
Mark("GetQuestLogSpecialItemInfo", L_GetQuestLogSpecialItemInfo, nil)

function QL.GetQuestLogSpecialItemInfo(index)
    if L_GetQuestLogSpecialItemInfo then return L_GetQuestLogSpecialItemInfo(index) end
    -- No item button for this quest; callers already handle a nil link.
    return nil
end

local L_GetQuestGreenRange = _G.GetQuestGreenRange
local M_UnitQuestTrivialLevelRange = _G.UnitQuestTrivialLevelRange
Mark("GetQuestGreenRange", L_GetQuestGreenRange, M_UnitQuestTrivialLevelRange)

-- How many levels below the player a quest has to be before it counts as
-- trivial (grey). Classic takes no argument, newer clients take a unit, and
-- WoW Forever has neither - it only kept UnitQuestTrivialLevelRange. Try each
-- rather than assume, and fall back to the value the game itself uses.
function QL.GetQuestGreenRange()
    -- WoW Forever: the game's own trivial range. The legacy helper is one level
    -- off there (Questie 12.1: "off-by-one error for grey/green quest difficulty
    -- offset"); a quest exactly this many levels below is still green.
    if QM.isForever and C_QuestLog and C_QuestLog.GetTrivialRange then
        local ok, range = pcall(C_QuestLog.GetTrivialRange)
        if ok and type(range) == "number" then return range end
    end
    if L_GetQuestGreenRange then
        local ok, range = pcall(L_GetQuestGreenRange, "player")
        if ok and type(range) == "number" then return range end
        ok, range = pcall(L_GetQuestGreenRange)
        if ok and type(range) == "number" then return range end
    end
    if M_UnitQuestTrivialLevelRange then
        local ok, range = pcall(M_UnitQuestTrivialLevelRange, "player")
        if ok and type(range) == "number" then return range end
    end
    return 8
end

-- ----------------------------------------------------------------------------
-- The countdown of a timed quest
-- ----------------------------------------------------------------------------
-- Seconds left on a quest that has a time limit (the mug delivery in a
-- starting area), nil for one that has none. Each source is asked defensively;
-- a client that has none of them simply gives nil.
--   modern  C_QuestLog.GetTimeAllowed(questID) -> total, elapsed
--   legacy  GetQuestTimers() + GetQuestIndexForTimer(n): one value per timed
--           quest, in the log's order
--   legacy  SelectQuestLogEntry(index) + GetQuestLogTimeLeft()
--   modern  C_QuestLog.GetQuestTimers() -> a list of {questID, questTimer}
--           (the seconds left). This is what WoW Forever has - it has neither
--           of the others, which is why a timed quest showed no countdown
--           there: the game's own log had it, we asked the wrong call.
local M_GetTimeAllowed = CQL and CQL.GetTimeAllowed
local M_GetQuestTimers = CQL and CQL.GetQuestTimers
local L_GetQuestTimers = _G.GetQuestTimers
local L_GetQuestIndexForTimer = _G.GetQuestIndexForTimer
local L_GetQuestLogTimeLeft = _G.GetQuestLogTimeLeft
Mark("GetQuestTimeLeft", L_GetQuestLogTimeLeft or L_GetQuestTimers, M_GetTimeAllowed or M_GetQuestTimers)

-- The timers the game lists, by quest ID: {[questID] = seconds left}. nil
-- where the client has no such list (an empty table: none is running).
function QL.GetQuestTimerList()
    if not M_GetQuestTimers then return nil end
    local ok, list = pcall(M_GetQuestTimers)
    if not ok or type(list) ~= "table" then return nil end
    local byQuest = {}
    for _, info in ipairs(list) do
        if type(info) == "table" and type(info.questID) == "number" and type(info.questTimer) == "number" then
            byQuest[info.questID] = info.questTimer
        end
    end
    return byQuest
end

-- The quests that run a timer right now, {[questID] = seconds left}, from
-- what the game says: its own list where there is one (WoW Forever), else
-- GetTimeAllowed for each quest in `quests` (a table keyed by quest ID).
-- Never selects a quest log entry, so it is safe to call every second.
-- nil where the client can answer neither way.
function QL.GetTimedQuests(quests)
    local list = QL.GetQuestTimerList()
    if list then return list end
    if M_GetTimeAllowed and type(quests) == "table" then
        local found = {}
        for questID in pairs(quests) do
            if type(questID) == "number" then
                local ok, total, elapsed = pcall(M_GetTimeAllowed, questID)
                if ok and type(total) == "number" and total > 0 then
                    local left = total - (tonumber(elapsed) or 0)
                    found[questID] = left > 0 and left or 0
                end
            end
        end
        return found
    end
    return nil
end

-- Seconds until the daily quests reset (GetQuestResetTime; on every client
-- of the Classic line, WoW Forever included), nil where it is not there or
-- gives nothing.
local G_GetQuestResetTime = _G.GetQuestResetTime
Mark("GetQuestResetTime", G_GetQuestResetTime, nil)
function QL.GetDailyResetSeconds()
    if not G_GetQuestResetTime then return nil end
    local ok, seconds = pcall(G_GetQuestResetTime)
    if ok and type(seconds) == "number" and seconds >= 0 then return seconds end
    return nil
end

function QL.GetQuestTimeLeft(questID, logIndex)
    if M_GetTimeAllowed and type(questID) == "number" then
        local ok, total, elapsed = pcall(M_GetTimeAllowed, questID)
        if ok and type(total) == "number" and total > 0 then
            local left = total - (tonumber(elapsed) or 0)
            return left > 0 and left or 0
        end
    end
    if type(questID) == "number" then
        local timers = QL.GetQuestTimerList()
        if timers and timers[questID] then
            return timers[questID] > 0 and timers[questID] or 0
        end
    end
    if L_GetQuestTimers and L_GetQuestIndexForTimer and type(logIndex) == "number" then
        local ok, packed = pcall(function() return {L_GetQuestTimers()} end)
        if ok and type(packed) == "table" then
            for n, seconds in ipairs(packed) do
                local okIndex, index = pcall(L_GetQuestIndexForTimer, n)
                if okIndex and index == logIndex and type(seconds) == "number" then return seconds end
            end
        end
    end
    if L_GetQuestLogTimeLeft and type(logIndex) == "number" and QL.SelectQuestLogEntry then
        local okSelect = pcall(QL.SelectQuestLogEntry, logIndex)
        if okSelect then
            local ok, seconds = pcall(L_GetQuestLogTimeLeft)
            if ok and type(seconds) == "number" and seconds >= 0 then return seconds end
        end
    end
    return nil
end

-- True when this client still has the original quest log globals. Everything
-- below the wrappers works either way; this is for diagnostics and messages.
QL.hasLegacyQuestLog = (L_GetNumQuestLogEntries ~= nil)

-- ============================================================================
-- Quest events: index or ID?
-- ============================================================================

local M_GetLogIndexForQuestID = CQL and CQL.GetLogIndexForQuestID

-- The log position of a quest, or nil when it is not in the log.
function QL.LogIndexForQuestID(questID)
    if type(questID) ~= "number" or questID <= 0 then return nil end
    if M_GetLogIndexForQuestID then
        local ok, index = pcall(M_GetLogIndexForQuestID, questID)
        if ok and type(index) == "number" and index > 0 then return index end
    end
    local numEntries = QL.GetNumQuestLogEntries() or 0
    for i = 1, numEntries do
        if QuestIdForIndex(i) == questID then return i end
    end
    return nil
end

-- The quest events changed their arguments between engines:
--
--   QUEST_ACCEPTED       old: questLogIndex, questID    modern: questID
--   QUEST_WATCH_UPDATE   old: questLogIndex             modern: questID
--
-- WoW Forever runs the modern engine. Reading its quest ID as a log index
-- finds no entry, and the old fallback then asked "which quest is selected?"
-- - and rewrote THAT quest's objectives with nothing, clearing its complete
-- flag too. The tracker showed a quest with no progress and no "turn in"
-- until the next full scan happened to repair it.
--
-- Returns logIndex, questID - either may be nil, never a guess.
function QL.ResolveQuestEvent(arg1, arg2)
    if type(arg2) == "number" and arg2 > 0 then
        -- Two arguments: the old QUEST_ACCEPTED, index then ID.
        return arg1, arg2
    end
    if type(arg1) ~= "number" or arg1 <= 0 then return nil, nil end

    if not QL.hasLegacyQuestLog then
        -- Modern engine: the one argument is a quest ID.
        return QL.LogIndexForQuestID(arg1), arg1
    end

    -- Old quest log with one argument: an index - if it points at a quest.
    local questID = QuestIdForIndex(arg1)
    if questID then return arg1, questID end

    -- It did not; a client that has moved to IDs while keeping the old
    -- globals. Try it as one.
    local index = QL.LogIndexForQuestID(arg1)
    if index then return index, arg1 end
    return nil, nil
end

-- ============================================================================
-- A store that survives where saved variables do not
-- ============================================================================
-- Some clients write addon saved variables at logout and never read them back -
-- the WoW Forever beta does exactly that, for every addon on it. Settings chosen
-- there are gone after a reload, and no amount of care on the writing side helps,
-- because the reading never happens.
--
-- The game's own settings do survive on those clients: they live in Config.wtf,
-- which is written and read by the client itself. A CVar registered by an addon
-- goes into that same file, so it is the one place a setting can be put that
-- comes back. It is used here for the interface language, which is the setting
-- that is most obviously broken when it does not stick.
--
-- Registration is required before a custom CVar can be read, every session, and
-- every call is wrapped: a client without C_CVar.RegisterCVar simply has no such
-- store, and everything falls back to the saved variables as before.

local Store = {}
QM.Store = Store

local LANGUAGE_CVAR = "questmasterLanguage"
local cvarReady = nil

local function EnsureCVar()
    if cvarReady ~= nil then return cvarReady end

    cvarReady = false
    if C_CVar and C_CVar.RegisterCVar then
        -- Registering an existing CVar is harmless; it keeps the stored value.
        cvarReady = pcall(C_CVar.RegisterCVar, LANGUAGE_CVAR, "")
    end
    return cvarReady
end

Store.available = nil   -- filled on first use, reported by /qm db

function Store:IsAvailable()
    if self.available == nil then
        self.available = EnsureCVar() and true or false
    end
    return self.available
end

function Store:GetLanguage()
    if not self:IsAvailable() then return nil end

    local get = (C_CVar and C_CVar.GetCVar) or _G.GetCVar
    if not get then return nil end

    local ok, value = pcall(get, LANGUAGE_CVAR)
    if ok and type(value) == "string" and value ~= "" then
        return value
    end
    return nil
end

function Store:SetLanguage(code)
    if not self:IsAvailable() then return false end
    if type(code) ~= "string" or code == "" then return false end

    local set = (C_CVar and C_CVar.SetCVar) or _G.SetCVar
    if not set then return false end

    return pcall(set, LANGUAGE_CVAR, code) and true or false
end

-- ============================================================================
-- Discovery APIs
-- ============================================================================
-- These are not wrapped, only probed. They are the calls through which a client
-- describes quests the bundled database has never heard of - WoW Forever's own
-- quest lines, for instance: where a quest sits on the map, where its next step
-- is, which quest lines a zone offers. Whether a self-learning quest database
-- is even possible on a client depends entirely on which of these it has, and
-- guessing that from the outside is what /qm api exists to avoid.
QL.discovery = {}
QL.discoveryNames = {
    "C_QuestLog.GetQuestsOnMap",          -- quest positions on a map
    "C_QuestLog.GetNextWaypoint",         -- exact map + x/y of the next step
    "C_QuestLog.GetQuestObjectives",      -- objective text, type and progress
    "C_QuestLog.GetTitleForQuestID",      -- title without having the quest
    "C_QuestLog.GetLogIndexForQuestID",
    "C_QuestLog.GetQuestDifficultyLevel",
    "C_QuestLog.IsOnQuest",
    "C_QuestLog.IsComplete",
    "C_QuestLine.GetAvailableQuestLines", -- quests not yet accepted, with positions
    "C_QuestLine.RequestQuestLinesForMap",
    "C_QuestLine.GetQuestLineInfo",
    "C_Map.GetBestMapForUnit",
}

for _, path in ipairs(QL.discoveryNames) do
    local namespace, member = path:match("^([^.]+)%.(.+)$")
    local container = namespace and _G[namespace]
    QL.discovery[path] = (type(container) == "table" and type(container[member]) == "function") or false
end

-- Names in the order /qm api prints them
QL.names = {
    "GetNumQuestLogEntries", "GetQuestLogTitle", "GetNumQuestLeaderBoards",
    "GetQuestLogLeaderBoard", "SelectQuestLogEntry", "GetQuestID",
    "ExpandQuestHeader", "CollapseQuestHeader", "IsQuestWatched",
    "SetAbandonQuest", "AbandonQuest", "GetQuestLogPushable",
    "QuestLogPushQuest", "GetQuestLogSpecialItemInfo", "GetQuestGreenRange",
    "GetQuestLogQuestText", "GetQuestTimeLeft",
}
