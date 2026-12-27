--[[
    QuestMaster - "While you're here" (3.13.0)
    ------------------------------------------
    A quest you can take is close by - a small card at the top of the screen
    says so: the quest, its level, who gives it and how far. A left click
    points the arrow there, a right click puts it away (for this session).
    Once per quest; not in a fight, a dungeon or a flight; not for grey quests,
    nor for the one the arrow already points to. It goes by itself after a
    few seconds (held while the mouse is on it).

    Settings > Guide "While you're here" (whileHere.enabled, on;
    whileHere.yards, 60).

    The idea is Polestar's (github.com/fitzforge/polestar, its "While you're
    here" toast); the code is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

local Here = {}
QM.WhileHere = Here

Here.EVERY = 4            -- seconds between looks
Here.RESCAN = 30          -- the map's quests looked up again at most this often
Here.SHOW = 10            -- seconds the card stays
Here.GAP = 20             -- 3.17.1: seconds between two cards (one that went by itself)

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end
local function Now() return (G("GetTime") and Call(G("GetTime"))) or 0 end

function Here:Settings()
    local p = QM.db and QM.db.profile
    if not p then return {} end
    p.whileHere = p.whileHere or {}
    return p.whileHere
end
function Here:Enabled() return self:Settings().enabled ~= false end

Here.told = {}            -- questId -> true (shown or put away this session)

-- Not now: a fight, a dungeon, a flight, dead
function Here:Busy()
    if Call(G("InCombatLockdown")) or Call(G("UnitAffectingCombat"), "player") then return true end
    if Call(G("UnitOnTaxi"), "player") or Call(G("UnitIsDeadOrGhost"), "player") then return true end
    local inside, kind = Call(G("IsInInstance"))
    return inside == true and kind ~= "none"
end

-- The quests of the map the character is on (looked up again now and then, or when told to)
function Here:Quests(mapId)
    local now = Now()
    if self.mapId ~= mapId or not self.list or now - (self.at or 0) > self.RESCAN then
        self.mapId, self.at = mapId, now
        self.list = (QM.ScanAvailableQuestsForMap and Call(QM.ScanAvailableQuestsForMap, QM, mapId)) or {}
    end
    return self.list
end
function Here:Forget() self.list = nil end

-- The nearest quest worth a card: {entry, yards} or nil
function Here:Nearest()
    -- (not "QM.GetPlayerPosition and QM:GetPlayerPosition()": an "and" keeps only the first answer)
    if not QM.GetPlayerPosition then return nil end
    local _, _, mapId = QM:GetPlayerPosition()
    if not mapId then return nil end
    local level = tonumber(Call(G("UnitLevel"), "player")) or 1
    local green = (QM.QL and QM.QL.GetQuestGreenRange and Call(QM.QL.GetQuestGreenRange)) or 8
    local yards = tonumber(self:Settings().yards) or 60
    local arrow = QM.currentWaypoint and QM.currentWaypoint.questId
    local best, bestYards
    for _, entry in ipairs(self:Quests(mapId)) do
        if not self.told[entry.questId] and entry.questId ~= arrow and (entry.level or level) >= level - green then
            local d = QM.GetDistanceToPoint and Call(QM.GetDistanceToPoint, QM, entry.x, entry.y, entry.mapId)
            if type(d) == "number" and d <= yards and (not bestYards or d < bestYards) then
                best, bestYards = entry, d
            end
        end
    end
    return best, bestYards
end

-- ----------------------------------------------------------------- the card
function Here:Build()
    if self.card or not CreateFrame then return self.card end
    local UI = QM.UI
    local f = CreateFrame("Button", "QuestMasterWhileHere", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(340, 52)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("MEDIUM")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if f.SetBackdrop then
        f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    end
    QM.UI.GuildCase(f)
    f.edge = f:CreateTexture(nil, "ARTWORK")
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(3)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(22, 22)
    f.icon:SetPoint("LEFT", 12, 0)
    local font = QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF"
    f.head = f:CreateFontString(nil, "OVERLAY")
    f.head:SetFont(font, 11, "")
    f.head:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 4)
    f.head:SetText(L["WHILE_HERE"])
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFont(font, 13, "")
    f.text:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -3)
    f.text:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.text:SetJustifyH("LEFT")
    if f.text.SetWordWrap then f.text:SetWordWrap(false) end
    f:SetScript("OnClick", function(_, button)
        local entry = Here.shown
        if button == "RightButton" then Here:Dismiss() return end
        if entry and QM.SetWaypoint then
            pcall(QM.SetWaypoint, QM, entry.questId, 0, entry.x, entry.y, entry.mapId, entry.title, true)
        end
        Here:Hide()
    end)
    f:SetScript("OnEnter", function(s)
        Here.hold = true
        if GameTooltip then
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(L["WHILE_HERE_TIP"], 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    f:SetScript("OnLeave", function() Here.hold = nil; if GameTooltip then GameTooltip:Hide() end end)
    QM.UI.Notice(f, 110)
    f:Hide()
    self.card = f
    return f
end

function Here:Paint()
    local f = self.card
    if not f then return end
    local r, g, b = 0.035, 0.038, 0.048
    if QM.Design and QM.Design.Surface then
        local ok, sr, sg, sb = pcall(QM.Design.Surface, QM.Design)
        if ok and sr then r, g, b = sr, sg, sb end
    end
    local ar, ag, ab = 0.95, 0.78, 0.25
    if QM.UI and QM.UI.Accent then ar, ag, ab = QM.UI.Accent() end
    if f.SetBackdropColor then
        f:SetBackdropColor(r, g, b, 0.95)
        f:SetBackdropBorderColor(ar, ag, ab, 0.4)
    end
    f.edge:SetColorTexture(ar, ag, ab, 1)
    f.head:SetTextColor(ar, ag, ab)
    local light = QM.Design and QM.Design.IsLight and QM.Design:IsLight()
    if light then f.text:SetTextColor(0.2, 0.12, 0.05) else f.text:SetTextColor(0.94, 0.94, 0.96) end
    f.edge:SetShown(not QM.UI.IsAstral())
    f.icon:SetTexture(QM.UI.Icon("atlas_bang") or QM.UI.Icon("gossip_available"))
end

-- Who gives it: a creature's or an object's name
function Here.Giver(entry)
    local DB = QM.DB
    if not DB then return nil end
    if entry.npcId and DB.NPCName then return Call(DB.NPCName, DB, entry.npcId) end
    if entry.objectId and DB.ObjectName then return Call(DB.ObjectName, DB, entry.objectId) end
    return nil
end

function Here:Show(entry, yards)
    local f = self:Build()
    if not f then return false end
    self.told[entry.questId] = true
    self.shown, self.shownAt = entry, Now()
    self:Paint()
    local giver = Here.Giver(entry)
    local text = string.format("[%d] %s", entry.level or 0, tostring(entry.title or "?"))
    if giver and giver ~= "" then text = text .. "  |cFF9A9AA2" .. string.format(L["WHILE_HERE_FROM"], giver) .. "|r" end
    text = text .. "  |cFF9A9AA2" .. string.format(L["WHILE_HERE_YARDS"], math.floor(yards + 0.5)) .. "|r"
    f.text:SetText(text)
    f:Show()
    QM.UI.GuildFlash(f, f.icon)
    if QM.UI and QM.UI.FadeIn then pcall(QM.UI.FadeIn, f, 0.2, 8) end
    return true
end

function Here:Hide()
    self.shown = nil
    if self.card then self.card:Hide() end
end

-- 3.17.1 (carolina__dog: "if you dismiss one you'll get spammed with others ... create an internal cooldown
-- of 60 seconds or maybe make it configurable"): put away with a right click, no card for a while
-- (whileHere.quiet seconds, Settings > Guide); one that went by itself keeps the next back a little too
function Here:Dismiss()
    self:Hide()
    local quiet = tonumber(self:Settings().quiet) or 60
    self.quietUntil = Now() + math.max(0, quiet)
end

function Here:Quiet()
    return self.quietUntil ~= nil and Now() < self.quietUntil
end

-- Every few seconds: a card for the nearest one, or the shown one gone
function Here:Look()
    if not self:Enabled() then self:Hide() return false end
    if self.shown then
        if not self.hold and Now() - (self.shownAt or 0) > self.SHOW then
            self:Hide()
            self.quietUntil = math.max(self.quietUntil or 0, Now() + self.GAP)
        end
        return false
    end
    if self:Quiet() then return false end
    if self:Busy() then return false end
    local entry, yards = self:Nearest()
    if entry then return self:Show(entry, yards) end
    return false
end

function Here:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local watch = CreateFrame("Frame")
    for _, event in ipairs({"QUEST_ACCEPTED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA"}) do
        pcall(watch.RegisterEvent, watch, event)
    end
    watch:SetScript("OnEvent", function() Here:Forget() end)
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(self.EVERY, function() pcall(Here.Look, Here) end)
    end
end

Here:Initialize()
