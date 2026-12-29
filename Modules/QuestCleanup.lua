--[[
    QuestMaster - make room in the quest log (3.11.0)
    -------------------------------------------------
    A small window of the quests in the log that are worth little now: grey
    ones (far below the character: little or no experience) and failed ones,
    each with its reason and its own "Abandon" button. A press asks first (a
    question of QuestMaster's own, naming the quest); nothing is abandoned
    without a yes. Opened from the tracker's left rail ("Clean up") and
    Settings > Tracker.

    The idea is Polestar's (github.com/fitzforge/polestar, its quest room);
    the code is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

local Cleanup = {}
QM.QuestCleanup = Cleanup

Cleanup.ROWS = 25

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end

-- The quests worth little: {id, title, level, reason ("grey"|"failed")}
function Cleanup:List()
    local QL = QM.QL
    if not QL then return {} end
    local me = tonumber(Call(G("UnitLevel"), "player")) or 1
    local green = (QL.GetQuestGreenRange and Call(QL.GetQuestGreenRange)) or 8
    local count = Call(QL.GetNumQuestLogEntries) or 0
    local list = {}
    for index = 1, count do
        local title, level, _, isHeader, _, isComplete, _, questId = Call(QL.GetQuestLogTitle, index)
        if title and not isHeader then
            questId = questId or (QL.QuestIDAtIndex and Call(QL.QuestIDAtIndex, index))
            local reason
            if isComplete == -1 then reason = "failed"
            elseif type(level) == "number" and level > 0 and level < me - green and isComplete ~= 1 then reason = "grey" end
            if reason and questId then
                list[#list + 1] = {id = questId, title = title, level = level, reason = reason}
            end
        end
    end
    table.sort(list, function(a, b)
        if a.reason ~= b.reason then return a.reason == "failed" end
        return (a.level or 0) < (b.level or 0)
    end)
    return list
end

function Cleanup:Count() return #self:List() end

-- ----------------------------------------------------------------- asking first
local POPUP = "QUESTMASTER_CLEANUP_ABANDON"
function Cleanup:Ask(quest)
    if not quest or type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return false end
    StaticPopupDialogs[POPUP] = {
        text = L["CLEANUP_ASK"], button1 = L["CLEANUP_ABANDON"], button2 = CANCEL or "Cancel",
        OnAccept = function()
            if QM.AbandonQuest then pcall(QM.AbandonQuest, QM, quest.id) end
            if C_Timer and C_Timer.After then C_Timer.After(0.5, function() Cleanup:Refresh() end) end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show(POPUP, quest.title)
    return true
end

-- ----------------------------------------------------------------- the window
function Cleanup:Build()
    if self.frame or not CreateFrame then return self.frame end
    local UI = QM.UI
    local f = CreateFrame("Frame", "QuestMasterQuestCleanup", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(380, 140)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end end)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterQuestCleanup") end
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    end
    local font = QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF"
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(font, 14, "")
    QM.UI.GuildCase(f, 13)
    QM.UI.GuildBand(f, 24)
    QM.UI.GuildBadge(f, "guild_satchel", 24, 10, 4)
    f.title:SetPoint("TOPLEFT", 39, -10)
    f.title:SetText(L["CLEANUP_TITLE"])
    f.sub = f:CreateFontString(nil, "OVERLAY")
    f.sub:SetFont(font, 11, "")
    f.sub:SetPoint("TOPLEFT", 12, -34)
    f.sub:SetWidth(356)
    f.sub:SetJustifyH("LEFT")
    f.close = (UI and UI.CloseButton) and UI.CloseButton(f) or CreateFrame("Button", nil, f)
    f.close:SetSize(20, 20)
    f.close:SetPoint("TOPRIGHT", -4, -4)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.rows = {}
    for i = 1, self.ROWS do
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(356, 22)
        row.trim = QM.UI.NineSlice(row, QM.UI.ArtRef("classic_zone"), 6, nil, nil, "BACKGROUND", 2)
        row.trim:SetAlpha(0.55)
        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetFont(font, 12, "")
        row.text:SetPoint("LEFT", 6, 0)
        row.text:SetWidth(250)
        row.text:SetJustifyH("LEFT")
        if row.text.SetWordWrap then row.text:SetWordWrap(false) end
        row.button = (UI and UI.PlainButton) and UI.PlainButton(row) or CreateFrame("Button", nil, row)
        row.button:SetSize(96, 20)
        row.button:SetPoint("RIGHT", 0, 0)
        if row.button.SetText then row.button:SetText(L["CLEANUP_ABANDON"]) end
        row.button:SetScript("OnClick", function(s) Cleanup:Ask(s.quest) end)
        row:Hide()
        f.rows[i] = row
    end
    f:Hide()
    self.frame = f
    return f
end

function Cleanup:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    -- the window in the one look's colours (the dark surface, an accent hairline)
    local r, g, b = 0.035, 0.038, 0.048
    if QM.Design and QM.Design.Surface then
        local ok, sr, sg, sb = pcall(QM.Design.Surface, QM.Design)
        if ok and sr then r, g, b = sr, sg, sb end
    end
    local ar, ag, ab = 0.95, 0.78, 0.25
    if QM.UI and QM.UI.Accent then ar, ag, ab = QM.UI.Accent() end
    if f.SetBackdropColor then
        f:SetBackdropColor(r, g, b, 0.97)
        f:SetBackdropBorderColor(ar, ag, ab, 0.45)
    end
    local light = QM.Design and QM.Design.IsLight and QM.Design:IsLight()
    local ink = light and {0.2, 0.12, 0.05} or {0.92, 0.92, 0.94}
    f.title:SetTextColor(ar, ag, ab)
    f.sub:SetTextColor(ink[1], ink[2], ink[3], 0.75)

    local list = self:List()
    f.sub:SetText(#list > 0 and L["CLEANUP_SUB"] or L["CLEANUP_NONE"])
    local y = -math.max(54, 41 + (f.sub:GetStringHeight() or 0))
    for i, row in ipairs(f.rows) do
        local quest = list[i]
        if quest then
            local why = quest.reason == "failed" and L["CLEANUP_FAILED"] or L["CLEANUP_GREY"]
            row.text:SetText(string.format("[%d] %s  |cFF8A8A92%s|r", quest.level or 0, quest.title, why))
            row.text:SetTextColor(ink[1], ink[2], ink[3])
            row.button.quest = quest
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 12, y)
            row:Show()
            y = y - 24
        else
            row.button.quest = nil
            row:Hide()
        end
    end
    f:SetHeight(-y + 12)
end

function Cleanup:Open()
    local f = self:Build()
    if not f then return false end
    f:Show()
    self:Refresh()
    return true
end

function Cleanup:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() return end
    self:Open()
end

-- the list changes with the log
if CreateFrame then
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("QUEST_LOG_UPDATE")
    watch:SetScript("OnEvent", function() pcall(Cleanup.Refresh, Cleanup) end)
end
