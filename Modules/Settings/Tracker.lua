--[[
    QuestMaster Settings - Tracker tab
    ----------------------------------
    One tab of the settings window. The window, the search, the per-tab reset
    and the widgets are in Modules\Options.lua, which hands the widgets out as
    QM.OptionsUI; this file only builds the tab's cards (in its own file since
    2.18.0 - it was part of Options.lua). Nothing here keeps state.

    Small cards, one subject each (2.40.0: "Appearance" had 16 controls and
    "Display options" 21, from the window's layer to the quest's rewards).
    A switch that only does something while another is on (or off) sits
    indented under it and is dimmed while it has nothing to do (the last
    argument of the widgets, Options.lua's Nest).
]]

local addonName, QM = ...
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input
local LanguageOptions, RegisterThemedElement = Kit.LanguageOptions, Kit.RegisterThemedElement

function QM:CreateTrackerTab(content)
    local y = -8
    local card, cy
    local function Refresh() if QM.UpdateTracker then QM:UpdateTracker() end end
    local function Visibility() if QM.UpdateTrackerVisibility then QM:UpdateTrackerVisibility() end end
    -- Always the CURRENT profile's tracker settings: holding on to the table
    -- would keep editing the old profile after a profile switch.
    local T = setmetatable({}, {
        -- Through the design's own copy of the layout values while one is on
        __index = function(_, k)
            return (QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker)[k]
        end,
        __newindex = function(_, k, v)
            (QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker)[k] = v
        end,
    })

    -- ========================================================================
    -- Window
    -- ========================================================================

    -- Where and when the tracker shows
    card, y = CreateCard(content, y, L["QUEST_TRACKER"], "Interface\\Icons\\INV_Misc_Note_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_TRACKER"], L["ENABLE_TRACKER_DESC"],
        function() return T.enabled end,
        function(v) T.enabled = v; Visibility() end)
    -- In combat and in dungeons: show, minimise or hide - one choice each
    -- (it was a "hide" and a "minimise" switch each, both could be on)
    local contextChoices = {
        {value = "show", text = L["CONTEXT_SHOW"]},
        {value = "minimize", text = L["CONTEXT_MINIMIZE"]},
        {value = "hide", text = L["CONTEXT_HIDE"]},
    }
    local function ContextDropdown(label, hideKey, minimizeKey)
        return CreateDropdown(card.content, cy, label, contextChoices,
            function() return (T[hideKey] and "hide") or (T[minimizeKey] and "minimize") or "show" end,
            function(v)
                T[hideKey], T[minimizeKey] = v == "hide", v == "minimize"
                Visibility()
            end)
    end
    cy = ContextDropdown(L["TRACKER_IN_COMBAT"], "hideInCombat", "minimizeInCombat")
    cy = ContextDropdown(L["TRACKER_IN_DUNGEONS"], "hideInDungeons", "minimizeInDungeons")
    -- Pet battles exist from MoP on (Questie's hideTrackerInPetBattles)
    if QM.isMoP then
        cy = CreateToggle(card.content, cy, L["TRACKER_PET_BATTLES"], L["TRACKER_PET_BATTLES_DESC"],
            function() return T.hideInPetBattles ~= false end,
            function(v) T.hideInPetBattles = v; Visibility() end)
    end
    cy = CreateToggle(card.content, cy, L["HIDE_BLIZZARD_TRACKER"], L["HIDE_BLIZZARD_TRACKER_DESC"],
        function() return T.hideBlizzardTracker end,
        function(v) QM:SetHideBlizzardTracker(v) end)

    -- ========================================================================
    -- Quests: what each one shows
    -- ========================================================================

    card, y = CreateCard(content, y, L["TRACKER_EACH_QUEST"], "Interface\\Icons\\INV_Misc_Eye_02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["SHOW_QUEST_LEVEL"], L["SHOW_QUEST_LEVEL_DESC"],
        function() return T.showQuestLevel end,
        function(v) T.showQuestLevel = v; Refresh() end)
    -- The zone after the name (2.69.0): the order stays as chosen, unlike Group by zone
    cy = CreateToggle(card.content, cy, L["TRACKER_SHOW_ZONE"], L["TRACKER_SHOW_ZONE_DESC"],
        function() return T.showQuestZone ~= false end,
        function(v) T.showQuestZone = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["COLOR_BY_DIFFICULTY"], L["COLOR_BY_DIFFICULTY_DESC"],
        function() return T.colorByDifficulty ~= false end,
        function(v) T.colorByDifficulty = v; Refresh() end)
    -- The quest's name in its difficulty's colour too, as before 2.3 (2.31.0)
    cy = CreateToggle(card.content, cy, L["TITLE_BY_DIFFICULTY"], L["TITLE_BY_DIFFICULTY_DESC"],
        function() return T.titleByDifficulty ~= false end,
        function(v)
            T.titleByDifficulty = v
            -- the names take the difficulty's colour only with the colours on (2.34.0)
            if v then T.colorByDifficulty = true end
            Refresh()
        end,
        function() return T.colorByDifficulty ~= false end)
    -- A drawing before each quest's name: kill, collect, use, explore, talk
    cy = CreateToggle(card.content, cy, L["CATEGORY_ICONS"], L["CATEGORY_ICONS_DESC"],
        function() return T.categoryIcons ~= false end,
        function(v) T.categoryIcons = v; Refresh() end)
    -- How (2.38.0): a symbol on a disc in the kind's colour, or the drawings of before
    cy = CreateDropdown(card.content, cy, L["CATEGORY_STYLE"], {
            {value = "badge", text = L["CATEGORY_STYLE_BADGE"]},
            {value = "art", text = L["CATEGORY_STYLE_ART"]},
        },
        function() return T.categoryStyle == "art" and "art" or "badge" end,
        function(v) T.categoryStyle = v; T.categoryIcons = true; Refresh() end,
        function() return T.categoryIcons ~= false end)
    cy = CreateToggle(card.content, cy, L["SHOW_DISTANCE_TRACKER"], L["SHOW_DISTANCE_DESC"],
        function() return T.showDistance ~= false end,
        function(v) T.showDistance = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["HIDE_DISTANCE_CLOSE"], L["HIDE_DISTANCE_CLOSE_DESC"],
        function() return T.hideDistanceWhenClose end,
        function(v) T.hideDistanceWhenClose = v; Refresh() end,
        function() return T.showDistance ~= false end)
    cy = CreateToggle(card.content, cy, L["SHOW_TURNIN_NPC"], L["SHOW_TURNIN_NPC_DESC"],
        function() return T.showTurnInNpc ~= false end,
        function(v) T.showTurnInNpc = v; Refresh() end)
    -- What each quest gives (2.31.0)
    cy = CreateToggle(card.content, cy, L["TRACKER_SHOW_REWARDS"], L["TRACKER_SHOW_REWARDS_DESC"],
        function() return T.showRewards ~= false end,
        function(v) T.showRewards = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["SHOW_ITEM_BUTTONS"], L["SHOW_ITEM_BUTTONS_DESC"],
        function() return T.showItemButtons ~= false end,
        function(v) T.showItemButtons = v; Refresh(); if QM.ItemBar then QM.ItemBar:Schedule() end end)
    -- 3.12.0: the items in a bar of their own - the tracker can be sized in a fight (a reload switches)
    if QM.ItemBar then
        cy = CreateToggle(card.content, cy, L["ITEMBAR_ON"], L["ITEMBAR_ON_DESC"],
            function() return T.itemBar ~= false end,
            function(v) T.itemBar = v; QM.ItemBar:AskReload() end)
    end
    -- The quest's own text under the quest the arrow points at
    cy = CreateToggle(card.content, cy, L["QUEST_TEXT"], L["QUEST_TEXT_DESC"],
        function() return T.showQuestText == true end,
        function(v) T.showQuestText = v; Refresh() end)

    -- The objectives' progress
    card, y = CreateCard(content, y, L["TRACKER_PROGRESS_CARD"], "Interface\\Icons\\INV_Misc_PocketWatch_02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["SHOW_PROGRESS_BARS"], L["SHOW_PROGRESS_BARS_DESC"],
        function() return T.showProgressBar ~= false end,
        function(v) T.showProgressBar = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["SHOW_PROGRESS_TEXT"], L["SHOW_PROGRESS_TEXT_DESC"],
        function() return T.showProgressText ~= false end,
        function(v) T.showProgressText = v; Refresh() end)
    cy = CreateDropdown(card.content, cy, L["PROGRESS_STYLE"],
        {{value = "colored", text = L["PROGRESS_STYLE_COLORED"]}, {value = "plain", text = L["PROGRESS_STYLE_PLAIN"]}},
        function() return T.progressStyle == "plain" and "plain" or "colored" end,
        function(v) T.progressStyle = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["COMPACT_NUMBERS"], L["COMPACT_NUMBERS_DESC"],
        function() return T.compactNumbers ~= false end,
        function(v) T.compactNumbers = v; Refresh() end)

    -- ========================================================================
    -- List: what is open, in which order, which quests
    -- ========================================================================

    card, y = CreateCard(content, y, L["TRACKER_FOLDING"], "Interface\\Icons\\INV_Misc_Book_08")
    cy = -4
    -- One quest open at a time: a left-click opens it, the one before folds (2.33.0)
    cy = CreateToggle(card.content, cy, L["TRACKER_ACCORDION"], L["TRACKER_ACCORDION_DESC"],
        function() return T.accordion ~= false end,
        function(v) T.accordion = v; Refresh() end)
    -- The older fold rules: they only decide while the accordion is off
    -- (QuestTracker.lua, FoldedByDefault)
    local function AccordionOff() return T.accordion == false end
    cy = CreateToggle(card.content, cy, L["FOLD_OTHERS"], L["FOLD_OTHERS_DESC"],
        function() return T.foldOthers == true end,
        function(v) T.foldOthers = v; Refresh() end,
        AccordionOff)
    -- The journal layout (some designs): the quests other than the one the
    -- arrow points at open, or folded
    cy = CreateToggle(card.content, cy, L["JOURNAL_FOLD"], L["JOURNAL_FOLD_DESC"],
        function() return T.journalFold == true end,
        function(v) T.journalFold = v; Refresh() end,
        AccordionOff)
    cy = CreateToggle(card.content, cy, L["COLLAPSE_COMPLETED"], L["COLLAPSE_COMPLETED_DESC"],
        function() return T.collapseCompleted end,
        function(v) T.collapseCompleted = v; Refresh() end)
    -- The goal as a card, what follows as medium rows, the rest as lines
    cy = CreateToggle(card.content, cy, L["FOCUS_LAYOUT"], L["FOCUS_LAYOUT_DESC"],
        function() return QM:FocusLayoutOn() end,
        function(v) QM:SetFocusLayout(v); Refresh() end)
    cy = CreateSlider(card.content, cy, L["FOCUS_NEXT"], 0, 5, 1,
        function() return T.focusNext or 2 end,
        function(v) T.focusNext = v; Refresh() end,
        function(v) return string.format("%d", v) end,
        function() return T.focusLayout == true end)

    card, y = CreateCard(content, y, L["TRACKER_ORDER"], "Interface\\Icons\\INV_Misc_Note_06")
    cy = -4
    local sortChoices = {}
    for _, sort in ipairs(QM.TRACKER_SORTS or {{key = "distance", label = "SORT_DISTANCE"}, {key = "level", label = "SORT_LEVEL"}}) do
        sortChoices[#sortChoices + 1] = {value = sort.key, text = L[sort.label]}
    end
    cy = CreateDropdown(card.content, cy, L["SORT_QUESTS_BY"], sortChoices,
        function() return T.sortBy or "distance" end,
        function(v) T.sortBy = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["SORT_REVERSE"], L["SORT_REVERSE_DESC"],
        function() return T.sortReverse == true end,
        function(v) T.sortReverse = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["GROUP_BY_ZONE"], L["GROUP_BY_ZONE_DESC"],
        function() return T.groupByZone end,
        function(v) T.groupByZone = v; Refresh() end)
    -- 3.29.0: the order of the zones' groups, apart from the quests'
    local zoneOrders = {}
    for _, key in ipairs(QM.ZONE_ORDERS or {"auto"}) do
        zoneOrders[#zoneOrders + 1] = {value = key, text = L["ZONE_ORDER_" .. key:upper()]}
    end
    cy = CreateDropdown(card.content, cy, L["ZONE_ORDER"], zoneOrders,
        function() return T.zoneOrder or "auto" end,
        function(v) T.zoneOrder = v; Refresh() end,
        function() return T.groupByZone == true end)
    -- 3.3.0: dungeon quests as the quest log groups them, or by where their goals are
    cy = CreateDropdown(card.content, cy, L["DUNGEON_GROUPS"],
        {
            {value = "log", text = L["DUNGEON_GROUPS_LOG"]},
            {value = "goals", text = L["DUNGEON_GROUPS_GOALS"]},
        },
        function() return T.dungeonGroups == "goals" and "goals" or "log" end,
        function(v) T.dungeonGroups = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["ZONE_FILTER"], L["ZONE_FILTER_DESC"],
        function() return T.zoneFilter end,
        function(v) T.zoneFilter = v; Refresh() end)

    -- Which quests are on the list at all
    card, y = CreateCard(content, y, L["QUEST_FILTERS"], "Interface\\Icons\\INV_Misc_Note_05")
    cy = -4
    cy = CreateToggle(card.content, cy, L["TRACKER_AUTO_TRACK"], L["TRACKER_AUTO_TRACK_DESC"],
        function() return T.autoTrack ~= false end,
        function(v) T.autoTrack = v end)
    cy = CreateToggle(card.content, cy, L["SHOW_COMPLETED"], L["SHOW_COMPLETED_DESC"],
        function() return T.showCompleted ~= false end,
        function(v) T.showCompleted = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["SHOW_DUNGEON"], L["SHOW_DUNGEON_DESC"],
        function() return QM.db.profile.filter.showDungeon ~= false end,
        function(v) QM.db.profile.filter.showDungeon = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_RAID"], L["SHOW_RAID_DESC"],
        function() return QM.db.profile.filter.showRaid ~= false end,
        function(v) QM.db.profile.filter.showRaid = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_GROUP"], L["SHOW_GROUP_DESC"],
        function() return QM.db.profile.filter.showGroup ~= false end,
        function(v) QM.db.profile.filter.showGroup = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_PVP"], L["SHOW_PVP_DESC"],
        function() return QM.db.profile.filter.showPvP ~= false end,
        function(v) QM.db.profile.filter.showPvP = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_LOW_LEVEL"], L["SHOW_LOW_LEVEL_DESC"],
        function() return QM.db.profile.filter.showGray ~= false end,
        function(v) QM.db.profile.filter.showGray = v; if QM.UpdateTracker then QM:UpdateTracker() end end)

    -- ========================================================================
    -- The info bar on top of the list: everything it shows, in one place
    -- (the "show in tracker" switches were spread over the Statistics tab)
    -- ========================================================================

    local function InfoBar() if QM.UpdateInfoBar then QM:UpdateInfoBar() end end
    local function Show(section)
        return function() local s = QM.db.profile[section]; return s and s.showInTracker end,
            function(v)
                local s = QM.db.profile[section]
                if not s then return end
                s.showInTracker = v
                -- Showing it in the bar means wanting it: switch the
                -- feature on with it (zone progress has no other switch),
                -- and the statistics in the tracker that show it (2.34.0: the
                -- switch did nothing while they were off)
                if v then s.enabled = true; T.sessionStats = true end
                InfoBar()
            end
    end
    -- The bar's numbers only show with the statistics in the tracker on
    -- (QuestTracker.lua, StatsInTracker)
    local function StatsOn() return T.sessionStats == true end
    local function Shown(section)
        return function()
            local s = QM.db.profile[section]
            return StatsOn() and s ~= nil and s.showInTracker == true
        end
    end
    card, y = CreateCard(content, y, L["INFO_BAR"], "Interface\\Icons\\INV_Misc_PocketWatch_01")
    cy = -4
    -- The session's numbers here or only in the journal (2.30.0: off)
    cy = CreateToggle(card.content, cy, L["TRACKER_SESSION_STATS"], L["TRACKER_SESSION_STATS_DESC"],
        function() return T.sessionStats == true end,
        function(v)
            T.sessionStats = v
            if QM.UpdateInfoBar then QM:UpdateInfoBar() end
            Refresh()
        end)
    local xpGet, xpSet = Show("xpTracker")
    cy = CreateToggle(card.content, cy, L["XP_PER_HOUR"], L["INFO_SHOW_DESC"], xpGet, xpSet, StatsOn)
    -- The level line reads the XP numbers: it shows with them (QM:InfoBarXP)
    cy = CreateToggle(card.content, cy, L["INFO_XP_BAR"], L["INFO_XP_BAR_DESC"],
        function() return QM.db.profile.xpTracker.showBar ~= false end,
        function(v) QM.db.profile.xpTracker.showBar = v; InfoBar() end,
        function()
            local s = QM.db.profile.xpTracker
            return s ~= nil and s.enabled == true and s.showInTracker == true
        end)
    local restedGet, restedSet = Show("restedXP")
    cy = CreateToggle(card.content, cy, L["RESTED_XP"], L["INFO_SHOW_DESC"], restedGet, restedSet, StatsOn)
    local timeGet, timeSet = Show("levelTime")
    cy = CreateToggle(card.content, cy, L["LEVEL_TIME"], L["INFO_SHOW_DESC"], timeGet, timeSet, StatsOn)
    local zoneGet, zoneSet = Show("zoneProgress")
    cy = CreateToggle(card.content, cy, L["ZONE_PROGRESS"], L["INFO_SHOW_DESC"], zoneGet, zoneSet, StatsOn)
    cy = CreateToggle(card.content, cy, L["ZONE_PERCENT"], L["ZONE_PERCENT_DESC"],
        function() return QM.db.profile.zoneProgress.showPercentage ~= false end,
        function(v) QM.db.profile.zoneProgress.showPercentage = v; InfoBar() end,
        Shown("zoneProgress"))
    local repGet, repSet = Show("reputation")
    cy = CreateToggle(card.content, cy, L["REPUTATION"], L["INFO_SHOW_DESC"], repGet, repSet, StatsOn)
    cy = CreateToggle(card.content, cy, L["INFO_EXPANDED"], L["INFO_EXPANDED_DESC"],
        function() return T.infoExpanded end,
        function(v)
            T.infoExpanded = v
            -- the fold-out is part of the statistics in the tracker (2.34.0)
            if v then T.sessionStats = true end
            if QM.UpdateInfoBar then QM:UpdateInfoBar() end
        end,
        StatsOn)
    cy = CreateToggle(card.content, cy, L["INFO_READY_OPTION"], L["INFO_READY_OPTION_DESC"],
        function() return T.showReadyChip ~= false end,
        function(v) T.showReadyChip = v; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    -- 3.9.0: the tools and the chips beside the window, or in it as before. 3.21.0: one choice of
    -- three - the menus in the header (the default), the side rails, all in the window as before
    -- (the same as the onboarding's, QM.Rails:SetLayout; the classic one asks for a reload)
    if QM.Rails then
        cy = CreateDropdown(card.content, cy, L["TRACKER_LAYOUT"],
            {{value = "menus", text = L["TRACKER_LAYOUT_MENUS"]}, {value = "rails", text = L["TRACKER_LAYOUT_RAILS"]},
             {value = "classic", text = L["TRACKER_LAYOUT_CLASSIC"]}},
            function() return QM.Rails:Layout() end,
            function(v) QM.Rails:SetLayout(v) end)
        -- 3.12.2: the header's buttons only with the mouse over the window
        cy = CreateToggle(card.content, cy, L["HEADER_HOVER"], L["HEADER_HOVER_DESC"],
            function() return T.headerHover == true end,
            function(v) T.headerHover = v; if QM.RefreshTrackerTheme then QM:RefreshTrackerTheme() end end)
    end
    -- 3.7.0: the diary in the bar
    if QM.Diary then
        cy = CreateToggle(card.content, cy, L["TRACKER_DIARY_CHIP"], L["TRACKER_DIARY_CHIP_DESC"],
            function() return T.showDiaryChip ~= false end,
            function(v) T.showDiaryChip = v; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    end
    -- The navigation arrow as a line of the bar (DrShadowFaux's wish) is
    -- switched under Navigation > Navigation arrow, where a player looks for it

    -- ========================================================================
    -- Extras
    -- ========================================================================

    -- A click on a quest, and the quest menu
    card, y = CreateCard(content, y, L["TRACKER_CLICKS"], "Interface\\Icons\\INV_Misc_Spyglass_02")
    cy = -4
    -- A click on a quest opens the game's quest window with its map: off, a
    -- modifier click (the default - the plain click still sets the arrow) or
    -- the plain click as well
    cy = CreateDropdown(card.content, cy, L["OPEN_QUEST_LOG"],
        {{value = "off", text = L["OPEN_LOG_OFF"]}, {value = "ctrl", text = L["OPEN_LOG_CTRL"]},
         {value = "alt", text = L["OPEN_LOG_ALT"]}, {value = "click", text = L["OPEN_LOG_CLICK"]}},
        function() return T.openQuestLog or "ctrl" end,
        function(v) T.openQuestLog = v end)
    -- The quest's own page in the log: Blizzard's function, run from an addon, taints the map
    cy = CreateToggle(card.content, cy, L["QUEST_DETAILS_PAGE"], L["QUEST_DETAILS_PAGE_DESC"],
        function() return T.questDetailsPage == true end,
        function(v) T.questDetailsPage = v end)
    -- Questie's "Wowhead link" in the quest menu
    cy = CreateToggle(card.content, cy, L["WOWHEAD_LINK_SETTING"], L["WOWHEAD_LINK_SETTING_DESC"],
        function() return T.wowheadLink ~= false end,
        function(v) T.wowheadLink = v end)

    -- Questie's: VoiceOver's play button, the rows' buttons only under the mouse, the armour
    -- figure beside the tracker (Modules\TrackerExtras.lua); the window when a quest is done
    card, y = CreateCard(content, y, L["TRACKER_EXTRAS"], "Interface\\Icons\\INV_Misc_Bell_01")
    cy = -4
    -- 3.11.0: the quests worth little, each with its "Abandon" (Modules\QuestCleanup.lua)
    if QM.QuestCleanup then
        cy = CreateButton(card.content, cy, L["CLEANUP_OPEN"], function() QM.QuestCleanup:Open() end, L["CLEANUP_OPEN_DESC"])
    end
    local function ExtrasChanged()
        if QM.UpdateTracker then QM:UpdateTracker() end
    end
    cy = CreateToggle(card.content, cy, L["COMPLETE_POPUP"], L["COMPLETE_POPUP_DESC"],
        function() return T.completePopup ~= false end,
        function(v)
            T.completePopup = v
            if QM.QuestPopup then QM.QuestPopup:Refresh() end
        end)
    cy = CreateToggle(card.content, cy, L["TRACKER_VOICEOVER"], L["TRACKER_VOICEOVER_DESC"],
        function() return T.voiceOverButton ~= false end,
        function(v) T.voiceOverButton = v; ExtrasChanged() end)
    cy = CreateToggle(card.content, cy, L["TRACKER_FOCUS_BUTTON"], L["TRACKER_FOCUS_BUTTON_DESC"],
        function() return T.focusButton ~= false end,
        function(v) T.focusButton = v; ExtrasChanged() end)
    cy = CreateToggle(card.content, cy, L["MAP_HOVER_HIGHLIGHT"], L["MAP_HOVER_HIGHLIGHT_DESC"],
        function() return QM.db.profile.map.hoverHighlight ~= false end,
        function(v) QM.db.profile.map.hoverHighlight = v end)
    cy = CreateToggle(card.content, cy, L["MAP_FOCUS_ONLY"], L["MAP_FOCUS_ONLY_DESC"],
        function() return QM.db.profile.map.focusOnly ~= false end,
        function(v) QM.db.profile.map.focusOnly = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    cy = CreateToggle(card.content, cy, L["TRACKER_SHOW_RECIPES"], L["TRACKER_SHOW_RECIPES_DESC"],
        function() return T.showRecipes ~= false end,
        function(v) T.showRecipes = v; ExtrasChanged() end)
    cy = CreateToggle(card.content, cy, L["TRACKER_FADE_ITEMS"], L["TRACKER_FADE_DESC"],
        function() return T.fadeItemButtons == true end,
        function(v) T.fadeItemButtons = v; ExtrasChanged() end)
    cy = CreateToggle(card.content, cy, L["TRACKER_FADE_FOLD"], L["TRACKER_FADE_DESC"],
        function() return T.fadeFoldButtons == true end,
        function(v) T.fadeFoldButtons = v; ExtrasChanged() end)
    -- 3.27.0: the whole window, not only its buttons
    cy = CreateToggle(card.content, cy, L["TRACKER_FADE_ALL"], L["TRACKER_FADE_ALL_DESC"],
        function() return T.fadeTracker == true end,
        function(v) T.fadeTracker = v; ExtrasChanged() end)
    cy = CreateToggle(card.content, cy, L["TRACKER_DOCK_DURABILITY"], L["TRACKER_DOCK_DURABILITY_DESC"],
        function() return T.dockDurability == true end,
        function(v) T.dockDurability = v; ExtrasChanged() end)

    content:SetHeight(math.abs(y) + 20)
end
