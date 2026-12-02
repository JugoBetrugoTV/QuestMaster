--[[
    QuestMaster Settings - Map tab
    ------------------------------
    One tab of the settings window. The window, the search, the per-tab reset
    and the widgets are in Modules\Options.lua, which hands the widgets out as
    QM.OptionsUI; this file only builds the tab's cards (in its own file since
    2.18.0 - it was part of Options.lua). Nothing here keeps state.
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

function QM:CreateMapTab(content)
    local y = -8
    local card, cy

    -- Coordinates (from General): three toggles
    card, y = CreateCard(content, y, L["COORDINATES"], "Interface\\Icons\\INV_Misc_Map02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["COORD_ON_MAP"], L["COORD_ON_MAP_DESC"],
        function() return QM.db.profile.coordinates.showOnMap end,
        function(v) QM.db.profile.coordinates.showOnMap = v end)
    cy = CreateToggle(card.content, cy, L["COORD_ON_MINIMAP"], L["COORD_ON_MINIMAP_DESC"],
        function() return QM.db.profile.coordinates.showOnMinimap end,
        function(v) QM.db.profile.coordinates.showOnMinimap = v; if QM.UpdateMinimapCoordinates then QM:UpdateMinimapCoordinates() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_COORDINATES"], L["SHOW_COORDINATES_DESC"],
        function() return QM.db.profile.coordinates and QM.db.profile.coordinates.enabled end,
        function(v)
            QM.db.profile.coordinates.enabled = v
            if QM.UpdateCoordinateVisibility then QM:UpdateCoordinateVisibility() end
        end)
    cy = CreateSlider(card.content, cy, L["COORD_DECIMALS"], 0, 2, 1,
        function() return QM.db.profile.coordinates.precision or 1 end,
        function(v) QM.db.profile.coordinates.precision = v end,
        function(v) return string.format("%d", v) end)

    -- What is drawn at all, and what is thinned out
    card, y = CreateCard(content, y, L["WORLD_MAP"], "Interface\\WorldMap\\UI-World-Icon")
    cy = -4
    -- 3.12.0: the areas not explored yet (Modules\MapReveal.lua)
    if QM.MapReveal then
        cy = CreateDropdown(card.content, cy, L["MAP_REVEAL"], {
                {value = "tint", text = L["MAP_REVEAL_TINT"]},
                {value = "on", text = L["MAP_REVEAL_ON"]},
                {value = "off", text = L["MAP_REVEAL_OFF"]},
            },
            function() return QM.MapReveal:Mode() end,
            function(v) QM.db.profile.map.reveal = v; QM.MapReveal:Refresh() end)
    end
    cy = CreateToggle(card.content, cy, L["ENABLE_MAP_PINS"], L["ENABLE_MAP_PINS_DESC"],
        function() return QM.db.profile.map.enableWorldMap end,
        function(v) QM.db.profile.map.enableWorldMap = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- Pins placed without registering with the game's map (AlteredIgor: the
    -- map's "action blocked" in the gamepad mode) are switched under
    -- General > Controller since 2.17.0
    -- What is on the map and why not what is not, per objective
    cy = CreateButton(card.content, cy, L["MAP_CHECK"], function()
        QM.ShowReport("MAP_CHECK", function() QM:PrintMapPinReport() end)
    end)
    -- 2.88.0: each zone's level band on a continent map (Modules\ZoneLevels.lua)
    cy = CreateToggle(card.content, cy, L["ZONE_LEVELS"], L["ZONE_LEVELS_DESC"],
        function() return QM.db.profile.map.zoneLevels ~= false end,
        function(v) QM.db.profile.map.zoneLevels = v; if QM.ZoneLevels then pcall(QM.ZoneLevels.Draw, QM.ZoneLevels) end end)
    -- The one pin that is the game's own, not QuestMaster's: where a player
    -- looks for it (the same setting as under Navigation > World marker)
    cy = CreateToggle(card.content, cy, L["MAP_WAYPOINT"], L["MAP_WAYPOINT_DESC"],
        function() return QM.db.profile.arrow.mapWaypoint ~= false end,
        function(v)
            QM.db.profile.arrow.mapWaypoint = v
            if QM.WorldMarker and QM.WorldMarker.OnPinSettingChanged then QM.WorldMarker:OnPinSettingChanged() end
        end)
    -- Thinning the map out
    cy = CreateToggle(card.content, cy, L["MAP_FOLLOW_GAME"], L["MAP_FOLLOW_GAME_DESC"],
        function() return QM.db.profile.map.followGameMarkers ~= false end,
        function(v)
            QM.db.profile.map.followGameMarkers = v
            if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    cy = CreateToggle(card.content, cy, L["MAP_ONLY_TRACKED"], L["MAP_ONLY_TRACKED_DESC"],
        function() return QM.db.profile.map.onlyTrackedQuests == true end,
        function(v) QM.db.profile.map.onlyTrackedQuests = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    cy = CreateSlider(card.content, cy, L["MAP_NEAR_ONLY"], 0, 1500, 50,
        function() return QM.db.profile.map.pinMaxDistance or 0 end,
        function(v) QM.db.profile.map.pinMaxDistance = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end,
        function(v) if v <= 0 then return L["DISABLED"] end return string.format("%d", v) end)
    cy = CreateToggle(card.content, cy, L["MAP_FADE_OVER_PLAYER"], L["MAP_FADE_OVER_PLAYER_DESC"],
        function() return QM.db.profile.map.fadeOverPlayer == true end,
        function(v) QM.db.profile.map.fadeOverPlayer = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- read only while the marks fade over the player (QM:FadeOverPlayer)
    cy = CreateSlider(card.content, cy, L["MAP_FADE_DISTANCE"], 1, 10, 1,
        function() return QM.db.profile.map.fadeDistance or 3 end,
        function(v) QM.db.profile.map.fadeDistance = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end,
        function(v) return string.format("%d%%", v) end,
        function() return QM.db.profile.map.fadeOverPlayer == true end)
    -- Whose quest objectives: only where the game has its own (Forever, Wrath on)
    if QM.HasGameObjectives and QM:HasGameObjectives() then
        cy = CreateDropdown(card.content, cy, L["OBJECTIVE_STYLE"],
            {
                {value = "questmaster", text = L["OBJECTIVE_STYLE_QM"]},
                {value = "blizzard", text = L["OBJECTIVE_STYLE_GAME"]},
                {value = "both", text = L["OBJECTIVE_STYLE_BOTH"]},
            },
            function() return QM:GetObjectiveStyle() end,
            function(v) QM:SetObjectiveStyle(v) end)
    end

    -- The quests in the log: where to do them, where to hand them in
    card, y = CreateCard(content, y, L["MAP_QUEST_MARKS"], "Interface\\Minimap\\Tracking\\QuestBlob")
    cy = -4
    cy = CreateToggle(card.content, cy, L["OBJECTIVE_PINS"], L["OBJECTIVE_PINS_DESC"],
        function() return QM.db.profile.map.showObjectivePins ~= false end,
        function(v) QM.db.profile.map.showObjectivePins = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- Every place an objective can be done (Questie's swarm), not the first five
    cy = CreateToggle(card.content, cy, L["ALL_SPAWNS"], L["ALL_SPAWNS_DESC"],
        function() return QM.db.profile.map.allSpawnPoints ~= false end,
        function(v) QM.db.profile.map.allSpawnPoints = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end,
        function() return QM.db.profile.map.showObjectivePins ~= false end)
    -- The cap only counts while not every place is drawn (MapPins.lua: 1500 then)
    cy = CreateSlider(card.content, cy, L["MAX_PINS_PER_OBJECTIVE"], 1, 20, 1,
        function() return QM.db.profile.map.maxPinsPerObjective or 5 end,
        function(v) QM.db.profile.map.maxPinsPerObjective = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end,
        function(v) return string.format("%d", v) end,
        function() return QM.db.profile.map.allSpawnPoints == false and QM.db.profile.map.showObjectivePins ~= false end)
    cy = CreateToggle(card.content, cy, L["QUEST_AREAS"], L["QUEST_AREAS_DESC"],
        function() return QM.db.profile.map.showAreaBlobs ~= false end,
        function(v) QM.db.profile.map.showAreaBlobs = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    cy = CreateToggle(card.content, cy, L["TURNIN_PINS"], L["TURNIN_PINS_DESC"],
        function() return QM.db.profile.map.showTurnInPins ~= false end,
        function(v) QM.db.profile.map.showTurnInPins = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)

    -- The quests' creatures: where they walk, where they crowd
    card, y = CreateCard(content, y, L["MAP_CREATURES_CARD"], "Interface\\Icons\\Ability_Hunter_Pathfinding")
    cy = -4
    cy = CreateToggle(card.content, cy, L["PATROL_PATHS"], L["PATROL_PATHS_DESC"],
        function() return QM.db.profile.map.showPatrolPaths end,
        function(v) QM.db.profile.map.showPatrolPaths = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    local function PatrolsOn() return QM.db.profile.map.showPatrolPaths == true end
    cy = CreateSlider(card.content, cy, L["PATROL_ALPHA"], 0.2, 1.0, 0.05,
        function() return QM.db.profile.map.patrolPathAlpha or 0.6 end,
        function(v) QM.db.profile.map.patrolPathAlpha = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end,
        function(v) return string.format("%.0f%%", v * 100) end,
        PatrolsOn)
    cy = CreateToggle(card.content, cy, L["PATROL_MINIMAP"], L["PATROL_MINIMAP_DESC"],
        function() return QM.db.profile.map.patrolMinimap ~= false end,
        function(v) QM.db.profile.map.patrolMinimap = v; if QM.UpdateMinimapPins then QM:UpdateMinimapPins() end end,
        PatrolsOn)
    cy = CreateToggle(card.content, cy, L["PATROL_HIGHLIGHT"], L["PATROL_HIGHLIGHT_DESC"],
        function() return QM.db.profile.map.patrolHighlight ~= false end,
        function(v) QM.db.profile.map.patrolHighlight = v end,
        PatrolsOn)
    cy = CreateToggle(card.content, cy, L["RARE_MARKS"], L["RARE_MARKS_DESC"],
        function() return QM.db.profile.map.rareMarks ~= false end,
        function(v) QM.db.profile.map.rareMarks = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_DANGER_ZONES"], L["SHOW_DANGER_ZONES_DESC"],
        function() return QM.db.profile.map.showDangerZones ~= false end,
        function(v) QM.db.profile.map.showDangerZones = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)

    -- 2.83.0: a rare near the player (Modules\RareAlert.lua)
    card, y = CreateCard(content, y, L["RARE_ALERT"], "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    cy = -4
    local function Rare() QM.db.profile.rareAlert = QM.db.profile.rareAlert or {} return QM.db.profile.rareAlert end
    local function RareOn() return Rare().enabled ~= false end
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_ON"], L["RARE_ALERT_ON_DESC"],
        function() return Rare().enabled ~= false end,
        function(v) Rare().enabled = v end)
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_CARD"], L["RARE_ALERT_CARD_DESC"],
        function() return Rare().card ~= false end,
        function(v) Rare().card = v; if not v and QM.RareAlert then QM.RareAlert:HideCard() end end, RareOn)
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_SOUND"], L["RARE_ALERT_SOUND_DESC"],
        function() return Rare().sound ~= false end,
        function(v) Rare().sound = v end, RareOn)
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_CHAT"], L["RARE_ALERT_CHAT_DESC"],
        function() return Rare().chat ~= false end,
        function(v) Rare().chat = v end, RareOn)
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_NAMEPLATES"], L["RARE_ALERT_NAMEPLATES_DESC"],
        function() return Rare().nameplates ~= false end,
        function(v) Rare().nameplates = v end, RareOn)
    cy = CreateToggle(card.content, cy, L["RARE_ALERT_MARKERS"], L["RARE_ALERT_MARKERS_DESC"],
        function() return Rare().vignettes ~= false end,
        function(v) Rare().vignettes = v end, RareOn)

    -- Quests to pick up: which givers, of which levels
    card, y = CreateCard(content, y, L["MAP_GIVERS_CARD"], "Interface\\GossipFrame\\AvailableQuestIcon")
    cy = -4
    cy = CreateToggle(card.content, cy, L["AVAILABLE_QUESTS"], L["AVAILABLE_QUESTS_DESC"],
        function() return QM.db.profile.map.showAvailablePins ~= false end,
        function(v) QM.db.profile.map.showAvailablePins = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- The quest givers of quests that need a higher level or another quest
    -- first, in grey
    cy = CreateToggle(card.content, cy, L["LOCKED_QUESTS"], L["LOCKED_QUESTS_DESC"],
        function() return QM.db.profile.map.showLockedQuests == true end,
        function(v)
            QM.db.profile.map.showLockedQuests = v
            if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- 3.19.0 (proender): the colour of those that need another quest first (those waiting for a level stay grey)
    if QM.LOCKED_COLOUR_ORDER then
        local choices = {}
        for _, key in ipairs(QM.LOCKED_COLOUR_ORDER) do
            choices[#choices + 1] = {value = key, text = L[QM.LOCKED_COLOUR_NAMES[key]]}
        end
        cy = CreateDropdown(card.content, cy, L["LOCKED_COLOUR"], choices,
            function() return QM.db.profile.map.lockedPrereqColour or "grey" end,
            function(v)
                QM.db.profile.map.lockedPrereqColour = v
                if QM.UpdateMapPins then QM:UpdateMapPins() end
            end,
            function() return QM.db.profile.map.showLockedQuests == true end)
    end
    -- 3.29.0: the quests only an item starts, where it drops (Modules\\ItemStarters.lua)
    if QM.ItemStarters then
        cy = CreateToggle(card.content, cy, L["MAP_ITEM_STARTERS"], L["MAP_ITEM_STARTERS_DESC"],
            function() return QM.db.profile.map.itemStarters == true end,
            function(v)
                QM.db.profile.map.itemStarters = v
                if QM.UpdateMapPins then QM:UpdateMapPins() end
            end)
    end
    -- Quest givers where the map is still dark (QM:HiddenUnexplored)
    cy = CreateToggle(card.content, cy, L["MAP_HIDE_UNEXPLORED"], L["MAP_HIDE_UNEXPLORED_DESC"],
        function() return QM.db.profile.map.hideUnexploredGivers == true end,
        function(v)
            QM.db.profile.map.hideUnexploredGivers = v
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- Zoomed out to a continent: the marks of its zones (QM:OnShownMap, Questie's continent icons)
    cy = CreateToggle(card.content, cy, L["MAP_CONTINENT_ICONS"], L["MAP_CONTINENT_ICONS_DESC"],
        function() return QM.db.profile.map.continentIcons ~= false end,
        function(v)
            QM.db.profile.map.continentIcons = v
            if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- A quest hidden from a quest giver's pin (right-click) stays off the map;
    -- its list is Settings > Guide
    cy = CreateToggle(card.content, cy, L["MAP_HIDE_SKIPPED"], L["MAP_HIDE_SKIPPED_DESC"],
        function() return QM.db.profile.map.hideSkipped ~= false end,
        function(v)
            QM.db.profile.map.hideSkipped = v
            if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)

    -- Which available quests to offer by their level (map pins and guide)
    local function LevelFilterChanged()
        if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
        if QM.UpdateMapPins then QM:UpdateMapPins() end
        if QM.Guide and QM.Guide.Rebuild then QM.Guide:Rebuild(true) end
    end
    -- The sliders under the choice each belong to one way (QM:QuestLevelWindow)
    local function LevelStyle(style) return function() return QM.db.profile.filter.levelStyle == style end end
    local maxLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
    cy = CreateDropdown(card.content, cy, L["LEVEL_STYLE"],
        {
            {value = "auto", text = L["LEVEL_STYLE_AUTO"]},
            {value = "all", text = L["LEVEL_STYLE_ALL"]},
            {value = "offset", text = L["LEVEL_STYLE_OFFSET"]},
            {value = "range", text = L["LEVEL_STYLE_RANGE"]},
        },
        function() return QM.db.profile.filter.levelStyle or "auto" end,
        function(v) QM.db.profile.filter.levelStyle = v; LevelFilterChanged() end)
    -- 3.15.0: the highest, above the character's own level (not for "between two levels")
    cy = CreateSlider(card.content, cy, L["LEVEL_ABOVE"], 0, 20, 1,
        function() return QM.db.profile.filter.levelAbove or 10 end,
        function(v) QM.db.profile.filter.levelAbove = v; LevelFilterChanged() end,
        function(v) return string.format("+%d", v) end,
        function() return QM.db.profile.filter.levelStyle ~= "range" end)
    cy = CreateSlider(card.content, cy, L["LEVEL_OFFSET"], 0, maxLevel, 1,
        function() return QM.db.profile.filter.levelOffset or 7 end,
        function(v) QM.db.profile.filter.levelOffset = v; LevelFilterChanged() end,
        function(v) return string.format("%d", v) end,
        LevelStyle("offset"))
    cy = CreateSlider(card.content, cy, L["LEVEL_FROM"], 1, maxLevel, 1,
        function() return math.min(QM.db.profile.filter.levelMin or 1, maxLevel) end,
        function(v) QM.db.profile.filter.levelMin = v; LevelFilterChanged() end,
        function(v) return string.format("%d", v) end,
        LevelStyle("range"))
    cy = CreateSlider(card.content, cy, L["LEVEL_TO"], 1, maxLevel, 1,
        function() return math.min(QM.db.profile.filter.levelMax or maxLevel, maxLevel) end,
        function(v) QM.db.profile.filter.levelMax = v; LevelFilterChanged() end,
        function(v) return string.format("%d", v) end,
        LevelStyle("range"))

    -- Quest givers by kind (Questie's showDungeonQuests ... showRepeatableQuests; QM:GiverKindHidden)
    card, y = CreateCard(content, y, L["MAP_GIVER_KINDS"], "Interface\\GossipFrame\\AvailableQuestIcon")
    cy = -4
    local function KindChanged()
        if QM.UpdateMapPins then QM:UpdateMapPins() end
    end
    for _, kind in ipairs({
        {"giverDungeon", "MAP_GIVER_DUNGEON"}, {"giverRaid", "MAP_GIVER_RAID"}, {"giverPvP", "MAP_GIVER_PVP"},
        {"giverEvent", "MAP_GIVER_EVENT"}, {"giverRepeatable", "MAP_GIVER_REPEATABLE"},
    }) do
        local key = kind[1]
        cy = CreateToggle(card.content, cy, L[kind[2]], L["MAP_GIVER_KIND_DESC"],
            function() return QM.db.profile.map[key] ~= false end,
            function(v) QM.db.profile.map[key] = v; KindChanged() end)
    end

    -- The group's objectives (Questie's party objectives) and TomTom
    card, y = CreateCard(content, y, L["MAP_GROUP_TOMTOM"], "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend")
    cy = -4
    cy = CreateToggle(card.content, cy, L["MAP_PARTY_OBJECTIVES"], L["MAP_PARTY_OBJECTIVES_DESC"],
        function() return QM.db.profile.map.showPartyObjectives ~= false end,
        function(v) QM.db.profile.map.showPartyObjectives = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- MoP: phased NPCs (Questie's Phasing, Database\MoP\Phasing.lua)
    if QMData and QMData.phasing then
        cy = CreateToggle(card.content, cy, L["MAP_PHASING"], L["MAP_PHASING_DESC"],
            function() return QM.db.profile.map.phasing ~= false end,
            function(v)
                QM.db.profile.map.phasing = v
                if QM.DB and QM.DB.InvalidateSpawnCaches then QM.DB:InvalidateSpawnCaches() end
                if QM.UpdateMapPins then QM:UpdateMapPins() end
            end)
    end
    -- Season of Discovery: the rune quests (Questie's "Show Runes", Database\SoD\Corrections.lua)
    if QM.DB and QM.DB.blacklist and QM.DB.blacklist.runes then
        cy = CreateToggle(card.content, cy, L["MAP_SOD_RUNES"], L["MAP_SOD_RUNES_DESC"],
            function() return QM.db.profile.map.sodRuneQuests == true end,
            function(v)
                QM.db.profile.map.sodRuneQuests = v
                if QM.UpdateMapPins then QM:UpdateMapPins() end
            end)
    end
    -- TBC: the Isle of Quel'Danas' step (Questie's phase choice; Modules\Events.lua).
    -- Only once the data has the island's quests (the Sunwell patch)
    local Events = QM.Events
    if Events and Events.QuelDanasOpen and QM.DB and QM.DB.dataFlavor == "TBC" and Events:QuelDanasOpen() then
        local steps = {{value = 0, text = L["QUEL_DANAS_ALL"]}}
        for step = 1, Events.QUEL_DANAS_STEPS do steps[#steps + 1] = {value = step, text = L["QUEL_DANAS_" .. step]} end
        cy = CreateDropdown(card.content, cy, L["MAP_QUEL_DANAS"], steps,
            function() return Events:QuelDanasStep() or 0 end,
            function(v) Events:SetQuelDanasStep(v ~= 0 and v or nil) end)
    end
    cy = CreateToggle(card.content, cy, L["MAP_TOMTOM"], L["MAP_TOMTOM_DESC"],
        function() return QM.db.profile.map.tomtom ~= false end,
        function(v) QM.db.profile.map.tomtom = v end)
    -- 2.73.0: the quest menu's "Plan journey (Shortest Path)", when that addon is there
    cy = CreateToggle(card.content, cy, L["MAP_SHORTEST_PATH"], L["MAP_SHORTEST_PATH_DESC"],
        function() return QM.db.profile.map.shortestPath ~= false end,
        function(v) QM.db.profile.map.shortestPath = v end)

    -- Services on the map (Modules\Townsfolk.lua): one switch for all, one
    -- per kind; the arrow to the nearest of a kind is in the tracker's view
    -- menu and /qm find
    local Town = QM.Townsfolk
    if Town then
        card, y = CreateCard(content, y, L["TOWNSFOLK"], "Interface\\Minimap\\Tracking\\Innkeeper")
        cy = -4
        cy = CreateToggle(card.content, cy, L["TOWNSFOLK"], L["TOWNSFOLK_DESC"],
            function() return Town:IsEnabled() end,
            function(v) Town:SetEnabled(v) end)
        -- each kind and the minimap only count while the services are on
        local function TownOn() return Town:IsEnabled() end
        cy = CreateToggle(card.content, cy, L["TOWN_MINIMAP"], L["TOWN_MINIMAP_DESC"],
            function() return (QM.db.profile.townsfolk or {}).minimap ~= false end,
            function(v) Town:SetMinimapEnabled(v) end,
            TownOn)
        for _, c in ipairs(Town.CATEGORIES) do
          if not Town.IsForPlayer or Town:IsForPlayer(c) then
            cy = CreateToggle(card.content, cy, L[c.label], c.desc and L[c.desc] or nil,
                function() return Town:IsShown(c.key) end,
                function(v) Town:SetShown(c.key, v) end,
                TownOn)
          end
        end
        -- Which profession's trainers: for the symbols and for "Arrow to the
        -- nearest ... profession trainer" (AlteredIgor: the Leatherworking one)
        local professionChoices = {{value = "all", text = L["TOWN_PROF_ALL"]}}
        for _, key in ipairs(Town.PROFESSIONS or {}) do
            professionChoices[#professionChoices + 1] = {value = key, text = L["PROF_" .. key:upper()]}
        end
        cy = CreateDropdown(card.content, cy, L["TOWN_PROF_FILTER"], professionChoices,
            function() return Town:ProfessionFilter() or "all" end,
            function(v) Town:SetProfessionFilter(v) end,
            function() return Town:IsEnabled() and Town:IsShown("profession") end)
        -- The arrow to the nearest of a kind (also in the tracker's menu; was /qm find)
        cy = CreateButton(card.content, cy, L["TOWN_NEAREST_TITLE"], function()
            if not QM.ShowContextMenu then return end
            local items = {{text = L["TOWN_NEAREST_TITLE"], isTitle = true}}
            for _, c in ipairs(Town.CATEGORIES) do
                if not Town.IsForPlayer or Town:IsForPlayer(c) then
                    items[#items + 1] = {text = L[c.label], func = function() Town:GoToNearest(c.key) end}
                end
            end
            QM:ShowContextMenu(items)
        end)

        -- Profession trainers one by one, and only the learned professions
        -- (Alex21xx)
        card, y = CreateCard(content, y, L["TOWN_PROFESSION"], "Interface\\Minimap\\Tracking\\Profession")
        cy = -4
        -- the trainers' symbols only show with that kind on (Services on the map)
        local function TrainersOn() return Town:IsEnabled() and Town:IsShown("profession") end
        cy = CreateToggle(card.content, cy, L["TOWN_PROF_KNOWN"], L["TOWN_PROF_KNOWN_DESC"],
            function() return Town:KnownOnly() end,
            function(v) Town:SetKnownOnly(v) end,
            TrainersOn)
        for _, key in ipairs(Town.PROFESSIONS or {}) do
            cy = CreateToggle(card.content, cy, L["PROF_" .. key:upper()], nil,
                function() return Town:IsProfessionShown(key) end,
                function(v) Town:SetProfessionShown(key, v) end,
                TrainersOn)
        end
    end

    card, y = CreateCard(content, y, L["MINIMAP_PINS"], "Interface\\Minimap\\Tracking\\None")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_MINIMAP_PINS"], L["ENABLE_MINIMAP_PINS_DESC"],
        function() return QM.db.profile.map.enableMinimap ~= false end,
        function(v) QM.db.profile.map.enableMinimap = v; if QM.UpdateMinimapPins then QM:UpdateMinimapPins() end end)
    local function MinimapOn() return QM.db.profile.map.enableMinimap ~= false end
    cy = CreateToggle(card.content, cy, L["MINIMAP_EDGE_PINS"], L["MINIMAP_EDGE_PINS_DESC"],
        function() return QM.db.profile.map.minimapEdge ~= false end,
        function(v) QM.db.profile.map.minimapEdge = v; if QM.UpdateMinimapPins then QM:UpdateMinimapPins() end end,
        MinimapOn)
    cy = CreateToggle(card.content, cy, L["MINIMAP_AVAILABLE_PINS"], L["MINIMAP_AVAILABLE_PINS_DESC"],
        function() return QM.db.profile.map.minimapAvailable ~= false end,
        function(v) QM.db.profile.map.minimapAvailable = v; if QM.UpdateMinimapPins then QM:UpdateMinimapPins() end end,
        MinimapOn)

    content:SetHeight(math.abs(y) + 20)
end
