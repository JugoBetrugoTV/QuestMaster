--[[
    QuestMaster - Simple mode (3.20.0)
    ----------------------------------
    nexitem: "I need to disable 80% of the features just to have a decent tracker";
    TheSunnyMachine: people find the addon too complicated. One switch that keeps the
    quests - the tracker, the quest marks on the map and the minimap, the arrow, the
    nameplate marks - and turns the rest off.

    It writes the settings in Simple.SETTINGS and keeps what each one was before in the
    profile (profile.simple.saved). Switched off again, every one of them the player has
    not changed in between goes back to what it was; one changed in between stays as the
    player set it. Nothing is deleted: the diary, the statistics and the achievements keep
    counting quietly, and come back as they were.

    Where: Settings > General (first card), the first page of the introduction, the
    tracker's view menu.
]]

local addonName, QM = ...
local L = QM.L

local Simple = {}
QM.SimpleMode = Simple

-- Stands for "was not set" in the saved list (the saved variables cannot hold a nil)
Simple.NOTHING = "<nil>"

-- {setting, its value in simple mode}. A dotted name is one setting of a section.
Simple.SETTINGS = {
    -- the panels and windows beside the tracker
    {"guide.enabled", false},
    {"dialogue.enabled", false},          -- the game's own quest and gossip windows
    {"whileHere.enabled", false},
    {"rareAlert.enabled", false},
    {"reminders.enabled", false},         -- bags, repair, the mentor's tips
    -- voices and stories
    {"voice.enabled", false}, {"voice.chosen", true},
    {"places.enabled", false}, {"places.mapPanel", false},
    {"readables.enabled", false},
    {"bosses.enabled", false},
    -- the chat
    {"loginMessage", false},
    {"announce.ownChat", false}, {"announce.accept", false}, {"announce.abandon", false},
    {"announce.itemStarts", false}, {"announce.progress", false}, {"announce.progressGroup", false},
    {"announce.complete", false}, {"announce.breadcrumb", false},
    {"announce.levelUp", false}, {"announce.levelUpChat", false},
    {"achievements.announce", false},
    {"partySync.lootNeeds", false},
    {"diary.reunions", false},
    {"talentPlan.line", false},
    -- the tracker: the quests, nothing around them (one window, as before 3.9.0). The quest
    -- items' bar stays as it is: its buttons are made once, so switching it needs a reload -
    -- and simple mode works at once, without one
    {"tracker.layout", "classic"},        -- 3.21.0: the layout of one window (no rails, no "More" menu)
    {"tracker.sessionStats", false}, {"tracker.showDiaryChip", false},
    {"tracker.showRewards", false}, {"tracker.showRecipes", false},
    {"tracker.voiceOverButton", false}, {"tracker.categoryIcons", false},
    {"tracker.ornaments", false}, {"tracker.stageLayout", false},
    {"tracker.dockDurability", false}, {"tracker.showQuestText", false},
    {"tracker.inlineArrow", false},
    {"xpTracker.showInTracker", false}, {"restedXP.showInTracker", false},
    {"levelTime.showInTracker", false}, {"zoneProgress.showInTracker", false},
    {"reputation.showInTracker", false}, {"partySync.showInTracker", false},
    -- the map: the quests' marks, nothing else
    {"townsfolk.enabled", false},
    {"coordinates.enabled", false},
    {"map.showPatrolPaths", false}, {"map.showDangerZones", false}, {"map.rareMarks", false},
    {"map.zoneLevels", false}, {"map.showPartyObjectives", false}, {"map.showLockedQuests", false},
    {"map.itemStarters", false},
    -- the small extras on what stays
    {"tracker.focusButton", false},       -- the focus button on each quest's row
    {"nameplates.categoryIcons", false},  -- over enemies: the count alone, no drawing before it
    {"tooltips.partyProgress", false},
    {"talentPlan.marks", false},
    -- the tips that pop up beside the windows (kept account-wide by the introduction)
    {"tips", false,
        get = function() if QM.Tips and QM.Tips.Enabled then return QM.Tips:Enabled() end end,
        set = function(v) if QM.Tips and QM.Tips.SetEnabled and v ~= nil then QM.Tips:SetEnabled(v) end end},
}

local function Profile() return QM.db and QM.db.profile end

local function Split(path) return path:match("^([^.]+)%.(.+)$") end

-- One setting's value (a section's default when the player never set it)
function Simple.Get(path)
    local p = Profile()
    if not p then return nil end
    local section, key = Split(path)
    if not section then return p[path] end
    local t = p[section]
    if type(t) ~= "table" then return nil end
    return t[key]
end

function Simple.Put(path, value)
    local p = Profile()
    if not p then return end
    local section, key = Split(path)
    if not section then p[path] = value return end
    if type(p[section]) ~= "table" then p[section] = {} end
    p[section][key] = value
end

-- An entry of the list: its own get and set where it is not a plain setting
local function Read(entry)
    if entry.get then return entry.get() end
    return Simple.Get(entry[1])
end
local function Write(entry, value)
    if entry.set then entry.set(value) return end
    Simple.Put(entry[1], value)
end

function Simple:IsOn()
    local p = Profile()
    if not (p and type(p.simple) == "table") then return false end
    return p.simple.on == true
end

local function Store()
    local p = Profile()
    if type(p.simple) ~= "table" then p.simple = {} end
    return p.simple
end

-- Simple mode on: each setting's value kept, then the simple one written
function Simple:TurnOn()
    if not Profile() or self:IsOn() then return false end
    local saved = {}
    for _, entry in ipairs(self.SETTINGS) do
        local path = entry[1]
        local before = Read(entry)
        if before == nil then before = Simple.NOTHING end
        saved[path] = before
        Write(entry, entry[2])
    end
    local store = Store()
    store.saved, store.on = saved, true
    return true
end

-- Off: back to what was before - but a setting the player changed in between stays theirs
function Simple:TurnOff()
    if not Profile() or not self:IsOn() then return false end
    local store = Store()
    local saved = type(store.saved) == "table" and store.saved or {}
    for _, entry in ipairs(self.SETTINGS) do
        local path = entry[1]
        local before = saved[path]
        if before ~= nil and Read(entry) == entry[2] then
            if before == Simple.NOTHING then before = nil end
            Write(entry, before)
        end
    end
    store.on, store.saved = false, nil
    return true
end

-- Everything that shows a setting of the list drawn again; the rest after a reload
function Simple:Refresh()
    local p = Profile()
    if not p then return end
    local function Call(object, method, ...)
        if type(object) == "table" and type(object[method]) == "function" then
            pcall(object[method], object, ...)
        end
    end
    if QM.Guide then
        if p.guide and p.guide.enabled then Call(QM.Guide, "Show") else Call(QM.Guide, "Hide") end
    end
    Call(QM.Dialogue, "Apply")
    Call(QM.Townsfolk, "Refresh")
    Call(QM.Rails, "Refresh")             -- the side rails go and come without a reload
    if QM.Design and QM.Design.Refresh then Call(QM.Design, "Refresh") end   -- a design's tabs and footer
    Call(QM, "ClearAllNameplateIcons")    -- the marks over enemies drawn anew, with or without the drawing
    Call(QM, "UpdateTargetQuestIcon")
    if QM.WhileHere and not QM.WhileHere:Enabled() then Call(QM.WhileHere, "Hide") end
    if p.rareAlert and p.rareAlert.enabled == false then Call(QM.RareAlert, "HideCard") end
    if QM.Voice and QM.Voice.Enabled and not QM.Voice:Enabled() then Call(QM.Voice, "Stop") end
    for _, name in ipairs({"UpdateTrackerLayout", "UpdateInfoBar", "UpdateTracker", "UpdateMapPins",
            "UpdateMinimapPins", "UpdateCoordinateVisibility"}) do
        Call(QM, name)
    end
end

-- The switch: on or off, and drawn again at once - no reload
function Simple:Set(on)
    local changed
    if on then changed = self:TurnOn() else changed = self:TurnOff() end
    if not changed then return false end
    self:Refresh()
    return true
end

function Simple:Toggle() return self:Set(not self:IsOn()) end
