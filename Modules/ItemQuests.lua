--[[
    QuestMaster - items that start a quest
    --------------------------------------
    Some quests are not given by an NPC: an item in the bags begins them
    ("Use: Starts a quest"). Nothing in a quest database tells whether the
    player holds such an item - the game does: for every bag slot it names the
    quest the item belongs to and whether that quest is already active
    (C_Container.GetContainerItemQuestInfo, or the global of the same name on
    a client that still has it). So the bags are asked, nothing is guessed:

      - the item is listed in the tracker ("Items that start a quest"), with
        the quest's name
      - one chat line the first time per quest, so a drop is not missed

    A quest that is already in the log, or that the game says is completed,
    is not listed (C_QuestLog.IsOnQuest / IsQuestFlaggedCompleted through
    QM:IsQuestCompleted).
]]

local addonName, QM = ...
local L = QM.L

local Items = {}
QM.ItemQuests = Items

-- {questId, title, link, bag, slot}, in bag order
Items.list = {}

local announced = {}
local signature = ""

-- ----------------------------------------------------------------------------
-- What the game says about a slot
-- ----------------------------------------------------------------------------

local function SlotCount(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return (ok and type(n) == "number") and n or 0
end

local function SlotLink(bag, slot)
    local fn = (C_Container and C_Container.GetContainerItemLink) or _G.GetContainerItemLink
    if not fn then return nil end
    local ok, link = pcall(fn, bag, slot)
    return ok and link or nil
end

-- questID, isActive of the quest this item begins (or belongs to)
local function SlotQuest(bag, slot)
    local fn = (C_Container and C_Container.GetContainerItemQuestInfo) or _G.GetContainerItemQuestInfo
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, bag, slot)
    if not ok then return nil end
    if type(a) == "table" then return a.questID, a.isActive end
    -- the global: isQuestItem, questID, isActive
    return b, c
end

local function OnQuest(questId)
    if QM.activeQuests and QM.activeQuests[questId] then return true end
    if C_QuestLog and C_QuestLog.IsOnQuest then
        local ok, on = pcall(C_QuestLog.IsOnQuest, questId)
        if ok and on then return true end
    end
    return false
end

-- Not in the log and not completed: the state QM:GetQuestState names
-- "notStarted" (where that is not there, the completed flag alone)
local function NotStarted(questId)
    if QM.GetQuestState then return QM:GetQuestState(questId) == "notStarted" end
    return not (QM.IsQuestCompleted and QM:IsQuestCompleted(questId))
end

local function QuestTitle(questId)
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok and type(title) == "string" and title ~= "" then return title end
    end
    local q = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
    local name = q and (q.name or q.title)
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

-- ----------------------------------------------------------------------------
-- The scan
-- ----------------------------------------------------------------------------

-- Returns the list. `quiet`: no chat line (the first scan after login would
-- announce everything held).
function Items:Scan()
    local list, seen = {}, {}
    local lastBag = _G.NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, SlotCount(bag) do
            local questId, active = SlotQuest(bag, slot)
            if type(questId) == "number" and questId > 0 and not active and not seen[questId]
                    and not OnQuest(questId) and NotStarted(questId) then
                seen[questId] = true
                list[#list + 1] = {
                    questId = questId,
                    title = QuestTitle(questId) or ("#" .. questId),
                    link = SlotLink(bag, slot),
                    bag = bag, slot = slot,
                }
            end
        end
    end
    self.list = list

    local ids = {}
    for _, entry in ipairs(list) do ids[#ids + 1] = entry.questId end
    local now = table.concat(ids, ",")
    local changed = now ~= signature
    signature = now

    local news = false
    for _, entry in ipairs(list) do
        if not announced[entry.questId] then
            announced[entry.questId] = true
            news = news or self.announce == true
            if QM.db and QM.db.profile and QM.db.profile.itemQuests ~= false and self.announce then
                print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_ITEM_STARTS_QUEST"],
                    entry.link or "?", entry.title))
                -- ... and to the group, when asked for (Questie's questAnnounceItems)
                local announce = QM.db.profile.announce
                if announce and announce.itemStarts and QM.AnnounceToChannel then
                    -- 2.71.0: the quest as a link too, and the tag (QM:AnnounceQuest)
                    -- 2.81.0: the quest as the group can read it (QM:GroupQuestText)
                    local shown = QM.GroupQuestText and QM:GroupQuestText(entry.questId, nil, entry.title) or entry.title
                    local send = QM.AnnounceQuest or QM.AnnounceToChannel
                    send(QM, string.format(L["MSG_ITEM_STARTS_QUEST"], entry.link or "?", shown),
                        announce.acceptChannel or "PARTY")
                end
            end
        end
    end
    -- 3.29.0: a sound for it, once however many came at the same time (Settings > General > Sounds)
    if news and QM.PlayItemStartSound then QM:PlayItemStartSound() end
    return list, changed
end

-- ----------------------------------------------------------------------------
-- When to look
-- ----------------------------------------------------------------------------

local pending = false
local function Later()
    if pending then return end
    pending = true
    local function Run()
        pending = false
        local _, changed = Items:Scan()
        Items.announce = true       -- what came after the first look is news
        if changed and QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(1, Run) else Run() end
end
Items.Later = Later

local frame = CreateFrame("Frame")
for _, event in ipairs({"BAG_UPDATE_DELAYED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
        "PLAYER_ENTERING_WORLD"}) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function() Later() end)
