--[[
    QuestMaster Key Bindings
    ------------------------
    The actions behind Bindings.xml (Options > Key Bindings > QuestMaster).

    Asked for by a player with a gamepad (WoW's own gamepad mode): everything
    in QuestMaster was a click, and that mode reaches windows only through a
    virtual cursor. Controller buttons go on key bindings, so with these the
    arrow, the guide, the tracker and the journal work from a controller -
    and from the keyboard. "Next / previous quest" walks the arrow down the
    tracker's list and scrolls it along.

    Bindings.xml calls QuestMaster:RunBinding(action) (QuestMaster is the
    addon's global, QuestMaster.lua). The names in the key binding list are
    set here, in the player's language.
]]

local addonName, QM = ...
local L = QM.L

-- The quest the arrow points at, if it points at one
local function ArrowQuestId()
    local waypoint = QM.currentWaypoint
    return waypoint and waypoint.questId or nil
end

local ACTIONS = {
    -- The arrow
    nearest = function() QM:NavigateNext() end,
    turnin = function() QM:NavigateToNearestTurnIn() end,
    -- The marker and the arrow's target go, and stay away until a new target
    clearMarker = function() QM:ClearMarker() end,
    -- Down and up the tracker's list (the list scrolls along)
    nextQuest = function() if QM.CycleTrackedQuest then QM:CycleTrackedQuest(1) end end,
    prevQuest = function() if QM.CycleTrackedQuest then QM:CycleTrackedQuest(-1) end end,
    arrow = function()
        local arrow = QM.db.profile.arrow
        arrow.enabled = not arrow.enabled
        if QM.UpdateArrowVisibility then QM:UpdateArrowVisibility() end
        print(L["MSG_PREFIX"] .. " " .. L["BIND_ARROW"] .. ": " .. (arrow.enabled and L["ENABLED"] or L["DISABLED"]))
    end,
    -- The guide's two buttons
    guideArrow = function() QM:NavigateNext() end,
    guideSkip = function()
        local step = QM.Guide and QM.Guide.Skip and QM.Guide:Skip()
        if step then
            print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                string.format(L["GUIDE_SKIPPED_ONE"], step.title or "?"), L["GUIDE_UNDO"]))
        end
    end,
    -- The quest the arrow points at: its menu (waypoint, quest log, map,
    -- link, note, share, abandon), the map and the quest log - without
    -- aiming at a row with the gamepad cursor
    questMenu = function()
        local id = ArrowQuestId()
        local quest = id and QM.activeQuests and QM.activeQuests[id]
        if not (quest and QM.QuestMenuItems and QM.ShowContextMenu) then
            print(L["MSG_PREFIX"] .. " " .. L["PAD_NO_QUEST"])
            return
        end
        QM:ShowContextMenu(QM:QuestMenuItems(quest), QM.TrackerFrame and QM.TrackerFrame:IsShown() and QM.TrackerFrame or nil)
    end,
    showOnMap = function()
        local id = ArrowQuestId()
        if not id then print(L["MSG_PREFIX"] .. " " .. L["PAD_NO_QUEST"]) return end
        QM:ShowQuestOnMap(id)
    end,
    openLog = function()
        local id = ArrowQuestId()
        if not id then print(L["MSG_PREFIX"] .. " " .. L["PAD_NO_QUEST"]) return end
        QM:OpenQuestLog(id)
    end,
    worldMarker = function()
        local arrow = QM.db.profile.arrow
        arrow.worldMarker = arrow.worldMarker == false
        print(L["MSG_PREFIX"] .. " " .. L["BIND_WORLD_MARKER"] .. ": " .. (arrow.worldMarker ~= false and L["ENABLED"] or L["DISABLED"]))
    end,
    -- The world map: the mark under the gamepad cursor, as a click would (MapCanvasPins.lua)
    mapMark = function()
        if not (QM.CanvasPins and QM.CanvasPins.UseHovered and QM.CanvasPins:UseHovered("LeftButton")) then
            print(L["MSG_PREFIX"] .. " " .. L["PAD_NO_MAP_MARK"])
        end
    end,
    -- Windows
    tracker = function() if QM.ToggleTrackerMinimized then QM:ToggleTrackerMinimized() end end,
    journal = function() if QM.Journal then QM.Journal:Toggle() end end,
    settings = function() if QM.ToggleSettings then QM:ToggleSettings() end end,
    -- The quest read aloud (Modules\Voice.lua): quiet, or the last line again
    voice = function() if QM.Voice then QM.Voice:StopOrReplay() end end,
    -- 3.11.0: the next line, the diary, the stories
    voiceSkip = function() if QM.Voice then QM.Voice:Skip() end end,
    diary = function() if QM.Diary then QM.Diary:Toggle() end end,
    stories = function()
        if QM.OpenStoriesFromTracker then QM:OpenStoriesFromTracker()
        elseif QM.Hub and QM.Hub.Show then QM.Hub:Show("storyPlaces") end
    end,
    -- Shortest Path Forever (2.74.0): a journey to where the arrow points (Modules\MapPins.lua)
    journey = function()
        if QM.PlanJourneyToArrow then QM:PlanJourneyToArrow()
        else print(L["MSG_PREFIX"] .. " " .. L["SPF_MISSING"]) end
    end,
}
QM.BindingActions = ACTIONS

-- Bindings.xml: name -> action, in the order of the key binding list
QM.BINDINGS = {
    {"QUESTMASTER_NEAREST", "nearest", "BIND_NEAREST"},
    {"QUESTMASTER_NEXT_QUEST", "nextQuest", "BIND_NEXT_QUEST"},
    {"QUESTMASTER_PREV_QUEST", "prevQuest", "BIND_PREV_QUEST"},
    {"QUESTMASTER_TURNIN", "turnin", "BIND_TURNIN"},
    {"QUESTMASTER_GUIDE_ARROW", "guideArrow", "BIND_GUIDE_ARROW"},
    {"QUESTMASTER_GUIDE_SKIP", "guideSkip", "BIND_GUIDE_SKIP"},
    {"QUESTMASTER_TRACKER", "tracker", "BIND_TRACKER"},
    {"QUESTMASTER_JOURNAL", "journal", "BIND_JOURNAL"},
    {"QUESTMASTER_ARROW", "arrow", "BIND_ARROW"},
    {"QUESTMASTER_CLEAR_MARKER", "clearMarker", "BIND_CLEAR_MARKER"},
    {"QUESTMASTER_QUEST_MENU", "questMenu", "BIND_QUEST_MENU"},
    {"QUESTMASTER_SHOW_ON_MAP", "showOnMap", "BIND_SHOW_ON_MAP"},
    {"QUESTMASTER_OPEN_LOG", "openLog", "BIND_OPEN_LOG"},
    {"QUESTMASTER_WORLD_MARKER", "worldMarker", "BIND_WORLD_MARKER"},
    {"QUESTMASTER_MAP_MARK", "mapMark", "BIND_MAP_MARK"},
    {"QUESTMASTER_SETTINGS", "settings", "BIND_SETTINGS"},
    {"QUESTMASTER_VOICE", "voice", "BIND_VOICE"},
    {"QUESTMASTER_SPF_JOURNEY", "journey", "BIND_SPF_JOURNEY"},
    {"QUESTMASTER_VOICE_SKIP", "voiceSkip", "BIND_VOICE_SKIP"},
    {"QUESTMASTER_DIARY", "diary", "BIND_DIARY"},
    {"QUESTMASTER_STORIES", "stories", "BIND_STORIES"},
}

-- The same actions as slash words, for macros and controller wheel menus
-- (/qm next ...): a gamepad has few buttons, a macro can sit on any of a
-- wheel's slots. Settings > General > Controller lists them; the key
-- bindings above stay the first way. word -> action, in the order shown.
QM.MACRO_COMMANDS = {
    {"nearest", "nearest", "BIND_NEAREST"},
    {"turnin", "turnin", "BIND_TURNIN"},
    {"next", "nextQuest", "BIND_NEXT_QUEST"},
    {"prev", "prevQuest", "BIND_PREV_QUEST"},
    {"clear", "clearMarker", "BIND_CLEAR_MARKER"},
    {"menu", "questMenu", "BIND_QUEST_MENU"},
    {"map", "showOnMap", "BIND_SHOW_ON_MAP"},
    {"log", "openLog", "BIND_OPEN_LOG"},
    {"marker", "worldMarker", "BIND_WORLD_MARKER"},
    {"minimize", "tracker", "BIND_TRACKER"},
    {"mark", "mapMark", "BIND_MAP_MARK"},
    -- (not "journey": /qm journey opens the journal)
    {"spf", "journey", "BIND_SPF_JOURNEY"},
}
-- A few more spellings of the same words
local MACRO_ALIASES = {previous = "prevQuest", unselect = "clearMarker", deselect = "clearMarker",
    nextquest = "nextQuest", prevquest = "prevQuest", travel = "journey"}

-- Runs the action a slash word stands for; false when the word is not one
function QM:RunMacroCommand(word)
    word = tostring(word or ""):lower()
    local action = MACRO_ALIASES[word]
    if not action then
        for _, entry in ipairs(QM.MACRO_COMMANDS) do
            if entry[1] == word then action = entry[2] break end
        end
    end
    if not action then return false end
    self:RunBinding(action)
    return true
end

function QM:RunBinding(action)
    local run = ACTIONS[action]
    if not run or not self.db then return end
    -- A key must never raise an error into the game's binding handler
    local ok, err = pcall(run)
    if not ok and self.db.profile.debug then print(L["MSG_PREFIX"] .. " " .. tostring(err)) end
end

-- The names in the key binding list, in the player's language: set now,
-- and again whenever the language changes (QM:ApplyLocale calls this; the
-- player's own choice is applied after this file has loaded)
function QM:ApplyBindingNames()
    _G.BINDING_CATEGORY_QUESTMASTER = "QuestMaster"
    _G.BINDING_HEADER_QUESTMASTER = "QuestMaster"
    for _, entry in ipairs(QM.BINDINGS) do
        _G["BINDING_NAME_" .. entry[1]] = L[entry[3]]
    end
end
QM:ApplyBindingNames()
