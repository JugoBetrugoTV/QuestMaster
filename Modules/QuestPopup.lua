--[[
    QuestMaster Quest Popup
    -----------------------
    "Click to complete quest": some quests are not handed in at an NPC - they
    complete wherever the last objective is done (QUEST_AUTOCOMPLETE). The
    game shows a small box for them in its own tracker; with that tracker
    hidden, or this one in its place, nothing said the quest was ready.
    This is a box beside the tracker, as Questie draws it
    (Questie/Modules/Tracker/AutoCompleteFrame.lua - the idea and the call:
    GetNumAutoQuestPopUps, GetAutoQuestPopUp, ShowQuestComplete with the
    quest's log index). Written anew for QuestMaster.

    Settings > Tracker > "Show 'click to complete' box".
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

QM.QuestPopup = QM.QuestPopup or {}
local Popup = QM.QuestPopup

local WIDTH, HEIGHT, MARGIN = 250, 46, 6
local CHECK_DELAY = 0.5      -- other quest events need to finish first

local frame

local function Enabled()
    local t = QM.db and QM.db.profile and QM.db.profile.tracker
    return t and t.completePopup ~= false
end

-- The quest to show: the first of the game's auto-complete pop-ups that
-- completes a quest (the others offer one). nil when there is none.
function Popup:Pending()
    if type(_G.GetNumAutoQuestPopUps) ~= "function" or type(_G.GetAutoQuestPopUp) ~= "function" then return nil end
    local ok, count = pcall(_G.GetNumAutoQuestPopUps)
    if not ok or type(count) ~= "number" then return nil end
    for i = 1, count do
        local fine, questId, kind = pcall(_G.GetAutoQuestPopUp, i)
        if fine and type(questId) == "number" and (kind == nil or kind == "COMPLETE") then
            return questId
        end
    end
    return nil
end

local function Build()
    if frame then return frame end
    local parent = QM.TrackerFrame
    if not parent then return nil end
    frame = CreateFrame("Button", "QuestMasterQuestPopup", parent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameLevel((parent:GetFrameLevel() or 1) + 5)

    local UI = QM.UI
    if UI and UI.NineSlice and UI.Icon then
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        frame.surface = UI.NineSlice(frame, UI.Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        frame.surface:SetColor(r, g, b, 0.95)
        frame.outline = UI.NineSlice(frame, UI.Icon("border"), 8, nil, nil, "BORDER", 0)
        frame.outline:SetColor(0.35, 0.85, 0.45, 0.6)
        UI.GuildCase(frame)
    end

    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(22, 22)
    frame.icon:SetPoint("LEFT", 10, 0)
    local texture = UI and UI.Icon and UI.Icon("turnin")
    if texture then
        frame.icon:SetTexture(texture)
        frame.icon:SetVertexColor(0.35, 0.85, 0.45)
    end

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(QM:GetFont(), 11, "")
    frame.title:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 8, 1)
    frame.title:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetWordWrap(false)
    frame.title:SetTextColor(Themed(1, 0.82, 0.27))

    frame.hint = frame:CreateFontString(nil, "OVERLAY")
    frame.hint:SetFont(QM:GetFont(), 9, "")
    frame.hint:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -3)
    frame.hint:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    frame.hint:SetJustifyH("LEFT")
    frame.hint:SetTextColor(QM:SkinColor("textGray"))
    frame.hint:SetText(_G.QUEST_WATCH_POPUP_CLICK_TO_COMPLETE or L["POPUP_COMPLETE"])

    frame:SetScript("OnClick", function(self)
        Popup:Complete(self.questId)
    end)
    frame:SetScript("OnEnter", function(self)
        if self.outline then self.outline:SetColor(0.45, 1, 0.55, 1) end
    end)
    frame:SetScript("OnLeave", function(self)
        if self.outline then self.outline:SetColor(0.35, 0.85, 0.45, 0.6) end
    end)
    frame:Hide()
    return frame
end

-- Beside the tracker, on the side with room: left of it when it stands at
-- the right of the screen, else right of it
local function Place()
    local parent = QM.TrackerFrame
    frame:ClearAllPoints()
    local x = parent.GetCenter and parent:GetCenter()
    local screen = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 0
    if x and screen > 0 and x > screen / 2 then
        frame:SetPoint("TOPRIGHT", parent, "TOPLEFT", -MARGIN, 0)
    else
        frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", MARGIN, 0)
    end
end

-- Complete the quest, as the game's own box does. The log index, as
-- Questie passes it (Questie/Modules/Tracker/AutoCompleteFrame.lua).
function Popup:Complete(questId)
    if not questId then return false end
    local index = QM.QL and QM.QL.LogIndexForQuestID and QM.QL.LogIndexForQuestID(questId)
        or (QM.FindQuestLogIndex and QM:FindQuestLogIndex(questId))
    if index and type(_G.ShowQuestComplete) == "function" then
        pcall(_G.ShowQuestComplete, index)
    end
    if frame then frame:Hide() end
    return index ~= nil
end

function Popup:Refresh()
    if not Enabled() then
        if frame then frame:Hide() end
        return
    end
    local questId = self:Pending()
    if not questId then
        if frame then frame:Hide() end
        return
    end
    if not Build() then return end
    local quest = QM.activeQuests and QM.activeQuests[questId]
    local title = quest and ((QM.QuestDisplayTitle and QM:QuestDisplayTitle(questId, quest.title)) or quest.title)
    if not title and _G.C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, name = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok and type(name) == "string" then title = name end
    end
    local changed = frame.questId ~= questId or not frame:IsShown()
    if QM.UI.IsAstral() then
        frame.icon:SetTexture(QM.UI.Icon("atlas_ask"))
        frame.icon:SetVertexColor(1, 1, 1)
    else
        frame.icon:SetTexture(QM.UI.Icon("turnin"))
        frame.icon:SetVertexColor(0.35, 0.85, 0.45)
    end
    frame.questId = questId
    frame.title:SetText(title or L["UNKNOWN_QUEST"])
    Place()
    frame:Show()
    if changed then QM.UI.GuildFlash(frame, frame.icon) end
end

-- The check comes a moment after the event: other quest events need to
-- finish first
function Popup:Schedule()
    if self.pending then return end
    self.pending = true
    local function Run()
        self.pending = false
        self:Refresh()
    end
    if C_Timer and C_Timer.After then C_Timer.After(CHECK_DELAY, Run) else Run() end
end

function QM:InitializeQuestPopup()
    if Popup.events or type(CreateFrame) ~= "function" then return end
    local events = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_AUTOCOMPLETE", "QUEST_FINISHED", "QUEST_REMOVED", "QUEST_TURNED_IN",
                            "QUEST_ACCEPTED", "PLAYER_ENTERING_WORLD"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function() Popup:Schedule() end)
    Popup.events = events
    -- Quests that become complete by their last objective
    if hooksecurefunc then
        hooksecurefunc(QM, "UpdateAllQuests", function()
            if QM.questLogChanged ~= false then Popup:Schedule() end
        end)
    end
    Popup:Schedule()
end
