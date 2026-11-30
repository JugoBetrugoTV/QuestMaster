--[[
    QuestMaster Party Quest Sync Module
    Broadcasts quest progress to party members via addon messages
    Displays party member quest progress in the tracker

    Also shares where each player is heading - the step the guide, a route or
    the arrow points at - so the group can see it and walk there together.
]]

local addonName, QM = ...
local L = QM.L

-- Addon message prefix (max 16 chars for TBC)
local MSG_PREFIX = "QuestMasterPS"

-- Message types
local MSG_QUEST_LIST    = "QL"   -- Full quest list broadcast
local MSG_QUEST_UPDATE  = "QU"   -- Single quest progress update
local MSG_QUEST_DONE    = "QD"   -- Quest completed
local MSG_QUEST_NEW     = "QN"   -- New quest accepted
local MSG_WAYPOINT      = "WP"   -- Where this player is heading (empty: nowhere)

-- Separator for message fields
local SEP = ":"
local FIELD_SEP = "|"
local OBJ_SEP = "~"

-- Party quest data cache
QM.partyQuests = {}

-- Sending addon messages moved to C_ChatInfo; the old global was removed from
-- modern clients (including Classic 1.15 / Season of Discovery), where calling
-- it throws "attempt to call a nil value". Resolve once, keep the old global as
-- a fallback for very old clients.
local SendAddonMessage_ = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage

local function Settings()
    return QM.db and QM.db.profile and QM.db.profile.partySync
end

local function Enabled()
    local s = Settings()
    return s and s.enabled and true or false
end

-- ============================================================================
-- Initialization
-- ============================================================================

function QM:InitializePartySync()
    -- Register addon message prefix
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(MSG_PREFIX)
    end

    -- Share where the player is heading whenever the arrow gets a new target
    if hooksecurefunc then
        for _, name in ipairs({"SetWaypoint", "SetNewWaypoint", "ClearWaypoint"}) do
            if type(QM[name]) == "function" then
                hooksecurefunc(QM, name, function() QM:BroadcastWaypoint() end)
            end
        end
    end
end

-- ============================================================================
-- Message Encoding/Decoding
-- ============================================================================

-- Encode a single quest into a compact string
-- Format: questId|title|level|isComplete|numObj|obj1Progress~obj1Total~obj1Done|obj2...
-- At most max bytes, never half a character: titles in Russian, Chinese or
-- Korean take two or three bytes a letter
local function CutUtf8(text, max)
    if #text <= max then return text end
    local cut = max
    -- step back over continuation bytes (10xxxxxx) to the start of a character
    while cut > 0 and text:byte(cut + 1) and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do
        cut = cut - 1
    end
    return text:sub(1, cut)
end
QM.PartyCutUtf8 = CutUtf8

local function EncodeQuest(quest)
    if not quest or not quest.id then return nil end

    local parts = {
        quest.id,
        -- the title gives way, so the counts after it always fit
        CutUtf8((tostring(quest.title or ""):gsub("[|~]", "")), 80),
        quest.level or 0,
        quest.isComplete and 1 or 0,
        #(quest.objectives or {}),
    }

    -- The quest log stores counts as current/required. This read numGot and
    -- numNeeded, which nothing fills: every member saw everyone else at 0/0.
    for _, obj in ipairs(quest.objectives or {}) do
        local objStr = string.format("%d%s%d%s%d",
            tonumber(obj.current or obj.numGot) or 0, OBJ_SEP,
            tonumber(obj.required or obj.numNeeded) or 0, OBJ_SEP,
            obj.finished and 1 or 0)
        table.insert(parts, objStr)
    end

    return table.concat(parts, FIELD_SEP)
end

-- Decode a quest string back into a table
local function DecodeQuest(str)
    if not str or str == "" then return nil end

    local parts = { strsplit(FIELD_SEP, str) }
    if #parts < 5 then return nil end

    local quest = {
        id = tonumber(parts[1]),
        title = parts[2],
        level = tonumber(parts[3]),
        isComplete = parts[4] == "1",
        objectives = {},
    }

    local numObj = tonumber(parts[5]) or 0
    for i = 1, numObj do
        local objStr = parts[5 + i]
        if objStr then
            local got, needed, done = strsplit(OBJ_SEP, objStr)
            table.insert(quest.objectives, {
                numGot = tonumber(got) or 0,
                numNeeded = tonumber(needed) or 0,
                finished = done == "1",
            })
        end
    end

    return quest
end

-- Text another player sent us, made safe to show: no colour codes, links,
-- textures or other escape sequences, and not endless.
local function SafeText(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|", "")
    return text:sub(1, 100)
end
QM.PartySafeText = SafeText

-- ============================================================================
-- Sending Messages
-- ============================================================================

-- A group from the dungeon finder or a battleground talks in INSTANCE_CHAT:
-- PARTY or RAID there only gave "You are not in a party"
local function Channel()
    if not GetNumGroupMembers or GetNumGroupMembers() == 0 then return nil end
    local home, instance = LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE
    if IsInGroup and instance and IsInGroup(instance) and not (home and IsInGroup(home)) then
        return "INSTANCE_CHAT"
    end
    return IsInRaid and IsInRaid() and "RAID" or "PARTY"
end
QM.PartyChannel = Channel

local function SendNow(msgType, data)
    local channel = Channel()
    if not channel or not SendAddonMessage_ then return end

    local msg = msgType .. SEP .. (data or "")

    -- Truncate if too long (WoW addon messages max ~255 bytes)
    if #msg > 250 then
        local originalLen = #msg
        msg = CutUtf8(msg, 250)
        if QM.db and QM.db.profile and QM.db.profile.debug then
            print(string.format(L["DEBUG_MESSAGE_TRUNCATED"], originalLen, 250))
        end
    end

    pcall(SendAddonMessage_, MSG_PREFIX, msg, channel)
end

-- The client throttles addon messages: a full quest log sent at once (twenty
-- and more messages) lost most of them. Messages wait here and leave one at a
-- time; a newer message for the same thing replaces one still waiting.
local SEND_INTERVAL = 0.5
local queue, queued = {}, {}   -- order of keys; key -> {msgType, data}
local waiting = false          -- a timer will send the next one
local lastSendAt = -math.huge

local function SendNext()
    local key = table.remove(queue, 1)
    if not key then return end
    local item = queued[key]
    queued[key] = nil
    if item then SendNow(item[1], item[2]) end
    lastSendAt = GetTime()
end

local Kick
local function OnTimer()
    waiting = false
    SendNext()
    Kick()
end

-- Send the next message now if the last one left long enough ago, else
-- when it may.
Kick = function()
    if waiting or #queue == 0 then return end
    if not (C_Timer and C_Timer.After) then
        -- Without a timer (never in game) everything goes at once
        while #queue > 0 do SendNext() end
        return
    end
    local wait = SEND_INTERVAL - (GetTime() - lastSendAt)
    if wait <= 0 then
        SendNext()
        if #queue == 0 then return end
        wait = SEND_INTERVAL
    end
    waiting = true
    C_Timer.After(wait, OnTimer)
end

local function Queue(key, msgType, data)
    if not Enabled() or not Channel() then return end
    if not queued[key] then queue[#queue + 1] = key end
    queued[key] = {msgType, data}
    Kick()
end

-- Quest progress goes out only when "send your progress" is on
local function MayShareProgress()
    local s = Settings()
    return s and s.enabled and s.broadcastProgress ~= false
end

-- What each quest looked like when it was last sent: only what changed goes
-- out again, not the whole log on every quest log event.
local lastSent = {}
local listPending = false

local function SendQuestList(force)
    listPending = false
    if not MayShareProgress() or not Channel() then return end

    for questId, quest in pairs(QM.activeQuests or {}) do
        local encoded = EncodeQuest(quest)
        if encoded and (force or lastSent[questId] ~= encoded) then
            lastSent[questId] = encoded
            Queue("Q" .. questId, MSG_QUEST_LIST, encoded)
        end
    end
    -- Gone from the log without a turn-in (abandoned): the others drop it too
    for questId in pairs(lastSent) do
        if not (QM.activeQuests or {})[questId] then
            lastSent[questId] = nil
            Queue("Q" .. questId, MSG_QUEST_DONE, questId .. FIELD_SEP)
        end
    end
end

-- Broadcast the quest list to the party. A burst of quest log events becomes
-- one pass a moment later, when the quest data has caught up with them.
-- force: send every quest, not only the changed ones (someone joined).
function QM:BroadcastQuestList(force)
    if not MayShareProgress() then return end
    if force or not (C_Timer and C_Timer.After) then
        SendQuestList(force)
        return
    end
    if listPending then return end
    listPending = true
    C_Timer.After(1, function() SendQuestList(false) end)
end

-- Send a single quest update
function QM:BroadcastQuestUpdate(questId)
    if not MayShareProgress() then return end

    local quest = self.activeQuests and self.activeQuests[questId]
    if not quest then return end

    local encoded = EncodeQuest(quest)
    if encoded then
        lastSent[questId] = encoded
        Queue("Q" .. questId, MSG_QUEST_UPDATE, encoded)
    end
end

-- Send quest completion notification
function QM:BroadcastQuestComplete(questId, questTitle)
    if not MayShareProgress() or not questId then return end
    lastSent[questId] = nil
    Queue("Q" .. questId, MSG_QUEST_DONE, questId .. FIELD_SEP .. SafeText(questTitle))
end

-- Send new quest accepted notification
function QM:BroadcastQuestAccepted(questId, questTitle)
    if not MayShareProgress() or not questId then return end
    Queue("Q" .. questId, MSG_QUEST_NEW, questId .. FIELD_SEP .. SafeText(questTitle))
end

-- ----------------------------------------------------------------------------
-- Where this player is heading
-- ----------------------------------------------------------------------------

local lastWaypointSent = nil

local function MayShareWaypoint()
    local s = Settings()
    return s and s.enabled and s.shareWaypoint ~= false
end

-- Format: questId|mapId|x|y|text, x and y in ten-thousandths of the map.
-- An empty message: no target any more.
function QM:BroadcastWaypoint(force)
    if not MayShareWaypoint() then return end
    local wp = self.currentWaypoint
    local data = ""
    if wp and wp.x and wp.y and wp.mapId then
        data = table.concat({
            tonumber(wp.questId) or 0,
            wp.mapId,
            math.floor(wp.x * 10000 + 0.5),
            math.floor(wp.y * 10000 + 0.5),
            SafeText(wp.description or wp.title),
        }, FIELD_SEP)
    end
    if not force and data == lastWaypointSent then return end
    lastWaypointSent = data
    Queue("WP", MSG_WAYPOINT, data)
end

-- Sharing switched off: the others drop this player's target
function QM:StopSharingWaypoint()
    if lastWaypointSent and lastWaypointSent ~= "" then
        lastWaypointSent = ""
        Queue("WP", MSG_WAYPOINT, "")
    end
end

local function DecodeWaypoint(data)
    if not data or data == "" then return nil end
    local questId, mapId, x, y, text = strsplit(FIELD_SEP, data, 5)
    questId, mapId, x, y = tonumber(questId), tonumber(mapId), tonumber(x), tonumber(y)
    if not (mapId and x and y) or mapId <= 0 or mapId ~= math.floor(mapId) then return nil end
    if x < 0 or x > 10000 or y < 0 or y > 10000 then return nil end
    return {
        questId = (questId and questId > 0) and questId or nil,
        mapId = mapId, x = x / 10000, y = y / 10000,
        text = SafeText(text),
    }
end

-- ============================================================================
-- Receiving Messages
-- ============================================================================

function QM:OnPartySyncMessage(prefix, message, channel, sender)
    if prefix ~= MSG_PREFIX then return end
    if type(message) ~= "string" or type(sender) ~= "string" then return end

    -- Ignore messages from self
    local playerName = UnitName("player")
    -- Strip realm name if present
    local senderName = strsplit("-", sender)
    if senderName == playerName then return end

    if not Enabled() then return end

    -- Parse message type
    local msgType, data = strsplit(SEP, message, 2)
    if not msgType then return end

    -- Initialize party member data if needed
    if not QM.partyQuests[senderName] then
        QM.partyQuests[senderName] = {
            quests = {},
            lastUpdate = GetTime(),
        }
    end

    local memberData = QM.partyQuests[senderName]
    memberData.lastUpdate = GetTime()

    if msgType == MSG_QUEST_LIST or msgType == MSG_QUEST_UPDATE then
        local quest = DecodeQuest(data)
        if quest and quest.id then
            quest.title = SafeText(quest.title)
            memberData.quests[quest.id] = quest
        end

    elseif msgType == MSG_QUEST_DONE then
        local questId = tonumber((strsplit(FIELD_SEP, data or "", 2)))
        if questId then
            -- Remove from active quests
            memberData.quests[questId] = nil
        end

    elseif msgType == MSG_QUEST_NEW then
        local questId, questTitle = strsplit(FIELD_SEP, data or "", 2)
        questId = tonumber(questId)
        if questId and questTitle then
            memberData.quests[questId] = {
                id = questId,
                title = SafeText(questTitle),
                level = 0,
                isComplete = false,
                objectives = {},
            }
        end

    elseif msgType == MSG_WAYPOINT then
        memberData.waypoint = DecodeWaypoint(data)
        if memberData.waypoint then memberData.waypoint.time = GetTime() end
        if QM.Guide and QM.Guide.Refresh then QM.Guide:Refresh() end
        -- Only the guide shows where the others are headed: the tracker has
        -- nothing new to draw (a waypoint changes often)
        return
    end

    -- Trigger tracker update to show new party data
    if QM.ScheduleUpdate then
        QM.ScheduleUpdate({tracker = true})
    end
end

-- ============================================================================
-- Party Event Handlers
-- ============================================================================

local knownMembers = 0

-- The roster changed: someone joined (they get everything, once), someone
-- left (their data goes), or the group is gone.
function QM:OnGroupRosterChanged()
    local count = GetNumGroupMembers and GetNumGroupMembers() or 0
    if count == 0 then
        knownMembers = 0
        self:OnGroupLeft()
        return
    end
    self:CleanupPartyData()
    if count > knownMembers then
        -- Someone new: give the client a moment to set the group up
        C_Timer.After(3, function()
            QM:BroadcastQuestList(true)
            QM:BroadcastWaypoint(true)
        end)
    end
    knownMembers = count
end

function QM:OnGroupJoined()
    -- Broadcast quest list when joining a group
    C_Timer.After(2, function()
        QM:BroadcastQuestList(true)
        QM:BroadcastWaypoint(true)
    end)
end

function QM:OnGroupLeft()
    -- Clear party quest data; the next group gets everything afresh
    wipe(QM.partyQuests)
    wipe(lastSent)
    wipe(queue)
    wipe(queued)
    lastWaypointSent = nil
    if QM.ScheduleUpdate then
        QM.ScheduleUpdate({tracker = true})
    end
end

-- Clean up stale party data (members who left)
function QM:CleanupPartyData()
    if GetNumGroupMembers() == 0 then
        wipe(QM.partyQuests)
        return
    end

    local currentMembers = {}
    for i = 1, GetNumGroupMembers() do
        local name = GetRaidRosterInfo(i)
        if name then
            local shortName = strsplit("-", name)
            currentMembers[shortName] = true
        end
    end

    for name in pairs(QM.partyQuests) do
        if not currentMembers[name] then
            QM.partyQuests[name] = nil
        end
    end
end

-- ============================================================================
-- Party Quest Utilities
-- ============================================================================

-- Check if a quest is shared with any party member
function QM:IsQuestSharedWithParty(questId)
    for _, memberData in pairs(self.partyQuests) do
        if memberData.quests[questId] then
            return true
        end
    end
    return false
end

-- 2.75.0: how many of the group have the quest, as the game's quest log counts them
-- (party1-4): every member, with QuestMaster or without - the sync knows only those
-- running it, so the mark beside the quest was missing with the others (CurseForge,
-- shamus150). C_QuestLog.IsUnitOnQuest(unit, questID) where the client has it, the older
-- IsUnitOnQuest(logIndex, unit) else.
-- 2.79.5 (Lokir): the members the game says are on the quest, by name - also
-- those without QuestMaster. The game tells only that, not how far they are.
function QM:PartyNamesOnQuest(questId, logIndex)
    local names = {}
    if type(questId) ~= "number" or not UnitExists then return names end
    local modern = C_QuestLog and C_QuestLog.IsUnitOnQuest
    local older = IsUnitOnQuest
    if not modern and not older then return names end
    if older and not logIndex then
        local quest = self.activeQuests and self.activeQuests[questId]
        logIndex = quest and quest.logIndex
    end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local on = false
            if modern then
                local ok, yes = pcall(modern, unit, questId)
                on = ok and yes == true
            end
            if not on and older and logIndex then
                local ok, yes = pcall(older, logIndex, unit)
                on = ok and yes and yes ~= 0 and true or false
            end
            if on then
                local name = UnitName and UnitName(unit)
                if issecretvalue and issecretvalue(name) then name = nil end
                names[#names + 1] = type(name) == "string" and name or unit
            end
        end
    end
    return names
end

function QM:PartyOnQuestCount(questId, logIndex)
    return #self:PartyNamesOnQuest(questId, logIndex)
end

-- Did those counts change since asked last? A member's quest log changes with each kill
-- of theirs: the tracker is drawn again only when a mark would change.
function QM:PartyMarksChanged()
    local parts = {}
    for questId, quest in pairs(self.activeQuests or {}) do
        local n = self:PartyOnQuestCount(questId, quest.logIndex)
        if n > 0 then parts[#parts + 1] = questId .. "=" .. n end
    end
    table.sort(parts)
    local sig = table.concat(parts, ",")
    local changed = sig ~= (self._partyMarks or "")
    self._partyMarks = sig
    return changed
end

-- Get list of party members who share a quest
function QM:GetPartyMembersWithQuest(questId)
    local members = {}
    for name, memberData in pairs(self.partyQuests) do
        if memberData.quests[questId] then
            table.insert(members, {
                name = name,
                quest = memberData.quests[questId],
            })
        end
    end
    return members
end

-- Get party progress summary for a specific quest
function QM:GetPartyQuestProgress(questId)
    local progress = {}
    for name, memberData in pairs(self.partyQuests) do
        local quest = memberData.quests[questId]
        if quest then
            local entry = {
                name = name,
                isComplete = quest.isComplete,
                objectives = {},
            }
            for i, obj in ipairs(quest.objectives or {}) do
                table.insert(entry.objectives, {
                    numGot = obj.numGot,
                    numNeeded = obj.numNeeded,
                    finished = obj.finished,
                })
            end
            table.insert(progress, entry)
        end
    end
    return progress
end

-- The others' progress on one objective of a quest the player has as well, for the map's and
-- the minimap's tooltips (Questie's map icon tooltip: "Name: 3/15"), in each one's class
-- colour. {text, r, g, b} for each member who has the quest, sorted by name; none while Party
-- sync or "Your group's objectives" (Settings > Map) is off.
function QM:PartyObjectiveLines(questId, objectiveIndex)
    local lines = {}
    if not Enabled() or type(questId) ~= "number" or type(objectiveIndex) ~= "number" or objectiveIndex < 1 then
        return lines
    end
    local map = self.db and self.db.profile and self.db.profile.map
    if map and map.showPartyObjectives == false then return lines end
    local names = {}
    for name in pairs(self.partyQuests or {}) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local quests = self.partyQuests[name].quests
        local quest = quests and quests[questId]
        local objective = quest and quest.objectives and quest.objectives[objectiveIndex]
        if objective then
            local text
            if objective.finished or quest.isComplete then
                text = name .. ": " .. (L["DONE"] or "DONE")
            elseif (objective.numNeeded or 0) > 0 then
                text = string.format("%s: %d/%d", name, objective.numGot or 0, objective.numNeeded)
            else
                text = name
            end
            local r, g, b = 0.8, 0.85, 0.95
            local class = UnitClass and select(2, UnitClass(name))
            local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
            if color then r, g, b = color.r, color.g, color.b end
            lines[#lines + 1] = {text, r, g, b}
        end
    end
    return lines
end

-- Where each group member is heading, sorted by name: {name, questId, mapId,
-- x, y, text}. Only while sharing is on and shown.
function QM:GetPartyWaypoints()
    local s = Settings()
    local list = {}
    if not (s and s.enabled and s.showInTracker ~= false) then return list end
    for name, memberData in pairs(self.partyQuests or {}) do
        local wp = memberData.waypoint
        if wp then
            list[#list + 1] = {name = name, questId = wp.questId, mapId = wp.mapId, x = wp.x, y = wp.y, text = wp.text}
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- Get the total number of tracked party members
function QM:GetPartySyncMemberCount()
    local count = 0
    for _ in pairs(self.partyQuests) do
        count = count + 1
    end
    return count
end
