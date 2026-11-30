--[[
    QuestMaster Auto Quest
    ----------------------
    Accepting and handing in quests on their own (Settings > Automation:
    "accept quests", "complete quests"; the modifier key stops both).

    What it leaves alone - Questie's list (Database\AutoBlock.lua, generated
    by Tools/generate_autoblock.lua from Questie's DisallowedIDs.lua):

      npcs     nothing automated at them: the war effort and commendation
               officers, recipe and token traders, the Darkmoon Faire's
               ticket redemption... a hand-in there spends items or makes a
               choice the player should make
      accept   escorts (accepting starts them, the NPC walks off) and quests
               that cost items or gold
      turnIn   hand-ins that take crafting materials, gold or a reputation
               choice

    When it stands back it says so once, in the chat, so the player knows
    why nothing happened and does it by hand.

    In a gossip window finished quests are handed in before new ones are
    taken (as Questie does), and each part follows its own switch: a hand-in
    used to wait for "accept quests" to be on.

    Questie (https://github.com/Questie/Questie) - GPL-3.0; the list and the
    order of hand-in before accept are taken from it.
    Licensed under the GNU General Public License v3.0 or later (see LICENSE)
]]

local addonName, QM = ...
local L = QM.L

local AQ = {}
QM.AutoQuest = AQ

-- In instances the newest clients hand some unit values out as "secret": an
-- addon may pass them on but not read them, and trying taints and errors
-- (CurseForge: "attempt to perform string conversion on a secret string
-- value"). Such a value counts as unknown.
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Readable(value) if Secret(value) then return nil end return value end

local EMPTY = {npcs = {}, accept = {}, turnIn = {}}

local function Auto() return QM.db.profile.auto end
local function Block()
    local block = QM.DB and QM.DB.autoBlock
    if type(block) ~= "table" then return EMPTY end
    return block
end

-- The creature (or object) the player is talking to
local UNITS = {"npc", "questnpc", "target"}
function AQ.NpcIdFromGUID(guid)
    if Secret(guid) or type(guid) ~= "string" then return nil end
    local unitType, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if unitType ~= "Creature" and unitType ~= "Vehicle" and unitType ~= "GameObject" then return nil end
    return tonumber(id)
end

function AQ:InteractingNPC()
    for _, unit in ipairs(UNITS) do
        local guid = UnitGUID and UnitGUID(unit)
        local id = self.NpcIdFromGUID(guid)
        if id then return id, unit end
    end
    return nil
end

-- Once per quest or NPC and session: why nothing happened
AQ.told = {}
function AQ:Tell(key, text)
    if self.told[key] then return end
    self.told[key] = true
    print(L["MSG_PREFIX"] .. " " .. text)
end

-- Is the NPC one to leave alone? Says so.
function AQ:NpcBlocked()
    local npcId, unit = self:InteractingNPC()
    if npcId and Block().npcs[npcId] then
        local name = Readable(UnitName and UnitName(unit)) or ("#" .. npcId)
        self:Tell("npc:" .. npcId, string.format(L["AUTO_SKIPPED_NPC"], name))
        return true
    end
    return false
end

-- May this quest be accepted (turnIn false) or handed in (true) on its own?
function AQ:QuestAllowed(questId, turnIn, title)
    if not questId or questId <= 0 then return true end
    local block = Block()
    if (turnIn and block.turnIn[questId]) or (not turnIn and block.accept[questId]) then
        self:Tell((turnIn and "in:" or "acc:") .. questId,
            string.format(L[turnIn and "AUTO_SKIPPED_TURNIN" or "AUTO_SKIPPED_ACCEPT"], title or ("#" .. questId)))
        return false
    end
    return true
end

-- Held once while talking to someone, the modifier key stops the automation
-- for the rest of that conversation - not only for the window it was held
-- in: that accepted the quest the player had Shift-clicked to read the
-- moment the key was let go (Questie keeps it for the conversation too).
-- What was already selected once in a conversation is not selected again:
-- a quest left alone (blocked, grey) came straight back every time the
-- player went back to the list.
AQ.suppressed = false
AQ.tried = {}
local function Suppressed()
    if QM:AutoModifierHeld() then AQ.suppressed = true end
    return AQ.suppressed
end

local function AllWindowsClosed()
    for _, name in ipairs({"GossipFrame", "QuestFrame"}) do
        local frame = _G[name]
        if type(frame) == "table" and frame.IsVisible and frame:IsVisible() then return false end
    end
    return true
end

-- GOSSIP_CLOSED, QUEST_FINISHED. Between two windows of the same NPC all
-- are closed for a moment, so it waits a little before it forgets.
function AQ:OnWindowClosed()
    local function Forget()
        if AllWindowsClosed() then
            AQ.suppressed = false
            AQ.tried = {}
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, Forget) else Forget() end
end

local function TryOnce(key)
    if AQ.tried[key] then return false end
    AQ.tried[key] = true
    return true
end

-- A grey quest - far below the player's level - is only taken when the
-- player wants those too (Questie: off by default)
local function GreyAllowed() return Auto().acceptTrivial == true end
local function IsGrey(questId)
    if not questId or questId <= 0 then return false end
    if C_QuestLog and C_QuestLog.IsQuestTrivial then
        local ok, trivial = pcall(C_QuestLog.IsQuestTrivial, questId)
        if ok and trivial ~= nil then return trivial == true end
    end
    local quest = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
    local level = quest and tonumber(quest.questLevel)
    if not level or level <= 0 then return false end
    local playerLevel = (QM.PlayerLevel and QM:PlayerLevel()) or (UnitLevel and UnitLevel("player")) or 0
    local range = (QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()) or 8
    return playerLevel - level > range
end
AQ.IsGrey = IsGrey

local function CurrentQuest()
    local questId = GetQuestID and GetQuestID() or 0
    local title = GetTitleText and GetTitleText()
    return questId, title
end

-- ============================================================================
-- The quest window
-- ============================================================================

-- Questie's autoAccept.rejectSharedInBattleground: a quest another player
-- shares while in a battleground is declined at once (the window would only
-- be in the way there). Whether auto accept is on or not.
function AQ:RejectSharedInBattleground()
    if not (Auto().rejectSharedInBattleground and UnitInBattleground and DeclineQuest) then return false end
    if not UnitInBattleground("player") then return false end
    local guid = UnitGUID and UnitGUID("questnpc")
    if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) or not guid:find("^Player%-") then return false end
    DeclineQuest()
    print(L["MSG_PREFIX"] .. " " .. L["AUTO_REJECTED_SHARED"])
    return true
end

function AQ:OnQuestDetail()
    if self:RejectSharedInBattleground() then return end
    if not (Auto().acceptQuests and AcceptQuest) or Suppressed() then return end
    if self:NpcBlocked() then return end
    local questId, title = CurrentQuest()
    if not self:QuestAllowed(questId, false, title) then return end
    if not GreyAllowed() and IsGrey(questId) then return end
    AcceptQuest()
    -- 3.15.2: no line of its own any more - the quest's accept (QUEST_ACCEPTED, announce.accept)
    -- says it; a quest taken automatically was said twice ("Accepted quest:", "Quest accepted:")
end

-- "Continue" on a quest whose items are all there
function AQ:OnQuestProgress()
    if not Auto().completeQuests or Suppressed() then return end
    if self:NpcBlocked() then return end
    local questId, title = CurrentQuest()
    if not self:QuestAllowed(questId, true, title) then return end
    if IsQuestCompletable and IsQuestCompletable() and CompleteQuest then
        CompleteQuest()
    end
end

-- The reward page: taken when there is nothing to choose
function AQ:OnQuestComplete()
    if not Auto().completeQuests or Suppressed() then return end
    if self:NpcBlocked() then return end
    local questId, title = CurrentQuest()
    if not self:QuestAllowed(questId, true, title) then return end
    local choices = (GetNumQuestChoices and GetNumQuestChoices()) or 0
    -- More than one reward: the player picks (the "Skip reward choice"
    -- switch that never changed this is gone, 2.39.2)
    if choices > 1 then return end
    if GetQuestReward then GetQuestReward(1) end
end

-- ============================================================================
-- The gossip window: hand-ins first, then new quests
-- ============================================================================

function AQ:OnGossipShow()
    local auto = Auto()
    if not (auto.acceptQuests or auto.completeQuests) or Suppressed() then return end
    if self:NpcBlocked() then return end
    local block = Block()

    if C_GossipInfo and C_GossipInfo.GetAvailableQuests then
        if auto.completeQuests and C_GossipInfo.GetActiveQuests then
            for _, quest in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
                if quest.isComplete and not block.turnIn[quest.questID] and TryOnce("in:" .. tostring(quest.questID)) then
                    C_GossipInfo.SelectActiveQuest(quest.questID)
                    return
                end
            end
        end
        if auto.acceptQuests then
            for _, quest in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
                if not block.accept[quest.questID] and (GreyAllowed() or not quest.isTrivial)
                    and TryOnce("acc:" .. tostring(quest.questID)) then
                    C_GossipInfo.SelectAvailableQuest(quest.questID)
                    return
                end
            end
        end
    elseif GetGossipAvailableQuests then
        -- The old API gives no quest IDs here: the quest window checks the
        -- list when it opens (OnQuestDetail / OnQuestProgress)
        if auto.completeQuests and GetGossipActiveQuests then
            -- title, level, isComplete, isLegendary per quest
            local active = {GetGossipActiveQuests()}
            for i = 1, math.floor(#active / 4) do
                if active[(i - 1) * 4 + 3] and TryOnce("in:" .. tostring(active[(i - 1) * 4 + 1])) then
                    SelectGossipActiveQuest(i)
                    return
                end
            end
        end
        if auto.acceptQuests then
            -- title, level, isTrivial, isDaily, isRepeatable per quest
            local available = {GetGossipAvailableQuests()}
            for i = 1, math.floor(#available / 5) do
                local trivial = available[(i - 1) * 5 + 3]
                if (GreyAllowed() or not trivial) and TryOnce("acc:" .. tostring(available[(i - 1) * 5 + 1])) then
                    SelectGossipAvailableQuest(i)
                    return
                end
            end
        end
    end
end

-- ============================================================================
-- The quest greeting: an NPC with several quests and no gossip window
-- ============================================================================
-- Common in Classic: QUEST_GREETING instead of GOSSIP_SHOW. Nothing answered
-- it, so such NPCs were never served automatically.

function AQ:OnQuestGreeting()
    local auto = Auto()
    if not (auto.acceptQuests or auto.completeQuests) or Suppressed() then return end
    if self:NpcBlocked() then return end
    if auto.completeQuests and GetNumActiveQuests and GetActiveTitle and SelectActiveQuest then
        for i = 1, GetNumActiveQuests() or 0 do
            local title, isComplete = GetActiveTitle(i)
            if isComplete and TryOnce("in:" .. tostring(title)) then
                SelectActiveQuest(i)
                return
            end
        end
    end
    if auto.acceptQuests and GetNumAvailableQuests and SelectAvailableQuest then
        for i = 1, GetNumAvailableQuests() or 0 do
            local trivial = GetAvailableQuestInfo and GetAvailableQuestInfo(i)
            local title = GetAvailableTitle and GetAvailableTitle(i) or i
            if (GreyAllowed() or not trivial) and TryOnce("acc:" .. tostring(title)) then
                SelectAvailableQuest(i)
                return
            end
        end
    end
end
