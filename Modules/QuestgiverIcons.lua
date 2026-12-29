--[[
    QuestMaster - the quests in an NPC's window, by kind
    ----------------------------------------------------
    As Questie does (Modules\Quest\QuestgiverFrame.lua, "enableQuestFrameIcons"):
    the symbol in front of each quest in a quest giver's window says what it is -
    a yellow "!" an ordinary quest, blue a repeatable one, red PvP, purple a world
    event; a yellow "?" a quest ready to hand in, a grey one a quest not done yet
    (the game shows the same "?" for both).

    Done our own way: Blizzard's buttons are never replaced or hooked (that would
    carry our taint into the gamepad mode's windows on WoW Forever). A moment
    after the window has been filled (GOSSIP_SHOW, QUEST_GREETING, and again on
    QUEST_LOG_UPDATE, when the game fills it anew) the symbols are swapped for
    QuestMaster's - one texture each, never a tint, so a button the game uses
    again for something else carries nothing of ours into it.

    Settings > General > Tooltips: off by default (it changes a window of the game).
]]

local addonName, QM = ...

local Icons = {}
QM.QuestgiverIcons = Icons

local DIR = "Interface\\AddOns\\" .. addonName .. "\\Media\\Icons\\"
Icons.FILES = {
    available = DIR .. "gossip_available", repeatable = DIR .. "gossip_repeatable_available",
    pvp = DIR .. "gossip_pvp_available", event = DIR .. "gossip_event_available",
    complete = DIR .. "gossip_complete", repeatable_complete = DIR .. "gossip_repeatable_complete",
    pvp_complete = DIR .. "gossip_pvp_complete", event_complete = DIR .. "gossip_event_complete",
    incomplete = DIR .. "gossip_incomplete",
}

local function Enabled()
    local tips = QM.db and QM.db.profile and QM.db.profile.tooltips
    return tips and tips.questFrameIcons == true
end

-- The kind of a quest: "pvp", "event", "repeatable" or nil (an ordinary one)
function Icons.Kind(questId)
    if not questId or questId == 0 then return nil end
    local tag = QM.GetQuestTag and QM:GetQuestTag(questId)
    if tag == "pvp" then return "pvp" end
    if tag == "event" or (QM.Events and QM.Events.IsEventQuest and QM.Events:IsEventQuest(questId)) then return "event" end
    if QM.GetQuestRepeat and QM:GetQuestRepeat(questId) then return "repeatable" end
    return nil
end

-- Which picture: active = the quest is in the log (a "?" button)
function Icons.File(questId, active)
    local kind = Icons.Kind(questId)
    local classic = QM.UI and QM.UI.IsAstral and QM.UI.IsAstral()
    if active then
        local quest = questId and QM.activeQuests and QM.activeQuests[questId]
        local ready = quest and (quest.isComplete == 1 or quest.isComplete == true)
        if not ready then return Icons.FILES.incomplete end
        if classic and not kind then return QM.UI.Icon("atlas_ask") end
        return Icons.FILES[kind and (kind .. "_complete") or "complete"]
    end
    if classic and (not kind or kind == "repeatable") then
        return QM.UI.Icon(kind and "atlas_daily" or "atlas_bang")
    end
    return Icons.FILES[kind or "available"]
end

-- A quest by its title, where the window gives no ID (older clients): one in the log,
-- or one the NPC in front of us gives
function Icons.QuestByTitle(title, active)
    if type(title) ~= "string" or title == "" then return nil end
    if active then
        for questId, quest in pairs(QM.activeQuests or {}) do
            if quest.title == title then return questId end
        end
        return nil
    end
    local guid = UnitGUID and UnitGUID("npc")
    if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
    local npcId = tonumber(select(6, strsplit("-", guid)))
    local DB = QM.DB
    local npc = npcId and DB and DB.GetNPC and DB:GetNPC(npcId)
    for _, questId in ipairs(npc and npc.questsGiven or {}) do
        local info = DB:GetQuest(questId)
        if info and (info.title == title or info.name == title) then return questId end
    end
    return nil
end

-- The modern gossip window (a scroll box of buttons that carry their quest's ID)
function Icons:MarkGossip()
    local panel = GossipFrame and GossipFrame:IsShown() and GossipFrame.GreetingPanel
    local box = panel and panel.ScrollBox
    if box and box.ForEachFrame then
        box:ForEachFrame(function(button)
            local data = button.GetElementData and button:GetElementData()
            local questId = data and data.info and data.info.questID
            if questId and button.Icon then
                if data.availableQuestButton then
                    button.Icon:SetTexture(Icons.File(questId, false))
                elseif data.activeQuestButton then
                    button.Icon:SetTexture(Icons.File(questId, true))
                end
            end
        end)
        return true
    end
    -- The old one: numbered buttons, available quests first, a gap, then the active ones
    if not (GossipFrame and GossipFrame:IsShown()) then return false end
    local available = (C_GossipInfo and C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests()) or {}
    local active = (C_GossipInfo and C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests()) or {}
    local index = 0
    for _, info in ipairs(available) do
        index = index + 1
        local icon = _G["GossipTitleButton" .. index .. "GossipIcon"]
        local questId = (info.questID and info.questID > 0) and info.questID or Icons.QuestByTitle(info.title, false)
        if icon and questId then icon:SetTexture(Icons.File(questId, false)) end
    end
    if #available > 0 and #active > 0 then index = index + 1 end
    for _, info in ipairs(active) do
        index = index + 1
        local icon = _G["GossipTitleButton" .. index .. "GossipIcon"]
        local questId = (info.questID and info.questID > 0) and info.questID or Icons.QuestByTitle(info.title, true)
        if icon and questId then icon:SetTexture(Icons.File(questId, true)) end
    end
    return true
end

-- The greeting window (an NPC with only quests to talk about)
function Icons:MarkGreeting()
    if not (QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown()) then return false end
    local function Mark(button, icon)
        local active = button.isActive == 1
        local index = button.GetID and button:GetID() or 0
        local count = active and (GetNumActiveQuests and GetNumActiveQuests() or 0)
            or (GetNumAvailableQuests and GetNumAvailableQuests() or 0)
        if index < 1 or index > count then return end
        local questId
        if active and GetActiveQuestID then questId = GetActiveQuestID(index)
        elseif not active and GetAvailableQuestInfo then questId = select(5, GetAvailableQuestInfo(index)) end
        if not (type(questId) == "number" and questId > 0) then
            local title
            if active then title = GetActiveTitle and GetActiveTitle(index)
            else title = GetAvailableTitle and GetAvailableTitle(index) end
            questId = Icons.QuestByTitle(title, active)
        end
        if questId then icon:SetTexture(Icons.File(questId, active)) end
    end
    local pool = QuestFrameGreetingPanel.titleButtonPool
    if pool and pool.EnumerateActive then
        for button in pool:EnumerateActive() do
            if button:IsShown() and button.Icon then Mark(button, button.Icon) end
        end
        return true
    end
    for i = 1, (MAX_NUM_QUESTS or 32) do
        local button = _G["QuestTitleButton" .. i]
        if not button then break end
        local icon = _G["QuestTitleButton" .. i .. "QuestIcon"]
        if button:IsShown() and icon then Mark(button, icon) end
    end
    return true
end

-- After the game has filled the window: the next frame
function Icons:Schedule()
    if not Enabled() then return end
    local function Run()
        pcall(Icons.MarkGossip, Icons)
        pcall(Icons.MarkGreeting, Icons)
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, Run) else Run() end
end

function Icons:Initialize()
    if self.frame or type(CreateFrame) ~= "function" then return end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"GOSSIP_SHOW", "QUEST_GREETING", "QUEST_LOG_UPDATE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "QUEST_LOG_UPDATE" then
            -- only while one of the windows is open
            local open = (GossipFrame and GossipFrame:IsShown()) or (QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown())
            if not open then return end
        end
        Icons:Schedule()
    end)
    self.frame = frame
end
