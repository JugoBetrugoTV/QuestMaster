--[[
    QuestMaster - three things around the tracker, as Questie has them
    -------------------------------------------------------------------
    VoiceOver   the addon VoiceOver (or Spoken) reads quest texts aloud; a play button on a
                quest's row and an entry in its menu start it (Questie:
                Tracker\LinePool\VoiceOverPlayButton.lua). VoiceOver has no
                public interface - its own tables are used as Questie does, and
                every one of them is asked for first: a VoiceOver that changed
                them shows no button, it does not raise an error. Without
                VoiceOver the button and the entry use QuestMaster's own voice
                when it is on and a pack is there (Modules\Voice.lua, 2.48.0).
    Fading      the quest item buttons and the fold buttons of the rows only
                show while the mouse is over the tracker (Questie:
                trackerFadeQuestItemButtons, trackerFadeMinMaxButtons); since
                3.27.0 also the whole tracker (Questie 12.16: fully fade the
                tracker) - the mouse over its place brings it back.
    Durability  the game's armour figure (shown when gear is damaged) docked
                beside the tracker (Questie: stickyDurabilityFrame).
    All three are switched in Settings > Tracker; the fading and the docking are
    off by default.
]]

local addonName, QM = ...
local L = QM.L

local Extras = {}
QM.TrackerExtras = Extras

-- ============================================================================
-- The focused quest (2.63.0, the idea from Questie's tracker): per character. The
-- arrow goes to it and the map's other quest marks step aside. Not tied to the
-- game's super tracking as Questie does it: QuestMaster's world marker uses that
-- for its own waypoint, and Modules\WorldMarker.lua already tells the game which
-- quest the arrow is on.
-- ============================================================================

function QM:FocusedQuest()
    local char = self.db and self.db.char
    local id = char and char.focusQuest
    if id and self.activeQuests and self.activeQuests[id] then return id end
    return nil
end

function QM:ToggleFocusQuest(questId)
    local char = self.db and self.db.char
    if not (char and questId) then return end
    if char.focusQuest == questId then
        char.focusQuest = nil
    else
        char.focusQuest = questId
        self.waypointCleared = false
        if self.SetWaypointForQuest then self:SetWaypointForQuest(questId, true) end
    end
    if self.UpdateMapPins then self:UpdateMapPins() end
    if self.UpdateTracker then self:UpdateTracker() end
end

-- A quest gone from the log (handed in, abandoned) takes its focus with it
function QM:ForgetFocusQuest(questId)
    local char = self.db and self.db.char
    if not (char and questId and char.focusQuest == questId) then return end
    char.focusQuest = nil
    if self.UpdateMapPins then self:UpdateMapPins() end
end

-- the tracker's settings, as the tracker reads them (QM:TrackerSettings where there is one)
local function T()
    if QM.TrackerSettings then
        local ok, t = pcall(QM.TrackerSettings, QM)
        if ok and type(t) == "table" then return t end
    end
    return QM.db and QM.db.profile and QM.db.profile.tracker or {}
end

-- ============================================================================
-- VoiceOver
-- ============================================================================

local function VO()
    local vo = _G.VoiceOver
    if type(vo) ~= "table" then return nil end
    local queue, data, enums = vo.SoundQueue, vo.DataModules, vo.Enums
    if type(queue) ~= "table" or type(data) ~= "table" or type(enums) ~= "table" then return nil end
    if type(queue.AddSoundToQueue) ~= "function" or type(queue.Contains) ~= "function"
        or type(queue.RemoveSoundFromQueue) ~= "function" then return nil end
    if type(data.GetQuestLogQuestGiverTypeAndID) ~= "function" then return nil end
    if not (enums.SoundEvent and enums.SoundEvent.QuestAccept) then return nil end
    return vo
end

-- QuestMaster's own voice, where VoiceOver is not there
local function OwnVoice()
    local voice = QM.Voice
    return voice and voice.Ready and voice:Ready() and voice or nil
end

-- questId: with QuestMaster's voice, only for a quest a pack has a voice for
-- (2.49.0: the button was on every row, and a click said "no voice")
function QM:VoiceOverAvailable(questId)
    if VO() then return true end
    local own = OwnVoice()
    return own ~= nil and (questId == nil or own:HasLine(questId))
end

-- The play button on the rows (Settings > Tracker; shown only with VoiceOver
-- or QuestMaster's voice)
function QM:VoiceOverShown(questId)
    return T().voiceOverButton ~= false and self:VoiceOverAvailable(questId)
end

-- The button's and the menu's words: whose voice reads
function QM:VoiceOverLabel()
    return VO() and L["VOICEOVER_PLAY"] or L["VOICE_READ_ALOUD"]
end

Extras.playing = {}   -- questId -> the sound VoiceOver was given

function QM:VoiceOverPlaying(questId)
    local vo, sound = VO(), Extras.playing[questId]
    if not vo then
        local own = OwnVoice()
        return own and own:IsPlayingQuest(questId) or false
    end
    if not (vo and sound) then return false end
    local ok, on = pcall(vo.SoundQueue.Contains, vo.SoundQueue, sound)
    return ok and on and true or false
end

-- Start, or stop, the quest's text. Returns true while it plays
function QM:VoiceOverToggle(questId)
    local vo = VO()
    if not vo and questId and OwnVoice() then return QM.Voice:ToggleQuest(questId) end
    if not (vo and questId) then return false end
    local playing = Extras.playing[questId]
    if playing and self:VoiceOverPlaying(questId) then
        pcall(vo.SoundQueue.RemoveSoundFromQueue, vo.SoundQueue, playing)
        Extras.playing[questId] = nil
        if self.UpdateTracker then self:UpdateTracker() end
        return false
    end
    local ok, kind, id = pcall(vo.DataModules.GetQuestLogQuestGiverTypeAndID, vo.DataModules, questId)
    if not ok then kind, id = nil, nil end
    local quest = self.activeQuests and self.activeQuests[questId]
    local sound = {event = vo.Enums.SoundEvent.QuestAccept, questID = questId,
        title = quest and quest.title or nil, name = "Unknown Name"}
    if id then
        if type(vo.DataModules.GetObjectName) == "function" then
            local named, name = pcall(vo.DataModules.GetObjectName, vo.DataModules, kind, id)
            if named and name then sound.name = name end
        end
        local guidKind = vo.Enums.GUID
        if guidKind and type(guidKind.CanHaveID) == "function" and vo.Utils and type(vo.Utils.MakeGUID) == "function" then
            local can, yes = pcall(guidKind.CanHaveID, guidKind, kind)
            if can and yes then
                local made, guid = pcall(vo.Utils.MakeGUID, vo.Utils, kind, id)
                if made then sound.unitGUID = guid end
            end
        end
    end
    sound.stopCallback = function()
        Extras.playing[questId] = nil
        if QM.UpdateTracker then pcall(QM.UpdateTracker, QM) end
    end
    local added = pcall(vo.SoundQueue.AddSoundToQueue, vo.SoundQueue, sound)
    if not added then
        print(L["MSG_PREFIX"] .. " " .. L["VOICEOVER_NONE"])
        return false
    end
    Extras.playing[questId] = sound
    if self.UpdateTracker then self:UpdateTracker() end
    return true
end

-- The button on a row: made once, outside a fight (the row is protected in one)
function Extras.VoiceButton(row)
    if row.voiceBtn then return row.voiceBtn end
    if InCombatLockdown and InCombatLockdown() then return nil end
    local b = CreateFrame("Button", nil, row)
    b:RegisterForClicks("LeftButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b:SetScript("OnClick", function(self)
        local questId = self:GetParent().questId
        if questId then QM:VoiceOverToggle(questId) end
    end)
    -- the card stays lit while the mouse is on the button (it is the row's child)
    b:SetScript("OnEnter", function(self)
        local paint = QM.Tracker and QM.Tracker.PaintCard
        if paint then paint(self:GetParent().card, true) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(QM:VoiceOverLabel(), 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        local paint = QM.Tracker and QM.Tracker.PaintCard
        local row = self:GetParent()
        if paint then paint(row.card, row.IsMouseOver and row:IsMouseOver() or false) end
        GameTooltip:Hide()
    end)
    b:Hide()
    row.voiceBtn = b
    return b
end

-- The picture: play, or stop while it reads
function Extras.PaintVoiceButton(b, questId)
    local playing = QM:VoiceOverPlaying(questId)
    local classic = QM.UI.IsAstral()
    b.icon:SetTexture(QM.UI.Icon(playing and "stop" or (classic and "classic_voice" or "play")))
    if classic and not playing then b.icon:SetVertexColor(0.85, 0.72, 0.50)
    elseif classic then b.icon:SetVertexColor(1, 0.56, 0.35)
    else b.icon:SetVertexColor(1, 1, 1) end
    b.icon:SetTexCoord(0, 1, 0, 1)
end

-- ============================================================================
-- Fading the buttons of the rows
-- ============================================================================

Extras.alpha = 1

-- The rows' buttons at an alpha: item buttons, fold buttons, play buttons
function Extras.ApplyAlpha(rows, alpha)
    if type(rows) ~= "table" then return end
    local t = T()
    for _, row in ipairs(rows) do
        if row.itemButton then row.itemButton:SetAlpha(t.fadeItemButtons and alpha or 1) end
        -- the card's own rule first (on hover, or on a folded quest), the fade on top
        if row.collapseBtn then row.collapseBtn:SetAlpha((row.chevronAlpha or 1) * (t.fadeFoldButtons and alpha or 1)) end
        if row.focusBtn then row.focusBtn:SetAlpha(t.fadeItemButtons and alpha or 1) end
        if row.voiceBtn then row.voiceBtn:SetAlpha(t.fadeItemButtons and alpha or 1) end
    end
end

-- The whole window at an alpha (3.27.0). A fight that made it invisible (QM:SetCombatLook
-- "hide") keeps it so: that alpha is the fight's, the fading takes over after it.
function Extras.ApplyFrameAlpha(frame, alpha)
    if not (frame and frame.SetAlpha) or frame.combatHidden then return end
    frame:SetAlpha(T().fadeTracker and alpha or 1)
end

-- Every few hundredths of a second while a switch is on: towards 1 with the
-- mouse over the tracker, towards 0 without (as Questie's fade ticker does)
function Extras:FadeStep(over, rows, elapsed)
    local target = over and 1 or 0
    local step = (elapsed or 0.05) * 5
    if self.alpha < target then self.alpha = math.min(target, self.alpha + step)
    elseif self.alpha > target then self.alpha = math.max(target, self.alpha - step) end
    Extras.ApplyAlpha(rows, self.alpha)
    Extras.ApplyFrameAlpha(self.fadeTracker, self.alpha)
    return self.alpha
end

function Extras:StartFade(trackerFrame, rows)
    local t = T()
    if not (t.fadeItemButtons or t.fadeFoldButtons or t.fadeTracker) then
        if self.fader then self.fader:Hide() end
        if self.alpha ~= 1 then self.alpha = 1; Extras.ApplyAlpha(rows, 1) end
        -- the window back to full, once, when the switch went off
        if self.frameFaded then
            self.frameFaded = nil
            Extras.ApplyFrameAlpha(trackerFrame, 1)
        end
        return
    end
    self.frameFaded = t.fadeTracker or nil
    if not t.fadeTracker then Extras.ApplyFrameAlpha(trackerFrame, 1) end
    if not self.fader then
        self.fader = CreateFrame("Frame")
        self.fader:SetScript("OnUpdate", function(_, elapsed)
            local frame = self.fadeTracker
            -- the frame's own method: the global MouseIsOver is missing on WoW Forever
            local over = frame and frame:IsShown() and frame.IsMouseOver and frame:IsMouseOver()
            self:FadeStep(over, self.fadeRows, elapsed)
        end)
    end
    self.fadeTracker, self.fadeRows = trackerFrame, rows
    self.fader:Show()
end

-- ============================================================================
-- The armour figure beside the tracker
-- ============================================================================

local function Damaged()
    if not (GetInventoryAlertStatus and INVENTORY_ALERT_STATUS_SLOTS) then return false end
    for i = 1, #INVENTORY_ALERT_STATUS_SLOTS do
        if (GetInventoryAlertStatus(i) or 0) > 0 then return true end
    end
    return false
end

function Extras:UpdateDurability(trackerFrame)
    local frame = _G.DurabilityFrame
    if not frame or (InCombatLockdown and InCombatLockdown()) then return end
    local docked = T().dockDurability == true
    if not docked then
        -- back where the game had it
        if self.durabilityHome then
            frame:ClearAllPoints()
            for _, point in ipairs(self.durabilityHome) do frame:SetPoint(unpack(point)) end
            self.durabilityHome = nil
        end
        return
    end
    if not (trackerFrame and trackerFrame:IsShown()) or not Damaged() then return end
    if not self.durabilityHome then
        self.durabilityHome = {}
        for i = 1, frame:GetNumPoints() do self.durabilityHome[i] = {frame:GetPoint(i)} end
    end
    local left = (trackerFrame:GetCenter() or 0) * (trackerFrame:GetEffectiveScale() or 1)
        <= ((GetScreenWidth and GetScreenWidth() or 1920) * (UIParent:GetEffectiveScale() or 1)) / 2
    frame:ClearAllPoints()
    if left then
        frame:SetPoint("LEFT", trackerFrame, "TOPRIGHT", 0, -40)
    else
        frame:SetPoint("RIGHT", trackerFrame, "TOPLEFT", 0, -40)
    end
    frame:Show()
end

function Extras:Initialize(trackerFrame)
    if self.events or type(CreateFrame) ~= "function" then return end
    local events = CreateFrame("Frame")
    for _, event in ipairs({"UPDATE_INVENTORY_DURABILITY", "UPDATE_INVENTORY_ALERTS", "PLAYER_ENTERING_WORLD",
            "PLAYER_ALIVE", "PLAYER_REGEN_ENABLED"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function()
        local function Run() pcall(Extras.UpdateDurability, Extras, QM.TrackerFrame) end
        if C_Timer and C_Timer.After then C_Timer.After(0, Run) else Run() end
    end)
    -- The game puts its managed frames back in place now and then: put the figure back beside us
    if hooksecurefunc and _G.UIParent_ManageFramePositions then
        hooksecurefunc("UIParent_ManageFramePositions", function()
            if T().dockDurability then pcall(Extras.UpdateDurability, Extras, QM.TrackerFrame) end
        end)
    end
    self.events = events
    -- after every redraw of the tracker: the fading and the figure
    if hooksecurefunc and type(QM.UpdateTracker) == "function" then
        hooksecurefunc(QM, "UpdateTracker", function() Extras:AfterUpdate() end)
    end
end

function Extras:AfterUpdate()
    local frame = QM.TrackerFrame
    pcall(Extras.StartFade, Extras, frame, QM.TrackerQuestPool)
    if T().dockDurability or self.durabilityHome then pcall(Extras.UpdateDurability, Extras, frame) end
end
