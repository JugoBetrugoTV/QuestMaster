--[[
    QuestMaster Map Pins Module
    Displays quest objective pins on the world map and minimap
    Shows available quests (!) and turn-in quests (?)
    Shows quest areas with colored blob overlays
    Shows danger zones (elite mobs, contested areas)
    Uses HereBeDragons for coordinate handling
]]

local addonName, QM = ...
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end
local L = QM.L
local HBD = QM.HBD
local HBDPins = QM.HBDPins

-- Pin frame pools
local worldMapPinPool = {}
local minimapPinPool = {}
local areaBlobPool = {}
local dangerZonePool = {}
local patrolLinePool = {}
local patrolDotPool = {}

-- 3.22.1 (TheSunnyMachine: "script ran too long" opening the map on WoW Forever): a pool hands
-- out a free piece at once - the ones given back wait on a stack of their own. Looking for one
-- from the start of the pool each time was the square of the number of marks: on a continent with
-- a thousand "!" it ran past the game's time limit for a script.
local freeOf = setmetatable({}, {__mode = "k"})   -- [pool] = {piece, ...} not in use
local function TakeFree(pool)
    local stack = freeOf[pool]
    while stack and #stack > 0 do
        local piece = table.remove(stack)
        if not piece.inUse then
            piece.inUse = true
            return piece
        end
    end
    return nil
end
local function GiveBack(pool, piece)
    if not piece.inUse then return end   -- given back twice: on the stack once
    piece.inUse = false
    local stack = freeOf[pool]
    if not stack then stack = {}; freeOf[pool] = stack end
    stack[#stack + 1] = piece
end
QM.PoolTakeFree, QM.PoolGiveBack = TakeFree, GiveBack

-- Active pins
local activeWorldPins = {}
local activeMinimapPins = {}
local activeAreaBlobs = {}
local activeDangerZones = {}
local activePatrolLines = {}
local activePatrolDots = {}

-- Quest objective location cache (invalidated on quest updates)
local questLocationCache = {}
local questLocationCacheTime = {}

-- Available quest pin cache (per mapId, invalidated on level up / quest changes)
local availableQuestCache = {}
local availableQuestCacheTime = {}
local AVAILABLE_QUEST_CACHE_TTL = 60  -- Cache for 60 seconds

-- Throttle for UpdateWorldMapPins
local lastWorldMapPinUpdate = 0
local WORLD_MAP_PIN_THROTTLE = 0.5  -- Max 2 updates per second

-- Pin sizes
local PIN_SIZE_OBJECTIVE = 16
local PIN_SIZE_AVAILABLE = 20
local PIN_SIZE_TURNIN = 20

-- Helper to get correct world map parent (TBC Classic vs Retail)
local function GetWorldMapParent()
    -- TBC Classic 2.5.5 uses WorldMapButton
    if WorldMapButton then
        return WorldMapButton
    end
    -- Retail uses ScrollContainer.Child
    if WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child then
        return WorldMapFrame.ScrollContainer.Child
    end
    -- Fallback
    return WorldMapFrame
end
local MINIMAP_PIN_SIZE = 12
local AREA_BLOB_BASE_SIZE = 100

-- Quest icon textures
local ICON_AVAILABLE_QUEST = "Interface\\GossipFrame\\AvailableQuestIcon"
local ICON_AVAILABLE_QUEST_TRIVIAL = "Interface\\GossipFrame\\AvailableLegendaryQuestIcon"
local ICON_TURNIN_QUEST = "Interface\\GossipFrame\\ActiveQuestIcon"
local ICON_OBJECTIVE_SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local ICON_OBJECTIVE_DOT = "Interface\\COMMON\\Indicator-Yellow"
local ICON_OBJECTIVE_ITEM = "Interface\\MINIMAP\\Tracking\\Banker"
local ICON_DANGER = "Interface\\TargetingFrame\\UI-TargetingFrame-Elite"

-- Colors for different objective types (like Retail WoW)
local AREA_COLORS = {
    kill = {r = 0.9, g = 0.2, b = 0.2, a = 0.35},      -- Red for kill quests
    item = {r = 0.9, g = 0.9, b = 0.2, a = 0.35},      -- Yellow for item collection
    interact = {r = 0.2, g = 0.6, b = 0.9, a = 0.35},  -- Blue for interaction
    explore = {r = 0.2, g = 0.9, b = 0.4, a = 0.35},   -- Green for exploration
    default = {r = 0.9, g = 0.7, b = 0.2, a = 0.35},   -- Gold default
    turnin = {r = 0.2, g = 0.9, b = 0.2, a = 0.4},     -- Bright green for turn-in
}

local DANGER_COLORS = {
    elite = {r = 1.0, g = 0.4, b = 0.1, a = 0.25},     -- Orange for elite areas
    pvp = {r = 0.8, g = 0.2, b = 0.2, a = 0.2},        -- Red for PvP areas
    dungeon = {r = 0.5, g = 0.2, b = 0.8, a = 0.3},    -- Purple for dungeon entrances
}

-- ============================================================================
-- Pin Frame Creation
-- ============================================================================

-- Only one objective per map gets an animated halo. The four gold
-- pointers remain visible when the player turns motion off.
local function FocusPin(pin, on)
    if not on then
        if pin.focusHalo then QM.UI.StopRipple(pin.focusHalo) end
        if pin.focusArt then pin.focusArt:Hide() end
        return
    end
    if not pin.focusArt then
        pin.focusArt = pin:CreateTexture(nil, "OVERLAY", nil, 2)
        pin.focusArt:SetPoint("CENTER")
        pin.focusArt:SetTexture(QM.UI.Icon("atlas_focus"))
        pin.focusHalo = pin:CreateTexture(nil, "BACKGROUND", nil, -1)
        pin.focusHalo:SetPoint("CENTER")
        pin.focusHalo:SetTexture(QM.UI.Icon("map_halo"))
        pin.focusHalo:SetBlendMode("ADD")
        pin.focusHalo:Hide()
    end
    local size = pin:GetWidth()
    pin.focusArt:SetSize(size * 1.95, size * 1.95)
    pin.focusArt:Show()
    pin.focusHalo:SetSize(size * 1.3, size * 1.3)
    pin.focusHalo:SetVertexColor(1, 0.78, 0.32)
    QM.UI.Ripple(pin.focusHalo)
end

-- Pins keep their original zone coordinates even on continent maps.
local function TargetDistanceSquared(wp, loc)
    if wp.mapId and wp.mapId == loc.mapId and wp.x and wp.y and loc.x and loc.y then
        return (wp.x - loc.x)^2 + (wp.y - loc.y)^2
    end
end

local function RefreshFocus(pins, field)
    local wp = QM.currentWaypoint
    local best, distance
    if wp and wp.questId and QM.UI.IsAstral() and QM:SymbolStyle() ~= "wow" then
        for _, pin in ipairs(pins) do
            local data = pin.pinData
            if data and data.questId == wp.questId and data.pinType ~= "party"
                and (not wp.mapId or wp.mapId == data.mapId)
                and (not wp.objectiveIndex or data.objectiveIndex == wp.objectiveIndex
                    or (wp.objectiveIndex == 0 and data.pinType == "available")) then
                local delta = TargetDistanceSquared(wp, data) or math.huge
                if not best or delta < distance then best, distance = pin, delta end
            end
        end
    end
    if QM[field] and QM[field] ~= best then FocusPin(QM[field], false) end
    QM[field] = best
    if best then FocusPin(best, true) end
end

function QM:RefreshMinimapFocus()
    RefreshFocus(activeMinimapPins, "focusedMinimapPin")
end

function QM:RefreshWorldFocus()
    RefreshFocus(activeWorldPins, "focusedWorldPin")
end

function QM:InitializeMapPins()
    self.mapPinsReady = true
    worldMapPinPool = {}
    minimapPinPool = {}
    areaBlobPool = {}
    dangerZonePool = {}
    patrolLinePool = {}
    activeWorldPins = {}
    activeMinimapPins = {}
    activeAreaBlobs = {}
    activeDangerZones = {}
    activePatrolLines = {}

    -- A new target can be another spawn of the very same objective.
    if hooksecurefunc and not self.minimapTargetHooked then
        self.minimapTargetHooked = true
        local function TargetChanged()
            local wp = QM.currentWaypoint or {}
            local questChanged = wp.questId ~= QM.lastMinimapTarget
            if not questChanged and wp.objectiveIndex == QM.lastMinimapObjective
                and wp.mapId == QM.lastPinMap and wp.x == QM.lastPinX and wp.y == QM.lastPinY then return end
            QM.lastMinimapTarget, QM.lastMinimapObjective = wp.questId, wp.objectiveIndex
            QM.lastPinMap, QM.lastPinX, QM.lastPinY = wp.mapId, wp.x, wp.y
            QM:RefreshWorldFocus()
            if QM.UpdateMinimapPins then pcall(QM.UpdateMinimapPins, QM) end
            if questChanged then
                -- With "Only tracked quests" the quests the world map draws are the tracked ones plus
                -- the arrow's: another target is another set (Kopl: icons missing or stale until the
                -- map was closed and opened)
                local map = QM.db and QM.db.profile and QM.db.profile.map
                if map and map.onlyTrackedQuests then
                    lastWorldMapPinUpdate = 0
                    if QM.UpdateMapPins then pcall(QM.UpdateMapPins, QM) end
                end
            end
        end
        hooksecurefunc(QM, "SetWaypoint", TargetChanged)
        if QM.SetNewWaypoint then hooksecurefunc(QM, "SetNewWaypoint", TargetChanged) end
        -- No target any more is a change too
        if QM.ClearWaypoint then hooksecurefunc(QM, "ClearWaypoint", TargetChanged) end
    end

    -- A part of the map explored: its quest givers come out (Settings > Map, QM:HiddenUnexplored)
    local exploreFrame = CreateFrame("Frame")
    exploreFrame:RegisterEvent("MAP_EXPLORATION_UPDATED")
    exploreFrame:SetScript("OnEvent", function()
        local map = QM.db and QM.db.profile and QM.db.profile.map
        if map and map.hideUnexploredGivers and QM.UpdateMapPins then QM:UpdateMapPins() end
    end)

    -- The objective choice, once the world is there
    local styleFrame = CreateFrame("Frame")
    styleFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    styleFrame:SetScript("OnEvent", function(f)
        f:UnregisterAllEvents()
        QM:ApplyObjectiveStyle()
        -- HideUIPanel from our code is a call into the game's panel
        -- handling: not where the gamepad mode's map is concerned
        if QM:HasGameObjectives() and GetCVar("questPOI") == "0" and WorldMapFrame and WorldMapFrame:IsShown()
            and HideUIPanel and not (QM.UseCanvasPins and QM:UseCanvasPins()) then
            HideUIPanel(WorldMapFrame)
        end
    end)

    -- Hook into world map opening
    if WorldMapFrame then
        WorldMapFrame:HookScript("OnShow", function()
            if QM.CanvasPins then QM.CanvasPins:Refresh() end
            -- the gamepad's cursor shows our icons' tooltips (MapCanvasPins.lua)
            if QM.CanvasPins and QM.CanvasPins.StartHover then QM.CanvasPins:StartHover() end
            QM:UpdateWorldMapPins()
            -- Did the icons reach the map? If not, QuestMaster places them itself
            if C_Timer and C_Timer.After then
                C_Timer.After(1.5, function() if QM.CanvasPins then QM.CanvasPins:Verify() end end)
            end
        end)

        -- SetMapID hook (may not exist in all Classic versions)
        if WorldMapFrame.SetMapID then
            hooksecurefunc(WorldMapFrame, "SetMapID", function()
                -- The icons placed by QuestMaster itself (MapCanvasPins.lua)
                -- follow the new map at once, as the library's pins do
                if QM.CanvasPins then QM.CanvasPins:Refresh() end
                C_Timer.After(0.1, function()
                    QM:UpdateWorldMapPins()
                end)
                C_Timer.After(1.2, function() if QM.CanvasPins then QM.CanvasPins:Verify() end end)
            end)
        end
    end

    self:UpdateMapPins()
end

-- ============================================================================
-- Area Blob Creation (Retail-style quest areas)
-- ============================================================================

function QM:CreateAreaBlob()
    local frame = CreateFrame("Frame", nil, GetWorldMapParent())
    frame:SetSize(AREA_BLOB_BASE_SIZE, AREA_BLOB_BASE_SIZE)
    frame:SetFrameStrata("BACKGROUND")
    frame:SetFrameLevel(10)

    -- Main area texture - circular gradient blob
    frame.texture = frame:CreateTexture(nil, "BACKGROUND")
    frame.texture:SetAllPoints()
    frame.texture:SetTexture(QM.UI.Icon("quest_area") or "Interface\\AddOns\\QuestMaster\\Textures\\QuestArea")
    frame.texture:SetBlendMode("ADD")

    -- Fallback if custom texture doesn't exist
    if not frame.texture:GetTexture() then
        frame.texture:SetTexture("Interface\\GLUES\\Models\\UI_MainMenu_Cataclysm\\Circle")
    end

    -- Edge glow for better visibility
    frame.glow = frame:CreateTexture(nil, "ARTWORK")
    frame.glow:SetPoint("CENTER")
    frame.glow:SetSize(AREA_BLOB_BASE_SIZE + 20, AREA_BLOB_BASE_SIZE + 20)
    frame.glow:SetTexture(QM.UI.Icon("map_halo") or "Interface\\GLUES\\Models\\UI_MainMenu_Cataclysm\\Circle")
    frame.glow:SetBlendMode("ADD")
    frame.glow:SetAlpha(0.15)

    -- Pulsing animation for active areas
    frame.animGroup = frame:CreateAnimationGroup()
    local pulse = frame.animGroup:CreateAnimation("Alpha")
    pulse:SetFromAlpha(0.8)
    pulse:SetToAlpha(1.0)
    pulse:SetDuration(1.5)
    pulse:SetSmoothing("IN_OUT")
    frame.animGroup:SetLooping("BOUNCE")

    frame:Hide()
    return frame
end

function QM:CreateDangerZone()
    local frame = CreateFrame("Frame", nil, GetWorldMapParent())
    frame:SetSize(AREA_BLOB_BASE_SIZE, AREA_BLOB_BASE_SIZE)
    frame:SetFrameStrata("BACKGROUND")
    frame:SetFrameLevel(5)

    -- Danger zone texture with hazard pattern
    frame.texture = frame:CreateTexture(nil, "BACKGROUND")
    frame.texture:SetAllPoints()
    frame.texture:SetTexture("Interface\\GLUES\\Models\\UI_MainMenu_Cataclysm\\Circle")
    frame.texture:SetBlendMode("ADD")

    -- Skull indicator for elite areas
    frame.skull = frame:CreateTexture(nil, "OVERLAY")
    frame.skull:SetSize(20, 20)
    frame.skull:SetPoint("CENTER")
    frame.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    frame.skull:SetAlpha(0.6)

    frame:Hide()
    return frame
end

-- ============================================================================
-- World Map Pin Creation
-- ============================================================================

-- ============================================================================
-- Clicking a pin
-- ============================================================================
-- A hand-in pin opens the quest log (shift: the waypoint); every other pin
-- sets the waypoint. The waypoint chosen here is the player's and is kept
-- (QM:ManualWaypointHolds). "Never open the quest log" in the settings leaves
-- every pin a plain waypoint. The idea is Crutchie's (QuestMaster Tweaks).

function QM:PinsOpenQuestLog()
    local t = self.db and self.db.profile and self.db.profile.tracker
    return not (t and t.openQuestLog == "off")
end

-- The hint lines under a pin's tooltip
function QM:PinHintLines(pinData)
    local lines
    if pinData and pinData.pinType == "turnin" and self:PinsOpenQuestLog() then
        lines = {L["PIN_TURNIN_CLICK_LOG"], L["PIN_TURNIN_SHIFT_WAYPOINT"]}
    else
        lines = {L["PIN_TOOLTIP_CLICK_WAYPOINT"]}
    end
    -- The pin the arrow points at can be cleared with a right-click
    if self:PinIsTarget(pinData) then lines[#lines + 1] = L["PIN_RIGHT_CLICK_CLEAR"]
    elseif pinData and pinData.pinType == "available" and pinData.questId then
        -- any other quest giver's pin: a menu to hide that quest
        lines[#lines + 1] = L["PIN_RIGHT_CLICK_HIDE"]
    end
    return lines
end

-- What kind of quest a quest giver offers, in a few words: a dungeon or raid
-- quest (and which dungeon, where the database knows), heroic, PvP, escort.
local TAG_KEYS = {dungeon = "PIN_TAG_DUNGEON", raid = "PIN_TAG_RAID", heroic = "PIN_TAG_HEROIC",
    pvp = "PIN_TAG_PVP", escort = "PIN_TAG_ESCORT"}
function QM:PinTagText(questId)
    if not questId then return nil end
    local tag = self.GetQuestTag and self:GetQuestTag(questId)
    local label = tag and TAG_KEYS[tag] and L[TAG_KEYS[tag]] or nil
    local name
    if self.GetQuestDungeonName then
        local ok, found = pcall(self.GetQuestDungeonName, self, questId)
        if ok and type(found) == "string" and found ~= "" then name = found end
    end
    if not label and name then label = L["PIN_TAG_DUNGEON"] end
    if not label then return nil end
    if name then return label .. ": " .. name end
    return label
end

-- The small picture before a dungeon / raid / heroic quest's tag in the tooltip
-- (Kopl): the game's own picture where the client has one, else a key. Tried
-- in this order; the first that exists is used.
local KIND_ATLAS = {
    dungeon = {"Dungeon", "dungeon", "worldquest-icon-dungeon", "poi-dungeon"},
    heroic = {"Dungeon", "dungeon", "worldquest-icon-dungeon", "poi-dungeon"},
    raid = {"Raid", "raid", "worldquest-icon-raid", "poi-raid"},
}
local KIND_FILE = "Interface\\Icons\\INV_Misc_Key_03"
function QM:KindIconMarkup(tag, size)
    local atlases = tag and KIND_ATLAS[tag]
    if not atlases then return "" end
    size = size or 14
    local info = C_Texture and C_Texture.GetAtlasInfo
    if info then
        for _, name in ipairs(atlases) do
            local ok, found = pcall(info, name)
            if ok and found then return string.format("|A:%s:%d:%d|a ", name, size, size) end
        end
    end
    return string.format("|T%s:%d:%d:0:0|t ", KIND_FILE, size, size)
end

-- Settings > Map: quest givers in parts of a zone not explored yet are left out (Questie's
-- "hide unexplored map icons"; here the givers only - a quest in the log always shows). The
-- capitals count as explored: the game has no exploration there. Only zone maps are asked,
-- the others have no exploration to tell.
local CAPITALS = {[1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true,
    [84] = true, [85] = true, [87] = true, [88] = true, [89] = true, [90] = true, [103] = true, [110] = true}
function QM:HiddenUnexplored(mapId, x, y)
    local map = self.db and self.db.profile and self.db.profile.map
    if not (map and map.hideUnexploredGivers) then return false end
    if type(mapId) ~= "number" or type(x) ~= "number" or type(y) ~= "number" or CAPITALS[mapId] then return false end
    local explore = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition
    if not (explore and CreateVector2D) then return false end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone
    if not (info and zone and info.mapType == zone) then return false end
    local ok, areas = pcall(explore, mapId, CreateVector2D(x, y))
    if not ok then return false end
    return not (type(areas) == "table" and next(areas) ~= nil)
end

-- Settings > Map > Quest givers by kind (Questie: showDungeonQuests, showRaidQuests,
-- showPvPQuests, showEventQuests, showRepeatableQuests): a giver is left out when any kind its
-- quest is of is switched off. Only the marks of quest givers; a quest in the log always shows.
function QM:GiverKindHidden(questId)
    local map = self.db and self.db.profile and self.db.profile.map
    if not (map and questId) then return false end
    local tag = self.GetQuestTag and self:GetQuestTag(questId)
    if map.giverDungeon == false then
        local dungeon = tag == "dungeon" or tag == "heroic"
        -- Where the quest's goals are (walks its creatures' and objects' places): only when it
        -- matters - it ran for every quest giver on every redraw of the map, the switch on or off
        if not tag and self.GetQuestDungeonName then
            local ok, name = pcall(self.GetQuestDungeonName, self, questId)
            dungeon = ok and type(name) == "string" and name ~= ""
        end
        if dungeon then return true end
    end
    if map.giverRaid == false and tag == "raid" then return true end
    if map.giverPvP == false and tag == "pvp" then return true end
    if map.giverEvent == false and (tag == "event" or (self.Events and self.Events.IsEventQuest and self.Events:IsEventQuest(questId))) then
        return true
    end
    if map.giverRepeatable == false and self.GetQuestRepeat and self:GetQuestRepeat(questId) then return true end
    return false
end

-- 1234 -> "1,234"
local function Thousands(n)
    local text = tostring(math.floor(n))
    local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- Settings > Tooltips: "(1234)" after a quest's name, as Questie can (enableTooltipsQuestID)
function QM:WithQuestId(text, questId)
    local tips = self.db and self.db.profile and self.db.profile.tooltips
    if not (tips and tips.showQuestIds and questId) then return text end
    return (text or "?") .. " |cFF888888(" .. tostring(questId) .. ")|r"
end

-- The experience a quest gives, for a quest giver's tooltip (Questie's map icon tooltip);
-- nil when it gives none or the setting is off
function QM:GiverXpText(questId)
    local tips = self.db and self.db.profile and self.db.profile.tooltips
    if tips and tips.giverXp == false then return nil end
    -- 2.79.5: what the game said for this quest at this level (its window was open, or it is
    -- in the log), else the quest table's estimate - marked "~" on WoW Forever, whose rates differ
    if questId and QM.GameQuestXP then
        local ok, game = pcall(QM.GameQuestXP, QM, questId)
        if ok and type(game) == "number" then
            if game <= 0 then return nil end
            return string.format(L["PIN_TOOLTIP_XP"], Thousands(game))
        end
    end
    local DB = QM.DB
    if not (DB and DB.GetQuestXP and questId) then return nil end
    local ok, xp = pcall(DB.GetQuestXP, DB, questId, nil, tips and tips.xpAtMaxLevel == true)
    if not ok or type(xp) ~= "number" or xp <= 0 then return nil end
    return string.format(L["PIN_TOOLTIP_XP"], (QM.isForever and "~" or "") .. Thousands(xp))
end

-- ============================================================================
-- TomTom (Questie: Ctrl-click on a map icon, the tracker's "Set TomTom target")
-- ============================================================================
-- One waypoint of ours at a time in TomTom: the old one goes when a new one comes, and the
-- same place twice takes it away again (as Questie does). Nothing without TomTom.
function QM:TomTomAvailable()
    local map = self.db and self.db.profile and self.db.profile.map
    if map and map.tomtom == false then return false end
    return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function"
end

function QM:SetTomTomTarget(title, mapId, x, y)
    if not (self:TomTomAvailable() and type(mapId) == "number" and type(x) == "number" and type(y) == "number") then
        return false
    end
    local old, same = self.tomtomWaypoint, false
    if old then
        same = old.mapId == mapId and old.x == x and old.y == y and old.title == title
        if TomTom.RemoveWaypoint and old.uid then pcall(TomTom.RemoveWaypoint, TomTom, old.uid) end
        self.tomtomWaypoint = nil
    end
    if same then return true end
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, mapId, x, y,
        {title = title or "QuestMaster", crazy = true, persistent = false, from = "QuestMaster"})
    if ok and uid then self.tomtomWaypoint = {uid = uid, mapId = mapId, x = x, y = y, title = title} end
    return ok and uid ~= nil
end

-- A map mark Ctrl-clicked: TomTom there instead of our arrow. true when it was
function QM:PinTomTom(data)
    if not (data and IsControlKeyDown and IsControlKeyDown() and self:TomTomAvailable()) then return false end
    return self:SetTomTomTarget(data.title, data.mapId, data.x, data.y)
end

-- ============================================================================
-- Shortest Path Forever (2.73.0)
-- ============================================================================
-- When Shortest Path Forever (cjber, GPL-3.0) is installed, a quest's target can be
-- handed to it as a journey: walking, flight paths, boats, zeppelins, lifts and
-- portals, with live departure times - through its public API
-- (ShortestPathForever.API: Navigate, Estimate). QuestMaster's own arrow stays as it
-- is. Nothing changes without that addon, or with "Shortest Path Forever" off
-- (Settings > Map). While a journey is guided, the world marker keeps its hands off
-- the game's waypoint (2.74.0, Modules\WorldMarker.lua: WatchJourney).
QM.SPF_OWNER = "QuestMaster"

function QM:ShortestPathAPI()
    local map = self.db and self.db.profile and self.db.profile.map
    if map and map.shortestPath == false then return nil end
    local spf = rawget(_G, "ShortestPathForever")
    local api = type(spf) == "table" and spf.API
    if type(api) == "table" and type(api.Navigate) == "function" then return api end
    return nil
end

-- Without TomTom, Shortest Path answers TomTom's calls itself: the "TomTom" in the
-- global is then its stand-in, and the quest menu names it for what it is.
function QM:TomTomIsShortestPath()
    if type(rawget(_G, "ShortestPathForever")) ~= "table" then return false end
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(loaded) ~= "function" then return false end
    local ok, isLoaded = pcall(loaded, "TomTom")
    return not (ok and isLoaded)
end

-- About how many minutes Shortest Path's journey there takes from here, or nil
-- (unknown, unreachable, in combat). Its answers are cached; one call costs a few ms.
function QM:ShortestPathMinutes(mapId, x, y)
    local api = self:ShortestPathAPI()
    if not (api and type(api.Estimate) == "function") then return nil end
    local px, py, pmap = self:GetPlayerPosition()
    if not (px and py and pmap) then return nil end
    local ok, seconds = pcall(api.Estimate, pmap, px, py, mapId, x, y)
    if not (ok and type(seconds) == "number" and seconds >= 0) then return nil end
    return math.max(1, math.ceil(seconds / 60))
end

-- A journey there; true when Shortest Path took it. kind ("objective", "turnin",
-- "pickup") gives its stop pin the game's own quest mark.
function QM:PlanShortestPath(title, mapId, x, y, kind)
    local api = self:ShortestPathAPI()
    if not (api and type(mapId) == "number" and type(x) == "number" and type(y) == "number") then return false end
    local ok, started = pcall(api.Navigate, self.SPF_OWNER, mapId, x, y, title, kind)
    if ok and started then return true end
    print(L["MSG_PREFIX"] .. " " .. L["SPF_REFUSED"])
    return false
end

-- A journey to where the arrow points now (2.74.0, a key binding and /qm spf):
-- a quest's objective, its hand-in, a quest giver of the guide's, a /way point.
-- true when Shortest Path took it; otherwise it says why not.
function QM:PlanJourneyToArrow()
    if not self:ShortestPathAPI() then
        print(L["MSG_PREFIX"] .. " " .. L["SPF_MISSING"])
        return false
    end
    local wp = self.currentWaypoint
    if not (wp and type(wp.x) == "number" and type(wp.y) == "number" and type(wp.mapId) == "number") then
        print(L["MSG_PREFIX"] .. " " .. L["SPF_NO_TARGET"])
        return false
    end
    local questId = wp.questId
    local quest = questId and questId > 0 and self.activeQuests and self.activeQuests[questId]
    local kind
    if quest then
        kind = ((wp.objectiveIndex or 0) == 0 and quest.isComplete) and "turnin" or "objective"
    elseif questId and questId > 0 then
        kind = "pickup"
    end
    local title = (quest and ((self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title))
        or wp.description or "QuestMaster"
    return self:PlanShortestPath(title, wp.mapId, wp.x, wp.y, kind)
end

-- What a quest giver's pin says, on the world map and on the minimap alike:
-- the quest, whether it is locked, how often it can be done, its level, a
-- dungeon or raid tag with the dungeon's picture, and what it is about
-- tooltip: GameTooltip unless another is given (the gamepad's map cursor has one of its own)
function QM:AddQuestGiverTooltip(pinData, tooltip)
    tooltip = tooltip or GameTooltip
    tooltip:AddLine(L["PIN_TOOLTIP_AVAILABLE_QUEST"], 1, 0.82, 0)
    tooltip:AddLine(self:WithQuestId(pinData.title or "?", pinData.questId), 1, 1, 1)
    if pinData.starter and self.ItemStarters then
        pcall(self.ItemStarters.AddTooltip, self.ItemStarters, pinData.starter, tooltip)
    end
    if pinData.lockReason == "level" then
        tooltip:AddLine(L["PIN_LOCKED_LEVEL"], 0.85, 0.55, 0.3)
    elseif pinData.lockReason == "prerequisite" then
        tooltip:AddLine(L["PIN_LOCKED_PREREQ"], 0.85, 0.55, 0.3)
        if self.AddPrerequisiteLines then pcall(self.AddPrerequisiteLines, self, pinData.questId, tooltip) end
    end
    if pinData.repeatText then tooltip:AddLine(pinData.repeatText, 0.45, 0.75, 1) end
    -- 2.87.0: a quest only WoW Forever has (Modules\ForeverMark.lua)
    if self.IsForeverQuest and self:ForeverMarkOn() and self:IsForeverQuest(pinData.questId) then
        tooltip:AddLine(self:ForeverMark(pinData.questId) .. " " .. L["FOREVER_NEW"], 0.4, 0.8, 1)
    end
    if pinData.level then
        local color = self:GetQuestDifficultyColor(pinData.level, pinData.questId)
        tooltip:AddLine(string.format(L["PIN_TOOLTIP_LEVEL"], pinData.level), color.r, color.g, color.b)
    end
    if pinData.isElite then
        tooltip:AddLine("|cFFFF8800" .. L["PIN_TOOLTIP_ELITE_BADGE"] .. "|r", 1, 0.5, 0)
    end
    -- A dungeon or raid quest, and what it is about in one line
    local tag = self:PinTagText(pinData.questId)
    if tag then
        local kind = self.GetQuestTag and self:GetQuestTag(pinData.questId)
        if not kind and self.GetQuestDungeonName then kind = "dungeon" end
        tooltip:AddLine(self:KindIconMarkup(kind) .. tag, 0.55, 0.8, 1)
    end
    local summary = self.QuestSummaryText and self:QuestSummaryText(pinData.questId)
    if summary then tooltip:AddLine(summary, 0.85, 0.85, 0.88, true) end
    -- What it leads to (Questie's "next in chain"): the quest it opens
    local nextLine = self.NextInChainText and self:NextInChainText(pinData.questId)
    if nextLine then tooltip:AddLine(nextLine, 0.65, 0.65, 0.7, true) end
    -- The experience it gives (Questie's map icon tooltip)
    local xpLine = self:GiverXpText(pinData.questId)
    if xpLine then tooltip:AddLine(xpLine, 0.55, 0.8, 1) end
    -- The breadcrumbs that lead to it, with Shift (Questie's enableTooltipsBreadcrumbQuests)
    for _, line in ipairs(self:BreadcrumbLines(pinData.questId, IsShiftKeyDown and IsShiftKeyDown())) do
        tooltip:AddLine(line[1], line[2], line[3], line[4], true)
    end
end

-- The breadcrumb quests that lead to a quest: with Shift held, each with how it stands; without,
-- one grey line saying Shift shows them. Nothing when there are none or the setting is off.
function QM:BreadcrumbLines(questId, shift)
    local tips = self.db and self.db.profile and self.db.profile.tooltips
    if tips and tips.giverBreadcrumbs == false then return {} end
    local DB = QM.DB
    local raw = DB and DB.questData and questId and DB.questData[questId]
    local crumbs = raw and raw[(DB.questSchema and DB.questSchema.qBreadcrumbs) or 29]
    if type(crumbs) ~= "table" or #crumbs == 0 then return {} end
    if not shift then return {{string.format(L["PIN_BREADCRUMBS_SHIFT"], #crumbs), 0.55, 0.55, 0.6}} end
    local lines = {{L["PIN_BREADCRUMBS"], 0.85, 0.75, 0.45}}
    for _, crumb in ipairs(crumbs) do
        local info = DB:GetQuest(crumb)
        local title = info and (info.title or info.name) or ("#" .. crumb)
        local state, r, g, b = L["JOURNAL_LATER"], 0.6, 0.6, 0.62
        if self:IsQuestCompleted(crumb) == true then state, r, g, b = L["JOURNAL_DONE"], 0.37, 0.82, 0.48
        elseif self:IsQuestActive(crumb) then state, r, g, b = L["JOURNAL_ACTIVE"], 1, 0.84, 0 end
        lines[#lines + 1] = {"  " .. title .. "  (" .. state .. ")", r, g, b}
    end
    return lines
end

-- Right-click on a quest giver's pin: a small menu - the arrow there, or the
-- quest hidden. Hiding is the guide's skip list (the guide leaves the quest
-- out as well, and Settings > Guide has the list to take it back from), so
-- there is one list, not two.
function QM:ShowPinMenu(data)
    if not (data and data.questId and self.ShowContextMenu) then return false end
    local now = GetTime and GetTime() or 0
    if self.lastPinMenu and now - self.lastPinMenu < 0.25 then return true end   -- press and release
    self.lastPinMenu = now
    local items = {{text = data.title or "?", isTitle = true}}
    items[#items + 1] = {text = L["GUIDE_WAYPOINT"], icon = "navigate", func = function() QM:PinClick(data) end}
    if self.Guide and self.Guide.SetSkipped then
        items[#items + 1] = {text = L["PIN_HIDE_QUEST"], icon = "skip", func = function()
            QM.Guide:SetSkipped(data.questId, true, data.title)
            print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                string.format(L["GUIDE_SKIPPED_ONE"], data.title or "?"), L["PIN_HIDE_UNDO"]))
        end}
    end
    -- Nobody there: hidden as above, and the place kept for the report (Guide:MarkNotHere)
    if self.Guide and self.Guide.MarkNotHere then
        items[#items + 1] = {text = L["GUIDE_NOT_HERE"], icon = "flag", func = function()
            local step = {kind = "ACCEPT", questId = data.questId, title = data.title, npcId = data.npcId,
                x = data.x, y = data.y, mapId = data.mapId}
            QM.Guide.SayNotHere(QM.Guide:MarkNotHere(step))
        end}
    end
    self:ShowContextMenu(items)
    return true
end

-- Is this pin the place the arrow points at?
function QM:PinIsTarget(data)
    local wp = self.currentWaypoint
    if type(data) ~= "table" or not wp or not wp.x or not wp.y or not data.x or not data.y then return false end
    return data.mapId == wp.mapId and math.abs(data.x - wp.x) < 0.0005 and math.abs(data.y - wp.y) < 0.0005
end

-- A right-click on the pin the arrow points at clears the marker, and it
-- stays cleared (Crutchie). Any other pin: nothing, as before.
function QM:PinRightClick(data)
    if not self:PinIsTarget(data) then
        if type(data) == "table" and data.pinType == "available" then return self:ShowPinMenu(data) end
        return false
    end
    local now = GetTime and GetTime() or 0
    if self.lastPinClear and now - self.lastPinClear < 0.25 then return true end   -- press and release
    self.lastPinClear = now
    self:ClearMarker()
    return true
end

function QM:PinClick(data)
    if type(data) ~= "table" then return false end
    -- A minimap pin hears the press and the release: once is enough
    local now = GetTime and GetTime() or 0
    local last = self.lastPinClick
    if last and last.data == data and now - last.at < 0.25 then return false end
    self.lastPinClick = {data = data, at = now}

    local shift = IsShiftKeyDown and IsShiftKeyDown()
    if data.pinType == "turnin" and not shift and self:PinsOpenQuestLog() and data.questId then
        self:OpenQuestLog(data.questId)
        return "log"
    end
    self:SetWaypoint(data.questId, data.objectiveIndex or 0, data.x, data.y, data.mapId,
        data.description or data.title, true)
    -- What kind of pin it came from: a quest giver is held until the quest
    -- is taken (the arrow dropped it a moment later, the quest not being in
    -- the log)
    if self.currentWaypoint then self.currentWaypoint.fromPin = data.pinType end
    print(L["MSG_PREFIX"] .. " " .. L["MSG_WAYPOINT_SET_MANUAL"])
    return "waypoint"
end

function QM:CreateWorldMapPin()
    local frame = CreateFrame("Button", nil, GetWorldMapParent())
    frame:SetSize(PIN_SIZE_OBJECTIVE, PIN_SIZE_OBJECTIVE)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(100)
    frame:EnableMouse(true)
    if frame.RegisterForClicks then
        frame:RegisterForClicks("AnyUp", "AnyDown")
    end
    -- A 16 px pin is hard to hit with the gamepad mode's cursor
    if QM.Gamepad then QM.Gamepad.Reach(frame, 6) end

    -- Background circle for better visibility
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetSize(frame:GetWidth() + 6, frame:GetHeight() + 6)
    frame.bg:SetPoint("CENTER")
    frame.bg:SetTexture("Interface\\COMMON\\Indicator-Gray")
    frame.bg:SetVertexColor(0, 0, 0, 0.6)

    -- Icon texture
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetAllPoints()

    -- Glow effect
    frame.glow = frame:CreateTexture(nil, "OVERLAY")
    frame.glow:SetSize(frame:GetWidth() + 12, frame:GetHeight() + 12)
    frame.glow:SetPoint("CENTER")
    frame.glow:SetTexture(QM.UI.Icon("map_halo") or "Interface\\GLUES\\MODELS\\UI_MainMenu\\swordglow")
    frame.glow:SetBlendMode("ADD")
    frame.glow:SetAlpha(0)

    -- Count/progress text
    frame.count = frame:CreateFontString(nil, "OVERLAY")
    frame.count:SetFont(QM:GetFont(), 9, "OUTLINE")
    frame.count:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 4, -4)
    frame.count:SetTextColor(1, 1, 1, 1)

    -- Elite indicator
    frame.elite = frame:CreateTexture(nil, "OVERLAY")
    frame.elite:SetSize(12, 12)
    frame.elite:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 4)
    QM.UI.SetArt(frame.elite, "mark_elite")
    frame.elite:SetVertexColor(1, 0.82, 0.25, 1)
    frame.elite:Hide()

    -- Rare indicator (2.61.0): silver, where the elite's crown would be
    frame.rare = frame:CreateTexture(nil, "OVERLAY")
    frame.rare:SetSize(12, 12)
    frame.rare:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 4)
    QM.UI.SetArt(frame.rare, "mark_rare")
    frame.rare:SetVertexColor(0.84, 0.88, 0.97, 1)
    frame.rare:Hide()

    -- Tooltip. tooltip: GameTooltip for the mouse; the gamepad's map cursor
    -- (MapCanvasPins.lua) hands in one of its own - written from there, the
    -- game's tooltip would carry our taint into the gamepad mode's windows
    frame.qmTooltipAware = true
    frame:SetScript("OnEnter", function(self, tooltip)
        if type(tooltip) ~= "table" then tooltip = GameTooltip end
        self.glow:SetAlpha(0.6)
        if QM.UI.IsAstral() then QM.UI.Pop(self.icon, 1.18) end
        if self.pinData then
            tooltip:SetOwner(self, "ANCHOR_RIGHT")

            if self.pinData.pinType == "available" then
                QM:AddQuestGiverTooltip(self.pinData, tooltip)
            elseif self.pinData.pinType == "turnin" then
                tooltip:AddLine(L["PIN_TOOLTIP_TURNIN_QUEST"], 0, 1, 0)
                tooltip:AddLine(QM:WithQuestId(self.pinData.title, self.pinData.questId), 1, 1, 1)
            elseif self.pinData.pinType == "party" then
                -- a group member's objective (QM:AddPartyObjectivePins)
                tooltip:AddLine(L["PIN_TOOLTIP_PARTY"], 0.45, 0.7, 1)
                tooltip:AddLine(QM:WithQuestId(self.pinData.title or "?", self.pinData.questId), 1, 1, 1)
                for _, who in ipairs(self.pinData.members or {}) do
                    tooltip:AddLine(who, 0.8, 0.85, 0.95)
                end
            elseif self.pinData.pinType == "danger" then
                tooltip:AddLine("|cFFFF4444" .. L["PIN_TOOLTIP_DANGER_ZONE"] .. "|r", 1, 0.3, 0.3)
                tooltip:AddLine(self.pinData.description or L["PIN_TOOLTIP_DANGER_ZONE_DESC"], 1, 0.7, 0.3)
            else
                local mc = self.pinData.markColor
                tooltip:AddLine(QM:WithQuestId(self.pinData.title or L["PIN_TOOLTIP_QUEST_OBJECTIVE"], self.pinData.questId),
                    mc and mc[1] or 1, mc and mc[2] or 0.82, mc and mc[3] or 0)
                if self.pinData.description then
                    tooltip:AddLine(self.pinData.description, 1, 1, 1, true)
                end
                if self.pinData.progress then
                    tooltip:AddLine(self.pinData.progress, 0.6, 0.9, 0.6)
                end
                if self.pinData.isRare then
                    tooltip:AddLine("|cFFC8D2E8" .. L["PIN_TOOLTIP_RARE_ENEMY"] .. "|r", 0.78, 0.82, 0.91)
                end
                if self.pinData.isElite then
                    tooltip:AddLine("|cFFFF8800" .. L["PIN_TOOLTIP_ELITE_ENEMY"] .. "|r", 1, 0.5, 0)
                end
                -- the group's progress on the same objective (Party sync)
                for _, line in ipairs(QM.PartyObjectiveLines and QM:PartyObjectiveLines(self.pinData.questId, self.pinData.objectiveIndex) or {}) do
                    tooltip:AddLine(line[1], line[2], line[3], line[4])
                end
                -- its creatures' patrols lit (Questie's highlight)
                if QM.HighlightPatrols then QM:HighlightPatrols(self.pinData.questId, self.pinData.objectiveIndex) end
            end

            tooltip:AddLine(" ")
            for _, hint in ipairs(QM:PinHintLines(self.pinData)) do
                tooltip:AddLine("|cFF888888" .. hint .. "|r", 0.5, 0.5, 0.5)
            end
            tooltip:Show()
        end
    end)

    frame:SetScript("OnLeave", function(self, tooltip)
        self.glow:SetAlpha(self.restGlow or 0)
        if type(tooltip) == "table" then tooltip:Hide() else GameTooltip:Hide() end
        if QM.ClearPatrolHighlight then QM:ClearPatrolHighlight() end
    end)

    frame:SetScript("OnClick", function(self, button)
        if self.pinData and button == "RightButton" then QM:PinRightClick(self.pinData) return end
        -- Ctrl-click: a TomTom waypoint (Questie's way), when TomTom is there
        if self.pinData and button == "LeftButton" and QM:PinTomTom(self.pinData) then return end
        if self.pinData and button == "LeftButton" then
            -- A new waypoint: the arrow blends in again
            if QM:PinClick(self.pinData) == "waypoint" and QM.ArrowFrame and UIFrameFadeIn and QM.UI.AnimationsOn() then
                QM.ArrowFrame:SetAlpha(0)
                UIFrameFadeIn(QM.ArrowFrame, 0.3, 0, QM.db.profile.arrow.alpha or 1)
            end
        end
    end)

    frame:Hide()
    return frame
end

function QM:CreateMinimapPin()
    local frame = CreateFrame("Button", nil, Minimap)
    frame:SetSize(MINIMAP_PIN_SIZE, MINIMAP_PIN_SIZE)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(10)
    frame:EnableMouse(true)
    if frame.RegisterForClicks then
        frame:RegisterForClicks("AnyUp", "AnyDown")
    end

    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetAllPoints()

    frame:SetScript("OnEnter", function(self)
        if QM.UI.IsAstral() then QM.UI.Pop(self.icon, 1.2) end
        if self.pinData then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.pinData.pinType == "available" and self.pinData.questId then
                -- a quest giver: what the world map's pin says (the level, the
                -- dungeon tag with its picture, what it is about)
                QM:AddQuestGiverTooltip(self.pinData)
            else
                GameTooltip:AddLine(self.pinData.title or L["PIN_TOOLTIP_QUEST_OBJECTIVE"], 1, 0.82, 0)
                if self.pinData.description then
                    GameTooltip:AddLine(self.pinData.description, 1, 1, 1, true)
                end
                if self.pinData.pinType ~= "party" then
                    for _, line in ipairs(QM.PartyObjectiveLines and QM:PartyObjectiveLines(self.pinData.questId, self.pinData.objectiveIndex) or {}) do
                        GameTooltip:AddLine(line[1], line[2], line[3], line[4])
                    end
                    if QM.HighlightPatrols then QM:HighlightPatrols(self.pinData.questId, self.pinData.objectiveIndex) end
                end
            end
            GameTooltip:AddLine(" ")
            for _, hint in ipairs(QM:PinHintLines(self.pinData)) do
                GameTooltip:AddLine("|cFF888888" .. hint .. "|r", 0.5, 0.5, 0.5)
            end
            GameTooltip:Show()
        end
    end)

    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
        if QM.ClearPatrolHighlight then QM:ClearPatrolHighlight() end
    end)

    frame:SetScript("OnClick", function(self, button)
        if self.pinData and button == "RightButton" then QM:PinRightClick(self.pinData) return end
        if self.pinData and button == "LeftButton" and QM:PinTomTom(self.pinData) then return end
        if self.pinData and button == "LeftButton" then QM:PinClick(self.pinData) end
    end)

    frame:Hide()
    return frame
end

-- ============================================================================
-- Pin Pool Management
-- ============================================================================

function QM:GetWorldMapPin()
    do
        local pin = TakeFree(worldMapPinPool)
        if pin then
            -- as made: a smaller mark of the last user left its disc small
            if pin.bg then
                pin.bg:SetTexture("Interface\\COMMON\\Indicator-Gray")
                pin.bg:SetSize(PIN_SIZE_OBJECTIVE + 6, PIN_SIZE_OBJECTIVE + 6)
                pin.bg:SetVertexColor(0, 0, 0, 0.6)
                pin.bg:Show()
            end
            if pin.icon.SetDesaturated then pin.icon:SetDesaturated(false) end
            if pin.ring then pin.ring:Hide() end
            if pin.glow then
                pin.glow:SetSize(PIN_SIZE_OBJECTIVE + 12, PIN_SIZE_OBJECTIVE + 12)
                pin.glow:SetVertexColor(1, 1, 1, 1)
                pin.glow:SetAlpha(0)
            end
            pin.restGlow = nil
            return pin
        end
    end
    local pin = self:CreateWorldMapPin()
    pin.inUse = true
    table.insert(worldMapPinPool, pin)
    return pin
end

function QM:ReleaseWorldMapPin(pin)
    if self.focusedWorldPin == pin then
        FocusPin(pin, false)
        self.focusedWorldPin = nil
    end
    GiveBack(worldMapPinPool, pin)
    pin:Hide()
    pin.pinData = nil
    pin.qmHover = nil
    pin.elite:Hide()
    pin.rare:Hide()
    if HBDPins then
        HBDPins:RemoveWorldMapIcon("QuestMaster", pin)
    end
end

function QM:GetMinimapPin()
    local free = TakeFree(minimapPinPool)
    if free then return free end
    local pin = self:CreateMinimapPin()
    pin.inUse = true
    table.insert(minimapPinPool, pin)
    return pin
end

-- A glow in the quest's colour behind a minimap mark (questId), or none (nil)
function QM:MinimapGlow(pin, questId)
    if not questId then
        if pin.qmGlow then pin.qmGlow:Hide() end
        return
    end
    if not pin.qmGlow then
        pin.qmGlow = pin:CreateTexture(nil, "BACKGROUND")
        pin.qmGlow:SetTexture(QM.UI.Icon("map_halo") or "Interface\\GLUES\\MODELS\\UI_MainMenu\\swordglow")
        pin.qmGlow:SetBlendMode("ADD")
        pin.qmGlow:SetPoint("CENTER")
    end
    local r, g, b = 1, 0.82, 0
    if self.QuestMarkColor then r, g, b = self:QuestMarkColor(questId) end
    local w = pin.GetWidth and pin:GetWidth() or MINIMAP_PIN_SIZE
    pin.qmGlow:SetSize(w * 2, w * 2)
    pin.qmGlow:SetVertexColor(r, g, b, 0.6)
    pin.qmGlow:Show()
end

-- A minimap pin handed to HereBeDragons-Pins, and showing it left to the library. The library
-- draws only the pins of the zone the player is in: a pin of another zone is skipped, never
-- hidden - shown here, it stayed on the minimap at the anchor it last had (pins are pooled) and
-- moved with the player (a player's report with a patch: Stranglethorn quests tracked in the
-- Wetlands, their pins following the character, through a /reload too).
function QM:PlaceMinimapPin(ref, pin, mapId, x, y, floatOnEdge)
    pin:Hide()
    pin:ClearAllPoints()
    if HBDPins then
        HBDPins:AddMinimapIconMap(ref, pin, mapId, x, y, false, floatOnEdge)
    end
end

function QM:ReleaseMinimapPin(pin)
    if self.focusedMinimapPin == pin then
        FocusPin(pin, false)
        self.focusedMinimapPin = nil
    end
    GiveBack(minimapPinPool, pin)
    if pin.ring then pin.ring:Hide() end
    if pin.icon.SetDesaturated then pin.icon:SetDesaturated(false) end
    pin.icon:SetTexCoord(0, 1, 0, 1)
    pin:Hide()
    pin.pinData = nil
    pin.qmHover = nil
    if pin.qmGlow then pin.qmGlow:Hide() end
    if HBDPins then
        HBDPins:RemoveMinimapIcon("QuestMaster", pin)
    end
end

function QM:GetAreaBlob()
    local free = TakeFree(areaBlobPool)
    if free then return free end
    local blob = self:CreateAreaBlob()
    blob.inUse = true
    table.insert(areaBlobPool, blob)
    return blob
end

function QM:ReleaseAreaBlob(blob)
    GiveBack(areaBlobPool, blob)
    blob:Hide()
    blob.animGroup:Stop()
    if HBDPins then
        HBDPins:RemoveWorldMapIcon("QuestMasterArea", blob)
    end
end

function QM:GetDangerZone()
    local free = TakeFree(dangerZonePool)
    if free then return free end
    local zone = self:CreateDangerZone()
    zone.inUse = true
    table.insert(dangerZonePool, zone)
    return zone
end

function QM:ReleaseDangerZone(zone)
    GiveBack(dangerZonePool, zone)
    zone:Hide()
    if HBDPins then
        HBDPins:RemoveWorldMapIcon("QuestMasterDanger", zone)
    end
end

-- ============================================================================
-- Patrol Path Line Creation
-- ============================================================================

function QM:CreatePatrolLine()
    local frame = CreateFrame("Frame", nil, GetWorldMapParent())
    frame:SetSize(2, 2)
    frame:SetFrameStrata("BACKGROUND")
    frame:SetFrameLevel(8)

    -- Line texture
    frame.line = frame:CreateLine(nil, "BACKGROUND")
    frame.line:SetThickness(2)
    frame.line:SetColorTexture(0.4, 0.7, 1.0, 0.6)

    frame:Hide()
    return frame
end

function QM:GetPatrolLine()
    local free = TakeFree(patrolLinePool)
    if free then return free end
    local line = self:CreatePatrolLine()
    line.inUse = true
    table.insert(patrolLinePool, line)
    return line
end

function QM:ReleasePatrolLine(line)
    GiveBack(patrolLinePool, line)
    line:Hide()
end

-- A patrol's line on the world map or dot on the minimap, in its own colour
-- or lit (Questie's highlight colour) while its objective's mark is hovered
local PATROL_LIT = {0.93, 0.46, 0.13}
local function StylePatrol(frame, lit)
    local color = lit and PATROL_LIT or frame.baseColor or {0.4, 0.7, 1.0}
    local alpha = lit and 0.95 or frame.baseAlpha or 0.6
    if frame.line then
        frame.line:SetColorTexture(color[1], color[2], color[3], alpha)
        frame.line:SetThickness(lit and 3 or 2)
    end
    if frame.dot then
        frame.dot:SetColorTexture(color[1], color[2], color[3], alpha)
        frame:SetSize(lit and 4 or 3, lit and 4 or 3)
    end
end

-- An NPC's patrols on one map, each a list of points (0-1). The database
-- (Questie's) keeps for each zone a list of patrols, each a list of points:
-- read as one list of points, a single patrol drew nothing and two were a
-- Lua error - the patrol paths never showed.
function QM:PatrolPathsOn(npcId, mapId)
    local out = {}
    local npc = QM.DB and QM.DB.GetNPC and QM.DB:GetNPC(npcId)
    if not (npc and type(npc.waypoints) == "table" and mapId) then return out end
    for zoneId, patrols in pairs(npc.waypoints) do
        if type(patrols) == "table" and QM.DB:GetZoneMapId(zoneId) == mapId then
            -- one flat list of points, should a source keep it that way
            if type(patrols[1]) == "table" and type(patrols[1][1]) == "number" then patrols = {patrols} end
            for _, patrol in ipairs(patrols) do
                local points = {}
                for _, coord in ipairs(type(patrol) == "table" and patrol or {}) do
                    local px, py = type(coord) == "table" and coord[1], type(coord) == "table" and coord[2]
                    if type(px) == "number" and type(py) == "number" and px >= 0 and py >= 0 then
                        local x, y = QM.DB:MapPoint(zoneId, px, py)
                        local last = points[#points]
                        if not (last and last.x == x and last.y == y) then points[#points + 1] = {x = x, y = y} end
                    end
                end
                if #points >= 2 then out[#out + 1] = points end
            end
        end
    end
    return out
end

-- ============================================================================
-- Quest Difficulty Colors
-- ============================================================================

-- GetQuestDifficultyColor is now defined in QuestMaster.lua

-- ============================================================================
-- Quest Availability Check
-- ============================================================================

-- Which quest levels are offered (the filter "Which quests to show"): from
-- what the game still pays experience for (the default), all of the lower
-- ones, a set number of levels below the player, or between two set levels.
-- The idea is Questie's quest level options (lowLevelStyle, manualLevelOffset,
-- minLevelFilter, maxLevelFilter); the code is our own. Returns the lowest
-- and the highest level shown.
function QM:QuestLevelWindow(playerLevel)
    local filter = self.db and self.db.profile and self.db.profile.filter or {}
    local style = filter.levelStyle
    -- 3.15.0: how far above the character's level, chosen (Wraith12: "only quests up to 4 levels above me")
    local high = playerLevel + math.max(0, tonumber(filter.levelAbove) or 10)
    if style == "all" then
        return 0, high
    elseif style == "offset" then
        local offset = tonumber(filter.levelOffset) or 7
        return playerLevel - math.max(0, offset), high
    elseif style == "range" then
        local from, to = tonumber(filter.levelMin) or 1, tonumber(filter.levelMax) or 90
        if from > to then from, to = to, from end
        return from, to
    end
    return playerLevel - 8, high
end

-- What a quest needs done first, as Questie's database states it, asked of
-- `done(questId)`: true, false, or nil where the client cannot say.
--
-- "Any one of" (preQuestSingle) when the quest has such a list, otherwise
-- "all of" (preQuestGroup). In the "all of" list a negative ID must be done
-- itself; a positive one also counts as done when one of its mutually
-- exclusive quests is.
--
-- Returns "met", "missing" or "unknown" (nothing is provably missing, but at
-- least one answer was nil), the quest ids that are provably missing, and the
-- mode the list was read in ("any" or "all"). A quest without prerequisites,
-- or a client without the database, is "met": nothing is in the way.
function QM:PrerequisiteStatus(questData, done)
    local DB = QM.DB
    local missing = {}
    if type(questData) ~= "table" or not (DB and DB.questKeys) then
        return "met", missing, "all"
    end

    local unknown = false

    local preAny = questData[DB.questKeys.preQuestAny]
    if type(preAny) == "table" and #preAny > 0 then
        for _, preId in ipairs(preAny) do
            local state = done(preId)
            if state == true then return "met", {}, "any" end
            if state == nil then unknown = true else missing[#missing + 1] = preId end
        end
        if unknown then return "unknown", missing, "any" end
        return "missing", missing, "any"
    end

    local preAll = questData[DB.questKeys.preQuestAll]
    if type(preAll) == "table" then
        for _, preId in ipairs(preAll) do
            local id = math.abs(preId)
            local state = done(id)
            if state ~= true and preId > 0 then
                local pre = DB.questData and DB.questData[id]
                local others = pre and pre[DB.questKeys.exclusiveTo]
                for _, other in ipairs(type(others) == "table" and others or {}) do
                    local otherState = done(other)
                    if otherState == true then state = true break end
                    if otherState == nil and state == false then state = nil end
                end
            end
            if state == false then
                missing[#missing + 1] = id
            elseif state == nil then
                unknown = true
            end
        end
    end

    if #missing > 0 then return "missing", missing, "all" end
    if unknown then return "unknown", missing, "all" end
    return "met", missing, "all"
end

-- Is the quest for this race and class at all? (A quest "not yet" available
-- to a mage is of no interest to a warrior.)
function QM:QuestSuitsPlayer(questData, playerClass)
    local DB = QM.DB
    if not (questData and DB and DB.questKeys) then return false end
    local races = questData[DB.questKeys.requiredRaces]
    if races and races > 0 and not self:RaceAllowed(races) then return false end
    local classes = questData[DB.questKeys.requiredClasses]
    if classes and classes > 0 then
        local mask = self:GetClassMask(playerClass)
        if mask and bit.band(classes, mask) == 0 then return false end
    end
    return true
end

-- 3.19.0 (proender: "a tooltip show whether I already have the quest in my quest log and, if not, which
-- prerequisite quest or quest chain I need to complete to unlock it"): the quests that come first, each with
-- whether it is in the quest log; and where the chain begins - its first quest not done yet - and who gives it.
QM.PREREQ_LINES = 4
QM.CHAIN_DEPTH = 20
function QM:MissingPrerequisites(questId)
    local DB = self.DB
    local raw = DB and DB.questData and DB.questData[questId]
    if not raw then return {} end
    local status, missing = self:PrerequisiteStatus(raw, function(id) return self:IsQuestCompleted(id) == true end)
    if status ~= "missing" then return {} end
    return missing or {}
end

-- The first quest of the chain before this one the character has not done (or has in the log)
function QM:ChainStart(questId)
    local id, seen = questId, {}
    for _ = 1, self.CHAIN_DEPTH do
        if not id or seen[id] then break end
        seen[id] = true
        if self.activeQuests and self.activeQuests[id] then return id end
        local missing = self:MissingPrerequisites(id)
        if #missing == 0 then return id end
        id = missing[1]
    end
    return id
end

function QM:AddPrerequisiteLines(questId, tooltip)
    local missing = self:MissingPrerequisites(questId)
    if #missing == 0 then return false end
    local DB = self.DB
    local function Title(id)
        local q = DB and DB.GetQuest and DB:GetQuest(id)
        local title = q and q.title or ("#" .. tostring(id))
        return (self.ShownTitle and self:ShownTitle(id, title)) or title
    end
    local function Giver(id)
        local q = DB and DB.GetQuest and DB:GetQuest(id)
        local npc = q and q.starters and q.starters.npcs and q.starters.npcs[1]
        return npc and DB.NPCName and DB:NPCName(npc) or nil
    end
    local function InLog(id) return self.activeQuests ~= nil and self.activeQuests[id] ~= nil end
    local listed = {}
    for i, id in ipairs(missing) do
        if i > self.PREREQ_LINES then
            tooltip:AddLine(string.format(L["PREREQ_MORE"], #missing - self.PREREQ_LINES), 0.7, 0.7, 0.72)
            break
        end
        listed[id] = true
        if InLog(id) then
            tooltip:AddLine(string.format(L["PREREQ_IN_LOG"], Title(id)), 0.45, 0.9, 0.45, true)
        else
            tooltip:AddLine(string.format(L["PREREQ_NOT_TAKEN"], Title(id)), 0.95, 0.72, 0.4, true)
        end
    end
    -- where the chain begins: further back than the quest just before, and not in the log
    local first = self:ChainStart(missing[1])
    if first and not InLog(first) then
        local giver = Giver(first)
        if not listed[first] then
            if giver then tooltip:AddLine(string.format(L["PREREQ_CHAIN_FROM"], Title(first), giver), 0.95, 0.82, 0.5, true)
            else tooltip:AddLine(string.format(L["PREREQ_CHAIN"], Title(first)), 0.95, 0.82, 0.5, true) end
        elseif giver then
            tooltip:AddLine(string.format(L["PREREQ_FROM"], giver), 0.8, 0.8, 0.82, true)
        end
    elseif first and not listed[first] then
        tooltip:AddLine(string.format(L["PREREQ_IN_LOG"], Title(first)), 0.45, 0.9, 0.45, true)
    end
    return true
end

-- Why a quest cannot be taken yet, when the reason is one the player will get
-- past: "level" (the quest is for a higher level) or "prerequisite" (another
-- quest comes first). nil for every other reason - those are not "not yet".
function QM:QuestLockReason(questData, playerLevel)
    local DB = QM.DB
    if not (questData and DB and DB.questKeys) then return nil end
    local required = questData[DB.questKeys.requiredLevel] or 1
    local questLevel = questData[DB.questKeys.questLevel] or 1
    if playerLevel < required then return "level" end
    if questLevel > 0 then
        local _, highest = self:QuestLevelWindow(playerLevel)
        if questLevel > highest then return "level" end
    end
    local status = self:PrerequisiteStatus(questData, function(id)
        return self:IsQuestCompleted(id) == true
    end)
    if status == "missing" then return "prerequisite" end
    return nil
end

-- A quest just taken whose breadcrumb was not done (Questie: Quest/BreadcrumbQuests.lua): the
-- breadcrumb that would have led to it, when one of them is still open for this character - not
-- done, not in the log, for its race and class, no quest exclusive with it done or taken, not
-- past its "available until". nil otherwise.
function QM:IncompleteBreadcrumb(questId)
    local DB = QM.DB
    local raw = DB and DB.questData and DB.questData[questId]
    if not raw then return nil end
    local QS = DB.questSchema or {}
    local crumbs = raw[QS.qBreadcrumbs or 29]
    if type(crumbs) ~= "table" then return nil end
    local function Known(id)
        return id and id ~= 0 and (self:IsQuestCompleted(id) == true or self:IsQuestActive(id))
    end
    local last
    for _, crumb in ipairs(crumbs) do
        local data = DB.questData[crumb]
        if data and not Known(crumb) then
            local open = true
            local races = data[DB.questKeys.requiredRaces]
            if races and races > 0 and self.RaceAllowed and not self:RaceAllowed(races) then open = false end
            local classes = data[DB.questKeys.requiredClasses]
            if open and classes and classes > 0 and self.GetClassMask and bit and bit.band then
                local _, class = UnitClass and UnitClass("player")
                local mask = self:GetClassMask(class)
                if mask and bit.band(classes, mask) == 0 then open = false end
            end
            local exclusive = data[QS.qMutuallyExclusive or 16]
            for _, other in ipairs(open and type(exclusive) == "table" and exclusive or {}) do
                if Known(other) then open = false break end
            end
            local untilDone = data[QS.qAvailableUntil or 33]
            if open and untilDone and untilDone ~= 0 and self:IsQuestCompleted(untilDone) == true then open = false end
            if open then last = crumb end
        end
    end
    return last
end

-- On accepting a quest (QUEST_ACCEPTED): said in the chat, and - when asked for (Settings >
-- Automation) - the quest abandoned again, as Questie does. A moment later, so the quest log
-- has it.
function QM:CheckBreadcrumb(questId, title)
    local profile = self.db and self.db.profile
    if not profile then return end
    local warn = profile.announce and profile.announce.breadcrumb ~= false
    local abandon = profile.auto and profile.auto.abandonBreadcrumbFollowup == true
    if not (warn or abandon) then return end
    local crumb = self:IncompleteBreadcrumb(questId)
    if not crumb then return nil end
    local info = QM.DB:GetQuest(crumb)
    local crumbTitle = info and (info.title or info.name) or ("#" .. crumb)
    if abandon and self.AbandonQuest then
        local function Drop()
            if not (self.activeQuests and self.activeQuests[questId]) then return end
            self:AbandonQuest(questId)
            print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_BREADCRUMB_ABANDONED"], title or ("#" .. questId), crumbTitle))
        end
        if C_Timer and C_Timer.After then C_Timer.After(0.5, Drop) else Drop() end
    elseif warn then
        print(L["MSG_PREFIX"] .. " " .. string.format(L["MSG_BREADCRUMB_SKIPPED"], title or ("#" .. questId), crumbTitle))
    end
    return crumb
end

function QM:CanAcceptQuest(questData, playerLevel, playerFaction, playerRace, playerClass)
    if not questData then return false end

    local DB = QM.DB
    if not DB then return false end

    local reqLevel = questData[DB.questKeys.requiredLevel] or 1
    local questLevel = questData[DB.questKeys.questLevel] or 1
    local requiredRaces = questData[DB.questKeys.requiredRaces]
    local requiredClasses = questData[DB.questKeys.requiredClasses]

    if playerLevel < reqLevel then return false end
    -- A quest of level -1 (holidays, quests that scale) has no level to
    -- compare: it was always too low and never offered
    if questLevel > 0 then
        local lowest, highest = self:QuestLevelWindow(playerLevel)
        if questLevel > highest then return false end
        if questLevel < lowest then return false end
    end

    -- If the race/class is unknown to us, skip the check rather than filtering
    -- the quest out: showing one pin too many beats hiding every quest.
    if requiredRaces and requiredRaces > 0 and not self:RaceAllowed(requiredRaces) then
        return false
    end

    if requiredClasses and requiredClasses > 0 then
        local playerClassMask = self:GetClassMask(playerClass)
        if playerClassMask and bit.band(requiredClasses, playerClassMask) == 0 then
            return false
        end
    end

    -- Prerequisites (QM:PrerequisiteStatus): the client's completed flag
    -- answers each one, true or false
    local prerequisites = self:PrerequisiteStatus(questData, function(id)
        return self:IsQuestCompleted(id) == true
    end)
    if prerequisites == "missing" then return false end

    -- The rest of Questie's availability rules, on the fields its database has
    -- (Tools/import_questiedb.lua): each one a reason the game would not
    -- offer the quest now
    local QS = DB.questSchema or {}
    local function Done(id) return id and id ~= 0 and self:IsQuestCompleted(id) end
    local function Active(id) return id and id ~= 0 and self:IsQuestActive(id) end

    -- The next quest of the chain is already done or taken
    local nextQuest = questData[QS.qChainNext or 22]
    if Done(nextQuest) or Active(nextQuest) then return false end
    -- Only while its parent quest is in the log
    local parent = questData[QS.qParentId or 25]
    if parent and parent ~= 0 and not Active(parent) then return false end
    -- A breadcrumb: not once the quest it leads to is known
    local leadsTo = questData[QS.qBreadcrumbFor or 28]
    if Done(leadsTo) or Active(leadsTo) then return false end
    -- The quest a breadcrumb in the log leads to waits for it
    local crumbs = questData[QS.qBreadcrumbs or 29]
    for _, crumb in ipairs(type(crumbs) == "table" and crumbs or {}) do
        if Active(crumb) then return false end
    end
    -- Not while another quest is in the log
    if Active(questData[QS.qDisabledBy or 36]) then return false end
    -- Only until a quest is handed in / only once a quest is taken
    if Done(questData[QS.qAvailableUntil or 33]) then return false end
    local startsWith = questData[QS.qAvailableWith or 34]
    if startsWith and startsWith ~= 0 and not (Done(startsWith) or Active(startsWith)) then return false end
    -- Too high a level for it
    local maxLevel = questData[QS.qMaxLvl or 32]
    if maxLevel and maxLevel > 0 and playerLevel > maxLevel then return false end
    -- A spell the character must (positive) or must not (negative) know
    local spell = questData[QS.qRequiredSpell or 30]
    if spell and spell ~= 0 and IsSpellKnown then
        local ok, known = pcall(IsSpellKnown, math.abs(spell))
        if ok then
            if spell > 0 and not known then return false end
            if spell < 0 and known then return false end
        end
    end
    -- A profession specialization, and profession ranks (QuestieDB's fields 31 and 35)
    if not self:HasQuestSpecialization(questData[QS.qRequiredSpec or 31]) then return false end
    if not self:HasQuestRanks(questData[QS.qRequiredRanks or 35]) then return false end

    -- Mutually exclusive: taking one of these locks this quest out
    local exclusive = questData[DB.questKeys.exclusiveTo]
    if type(exclusive) == "table" then
        for _, exId in ipairs(exclusive) do
            if self:IsQuestCompleted(exId) or self:IsQuestActive(exId) then
                return false
            end
        end
    end

    -- A quest of the same name in the log: the same quest from another
    -- giver or for another race, or another step of it - the game will not
    -- offer it (report: "The Ashenvale Hunt" offered while one was in
    -- the log under another ID)
    if self:HasQuestNamed(questData[DB.questKeys.name]) then return false end

    -- Reputation requirements, stored as {factionId, standingValue}
    local minRep = questData[DB.questKeys.requiredMinRep]
    if type(minRep) == "table" and minRep[1] and minRep[2] then
        local standing = self:GetFactionStanding(minRep[1])
        if standing and standing < minRep[2] then
            return false
        end
    end

    local maxRep = questData[DB.questKeys.requiredMaxRep]
    if type(maxRep) == "table" and maxRep[1] and maxRep[2] then
        local standing = self:GetFactionStanding(maxRep[1])
        if standing and standing >= maxRep[2] then
            return false
        end
    end

    -- Profession requirement, stored as {skillId, requiredRank}
    local reqSkill = questData[DB.questKeys.requiredSkill]
    if type(reqSkill) == "table" and reqSkill[1] and reqSkill[2] then
        local rank = self:GetPlayerSkillRank(reqSkill[1])
        -- Only filter when the skill was positively identified; an unknown
        -- skill must not hide the quest.
        if rank ~= nil and rank < reqSkill[2] then
            return false
        end
    end

    return true
end

-- How often a quest can be done: "daily", "weekly", "repeatable" or nil (once).
-- From the database's quest flags (daily 0x1000, weekly 0x8000) and Questie's
-- special flags (1 = repeatable); for a quest in the log the quest log's own
-- frequency wins. The game offers them again after the reset by itself.
local function HasBit(value, flag)
    if type(value) ~= "number" or value <= 0 then return false end
    if bit and bit.band then return bit.band(value, flag) ~= 0 end
    return math.floor(value / flag) % 2 == 1
end
function QM:GetQuestRepeat(questId)
    local quest = self.activeQuests and self.activeQuests[questId]
    if quest and quest.frequency == 2 then return "daily" end
    if quest and quest.frequency == 3 then return "weekly" end
    local DB = QM.DB
    local raw = DB and DB.questData and DB.questData[questId]
    if not raw then return nil end
    local QS = DB.questSchema or {}
    local flags = raw[QS.qFlags or 23]
    if HasBit(flags, 0x1000) then return "daily" end
    if HasBit(flags, 0x8000) then return "weekly" end
    if HasBit(raw[QS.qSpecialFlags or 24], 1) then return "repeatable" end
    return nil
end

-- The words for it
function QM:QuestRepeatText(questId)
    local kind = self:GetQuestRepeat(questId)
    return kind and L[({daily = "QUEST_DAILY", weekly = "QUEST_WEEKLY", repeatable = "QUEST_REPEATABLE"})[kind]] or nil
end

-- Current reputation value with a faction, or nil when it cannot be read
function QM:GetFactionStanding(factionId)
    if not factionId then return nil end

    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionId)
        if data and data.currentStanding then
            return data.currentStanding
        end
    end

    if GetFactionInfoByID then
        local _, _, standingId, barMin, _, barValue = GetFactionInfoByID(factionId)
        if barValue then return barValue end
        if standingId then return standingId end
    end

    return nil
end

-- Skill line IDs the quest database uses for profession requirements
local SKILL_NAMES = {
    [129] = "First Aid",
    [164] = "Blacksmithing",
    [165] = "Leatherworking",
    [171] = "Alchemy",
    [182] = "Herbalism",
    [185] = "Cooking",
    [186] = "Mining",
    [197] = "Tailoring",
    [202] = "Engineering",
    [333] = "Enchanting",
    [356] = "Fishing",
    [393] = "Skinning",
    [755] = "Jewelcrafting",
    [773] = "Inscription",
}

-- What each profession is called in every client language. Taken from
-- Questie (Localization/Translations/Professions.lua, GPL-3.0): the skill
-- list only gives names, and with the English ones alone a German, French,
-- Russian... client never recognised a profession, so every profession quest
-- was offered to everyone.
local SKILL_LOCAL_NAMES = {
    [129] = {"First Aid", "Erste Hilfe", "Primeros auxilios", "Secourisme", "응급치료", "Primeiros Socorros", "Первая помощь", "急救"},
    [164] = {"Blacksmithing", "Schmiedekunst", "Herrería", "Forge", "대장기술", "Ferraria", "Кузнечное дело", "锻造", "鍛造"},
    [165] = {"Leatherworking", "Lederverarbeitung", "Peletería", "Travail du cuir", "가죽세공", "Couraria", "Кожевничество", "制皮", "製皮"},
    [171] = {"Alchemy", "Alchemie", "Alquimia", "Alchimie", "연금술", "Алхимия", "炼金术", "鍊金術"},
    [182] = {"Herbalism", "Kräuterkunde", "Herboristería", "Herboristerie", "약초채집", "Herborismo", "Травничество", "草药学", "草藥學"},
    [185] = {"Cooking", "Kochkunst", "Cocina", "Cuisine", "요리", "Culinária", "Кулинария", "烹饪", "烹飪"},
    [186] = {"Mining", "Bergbau", "Minería", "Minage", "채광", "Mineração", "Горное дело", "采矿", "採礦"},
    [197] = {"Tailoring", "Schneiderei", "Sastrería", "Couture", "재봉술", "Alfaiataria", "Портняжное дело", "裁缝", "裁縫"},
    [202] = {"Engineering", "Ingenieurskunst", "Ingeniería", "Ingénierie", "기계공학", "Engenharia", "Инженерное дело", "工程学", "工程學"},
    [333] = {"Enchanting", "Verzauberkunst", "Encantamiento", "Enchantement", "마법부여", "Encantamento", "Наложение чар", "附魔"},
    [356] = {"Fishing", "Angeln", "Pesca", "Pêche", "낚시", "Pescaria", "Рыбная ловля", "钓鱼", "釣魚"},
    [393] = {"Skinning", "Kürschnerei", "Desuello", "Dépeçage", "무두질", "Esfolamento", "Снятие шкур", "剥皮", "剝皮"},
    [755] = {"Jewelcrafting", "Juwelierskunst", "Joyería", "Joaillerie", "보석세공", "Joalheria", "Ювелирное дело", "珠宝加工", "珠寶設計"},
    [773] = {"Inscription", "Inschriftenkunde", "Inscripción", "Calligraphie", "주문각인", "Escrivania", "Начертание", "铭文", "銘文學"},
}
local SKILL_BY_NAME = {}
for skillId, names in pairs(SKILL_LOCAL_NAMES) do
    for _, name in ipairs(names) do SKILL_BY_NAME[name] = skillId end
end

-- Player's rank in a skill: 0 when the skills were read in full and it is
-- not among them, nil when that cannot be told (callers do not filter then).
function QM:GetPlayerSkillRank(skillId)
    if not SKILL_NAMES[skillId] then return nil end
    -- Clients since Cataclysm (MoP Classic) have no skill list: professions
    -- by index, each with its skill line ID (as Questie reads them there)
    if not GetSkillLineInfo and GetProfessions and GetProfessionInfo then
        for _, index in pairs({GetProfessions()}) do
            local _, _, rank, _, _, _, id = GetProfessionInfo(index)
            if id == skillId then return rank or 0 end
        end
        return 0
    end
    if not (GetNumSkillLines and GetSkillLineInfo) then return nil end
    local count = GetNumSkillLines() or 0
    if count == 0 then return nil end           -- not loaded yet
    local complete = true
    for i = 1, count do
        local name, isHeader, isExpanded, rank = GetSkillLineInfo(i)
        if isHeader then
            -- a folded header hides what is under it: then "not found" is unknown
            if not isExpanded then complete = false end
        elseif name and SKILL_BY_NAME[name] == skillId then
            return rank or 0
        end
    end
    return complete and 0 or nil
end

-- Profession specializations and ranks, as Questie's QuestieProfessions
-- (HasSpecialization, HasProfessionAndRankLevel) reads them: each is a spell
-- the character knows. Never hides a quest when the game cannot tell.
local SPECIALIZATIONS = {               -- a profession -> the spells of its specializations
    [171] = {28677, 28675, 28672},      -- Alchemy: Elixir, Potion, Transmutation Master
    [164] = {9788, 9787},               -- Blacksmithing: Armorsmith, Weaponsmith
    [202] = {20219, 20222},             -- Engineering: Gnomish, Goblin
    [165] = {10656, 10658, 10660},      -- Leatherworking: Dragonscale, Elemental, Tribal
    [197] = {26798, 26801, 26797},      -- Tailoring: Mooncloth, Shadoweave, Spellfire
}
local SPECIALIZATION_SPELLS = {[17039] = true, [17040] = true, [17041] = true}   -- the master weaponsmiths
for _, spells in pairs(SPECIALIZATIONS) do
    for _, spellId in ipairs(spells) do SPECIALIZATION_SPELLS[spellId] = true end
end
local RANK_SPELLS = {                   -- a profession -> its rank spells, Apprentice (1) to Zen Master (8)
    [129] = {3273, 3274, 7924, 10846, 27028, 45542, 74559, 110406},
    [164] = {2018, 3100, 3538, 9785, 29844, 51300, 76666, 110396},
    [165] = {2108, 3104, 3811, 10662, 32549, 51302, 81199, 110423},
    [171] = {2259, 3101, 3464, 11611, 28596, 51304, 80731, 105206},
    [182] = {2366, 2368, 3570, 11993, 28695, 50300, 74519, 110413},
    [185] = {2550, 3102, 3413, 18260, 33359, 51296, 88053, 104381},
    [186] = {2575, 2576, 3564, 10248, 29354, 50310, 74517, 102161},
    [197] = {3908, 3909, 3910, 12180, 26790, 51309, 75156, 110426},
    [202] = {4036, 4037, 4038, 12656, 30350, 51306, 82774, 110403},
    [333] = {7411, 7412, 7413, 13920, 28029, 51313, 74258, 110400},
    [356] = {7620, 7731, 7732, 18248, 33095, 51294, 88868, 110410},
    [393] = {8613, 8617, 8618, 10768, 32678, 50305, 74522, 102216},
    [755] = {25229, 25230, 28894, 28895, 28897, 51311, 73318, 110420},
}
QM.PROFESSION_SPECIALIZATIONS, QM.PROFESSION_RANK_SPELLS = SPECIALIZATIONS, RANK_SPELLS

-- Whether the character knows a spell: true, false, or nil when the game cannot tell
function QM:KnowsSpell(spellId)
    local fn = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
    if not fn then return nil end
    local ok, known = pcall(fn, spellId)
    if not ok or (issecretvalue and issecretvalue(known)) then return nil end
    return known == true
end

-- QuestieDB's requiredSpecialization: a specialization spell the character must
-- know, or a profession with specializations the character has none of yet
-- (the quests that lead to one), or another profession the character must have
function QM:HasQuestSpecialization(spec)
    if type(spec) ~= "number" or spec <= 0 then return true end
    local spells = SPECIALIZATIONS[spec]
    if spells then
        for _, spellId in ipairs(spells) do
            if self:KnowsSpell(spellId) then return false end
        end
        return true
    end
    if SKILL_NAMES[spec] then
        local rank = self:GetPlayerSkillRank(spec)
        return rank == nil or rank > 0
    end
    if SPECIALIZATION_SPELLS[spec] then return self:KnowsSpell(spec) ~= false end
    return true
end

-- A rank or higher (or exactly that rank): true, false, or nil when it cannot be told
local function HasRank(profession, rank, exact)
    local spells = RANK_SPELLS[profession]
    if not spells or not spells[rank] then return nil end
    local unknown = false
    for i = rank, exact and rank or #spells do
        local known = QM:KnowsSpell(spells[i])
        if known then return true end
        if known == nil then unknown = true end
    end
    if unknown then return nil end
    return false
end

-- QuestieDB's requiredRanks: {{profession, rank}, ...}; a positive rank: that
-- rank or higher in one of them; a negative one: not exactly that rank
function QM:HasQuestRanks(ranks)
    if type(ranks) ~= "table" or #ranks == 0 then return true end
    local hasProfession, hasRank, negative, any = false, false, false, false
    for _, entry in ipairs(ranks) do
        local profession, rank = type(entry) == "table" and entry[1], type(entry) == "table" and entry[2]
        if type(profession) == "number" and type(rank) == "number" and rank ~= 0 then
            any = true
            local exact = rank < 0
            if exact then negative = true end
            local skill = self:GetPlayerSkillRank(profession)
            if skill == nil then return true end
            if skill > 0 then
                hasProfession = true
                if not hasRank then
                    local has = HasRank(profession, math.abs(rank), exact)
                    if has == nil then return true end
                    hasRank = has
                end
            end
        end
    end
    if not any then return true end
    if negative then
        if hasProfession then hasRank = not hasRank end
        return not (hasProfession and not hasRank)
    end
    return hasProfession and hasRank
end

-- NOTE: these are the tokens UnitRace()/UnitClass() return, not display names.
-- Undead reports as "Scourge" - the old table keyed it as "Undead", which never
-- matched, so every race-restricted quest was hidden for Undead players.
-- Returns nil for an unknown race so the caller skips the check instead of
-- filtering everything away.
function QM:GetRaceMask(race)
    local raceMasks = {
        ["Human"] = 1,
        ["Orc"] = 2,
        ["Dwarf"] = 4,
        ["NightElf"] = 8,
        ["Scourge"] = 16,      -- Undead
        ["Tauren"] = 32,
        ["Gnome"] = 64,
        ["Troll"] = 128,
        ["Goblin"] = 256,
        ["BloodElf"] = 512,
        ["Draenei"] = 1024,
        ["Worgen"] = 2097152,
        ["Pandaren"] = 8388608,
    }
    if raceMasks[race] then return raceMasks[race] end
    -- WoW Forever's own races, the Skyborne: race 95 (High Order, Alliance)
    -- and 96 (Windshaper, Horde). Their own race bits (32 and 33) do not fit
    -- the client's 32-bit bit library and no Classic quest carries them, so
    -- they count as their faction - otherwise the race check was skipped and
    -- a Skyborne player was offered the other faction's quests as well.
    local raceId = UnitRace and select(3, UnitRace("player"))
    if QM.isForever and raceId == 95 then
        return 1 + 4 + 8 + 64 + 1024 + 2097152          -- every Alliance race
    elseif QM.isForever and raceId == 96 then
        return 2 + 16 + 32 + 128 + 256 + 512            -- every Horde race
    end
    return nil
end

-- Does the quest's race mask take the player? From the race ID, as Questie
-- reads it: the race name is "Pandaren" for all three Pandaren races
-- (neutral 24, Alliance 25, Horde 26), and only the ID tells them apart -
-- Alliance and Horde Pandaren were turned away from their faction's quests.
-- WoW Forever's Skyborne (95, 96) have bits no Classic quest carries: they
-- take the quests meant for their whole faction (77 Alliance, 178 Horde,
-- or a mask that holds all of those), never one race's - an all-races mask
-- for them let a Skyborne pick up Dwarf-only or Night Elf-only quests.
-- Unknown race: not filtered. Arithmetic, not the bit library, so bits
-- above 31 cannot overflow.
local function HasBits(mask, bits)
    for _, flag in ipairs(bits) do
        if mask % (2 * flag) < flag then return false end
    end
    return true
end
local SKYBORNE_FACTION = {[95] = {1, 4, 8, 64}, [96] = {2, 16, 32, 128}}

function QM:RaceAllowed(requiredRaces)
    if not requiredRaces or requiredRaces == 0 then return true end
    local raceId = UnitRace and select(3, UnitRace("player"))
    if type(raceId) ~= "number" or raceId <= 0 then return true end
    local faction = SKYBORNE_FACTION[raceId]
    if faction then return HasBits(requiredRaces, faction) end
    return HasBits(requiredRaces, {2 ^ (raceId - 1)})
end

-- Death Knight (32) and Monk (512) were missing, which hid class-restricted
-- quests for those classes on Wrath and MoP.
function QM:GetClassMask(class)
    local classMasks = {
        ["WARRIOR"] = 1,
        ["PALADIN"] = 2,
        ["HUNTER"] = 4,
        ["ROGUE"] = 8,
        ["PRIEST"] = 16,
        ["DEATHKNIGHT"] = 32,
        ["SHAMAN"] = 64,
        ["MAGE"] = 128,
        ["WARLOCK"] = 256,
        ["MONK"] = 512,
        ["DRUID"] = 1024,
    }
    return classMasks[class]
end

-- ============================================================================
-- Check if NPC is Elite
-- ============================================================================

function QM:IsNPCElite(npcId)
    if not npcId or not QM.DB then return false end
    local npcData = QM.DB.npcData and QM.DB.npcData[npcId]
    if npcData then
        local rank = npcData[QM.DB.npcKeys.rank]
        -- 1 = Elite, 2 = Rare Elite, 3 = World Boss; 4 = Rare, which is no elite
        return rank and rank >= 1 and rank <= 3
    end
    return false
end

-- A rare creature: no elite, but worth knowing about (Settings > Map)
function QM:IsNPCRare(npcId)
    if not npcId or not QM.DB then return false end
    local npcData = QM.DB.npcData and QM.DB.npcData[npcId]
    if npcData then return npcData[QM.DB.npcKeys.rank] == 4 end
    return false
end

function QM:GetNPCLevel(npcId)
    if not npcId or not QM.DB then return nil end
    local npcData = QM.DB.npcData and QM.DB.npcData[npcId]
    if npcData then
        return npcData[QM.DB.npcKeys.minLevel], npcData[QM.DB.npcKeys.maxLevel]
    end
    return nil, nil
end

-- ============================================================================
-- Main Pin Updates
-- ============================================================================

-- ============================================================================
-- Whose quest objectives the maps show
-- ============================================================================
--[==[
    "questmaster"  QuestMaster's pins and areas; the game's own objective
                   areas off (CVar questPOI 0)
    "blizzard"     the game's own (questPOI 1); QuestMaster's objective and
                   turn-in pins and areas step aside (its quest givers, the
                   services and everything else stay)
    "both"         both

    Only clients with the game's quest objective system (questPOI exists:
    WoW Forever, Wrath onwards) offer the choice; Classic Era has only
    QuestMaster's. Nothing is changed until the player picks: an unset
    choice describes what the client is doing already. The idea is Questie's
    objective style choice.
]==]
function QM:HasGameObjectives()
    return type(GetCVar) == "function" and GetCVar("questPOI") ~= nil
end

function QM:GetObjectiveStyle()
    if not self:HasGameObjectives() then return "questmaster" end
    local chosen = self.db and self.db.profile.map.objectiveStyle
    if chosen == "questmaster" or chosen == "blizzard" or chosen == "both" then return chosen end
    return GetCVar("questPOI") == "0" and "questmaster" or "both"
end

function QM:ShowsOwnObjectives()
    return self:GetObjectiveStyle() ~= "blizzard"
end

-- Puts the game's switch where the choice says
function QM:ApplyObjectiveStyle()
    local chosen = self.db and self.db.profile.map.objectiveStyle
    if not chosen or not self:HasGameObjectives() then return false end
    local want = chosen == "questmaster" and "0" or "1"
    if GetCVar("questPOI") ~= want and type(SetCVar) == "function" then pcall(SetCVar, "questPOI", want) end
    return true
end

function QM:SetObjectiveStyle(style)
    if style ~= "questmaster" and style ~= "blizzard" and style ~= "both" then return false end
    self.db.profile.map.objectiveStyle = style
    self:ApplyObjectiveStyle()
    lastWorldMapPinUpdate = 0
    self:UpdateWorldMapPins()
    self:UpdateMinimapPins()
    return true
end

function QM:UpdateMapPins()
    -- Lazy map updates: skip if map not visible and setting enabled
    if QM.db.profile.performance.lazyMapUpdates then
        local mapVisible = WorldMapFrame and WorldMapFrame:IsShown()
        if not mapVisible then
            return  -- Skip update when map is closed
        end
    end

    self:UpdateWorldMapPins()
    self:UpdateMinimapPins()
end

-- ============================================================================
-- What the map shows
-- ============================================================================
-- Three settings that thin the map out: only the quests that are tracked,
-- only objectives within some distance, and pins faded where the player
-- stands over them. The ideas are Questie's options (hideUntrackedQuests-
-- MapIcons, objectiveFilterDistance, fadeOverPlayer); the code is our own.

QM.MAP_FADE_LEVEL = 0.35

-- The quests whose objectives, areas and turn-ins are drawn. The quest the
-- arrow points to always stays: hiding it would leave the arrow pointing at
-- nothing the map shows.
function QM:MapQuests()
    local all = self.activeQuests or {}
    local map = self.db and self.db.profile and self.db.profile.map
    -- A focused quest (the tracker's button, 2.63.0): its marks and what can be handed
    -- in; quest givers and town folk are not drawn from this list and stay
    local focus = self.FocusedQuest and self:FocusedQuest()
    if focus and map and map.focusOnly ~= false then
        local only = {}
        for questId, quest in pairs(all) do
            if questId == focus or quest.isComplete then only[questId] = quest end
        end
        return only
    end
    if not (map and map.onlyTrackedQuests) then return all end
    local kept = {}
    local target = self.currentWaypoint and self.currentWaypoint.questId
    for questId, quest in pairs(all) do
        if questId == target or self:IsQuestTracked(questId) then kept[questId] = quest end
    end
    return kept
end

-- Is a place near enough to draw? 0 = no limit. A distance the game will not
-- give (another continent, no position yet) does not count as far.
function QM:PlaceWithinMapFilter(x, y, mapId)
    local map = self.db and self.db.profile and self.db.profile.map
    local limit = map and tonumber(map.pinMaxDistance) or 0
    if limit <= 0 then return true end
    local yards = self.GetDistanceToPoint and self:GetDistanceToPoint(x, y, mapId)
    if type(yards) ~= "number" then return true end
    return yards <= limit
end

-- A pin's opacity: lowered when the player's own marker is on it. The
-- distance is a part of the map's width (the setting is in percent).
function QM:FadeOverPlayer(alpha, mapId, x, y)
    local map = self.db and self.db.profile and self.db.profile.map
    if not (map and map.fadeOverPlayer) then return alpha end
    if not (x and y and mapId and self.GetPlayerPosition) then return alpha end
    local px, py, playerMap = self:GetPlayerPosition()
    if not (px and py) or playerMap ~= mapId then return alpha end
    local reach = (tonumber(map.fadeDistance) or 3) / 100
    local dx, dy = px - x, py - y
    if dx * dx + dy * dy <= reach * reach then
        return alpha * QM.MAP_FADE_LEVEL
    end
    return alpha
end

-- The pins of the world map are put on the game's map through its pin pools. In a fight that is where the
-- game refuses "Button:SetPassThroughButtons()" about a minute apart (a player's chat line): the
-- change waits for the end of the fight.
local fightPins = CreateFrame("Frame")
fightPins:RegisterEvent("PLAYER_REGEN_ENABLED")
fightPins:SetScript("OnEvent", function()
    if QM.worldPinsAfterCombat then
        QM.worldPinsAfterCombat = nil
        lastWorldMapPinUpdate = 0
        if QM.UpdateWorldMapPins then pcall(QM.UpdateWorldMapPins, QM) end
    end
end)

function QM:UpdateWorldMapPins()
    if not QM.db.profile.map.enableWorldMap then
        self:ClearWorldMapPins()
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        self.worldPinsAfterCombat = true
        return
    end

    -- Throttle updates to prevent FPS drops
    local now = GetTime()
    if now - lastWorldMapPinUpdate < WORLD_MAP_PIN_THROTTLE then
        -- Not now - but once the pause is over, so the last change is drawn too
        -- (2.45.0: a slider's last step fell into the pause, and the map kept an
        -- older opacity or size until something else redrew it)
        if not self.worldPinsTrailing and C_Timer and C_Timer.After then
            self.worldPinsTrailing = true
            C_Timer.After(WORLD_MAP_PIN_THROTTLE - (now - lastWorldMapPinUpdate) + 0.01, function()
                QM.worldPinsTrailing = false
                QM:UpdateWorldMapPins()
            end)
        end
        return
    end
    lastWorldMapPinUpdate = now

    -- Release all current pins (3.22.1: and what was still to come of the last drawing)
    self.worldPinGeneration = (self.worldPinGeneration or 0) + 1
    for _, pin in ipairs(activeWorldPins) do
        self:ReleaseWorldMapPin(pin)
    end
    wipe(activeWorldPins)

    for _, blob in ipairs(activeAreaBlobs) do
        self:ReleaseAreaBlob(blob)
    end
    wipe(activeAreaBlobs)

    for _, zone in ipairs(activeDangerZones) do
        self:ReleaseDangerZone(zone)
    end
    wipe(activeDangerZones)

    for _, line in ipairs(activePatrolLines) do
        self:ReleasePatrolLine(line)
    end
    wipe(activePatrolLines)

    if not WorldMapFrame:IsShown() then
        if QM.Townsfolk then QM.Townsfolk:ClearPins() end
        return
    end
    local currentMapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not currentMapId then return end

    local scale = QM.db.profile.map.pinScale or 1
    local alpha = QM.db.profile.map.pinAlpha or 1

    -- 1. Add danger zones first (background layer)
    if QM.db.profile.map.showDangerZones ~= false then
        self:AddDangerZones(currentMapId, scale)
    end

    -- 1.5. Add patrol paths for quest objective NPCs
    if QM.db.profile.map.showPatrolPaths then
        self:AddPatrolPaths(currentMapId)
    end

    -- 2. Add area blobs for quest objectives (like Retail WoW)
    local ownObjectives = self:ShowsOwnObjectives()
    if ownObjectives and QM.db.profile.map.showAreaBlobs ~= false then
        self:AddQuestAreaBlobs(currentMapId, scale, alpha)
    end

    -- 3. Add objective pins and turn-in pins (single loop)
    local showObjectives = QM.db.profile.map.showObjectivePins ~= false
    local showTurnIns = QM.db.profile.map.showTurnInPins ~= false
    if ownObjectives and (showObjectives or showTurnIns) then
        -- One quest's error must not leave the quests after it without marks
        -- (the map showed the first few quests only): each one is drawn on its
        -- own, and an error is kept for the map icon check and given to the
        -- game's error handler once
        self.pinErrors = {}
        self:PruneMarkColors()
        for questId, quest in pairs(self:MapQuests()) do
            local ok, err
            if quest.isComplete then
                if showTurnIns then
                    ok, err = pcall(self.AddTurnInPinForQuest, self, questId, quest, currentMapId, scale, alpha)
                end
            else
                if showObjectives then
                    ok, err = pcall(self.AddObjectivePinsForQuest, self, questId, quest, currentMapId, scale, alpha)
                end
            end
            if ok == false then
                err = tostring(err)
                self.pinErrors[questId] = err
                if err ~= self.lastPinErrorGiven then
                    self.lastPinErrorGiven = err
                    local handler = geterrorhandler and geterrorhandler()
                    if handler then pcall(handler, "QuestMaster map marks, quest " .. questId .. ": " .. err) end
                end
            end
        end
    end

    -- 4. The group's objectives for quests the player does not have (Questie's party objectives)
    if ownObjectives and showObjectives then
        local ok, err = pcall(self.AddPartyObjectivePins, self, currentMapId, scale, alpha)
        if not ok then self.pinErrors = self.pinErrors or {}; self.pinErrors.party = tostring(err) end
    end

    -- 5. Add available quest pins (NPCs with new quests)
    if QM.db.profile.map.showAvailablePins ~= false then
        self:AddAvailableQuestPins(currentMapId, scale, alpha)
    end

    -- 6. Services: flight masters, inns, mailboxes, trainers (Townsfolk.lua)
    if QM.Townsfolk then QM.Townsfolk:UpdateWorldMap(currentMapId) end

    -- 3.29.0: the quest under the mouse in the tracker stays lit
    if self.hoverMarks then self:LightHoverMarks("world") end
    self:RefreshWorldFocus()
end

-- ============================================================================
-- Quest Area Blobs (Retail-style)
-- ============================================================================

function QM:AddQuestAreaBlobs(currentMapId, scale, alpha)
    local processedAreas = {}
    alpha = alpha or 1

    for questId, quest in pairs(self:MapQuests()) do
        if not quest.isComplete then
            local dbLocations = self:GetQuestObjectiveLocationsFixed(questId)
            if dbLocations then
                for i, objective in ipairs(quest.objectives) do
                    if not objective.finished then
                        local locs = dbLocations[i]
                        if locs then
                            -- Group nearby locations to create larger area blobs
                            local areaGroups = self:GroupLocationsByProximity(locs, currentMapId, 0.08)

                            for _, group in ipairs(areaGroups) do
                                local centerX, centerY = self:GetGroupCenter(group)
                                local areaKey = string.format("%.2f_%.2f", centerX, centerY)

                                if not processedAreas[areaKey]
                                        and self:PlaceWithinMapFilter(centerX, centerY, currentMapId) then
                                    processedAreas[areaKey] = true

                                    local blob = self:GetAreaBlob()

                                    -- Determine color based on objective type
                                    local color = AREA_COLORS.default
                                    local objType = objective.type or ""
                                    if objType == "monster" or objType == "kill" then
                                        color = AREA_COLORS.kill
                                    elseif objType == "item" then
                                        color = AREA_COLORS.item
                                    elseif objType == "object" then
                                        color = AREA_COLORS.interact
                                    elseif objType == "event" or objType == "explore" then
                                        color = AREA_COLORS.explore
                                    end

                                    blob.texture:SetVertexColor(color.r, color.g, color.b, color.a * alpha)
                                    blob.glow:SetVertexColor(color.r, color.g, color.b, 0.2 * alpha)

                                    -- Scale based on number of spawns in group
                                    local areaScale = math.min(1.5, 0.8 + (#group * 0.1))
                                    blob:SetSize(AREA_BLOB_BASE_SIZE * areaScale, AREA_BLOB_BASE_SIZE * areaScale)
                                    blob.glow:SetSize((AREA_BLOB_BASE_SIZE + 20) * areaScale, (AREA_BLOB_BASE_SIZE + 20) * areaScale)
                                    blob:SetScale(scale)
                                    blob:SetAlpha(alpha)

                                    -- Start pulsing animation (only if not already playing)
                                    if QM.UI.AnimationsOn() and blob.animGroup and not blob.animGroup:IsPlaying() then
                                        blob.animGroup:Play()
                                    end

                                    if HBDPins then
                                        HBDPins:AddWorldMapIconMap("QuestMasterArea", blob, currentMapId, centerX, centerY, 1)
                                    end

                                    blob:Show()
                                    table.insert(activeAreaBlobs, blob)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

function QM:GroupLocationsByProximity(locations, targetMapId, threshold)
    local groups = {}
    local used = {}

    for i, loc in ipairs(locations) do
        if loc.mapId == targetMapId and not used[i] then
            local group = {loc}
            used[i] = true

            -- Find all nearby locations
            for j, otherLoc in ipairs(locations) do
                if not used[j] and otherLoc.mapId == targetMapId then
                    local dx = loc.x - otherLoc.x
                    local dy = loc.y - otherLoc.y
                    local dist = math.sqrt(dx*dx + dy*dy)

                    if dist < threshold then
                        table.insert(group, otherLoc)
                        used[j] = true
                    end
                end
            end

            table.insert(groups, group)
        end
    end

    return groups
end

function QM:GetGroupCenter(group)
    local sumX, sumY = 0, 0
    for _, loc in ipairs(group) do
        sumX = sumX + loc.x
        sumY = sumY + loc.y
    end
    return sumX / #group, sumY / #group
end

-- ============================================================================
-- Danger Zones
-- ============================================================================

function QM:AddDangerZones(currentMapId, scale)
    -- Add danger zones for elite mobs in active quest areas
    for questId, quest in pairs(self:MapQuests()) do
        if not quest.isComplete then
            local dbQuest = QM.DB and QM.DB:GetQuest(questId)
            if dbQuest and dbQuest.objectives then
                for _, creatureId in ipairs(self:QuestCreatureIds(dbQuest)) do
                    if creatureId and self:IsNPCElite(creatureId) then
                        local spawns = QM.DB:GetNPCSpawnLocations(creatureId)
                        if spawns then
                            local processedDanger = {}
                            for _, loc in ipairs(spawns) do
                                if loc.mapId == currentMapId then
                                    local key = string.format("%.2f_%.2f", loc.x, loc.y)
                                    if not processedDanger[key] then
                                        processedDanger[key] = true

                                        local zone = self:GetDangerZone()
                                        local color = DANGER_COLORS.elite

                                        zone.texture:SetVertexColor(color.r, color.g, color.b, color.a)
                                        zone:SetSize(AREA_BLOB_BASE_SIZE * 1.2, AREA_BLOB_BASE_SIZE * 1.2)
                                        zone:SetScale(scale)
                                        zone.skull:Show()

                                        if HBDPins then
                                            HBDPins:AddWorldMapIconMap("QuestMasterDanger", zone, loc.mapId, loc.x, loc.y, 1)
                                        end

                                        zone:Show()
                                        table.insert(activeDangerZones, zone)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

-- ============================================================================
-- Patrol Paths
-- ============================================================================

function QM:AddPatrolPaths(currentMapId)
    if not QM.DB or not QM.DB.creatures then return end

    local patrolColor = QM.db.profile.map.patrolPathColor or {0.4, 0.7, 1.0}
    local patrolAlpha = QM.db.profile.map.patrolPathAlpha or 0.6
    local processedNPCs = {}

    -- Get the world map parent for coordinate conversion (TBC Classic compatible)
    local mapParent = GetWorldMapParent()
    if not mapParent then return end

    local mapWidth, mapHeight = mapParent:GetSize()
    if not mapWidth or mapWidth == 0 then return end

    -- Draw patrol paths for quest objective NPCs
    for questId, quest in pairs(self:MapQuests()) do
        if not quest.isComplete then
            local dbQuest = QM.DB:GetQuest(questId)
            if dbQuest and dbQuest.objectives then
                for _, npcId in ipairs(self:QuestCreatureIds(dbQuest)) do
                    if npcId and not processedNPCs[npcId] then
                        processedNPCs[npcId] = true
                        self:DrawNPCPatrolPath(npcId, currentMapId, mapWidth, mapHeight, patrolColor, patrolAlpha)
                    end
                end
            end
        end
    end
end

function QM:DrawNPCPatrolPath(npcId, currentMapId, mapWidth, mapHeight, color, alpha)
    if not QM.DB then return end

    -- Each patrol a line through its points; one that returns to its start
    -- closes by itself (Questie's rule). A closing line was drawn from the last
    -- point to the first for every patrol, across places it never walks.
    for _, points in ipairs(self:PatrolPathsOn(npcId, currentMapId)) do
        for i = 1, #points - 1 do
            local wp1, wp2 = points[i], points[i + 1]
            local lineFrame = self:GetPatrolLine()
            lineFrame.line:SetStartPoint("TOPLEFT", GetWorldMapParent(), wp1.x * mapWidth, -wp1.y * mapHeight)
            lineFrame.line:SetEndPoint("TOPLEFT", GetWorldMapParent(), wp2.x * mapWidth, -wp2.y * mapHeight)
            lineFrame.npcId, lineFrame.baseColor, lineFrame.baseAlpha = npcId, color, alpha
            StylePatrol(lineFrame, false)
            lineFrame:SetAllPoints(GetWorldMapParent())
            lineFrame:Show()
            table.insert(activePatrolLines, lineFrame)
        end
    end
end

-- ============================================================================
-- Patrol paths on the minimap (Questie's, as a dotted line)
-- ============================================================================
-- A dot every few yards along the patrols of the player's zone, handed to
-- HereBeDragons-Pins like the quest pins: the library turns and moves them
-- with the minimap and hides those beyond its rim.
QM.PATROL_DOT_YARDS = 12
QM.PATROL_DOT_MAX = 250

function QM:CreatePatrolDot()
    local frame = CreateFrame("Frame", nil, Minimap)
    frame:SetSize(3, 3)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(5)          -- under the quest pins
    frame.dot = frame:CreateTexture(nil, "ARTWORK")
    frame.dot:SetAllPoints()
    frame:Hide()
    return frame
end

function QM:ReleasePatrolDots()
    for _, dot in ipairs(activePatrolDots) do
        dot.inUse = false
        dot:Hide()
        if HBDPins then HBDPins:RemoveMinimapIcon("QuestMaster", dot) end
    end
    wipe(activePatrolDots)
    self.patrolDotsKey = nil
end

-- The points of one patrol a dot each so many yards apart, in 0-1 map
-- coordinates; width and height are the zone's size in yards
function QM.PatrolDotPlaces(points, width, height, step, max)
    local out = {}
    local nextAt = 0                -- yards into the segment to the next dot
    for i = 1, #points - 1 do
        local a, b = points[i], points[i + 1]
        local dx, dy = (b.x - a.x) * width, (b.y - a.y) * height
        local length = math.sqrt(dx * dx + dy * dy)
        while nextAt <= length do
            if #out >= max then return out end
            local t = length > 0 and nextAt / length or 0
            out[#out + 1] = {x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t}
            nextAt = nextAt + step
        end
        nextAt = nextAt - length
    end
    return out
end

function QM:UpdatePatrolMinimap()
    local map = self.db and self.db.profile.map
    if not (map and map.showPatrolPaths and map.patrolMinimap ~= false and map.enableMinimap ~= false)
        or not (HBD and HBDPins and QM.DB and C_Map and C_Map.GetBestMapForUnit) then
        self:ReleasePatrolDots()
        return
    end
    local mapId = C_Map.GetBestMapForUnit("player")
    local width, height
    if mapId then width, height = HBD:GetZoneSize(mapId) end
    if not (width and width > 0 and height and height > 0) then
        self:ReleasePatrolDots()
        return
    end

    -- Whose patrols: the creatures of the quests on the map, as the world map
    local npcs, seen = {}, {}
    for questId, quest in pairs(self:MapQuests()) do
        if not quest.isComplete then
            local dbQuest = QM.DB:GetQuest(questId)
            for _, npcId in ipairs(dbQuest and self:QuestCreatureIds(dbQuest) or {}) do
                if not seen[npcId] then
                    seen[npcId] = true
                    npcs[#npcs + 1] = npcId
                end
            end
        end
    end
    table.sort(npcs)
    -- The same zone and creatures: the dots stay where they are
    local key = mapId .. ":" .. table.concat(npcs, ",") .. ":" .. tostring(map.patrolPathAlpha)
    if key == self.patrolDotsKey then return end
    self:ReleasePatrolDots()
    self.patrolDotsKey = key

    local color, alpha = map.patrolPathColor or {0.4, 0.7, 1.0}, map.patrolPathAlpha or 0.6
    local left = self.PATROL_DOT_MAX
    for _, npcId in ipairs(npcs) do
        for _, points in ipairs(self:PatrolPathsOn(npcId, mapId)) do
            for _, place in ipairs(QM.PatrolDotPlaces(points, width, height, self.PATROL_DOT_YARDS, left)) do
                local dot
                for _, free in ipairs(patrolDotPool) do
                    if not free.inUse then dot = free break end
                end
                if not dot then
                    dot = self:CreatePatrolDot()
                    patrolDotPool[#patrolDotPool + 1] = dot
                end
                dot.inUse = true
                dot.npcId, dot.baseColor, dot.baseAlpha = npcId, color, alpha
                StylePatrol(dot, false)
                self:PlaceMinimapPin("QuestMaster", dot, mapId, place.x, place.y, false)
                activePatrolDots[#activePatrolDots + 1] = dot
                left = left - 1
                if left <= 0 then return end
            end
        end
    end
end

-- ============================================================================
-- Patrols lit while their objective's mark is hovered (Questie's highlight)
-- ============================================================================

-- The creatures an objective's mark stands for: those the map gave that line
-- (QM:ObjectiveLineOf); a creature line nothing is known of: all of the quest's
function QM:PatrolCreaturesOf(questId, objectiveIndex)
    local set = {}
    local dbQuest = questId and QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
    if not (dbQuest and objectiveIndex and objectiveIndex > 0) then return set end
    local ids = self:QuestCreatureIds(dbQuest)
    local any = false
    for _, id in ipairs(ids) do
        if self.ObjectiveLineOf and self:ObjectiveLineOf(questId, "npc", id) == objectiveIndex then
            set[id] = true
            any = true
        end
    end
    if not any then
        local quest = self.activeQuests and self.activeQuests[questId]
        local objective = quest and quest.objectives and quest.objectives[objectiveIndex]
        if objective and (objective.type == "monster" or objective.type == "kill") then
            for _, id in ipairs(ids) do set[id] = true end
        end
    end
    return set
end

function QM:HighlightPatrols(questId, objectiveIndex)
    local map = self.db and self.db.profile.map
    if not map or map.patrolHighlight == false then return end
    local set = self:PatrolCreaturesOf(questId, objectiveIndex)
    if not next(set) then return end
    for _, frame in ipairs(activePatrolLines) do StylePatrol(frame, set[frame.npcId] == true) end
    for _, frame in ipairs(activePatrolDots) do StylePatrol(frame, set[frame.npcId] == true) end
    self.patrolLit = true
end

function QM:ClearPatrolHighlight()
    if not self.patrolLit then return end
    self.patrolLit = nil
    for _, frame in ipairs(activePatrolLines) do StylePatrol(frame, false) end
    for _, frame in ipairs(activePatrolDots) do StylePatrol(frame, false) end
end

-- ============================================================================
-- The marks of the quest under the mouse in the tracker (3.29.0; Questie 12.17's idea)
-- ============================================================================

-- objectiveIndex: only that objective's marks; nil: all of the quest's
function QM:HighlightQuestMarks(questId, objectiveIndex)
    local map = self.db and self.db.profile and self.db.profile.map
    if not map or map.hoverHighlight == false or not questId then return end
    if self.hoverMarks then self:ClearQuestMarks() end
    self.hoverMarks = {questId = questId, index = objectiveIndex}
    self:LightHoverMarks("world")
    self:LightHoverMarks("minimap")
end

-- which: "world" or "minimap". Called again after a redrawing, which begins with plain pins
function QM:LightHoverMarks(which)
    local hover = self.hoverMarks
    if not hover then return end
    for _, pin in ipairs(which == "world" and activeWorldPins or activeMinimapPins) do
        local data = pin.pinData
        if data and data.questId == hover.questId and data.pinType ~= "party"
                and (not hover.index or not data.objectiveIndex or data.objectiveIndex == hover.index) then
            if which == "world" then
                if pin.glow then
                    pin.glow:SetAlpha(0.9)
                    pin.qmHover = true
                end
            elseif not (pin.qmGlow and pin.qmGlow:IsShown()) then
                self:MinimapGlow(pin, data.questId)
                pin.qmHover = true
            end
        end
    end
end

function QM:ClearQuestMarks()
    if not self.hoverMarks then return end
    self.hoverMarks = nil
    for _, pin in ipairs(activeWorldPins) do
        if pin.qmHover then
            pin.qmHover = nil
            if pin.glow then pin.glow:SetAlpha(pin.restGlow or 0) end
        end
    end
    for _, pin in ipairs(activeMinimapPins) do
        if pin.qmHover then
            pin.qmHover = nil
            self:MinimapGlow(pin, nil)
        end
    end
end

-- ============================================================================
-- Objective Pins
-- ============================================================================

-- The drawing for an objective's mark, by what the objective is
-- QuestMaster's own drawn symbols for quest givers and hand-ins (the "!" and "?" of
-- Media\\Icons), or nil where they are switched off (Settings > Map > "Our own map
-- symbols") - then the game's textures are used, as before
-- The look of the map's symbols (Settings > Map > "Look of the symbols"): "wow" - the
-- game's own artwork, in the game's own colours, set right (no dark disc, the quest "!" and
-- "?" in gold and blue as the game draws them) - or "drawn", QuestMaster's own.
function QM:SymbolStyle()
    local map = self.db and self.db.profile and self.db.profile.map
    local style = map and map.symbolStyle
    if style == "wow" or style == "drawn" then return style end
    return "medal"
end

function QM:OwnSymbol(name)
    if self:SymbolStyle() ~= "drawn" then return nil end
    return self.UI and self.UI.Icon and self.UI.Icon(name) or nil
end

-- The game's quest-giver artwork (Interface\\GossipFrame): a gold "!", a blue one for what
-- repeats, a "?" for a hand-in. What cannot be taken yet is the "!" in grey.
local WOW_BANG = "Interface\\GossipFrame\\AvailableQuestIcon"
local WOW_BANG_DAILY = "Interface\\GossipFrame\\DailyQuestIcon"
local WOW_ASK = "Interface\\GossipFrame\\ActiveQuestIcon"
local function HideRing(pin)
    if pin.ring then pin.ring:Hide() end
end

-- A medallion: the picture on its dark disc (the pin's icon), a ring around it (the pin's disc
-- layer, or one made for a pin that has none) in the colour wanted. "grey": the picture
-- drained of colour (what cannot be taken yet).
local function ShowMedal(pin, art, ring, r, g, b, grey, size)
    pin.icon:SetTexture(art)
    pin.icon:SetTexCoord(0, 1, 0, 1)
    if pin.icon.SetDesaturated then pin.icon:SetDesaturated(grey and true or false) end
    pin.icon:SetVertexColor(1, 1, 1, 1)
    local layer = pin.bg
    if not layer then
        if not pin.ring then
            pin.ring = pin:CreateTexture(nil, "BACKGROUND")
            pin.ring:SetPoint("CENTER")
        end
        layer = pin.ring
    elseif pin.ring then
        pin.ring:Hide()
    end
    layer:SetTexture(ring)
    if size then layer:SetSize(size, size) end
    layer:SetVertexColor(r, g, b, 1)
    layer:Show()
end

local atlasMedals = {
    medal_ring = "atlas_ring", medal_crest = "atlas_crest",
    medal_kill = "atlas_kill", medal_collect = "atlas_collect",
    medal_use = "atlas_use", medal_explore = "atlas_explore",
    medal_bang = "atlas_bang", medal_ask = "atlas_ask",
}
function QM:MedalArt(name)
    if self:SymbolStyle() ~= "medal" then return nil end
    if atlasMedals[name] and self.UI and self.UI.IsAstral and self.UI.IsAstral() then
        return self.UI.Icon(atlasMedals[name])
    end
    return self.UI and self.UI.Icon and self.UI.Icon(name) or nil
end

local function ShowGameSymbol(pin, texture, grey, r, g, b)
    HideRing(pin)
    pin.icon:SetTexture(texture)
    pin.icon:SetTexCoord(0, 1, 0, 1)
    if pin.icon.SetDesaturated then pin.icon:SetDesaturated(grey and true or false) end
    -- (3.19.0: a colour of the player's own for a quest that needs another first)
    if grey and r then pin.icon:SetVertexColor(r, g, b, 0.95)
    elseif grey then pin.icon:SetVertexColor(0.75, 0.75, 0.75, 0.95) else pin.icon:SetVertexColor(1, 1, 1, 1) end
    -- no disc behind them: the artwork has its own shine, a dark disc made it murky
    if pin.bg then pin.bg:Hide() end
end

-- The colour of a quest giver's "!": gold, blue for what repeats, grey for what cannot be
-- taken yet
local function GiverColour(locked, repeats)
    if locked then return 0.62, 0.62, 0.62, 0.95 end
    if repeats then return 0.4, 0.7, 1, 1 end
    return 1, 0.82, 0.12, 1
end

-- 3.19.0 (proender: "change the color of exclamation marks for quests that I haven't unlocked yet because they
-- require completing a previous quest or quest chain"): the givers of quests that need another quest first in a
-- colour of the player's choice (Settings > Map, map.lockedPrereqColour); those that wait for a level stay grey,
-- so the two are told apart. Returns r, g, b and whether it is the grey.
QM.LOCKED_COLOURS = {grey = {0.62, 0.62, 0.62}, orange = {1, 0.55, 0.15}, red = {0.95, 0.28, 0.22},
    purple = {0.72, 0.42, 1}, blue = {0.32, 0.62, 1}, green = {0.38, 0.86, 0.38}, white = {1, 1, 1}}
QM.LOCKED_COLOUR_ORDER = {"grey", "orange", "red", "purple", "blue", "green", "white"}
QM.LOCKED_COLOUR_NAMES = {grey = "COLOUR_GREY", orange = "THEME_ORANGE", red = "THEME_RED", purple = "THEME_PURPLE",
    blue = "THEME_BLUE", green = "THEME_GREEN", white = "COLOUR_WHITE"}
function QM:LockedColour(reason)
    local map = self.db and self.db.profile and self.db.profile.map
    local key = (reason == "prerequisite" and map and map.lockedPrereqColour) or "grey"
    local c = self.LOCKED_COLOURS[key] or self.LOCKED_COLOURS.grey
    return c[1], c[2], c[3], (self.LOCKED_COLOURS[key] == nil or key == "grey")
end

-- Sets a map pin's picture to our symbol in a colour; behind it a small dot of the same
-- colour, all but covered by the glyph (and all that is seen if the game does not know the
-- picture's file yet: new files need a restart of the game)
local function ShowOwnSymbol(pin, art, r, g, b, a, size)
    HideRing(pin)
    pin.icon:SetTexture(art)
    pin.icon:SetTexCoord(0, 1, 0, 1)
    if pin.icon.SetDesaturated then pin.icon:SetDesaturated(false) end
    pin.icon:SetVertexColor(r, g, b, a or 1)
    if pin.bg and size then
        pin.bg:SetSize(size * 0.45, size * 0.45)
        pin.bg:SetVertexColor(r, g, b, 1)
    end
end

-- An axe for what is killed, a bag for what is collected, a gear for the rest
-- (Media\\Icons\\mark_*.tga: white with a dark outline, tinted per quest)
local MARK_ART = {monster = "mark_axe", kill = "mark_axe", item = "mark_bag"}
local MEDAL_ART = {monster = "medal_kill", kill = "medal_kill", item = "medal_collect", object = "medal_use",
    event = "medal_explore"}
-- 2.94.0: pfQuest's discs (by Shagu, MIT - Licenses\pfQuest-MIT.txt; the files as Questie ships them,
-- Icons\slay_mono / loot_mono / object_mono): a grey disc with a dark picture, tinted with the quest's
-- colour. A choice of its own for the objective marks (map.markStyle = "disc"); the quest givers'
-- and turn-ins' symbols keep the look chosen for them.
local DISC_ART = {monster = "disc_slay", kill = "disc_slay", item = "disc_loot"}
function QM:MarkStyle()
    local map = self.db and self.db.profile and self.db.profile.map
    return (map and map.markStyle == "disc") and "disc" or "auto"
end

function QM:ObjectiveMarkArt(objType)
    local name
    if self:MarkStyle() == "disc" then
        name = DISC_ART[objType] or "disc_object"
    elseif self:SymbolStyle() == "medal" then
        return self:MedalArt(MEDAL_ART[objType] or "medal_use")
    else
        name = MARK_ART[objType] or "mark_gear"
    end
    return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil
end

-- One colour for each quest in the log, clearly apart; kept for as long as the
-- quest is in the log, so a mark does not change colour when another quest
-- comes or goes. Off (Settings > Map): white.
QM.MARK_COLORS = {
    {1.00, 0.25, 0.25},   -- red
    {0.20, 0.90, 1.00},   -- cyan
    {0.60, 1.00, 0.20},   -- lime
    {1.00, 0.35, 0.90},   -- magenta
    {1.00, 0.95, 0.20},   -- yellow
    {1.00, 0.58, 0.10},   -- orange
    {0.62, 0.45, 1.00},   -- violet
    {0.30, 0.55, 1.00},   -- blue
    {1.00, 1.00, 1.00},   -- white
    {0.20, 1.00, 0.65},   -- mint
    {1.00, 0.70, 0.80},   -- pink
    {0.80, 0.60, 0.35},   -- sand
}
function QM:QuestMarkColor(questId)
    local map = self.db and self.db.profile and self.db.profile.map
    if not map or map.questColors == false then return 1, 1, 1 end
    local assigned = map.markColors
    if type(assigned) ~= "table" then assigned = {} map.markColors = assigned end
    local index = assigned[questId]
    if not index then
        local used = {}
        for id, i in pairs(assigned) do
            if self.activeQuests and self.activeQuests[id] then used[i] = true end
        end
        for i = 1, #QM.MARK_COLORS do
            if not used[i] then index = i break end
        end
        index = index or ((questId or 0) % #QM.MARK_COLORS) + 1
        assigned[questId] = index
    end
    local c = QM.MARK_COLORS[index] or QM.MARK_COLORS[1]
    return c[1], c[2], c[3]
end

-- Colours of quests that are gone are free again (not before the log is read)
function QM:PruneMarkColors()
    local map = self.db and self.db.profile and self.db.profile.map
    local assigned = map and map.markColors
    if type(assigned) ~= "table" or not (self.activeQuests and next(self.activeQuests)) then return end
    for id in pairs(assigned) do
        if not self.activeQuests[id] then assigned[id] = nil end
    end
end

-- /qm mappins and the button in Settings > World map: what is on the map, and
-- why not what is not - per objective of every quest in the log: its kind,
-- how many places the database has, how many of them lie on the map being
-- shown, how many marks were drawn, and how the marks get onto the map
function QM:PrintMapPinReport()
    local P = "|cFF00FF00QuestMaster:|r "
    local map = WorldMapFrame
    local mapId = map and map.GetMapID and map:GetMapID() or nil
    local name = mapId and C_Map and C_Map.GetMapInfo and (C_Map.GetMapInfo(mapId) or {}).name or "?"
    local s = self.db.profile.map
    Say(P .. string.format("map %s (%s), world map pins %s, objectives %s, only tracked %s, near only %s, every place %s",
        tostring(mapId), tostring(name), tostring(s.enableWorldMap ~= false), tostring(s.showObjectivePins ~= false),
        tostring(s.onlyTrackedQuests == true), tostring(s.pinMaxDistance or 0), tostring(s.allSpawnPoints ~= false)))
    -- 2.80.0 (report: quest givers on the map, no objectives at all): every switch that
    -- leaves the objectives out while the quest givers stay
    do
        local inLog, drawnQuests = 0, 0
        for _ in pairs(self.activeQuests or {}) do inLog = inLog + 1 end
        local okList, list = pcall(self.MapQuests, self)
        for _ in pairs(okList and type(list) == "table" and list or {}) do drawnQuests = drawnQuests + 1 end
        local okStyle, style = pcall(self.GetObjectiveStyle, self)
        local poi = (self.HasGameObjectives and self:HasGameObjectives()) and tostring(GetCVar("questPOI")) or "none"
        local focus = self.FocusedQuest and self:FocusedQuest()
        Say(P .. string.format("objectives by %s (chosen %s, game switch %s), areas %s, turn-ins %s, quest givers %s | focus %s (others step aside %s) | quests in the log %d, drawn %d | waiting for the fight's end %s",
            tostring(okStyle and style or "?"), tostring(s.objectiveStyle), poi, tostring(s.showAreaBlobs ~= false),
            tostring(s.showTurnInPins ~= false), tostring(s.showAvailablePins ~= false), tostring(focus),
            tostring(s.focusOnly ~= false), inLog, drawnQuests, tostring(self.worldPinsAfterCombat == true)))
    end
    local how = "the library"
    if self.UseCanvasPins and self:UseCanvasPins() then
        how = self.libPinsBroken and "QuestMaster itself (the library showed none)" or "QuestMaster itself"
    end
    local status = ""
    if HBDPins and HBDPins.WorldMapStatus then
        local ok, ready, total, expected, shown = pcall(HBDPins.WorldMapStatus, HBDPins)
        if ok then status = string.format(" - library: provider on the map %s, %s icons, %s of this map, %s shown",
            tostring(ready), tostring(total), tostring(expected), tostring(shown)) end
    end
    Say(P .. "icons are placed by " .. how .. status)
    -- Does the game know the three mark pictures? Compared with an old icon that
    -- is there for certain: if that one has a file number and these have none,
    -- the files are not there (copy the folder again, restart the game)
    if _G.GetFileIDFromPath and QM.UI and QM.UI.Icon then
        local function known(name)
            local ok, id = pcall(_G.GetFileIDFromPath, QM.UI.Icon(name) or "")
            return ok and id and tostring(id) or "none"
        end
        Say(P .. string.format("picture files the game knows: go %s, axe %s, bag %s, gear %s",
            known("go"), known("mark_axe"), known("mark_bag"), known("mark_gear")))
    end
    Say(P .. "database: " .. ((_G.QMData and _G.QMData.hasForeverData) and "WoW Forever data (QuestieDB Forever)" or "Classic data (no Forever-only quests)"))

    -- Are the marks that were drawn really on the screen? Per kind of mark:
    -- shown by the game, visible (every parent shown too), and how many are
    -- see-through; then three of the objective marks, where they sit
    do
        local total, shownN, visibleN, faint = 0, 0, 0, 0
        for _, pin in ipairs(activeWorldPins) do
            total = total + 1
            if pin:IsShown() then shownN = shownN + 1 end
            if pin:IsVisible() then visibleN = visibleN + 1 end
            local alpha = pin.GetEffectiveAlpha and pin:GetEffectiveAlpha() or 1
            if type(alpha) == "number" and alpha < 0.05 then faint = faint + 1 end
        end
        Say(P .. string.format("marks in the list %d: shown %d, visible %d, see-through %d", total, shownN, visibleN, faint))
        local canvas = self.CanvasPins
        if canvas and canvas.Describe and self.UseCanvasPins and self:UseCanvasPins() then
            local ok, text = pcall(canvas.Describe, canvas)
            Say(P .. (ok and text or ("layer: " .. tostring(text))))
        end
        -- the three objective marks nearest to the player (the ones that were missing)
        local near = {}
        for _, pin in ipairs(activeWorldPins) do
            local d = pin.pinData
            if d and d.pinType == "objective" and (d.objectiveIndex or 0) > 0 then
                local yards = self.GetDistanceToPoint and self:GetDistanceToPoint(d.x, d.y, d.mapId)
                near[#near + 1] = {pin = pin, d = type(yards) == "number" and yards or math.huge}
            end
        end
        table.sort(near, function(l, r) return l.d < r.d end)
        for n = 1, math.min(3, #near) do
            local pin = near[n].pin
            local d = pin.pinData
            do
                local point, relative, relPoint, px, py = pin:GetPoint()
                Say(P .. string.format("  nearest %d (%.0f yards): quest %s objective %s at %.3f / %.3f - point %s %s, offset %.0f / %.0f, size %.0f, alpha %.2f, scale %.2f, level %d, strata %s, shown %s, visible %s",
                    n, near[n].d, tostring(d.questId), tostring(d.objectiveIndex), d.x or 0, d.y or 0, tostring(point), tostring(relPoint),
                    px or 0, py or 0, pin:GetWidth() or 0, pin:GetAlpha() or 0, pin:GetScale() or 0,
                    pin:GetFrameLevel() or 0, tostring(pin:GetFrameStrata()), tostring(pin:IsShown()), tostring(pin:IsVisible())))
            end
        end
    end

    local drawn = {}
    local others = {}
    for _, pin in ipairs(activeWorldPins) do
        local d = pin.pinData
        if d and d.pinType == "objective" then
            local key = tostring(d.questId) .. ":" .. tostring(d.objectiveIndex)
            drawn[key] = (drawn[key] or 0) + 1
        elseif d then
            others[d.pinType or "?"] = (others[d.pinType or "?"] or 0) + 1
        end
    end
    local kinds = {}
    for kind, n in pairs(others) do kinds[#kinds + 1] = kind .. " " .. n end
    table.sort(kinds)
    Say(P .. "other marks drawn: " .. (#kinds > 0 and table.concat(kinds, ", ") or "none"))

    local ids = {}
    for questId in pairs(self.activeQuests or {}) do ids[#ids + 1] = questId end
    table.sort(ids)
    for _, questId in ipairs(ids) do
        local quest = self.activeQuests[questId]
        local locs = self:GetQuestObjectiveLocationsFixed(questId)
        Say(string.format("  [%d] %s%s", questId, quest.title or "?", locs and "" or "  |cFFFF8800no places known|r"))
        for i, objective in ipairs(quest.objectives or {}) do
            local list = locs and locs[i]
            local here = 0
            for _, loc in ipairs(list or {}) do
                if loc.mapId == mapId then here = here + 1 end
            end
            local spread = list and self:ThinnedPlaces(list, mapId, QM.MARK_SPACING) or {}
            local replaced = self.ObjectiveReplacedByGame and self:ObjectiveReplacedByGame(questId, i)
            Say(string.format("      %d: %s%s - database %d places, %d on this map (%d after spreading), %d marks drawn%s",
                i, tostring(objective.type), objective.finished and " (done)" or "", list and #list or 0, here,
                #spread, drawn[questId .. ":" .. i] or 0,
                replaced and "  |cFFFF8800the game's own point stands in for the places|r" or ""))
        end
        if self.pinErrors and self.pinErrors[questId] then
            Say("      |cFFFF0000error:|r " .. self.pinErrors[questId])
        end
    end
end

-- The places of one objective on the map being shown, as Questie thins them
-- (QuestieQuest _DrawObjectiveIcons, objectiveFilterDistance = 2): the nearest
-- to the player first, and a place only where no mark of this objective is
-- within MARK_SPACING of it (percent of the map, the x distance counted 1.5
-- times). Without it hundreds of places on top of each other were one dark
-- smear; Questie's map is the same places, an even spread.
-- The icons on a continent (and on the world map), as Questie draws them (its "Hide Icons on
-- Continent Map", off by default): zoomed out, the places of every zone there count as on the
-- map. Where they go is the map library's part - every quest mark is given with flag 3, "this
-- zone, its continent and the world map" - here only which places are drawn. Settings > Map
-- turns it off (continentIcons): then only a zone's own map, as before 2.39.0.
-- On a continent or the world map QuestMaster's marks are an overview: a click
-- goes through them to the map - into the zone under it - and the tooltip stays
-- (2.45.0: the marks covered the zones and the map could not be clicked into).
-- Every mark placed says it again: the pins are pooled, the next may be a zone's.
function QM.PassMapClicks(pin, wide)
    if pin.SetMouseClickEnabled then
        pin:SetMouseClickEnabled(not wide)
        if pin.SetMouseMotionEnabled then pin:SetMouseMotionEnabled(true) end
    elseif pin.EnableMouse then
        pin:EnableMouse(not wide)
    end
    pin.passesClicks = wide and true or nil
end

-- On an overview map one mark per zone for an objective: the place of that
-- zone nearest the middle of its places (2.45.0: dozens per zone stacked into
-- a heap that hid the continent)
function QM.OnePlacePerZone(places)
    local byZone, order = {}, {}
    for _, place in ipairs(places or {}) do
        if place.mapId and place.x and place.y then
            local zone = byZone[place.mapId]
            if not zone then
                zone = {sx = 0, sy = 0, list = {}}
                byZone[place.mapId] = zone
                order[#order + 1] = place.mapId
            end
            zone.sx, zone.sy = zone.sx + place.x, zone.sy + place.y
            zone.list[#zone.list + 1] = place
        end
    end
    local out = {}
    for _, mapId in ipairs(order) do
        local zone = byZone[mapId]
        local cx, cy = zone.sx / #zone.list, zone.sy / #zone.list
        local best, bestD
        for _, place in ipairs(zone.list) do
            local d = (place.x - cx) ^ 2 + (place.y - cy) ^ 2
            if not bestD or d < bestD then best, bestD = place, d end
        end
        out[#out + 1] = best
    end
    return out
end

local wideMaps, underMaps = {}, {}
function QM:IsWideMap(mapId)
    if type(mapId) ~= "number" then return false end
    local known = wideMaps[mapId]
    if known ~= nil then return known end
    local types = Enum and Enum.UIMapType
    local info = types and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    local wide = info ~= nil and (info.mapType == types.Continent or info.mapType == types.World)
    wideMaps[mapId] = wide
    return wide
end

-- Is a place in placeMap drawn while shownMap is shown? Its own map always; a continent or the
-- world map when the place's zone lies on it (its parents, up to eight steps).
function QM:OnShownMap(placeMap, shownMap)
    if placeMap == shownMap then return true end
    if type(placeMap) ~= "number" or not self:IsWideMap(shownMap) then return false end
    local map = self.db and self.db.profile and self.db.profile.map
    if map and map.continentIcons == false then return false end
    local key = placeMap * 100000 + shownMap
    local known = underMaps[key]
    if known ~= nil then return known end
    local under, id = false, placeMap
    for _ = 1, 8 do
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        local parent = info and info.parentMapID
        if not parent or parent == 0 then break end
        if parent == shownMap then under = true break end
        id = parent
    end
    underMaps[key] = under
    return under
end

-- On a continent each zone is thinned on its own (its places are in its own coordinates) and
-- wider apart: a zone is a small part of the continent, the marks would lie on each other.
QM.CONTINENT_SPACING = 3
QM.MARK_SPACING = 2
function QM:ThinnedPlaces(places, mapId, spacing)
    local here = {}
    for _, loc in ipairs(places) do
        if (loc.mapId == mapId or (self.OnShownMap and self:OnShownMap(loc.mapId, mapId)))
                and self:PlaceWithinMapFilter(loc.x, loc.y, loc.mapId) then
            local yards = self.GetDistanceToPoint and self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
            here[#here + 1] = {loc = loc, d = type(yards) == "number" and yards or math.huge}
        end
    end
    table.sort(here, function(l, r) return l.d < r.d end)
    if self.IsWideMap and self:IsWideMap(mapId) then spacing = spacing * (self.CONTINENT_SPACING or 3) end
    local kept, placedIn = {}, {}
    local limit = spacing * spacing
    for _, entry in ipairs(here) do
        local x, y = entry.loc.x * 100, entry.loc.y * 100
        local placed = placedIn[entry.loc.mapId or 0]
        if not placed then placed = {} placedIn[entry.loc.mapId or 0] = placed end
        local free = true
        for _, other in ipairs(placed) do
            local dx, dy = (x - other[1]) * 1.5, y - other[2]
            if dx * dx + dy * dy < limit then free = false break end
        end
        if free then
            placed[#placed + 1] = {x, y}
            kept[#kept + 1] = entry.loc
        end
    end
    return kept
end

function QM:AddObjectivePinsForQuest(questId, quest, currentMapId, scale, alpha)
    local dbLocations = self:GetQuestObjectiveLocationsFixed(questId)
    if not dbLocations then return end

    local dbQuest = QM.DB and QM.DB:GetQuest(questId)

    for i, objective in ipairs(quest.objectives) do
        if not objective.finished then
            local locs = dbLocations[i]
            if locs then
                local shown = 0
                -- Every place the objective can be done, as Questie draws them.
                -- It was the first five of the list (not even the nearest);
                -- "Show every spawn point" (Settings > Map) off brings that back.
                local mapSettings = QM.db.profile.map
                -- (Questie stops at 1500 icons as well)
                local maxPins = (mapSettings.allSpawnPoints ~= false) and 1500
                    or (mapSettings.maxPinsPerObjective or 5)
                -- Every place, thinned as Questie does (see ThinnedPlaces); on a
                -- continent or the world map one per zone (QM.OnePlacePerZone)
                local wide = self.IsWideMap ~= nil and self:IsWideMap(currentMapId) or false
                if wide then
                    local drawn = {}
                    for _, loc in ipairs(locs) do
                        if loc.mapId == currentMapId or self:OnShownMap(loc.mapId, currentMapId) then drawn[#drawn + 1] = loc end
                    end
                    locs = QM.OnePlacePerZone and QM.OnePlacePerZone(drawn) or drawn
                elseif mapSettings.allSpawnPoints ~= false then
                    locs = self:ThinnedPlaces(locs, currentMapId, QM.MARK_SPACING)
                end
                -- Many places: smaller marks, so the map stays readable
                local here = 0
                for _, loc in ipairs(locs) do
                    if loc.mapId == currentMapId or self:OnShownMap(loc.mapId, currentMapId) then here = here + 1 end
                end
                -- Small, and without the dark disc: the marks have their own
                -- outline, and must not hide the map
                -- 2.94.0: pfQuest's discs instead of the medallion, at the medallion's size
                local discStyle = self:MarkStyle() == "disc"
                local medalStyle = self:SymbolStyle() == "medal" and not discStyle
                local round = medalStyle or discStyle
                local pinSize = round and 18 or 14
                if here > 60 then pinSize = round and 14 or 11 elseif here > 25 then pinSize = round and 16 or 12 end
                -- an overview: small
                if wide then pinSize = round and 13 or 10 end
                local markR, markG, markB = self:QuestMarkColor(questId)

                -- Check if this objective involves elite mobs
                local isElite, isRare = false, false
                if dbQuest and dbQuest.objectives then
                    for _, npcId in ipairs(self:QuestCreatureIds(dbQuest)) do
                        if self:IsNPCElite(npcId) then
                            isElite = true
                            break
                        end
                        if mapSettings.rareMarks ~= false and self:IsNPCRare(npcId) then isRare = true end
                    end
                end
                if isElite then isRare = false end

                for _, loc in ipairs(locs) do
                    if shown >= maxPins then break end
                    if (loc.mapId == currentMapId or self:OnShownMap(loc.mapId, currentMapId))
                            and self:PlaceWithinMapFilter(loc.x, loc.y, loc.mapId) then
                        local pin = self:GetWorldMapPin()
                        pin:SetSize(pinSize, pinSize)
                        -- its disc and glow follow the size (pooled pins change hands)
                        if pin.bg then pin.bg:SetSize(pinSize + 6, pinSize + 6) end
                        if pin.glow then pin.glow:SetSize(pinSize + 12, pinSize + 12) end
                        pin.pinData = {
                            questId = questId,
                            objectiveIndex = i,
                            x = loc.x,
                            y = loc.y,
                            mapId = loc.mapId,
                            title = quest.title,
                            description = objective.text,
                            progress = objective.current and objective.required and
                                string.format("%d/%d", objective.current, objective.required) or nil,
                            pinType = "objective",
                            isElite = isElite,
                            isRare = isRare,
                            markColor = {markR, markG, markB},
                        }

                        -- Set icon based on objective type: a drawing of QuestMaster's
                        -- own (a skull, a bundle, a book, a mill - Media\\Designs\\
                        -- cartographer). The marks were textures of the game
                        -- (a banker's symbol, an indicator dot): the skull was
                        -- there on WoW Forever and the others were not - only the
                        -- creature objectives showed, no item objective at all.
                        local objType = objective.type or ""
                        local art = self:ObjectiveMarkArt(objType)
                        pin.icon:SetTexCoord(0, 1, 0, 1)
                        if art and medalStyle and self:MedalArt("medal_ring") then
                            -- a medallion: its picture, and the quest's colour as the ring
                            ShowMedal(pin, art, self:MedalArt("medal_ring"), markR, markG, markB, false, pinSize)
                        elseif art then
                            HideRing(pin)
                            pin.icon:SetTexture(art)
                            pin.icon:SetVertexColor(markR, markG, markB, 1)
                            -- Behind the glyph a small dot in the quest's colour: all
                            -- but covered by it, and the only thing seen if the
                            -- game does not know the glyph's file (new files need a
                            -- restart of the game, a reload is not enough)
                            if pin.bg then
                                pin.bg:SetSize(pinSize * 0.6, pinSize * 0.6)
                                pin.bg:SetVertexColor(markR, markG, markB, 1)
                            end
                        elseif objType == "monster" or objType == "kill" then
                            pin.icon:SetTexture(ICON_OBJECTIVE_SKULL)
                            pin.icon:SetVertexColor(1, 0.3, 0.3, 1)
                        elseif objType == "item" then
                            pin.icon:SetTexture(ICON_OBJECTIVE_ITEM)
                            pin.icon:SetVertexColor(1, 1, 0.5, 1)
                        else
                            pin.icon:SetTexture(ICON_OBJECTIVE_DOT)
                            pin.icon:SetVertexColor(1, 1, 0, 1)
                        end

                        -- Show elite indicator
                        if isElite then
                            pin.elite:Show()
                        elseif isRare then
                            pin.rare:Show()
                        end

                        -- Settings > Map: a glow in the quest's colour behind the mark (Questie's alwaysGlowMap)
                        if mapSettings.markGlow and pin.glow then
                            pin.glow:SetSize(pinSize * 1.9, pinSize * 1.9)
                            pin.glow:SetVertexColor(markR, markG, markB, 1)
                            pin.restGlow = 0.55
                            pin.glow:SetAlpha(pin.restGlow)
                        end

                        pin:SetScale(scale)
                        pin:SetAlpha(self:FadeOverPlayer(alpha, loc.mapId, loc.x, loc.y))
                        if QM.PassMapClicks then QM.PassMapClicks(pin, wide) end

                        if HBDPins then
                            HBDPins:AddWorldMapIconMap("QuestMaster", pin, loc.mapId, loc.x, loc.y, 3)
                        end

                        pin:Show()
                        table.insert(activeWorldPins, pin)
                        shown = shown + 1
                    end
                end
            end
        end
    end
end

function QM:AddTurnInPinForQuest(questId, quest, currentMapId, scale, alpha)
    local turnInLocs = QM:GetQuestTurnInLocations(questId)
    if not turnInLocs then return end
    alpha = alpha or 1

    for _, loc in ipairs(turnInLocs) do
        if loc.mapId == currentMapId or self:OnShownMap(loc.mapId, currentMapId) then
            -- Add turn-in area blob (on the zone's own map: zoomed out it is the mark alone)
            if loc.mapId == currentMapId then
                local blob = self:GetAreaBlob()
                local color = AREA_COLORS.turnin
                blob.texture:SetVertexColor(color.r, color.g, color.b, color.a * alpha)
                blob.glow:SetVertexColor(color.r, color.g, color.b, 0.3 * alpha)
                blob:SetSize(60, 60)
                blob:SetScale(scale)
                blob:SetAlpha(alpha)
                if QM.UI.AnimationsOn() then blob.animGroup:Play() end

                if HBDPins then
                    HBDPins:AddWorldMapIconMap("QuestMasterArea", blob, loc.mapId, loc.x, loc.y, 1)
                end
                blob:Show()
                table.insert(activeAreaBlobs, blob)
            end

            -- Add turn-in pin
            local pin = self:GetWorldMapPin()
            pin:SetSize(PIN_SIZE_TURNIN, PIN_SIZE_TURNIN)
            pin.pinData = {
                questId = questId,
                objectiveIndex = 0,
                x = loc.x,
                y = loc.y,
                mapId = loc.mapId,
                title = quest.title,
                description = "Turn in quest",
                pinType = "turnin",
            }

            local medalAsk = self:MedalArt("medal_ask")
            local askArt = self:OwnSymbol("quest_ask")
            if medalAsk and self:MedalArt("medal_crest") then
                pin:SetSize(PIN_SIZE_TURNIN + 2, PIN_SIZE_TURNIN + 2)
                ShowMedal(pin, medalAsk, self:MedalArt("medal_crest"), 1, 0.82, 0.2, false, PIN_SIZE_TURNIN + 2)
            elseif askArt then
                ShowOwnSymbol(pin, askArt, 1, 0.82, 0.12, 1, PIN_SIZE_TURNIN)
            else
                ShowGameSymbol(pin, WOW_ASK)
            end

            -- smaller, and the clicks to the map, on an overview map (2.45.0)
            local wide = self.IsWideMap ~= nil and self:IsWideMap(currentMapId) or false
            pin:SetScale(scale * (wide and 0.85 or 1.2))
            pin:SetAlpha(self:FadeOverPlayer(alpha, loc.mapId, loc.x, loc.y))
            if QM.PassMapClicks then QM.PassMapClicks(pin, wide) end

            if HBDPins then
                HBDPins:AddWorldMapIconMap("QuestMaster", pin, loc.mapId, loc.x, loc.y, 3)
            end

            pin:Show()
            table.insert(activeWorldPins, pin)
            break
        end
    end
end

-- Scan NPC database for available quests on a given map (expensive, results are cached)
-- ============================================================================
-- Does a quest exist on this client?
-- ============================================================================
-- The database is Classic's. WoW Forever replaced part of the quests, so a
-- quest giver from the database may offer nothing there - and every such "!"
-- on the map and minimap was a quest that does not exist. Clients that can
-- be asked (C_QuestLog.RequestLoadQuestByID, answered by QUEST_DATA_LOAD_RESULT)
-- are asked once per quest; a quest is shown only once the client has said
-- it exists. Where the client cannot be asked, the database is trusted.

local questExistsFalse = {}       -- this session: the client said no
local questExistsAsked = {}
local existsFrame, existsRefreshPending

local function ExistsStore()
    local global = QM.db and QM.db.global
    if not global then return {} end
    -- Keyed by client build: a patch can add or remove quests
    local build = tostring(QM.buildVersion or "") .. "." .. tostring(QM.buildNumber or "")
    if not global.questExists or global.questExists.build ~= build then
        global.questExists = {build = build, quests = {}}
    end
    return global.questExists.quests
end

local function RefreshAfterAnswers()
    if existsRefreshPending then return end
    existsRefreshPending = true
    C_Timer.After(1, function()
        existsRefreshPending = false
        QM:InvalidateAvailableQuestCache()
        if QM.Guide and QM.Guide.InvalidateScan then
            QM.Guide:InvalidateScan()
            if QM.Guide.Rebuild then QM.Guide:Rebuild() end
        end
        if QM.UpdateMapPins then QM:UpdateMapPins() end
    end)
end

-- Asking is paced and retried. A map asks about every quest of its zone at
-- once - a hundred and more - and the client does not answer them all: an
-- unanswered question used to stay unanswered for the whole session, and the
-- quest's "!" never came. Now at most EXISTS_PER_TICK questions go out per
-- tick, a question without an answer after EXISTS_RETRY seconds is asked
-- again, and after EXISTS_TRIES unanswered tries the quest is shown: no
-- answer is not "no". (A "no" - QUEST_DATA_LOAD_RESULT with success false -
-- still hides it.)
local EXISTS_PER_TICK, EXISTS_TICK, EXISTS_RETRY, EXISTS_TRIES = 25, 0.3, 6, 3
local existsQueue, existsTicker = {}, nil

local function Now() return (GetTime and GetTime()) or 0 end

local function PumpExistsQueue()
    local sent = 0
    while sent < EXISTS_PER_TICK and #existsQueue > 0 do
        local questId = table.remove(existsQueue, 1)
        local asked = questExistsAsked[questId]
        if asked and not asked.answered then
            asked.at = Now()
            pcall(C_QuestLog.RequestLoadQuestByID, questId)
            sent = sent + 1
        end
    end
    if #existsQueue == 0 and existsTicker then
        existsTicker:Cancel()
        existsTicker = nil
        -- The answers that never come are noticed after the retry time
        if C_Timer and C_Timer.After then C_Timer.After(EXISTS_RETRY + 1, RefreshAfterAnswers) end
    end
end

local function QueueExists(questId)
    existsQueue[#existsQueue + 1] = questId
    if not existsTicker and C_Timer and C_Timer.NewTicker then
        existsTicker = C_Timer.NewTicker(EXISTS_TICK, PumpExistsQueue)
    elseif not C_Timer then
        PumpExistsQueue()
    end
end

-- true: it exists (or the client has not answered in a long time). false: the
-- client says it does not. nil: asked, no answer yet.
function QM:QuestExistsOnClient(questId)
    if not (C_QuestLog and C_QuestLog.RequestLoadQuestByID) then return true end
    local store = ExistsStore()
    if store[questId] then return true end
    if questExistsFalse[questId] then return false end
    if HaveQuestData then
        local ok, have = pcall(HaveQuestData, questId)
        if ok and have then store[questId] = true return true end
    end

    if not existsFrame and CreateFrame then
        existsFrame = CreateFrame("Frame")
        pcall(existsFrame.RegisterEvent, existsFrame, "QUEST_DATA_LOAD_RESULT")
        existsFrame:SetScript("OnEvent", function(_, _, id, success)
            local asked = type(id) == "number" and questExistsAsked[id]
            if not asked then return end
            asked.answered = true
            if success then
                ExistsStore()[id] = true
            else
                -- Not kept across sessions: a "no" could be a busy server
                questExistsFalse[id] = true
            end
            RefreshAfterAnswers()
        end)
    end

    local asked = questExistsAsked[questId]
    if not asked then
        questExistsAsked[questId] = {tries = 1, at = Now()}
        QueueExists(questId)
        return nil
    end
    -- Asked and not answered: again after a while, then believed
    if Now() - (asked.at or 0) >= EXISTS_RETRY then
        if asked.tries >= EXISTS_TRIES then return true end
        asked.tries = asked.tries + 1
        asked.at = Now()
        QueueExists(questId)
    end
    return nil
end

-- Every quest the player could pick up, with who gives it and where - the
-- level, race, class, faction and pre-quest rules of CanAcceptQuest. With
-- onlyMapId only that map is looked at. fn(entry) runs once per quest and map.
local function EachAcceptableQuest(self, onlyMapId, fn)
    -- Also the quests that are not yet available (set by ScanAvailableQuestsForMap)
    local includeLocked = self.scanIncludeLocked
    -- A quest the player hid (the guide's skip list) stays off the map
    local hideSkipped = QM.Guide ~= nil and QM.db ~= nil and QM.db.profile ~= nil
        and not (QM.db.profile.map and QM.db.profile.map.hideSkipped == false)
    local DB = QM.DB
    if not DB or not DB.npcData then return end

    local playerLevel = self.PlayerLevel and self:PlayerLevel() or UnitLevel("player")
    local playerFaction = UnitFactionGroup("player")
    -- Friendly to the player: a neutral Pandaren on the Wandering Isle (MoP)
    -- counted as Horde here; neutral, only who is friendly to both sides
    local function Friendly(friendly)
        if not friendly then return true end
        if playerFaction == "Alliance" then return friendly:find("A") ~= nil end
        if playerFaction == "Horde" then return friendly:find("H") ~= nil end
        return friendly:find("A") ~= nil and friendly:find("H") ~= nil
    end
    local playerRace = select(2, UnitRace("player"))
    local playerClass = select(2, UnitClass("player"))

    local seenOnMap = {}

    -- The quests one giver offers in one zone
    local function Offer(zoneId, coords, questStarts, npcId, objectId)
        local mapId = DB:GetZoneMapId(zoneId)
        if not (mapId and (not onlyMapId or mapId == onlyMapId
                or (self.scanWide and self:OnShownMap(mapId, onlyMapId)))) then return end
        -- the first place of a phase the character sees (MoP data: {x, y, phase})
        local first
        for _, c in ipairs(coords) do
            if c[1] and c[2] and (not DB.PhaseVisible or DB:PhaseVisible(c[3])) then first = c break end
        end
        if not first then return end
        local seen = seenOnMap[mapId]
        if not seen then seen = {} seenOnMap[mapId] = seen end
        for _, questId in ipairs(questStarts) do
            if not seen[questId] then
                local questData = DB.questData[questId]
                local available, lockReason = false, nil
                if questData and not self:IsQuestCompleted(questId) and not self:IsQuestActive(questId)
                    and not (self.IsQuestHidden and self:IsQuestHidden(questId))
                    and not (self.IsKnownNotOffered and self:IsKnownNotOffered(questId))
                    and not (hideSkipped and QM.Guide:IsSkipped(questId)) then
                    if self:CanAcceptQuest(questData, playerLevel, playerFaction, playerRace, playerClass) then
                        available = true
                    elseif includeLocked and self:QuestSuitsPlayer(questData, playerClass) then
                        -- Not yet: a higher level, or another quest first
                        lockReason = self:QuestLockReason(questData, playerLevel)
                        available = lockReason ~= nil
                    end
                end
                if available then
                    seen[questId] = true
                    local coord = first
                    local x, y = QM.DB:MapPoint(zoneId, coord[1], coord[2])
                    fn({
                        questId = questId,
                        x = x,
                        y = y,
                        mapId = mapId,
                        title = (DB.QuestTitle and DB:QuestTitle(questId, questData[DB.questKeys.name]))
                            or questData[DB.questKeys.name] or "Unknown Quest",
                        level = questData[DB.questKeys.questLevel] or 1,
                        npcId = npcId,         -- who gives it (the guide names them)
                        objectId = objectId,   -- or what: a WANTED poster, a book
                        locked = lockReason and true or nil,   -- not yet available
                        lockReason = lockReason,
                    })
                end
            end
        end
    end

    for npcId, npcData in pairs(DB.npcData) do
        local questStarts = npcData[DB.npcKeys.questStarts]
        if questStarts then
            -- a fix for this client, the Darkmoon Faire's place this month, else the database's
            local spawns = npcData[DB.npcKeys.spawns]
            if DB.NpcSpawns then spawns = DB:NpcSpawns(npcId, spawns) end
            local friendly = npcData[DB.npcKeys.friendlyToFaction]

            -- An NPC that is not in the game offers nothing
            local gone = DB.blacklist and DB.blacklist.npcs[npcId]
            if spawns and not gone and Friendly(friendly) then
                for zoneId, coords in pairs(spawns) do Offer(zoneId, coords, questStarts, npcId, nil) end
            end
        end
    end

    -- Objects start quests too - WANTED posters, books, graves - and were
    -- never looked at: no "!" on the map, no pickup step in the guide (Questie
    -- counts them as quest givers like NPCs)
    local objectKeys = DB.objectKeys
    if DB.objectData and objectKeys and objectKeys.questStarts and objectKeys.spawns then
        for objectId, objectData in pairs(DB.objectData) do
            local questStarts = objectData[objectKeys.questStarts]
            local spawns = questStarts and objectData[objectKeys.spawns]
            if type(spawns) == "table" then
                for zoneId, coords in pairs(spawns) do Offer(zoneId, coords, questStarts, nil, objectId) end
            end
        end
    end
end

-- wide: a continent (or the world map) takes in the zones on it (the world map's icons; the
-- guide and the minimap ask about one map only)
function QM:ScanAvailableQuestsForMap(currentMapId, includeLocked, wide)
    local results = {}
    self.scanIncludeLocked = includeLocked and true or nil
    self.scanWide = wide and true or nil
    EachAcceptableQuest(self, currentMapId, function(entry)
        if self:QuestExistsOnClient(entry.questId) == true then
            results[#results + 1] = entry
        end
    end)
    self.scanIncludeLocked = nil
    self.scanWide = nil
    return results
end

-- Every map at once, for the guide's "next zone". Whether each quest exists on
-- this client is left to the caller: asking about a whole continent at once
-- would send the server hundreds of requests for zones nobody looks at.
function QM:ScanAvailableQuestsByMap()
    local byMap = {}
    EachAcceptableQuest(self, nil, function(entry)
        local list = byMap[entry.mapId]
        if not list then list = {} byMap[entry.mapId] = list end
        list[#list + 1] = entry
    end)
    return byMap
end

function QM:InvalidateAvailableQuestCache()
    wipe(availableQuestCache)
    wipe(availableQuestCacheTime)
end

-- 3.27.0 (Questie 12.15): a hand-in can complete other quests with it - the other versions of
-- "Call of Earth" (1517) - and the game marks those a moment later, mostly within a second
-- (Questie counted 181,671 hand-ins on WoW Forever). The quest offers worked out at the
-- hand-in itself still had them: they are worked out again a second later, once per burst.
QM.TURNIN_RECHECK = 1
function QM:RecheckAfterTurnIn()
    if self._turnInRecheck or not (C_Timer and C_Timer.After) then return end
    self._turnInRecheck = true
    C_Timer.After(self.TURNIN_RECHECK, function()
        QM._turnInRecheck = nil
        QM:InvalidateAvailableQuestCache()
        if QM.Guide and QM.Guide.InvalidateScan then
            QM.Guide:InvalidateScan()
            if QM.Guide.Rebuild then QM.Guide:Rebuild() end
        end
        if QM.UpdateMapPins then QM:UpdateMapPins() end
    end)
end

local AVAILABLE_PIN_BUDGET_MS = 10   -- 3.22.1: placed per frame at most, then on in the next

-- list, from, generation: the rest of a drawing begun a frame earlier (3.22.1)
function QM:AddAvailableQuestPins(currentMapId, scale, alpha, list, from, generation)
    if list then return self:PlaceAvailableQuestPins(currentMapId, scale, alpha, list, from, generation) end
    -- Use cached scan results to avoid iterating all NPCs every update
    local now = GetTime()
    -- With "quests I cannot take yet" on, those are in the list too (and in
    -- a cache entry of their own)
    local withLocked = QM.db.profile.map.showLockedQuests == true
    local cacheKey = withLocked and (tostring(currentMapId) .. "L") or currentMapId
    -- 3.29.0: the quests an item starts (Modules\\ItemStarters.lua), on a zone's map only - in a
    -- cache entry of their own, the minimap reads the plain one
    local withItems = self.ItemStarters and self.ItemStarters:Enabled() and not self:IsWideMap(currentMapId)
    if withItems then cacheKey = tostring(cacheKey) .. "I" end
    local cached = availableQuestCache[cacheKey]
    if not cached or not availableQuestCacheTime[cacheKey]
       or (now - availableQuestCacheTime[cacheKey]) > AVAILABLE_QUEST_CACHE_TTL then
        cached = self:ScanAvailableQuestsForMap(currentMapId, withLocked, self:IsWideMap(currentMapId))
        if withItems then
            local ok, more = pcall(self.ItemStarters.ForMap, self.ItemStarters, currentMapId)
            for _, entry in ipairs(ok and more or {}) do cached[#cached + 1] = entry end
        end
        availableQuestCache[cacheKey] = cached
        availableQuestCacheTime[cacheKey] = now
    end
    return self:PlaceAvailableQuestPins(currentMapId, scale, alpha, cached)
end

function QM:PlaceAvailableQuestPins(currentMapId, scale, alpha, cached, from, generation)
    -- 3.22.1: many givers (a continent) are placed a part at a time, the rest a frame later -
    -- all at once ran past WoW Forever's time limit for a script. A newer drawing of the map
    -- (worldPinGeneration) ends the older one's rest.
    local first = from or 1
    local gen = generation or self.worldPinGeneration or 0
    local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
    local started = clock and clock()
    for i = first, #cached do
        if started and i > first and (clock() - started) > AVAILABLE_PIN_BUDGET_MS and C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if (QM.worldPinGeneration or 0) ~= gen then return end
                QM:AddAvailableQuestPins(currentMapId, scale, alpha, cached, i, gen)
            end)
            return
        end
        local data = cached[i]
        -- Re-check dynamic state (quest may have been accepted since cache)
        if not self:IsQuestCompleted(data.questId) and not self:IsQuestActive(data.questId)
                and not self:HiddenUnexplored(data.mapId, data.x, data.y) and not self:GiverKindHidden(data.questId) then
            local pin = self:GetWorldMapPin()
            pin:SetSize(PIN_SIZE_AVAILABLE, PIN_SIZE_AVAILABLE)
            pin.pinData = {
                questId = data.questId,
                x = data.x,
                y = data.y,
                mapId = data.mapId,
                title = data.title,
                level = data.level,
                pinType = "available",
                lockReason = data.lockReason,
                starter = data.starter,     -- 3.29.0: an item starts it
            }

            -- Daily, weekly and repeatable quests: a blue "!", as the game draws them
            local repeats = self:GetQuestRepeat(data.questId) ~= nil
            local bangArt = self:OwnSymbol("quest_bang")
            local medalBang = self:MedalArt("medal_bang")
            if medalBang and repeats and not data.locked then
                medalBang = self.UI.Icon("atlas_daily") or medalBang
            end
            -- 3.29.0: an item starts it - a bag instead of the "!", in the look chosen
            if data.starter then
                if medalBang then medalBang = self:MedalArt("medal_collect") or medalBang
                else bangArt = (QM.UI and QM.UI.Icon and QM.UI.Icon("mark_bag")) or bangArt end
            end
            if medalBang and self:MedalArt("medal_crest") then
                -- a medallion: the "!" on its disc, the ring gold, blue (repeats) or grey (not yet)
                local r, g, b = 1, 0.82, 0.2
                local lockedGrey = true
                if data.locked then
                    local lr, lg, lb, grey = self:LockedColour(data.lockReason)
                    r, g, b, lockedGrey = lr, lg, lb, grey
                elseif repeats then r, g, b = 0.35, 0.65, 1 end
                pin:SetSize(PIN_SIZE_AVAILABLE + 2, PIN_SIZE_AVAILABLE + 2)
                ShowMedal(pin, medalBang, self:MedalArt("medal_crest"), r, g, b, data.locked and lockedGrey, PIN_SIZE_AVAILABLE + 2)
            elseif bangArt then
                local r, g, b, a = GiverColour(data.locked, repeats)
                if data.locked then r, g, b = self:LockedColour(data.lockReason) end
                ShowOwnSymbol(pin, bangArt, r, g, b, a, PIN_SIZE_AVAILABLE)
            else
                -- the game's own "!": gold, blue for what repeats, grey for not yet
                local lr, lg, lb, lgrey = self:LockedColour(data.lockReason)
                ShowGameSymbol(pin, repeats and WOW_BANG_DAILY or WOW_BANG, data.locked, (not lgrey) and lr or nil, lg, lb)
            end
            pin.pinData.repeatText = self:QuestRepeatText(data.questId)

            -- smaller, and the clicks to the map, on an overview map (2.45.0)
            local wide = self.IsWideMap ~= nil and self:IsWideMap(currentMapId) or false
            pin:SetScale(scale * (wide and 0.75 or 1.1))
            pin:SetAlpha(self:FadeOverPlayer(alpha, data.mapId, data.x, data.y))
            if QM.PassMapClicks then QM.PassMapClicks(pin, wide) end

            if HBDPins then
                HBDPins:AddWorldMapIconMap("QuestMaster", pin, data.mapId, data.x, data.y, 3)
            end

            pin:Show()
            table.insert(activeWorldPins, pin)
        end
    end
    if from and self.currentWaypoint then self:RefreshWorldFocus() end
end

-- ============================================================================
-- Fixed Quest Objective Location Retrieval
-- ============================================================================

-- Cache invalidation function (call when quest objectives change)
function QM:InvalidateQuestLocationCache(questId)
    if questId then
        questLocationCache[questId] = nil
        questLocationCacheTime[questId] = nil
    else
        -- Clear entire cache
        wipe(questLocationCache)
        wipe(questLocationCacheTime)
    end
end

-- The quest log's line a creature ("npc"), object or item of the database
-- counts for, as the map has it - or nil when nothing is known
function QM:ObjectiveLineOf(questId, kind, id)
    if not (questId and id) then return nil end
    if self.GetQuestObjectiveLocationsFixed then pcall(self.GetQuestObjectiveLocationsFixed, self, questId) end
    local owners = self.objectiveOwners and self.objectiveOwners[questId]
    return owners and owners[kind] and owners[kind][id] or nil
end

function QM:GetQuestObjectiveLocationsFixed(questId)
    if not questId then return nil end
    if not self.databaseReady then return nil end

    local quest = self.activeQuests and self.activeQuests[questId]
    if not quest then return nil end

    -- Check cache first (valid for 30 seconds)
    local now = GetTime()
    if questLocationCache[questId] and questLocationCacheTime[questId] then
        if now - questLocationCacheTime[questId] < 30 then
            return questLocationCache[questId]
        end
    end

    local dbQuest = QM.DB and QM.DB:GetQuest(questId)
    if not dbQuest then
        local result = QM.DB and QM.DB:GetQuestObjectiveLocations(questId)
        -- Not in the bundled database at all - a quest the client invented
        -- (WoW Forever's own quest lines). Whatever the client told us about it
        -- is all there is, so use that rather than giving up. An empty table
        -- is no answer either: it kept the learned places from being used
        -- (QuestMasterCompanion by SushiCode).
        if (type(result) ~= "table" or next(result) == nil) and QM.Discovery then
            result = QM.Discovery:GetObjectiveLocations(questId, quest.objectives and #quest.objectives or 1)
        end
        questLocationCache[questId] = result
        questLocationCacheTime[questId] = now
        return result
    end

    local locations = {}
    local dbObjectives = dbQuest.objectives

    local allCreatureSpawns = {}
    local allObjectSpawns = {}
    local allItemSpawns = {}

    if dbObjectives then
        if dbObjectives[1] then
            for _, obj in ipairs(dbObjectives[1]) do
                local creatureId = obj[1]
                if creatureId then
                    local spawns = QM.DB:GetNPCSpawnLocations(creatureId)
                    if spawns and #spawns > 0 then
                        table.insert(allCreatureSpawns, {spawns = spawns, used = false, id = creatureId})
                    end
                end
            end
        end

        -- Kill credit (the database's fifth list, from Questie): one line in
        -- the game that several creatures count for - "Kodo Roundup",
        -- "Pyrewood Ambush" and 290 more had no places and no arrow at all.
        -- One entry with the places of every one of them.
        if dbObjectives[5] then
            for _, credit in ipairs(dbObjectives[5]) do
                local ids = type(credit) == "table" and credit[1]
                if type(ids) == "table" then
                    local merged = {}
                    for _, creatureId in ipairs(ids) do
                        for _, loc in ipairs(QM.DB:GetNPCSpawnLocations(creatureId) or {}) do
                            merged[#merged + 1] = loc
                        end
                    end
                    if #merged > 0 then
                        table.insert(allCreatureSpawns, {spawns = merged, used = false,
                            id = credit[2] or ids[1], ids = ids, text = credit[3]})
                    end
                end
            end
        end

        if dbObjectives[2] then
            for _, obj in ipairs(dbObjectives[2]) do
                local objectId = obj[1]
                if objectId then
                    local spawns = QM.DB:GetObjectSpawnLocations(objectId)
                    if spawns and #spawns > 0 then
                        table.insert(allObjectSpawns, {spawns = spawns, used = false, id = objectId})
                    end
                end
            end
        end

        if dbObjectives[3] then
            for _, obj in ipairs(dbObjectives[3]) do
                local itemId = obj[1]
                if itemId then
                    local spawns = QM.DB:GetItemSourceLocations(itemId)
                    if spawns and #spawns > 0 then
                        table.insert(allItemSpawns, {spawns = spawns, used = false, id = itemId})
                    end
                end
            end
        end
    end

    -- The names the database has for an entry: the client's language and
    -- English, and the kill credit's own line
    local getters = {monster = QM.DB.GetNPC, object = QM.DB.GetObject, item = QM.DB.GetItem}
    local function Names(entry, kind)
        if entry.names then return entry.names end
        local names = {}
        if type(entry.text) == "string" then names[#names + 1] = entry.text end
        local getter = getters[kind]
        if getter then
            for _, id in ipairs(entry.ids or {entry.id}) do
                local ok, data = pcall(getter, QM.DB, id)
                if ok and type(data) == "table" then
                    if type(data.name) == "string" then names[#names + 1] = data.name end
                    if type(data.englishName) == "string" then names[#names + 1] = data.englishName end
                end
            end
        end
        entry.names = names
        return names
    end
    -- The entry the objective's line names ("Kobold Laborer slain: 0/12"),
    -- the longest name that fits ("Large Crag Boar" before "Crag Boar")
    local function ByName(entries, kind, text)
        if type(text) ~= "string" or text == "" then return nil end
        local line = text:lower()
        local best, bestLength
        for _, entry in ipairs(entries) do
            if not entry.used and entry.spawns and #entry.spawns > 0 then
                for _, name in ipairs(Names(entry, kind)) do
                    if #name >= 3 and (not bestLength or #name > bestLength)
                        and line:find(name:lower(), 1, true) then
                        best, bestLength = entry, #name
                    end
                end
            end
        end
        return best
    end
    -- First the lines that name their creature, object or item: the
    -- database lists them in its own order, not the quest log's, and two
    -- lines of one kind got each other's places
    local LISTS = {monster = allCreatureSpawns, kill = allCreatureSpawns,
        object = allObjectSpawns, item = allItemSpawns}
    for i, gameObj in ipairs(quest.objectives) do
        local objType = gameObj.type
        local list = LISTS[objType]
        local entry = list and ByName(list, objType == "kill" and "monster" or objType, gameObj.text)
        if entry then
            locations[i] = entry.spawns
            entry.used = true
            entry.line = i
        end
    end

    local lastOfKind = {}
    for i, gameObj in ipairs(quest.objectives) do
        local objType = gameObj.type
        local kind = (objType == "kill") and "monster" or objType
        if kind then lastOfKind[kind] = i end

        if locations[i] then
            -- named above
        elseif objType == "monster" or objType == "kill" then
            for _, entry in ipairs(allCreatureSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        elseif objType == "object" then
            for _, entry in ipairs(allObjectSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        elseif objType == "item" then
            for _, entry in ipairs(allItemSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        end

        -- Fallbacks
        if not locations[i] or #locations[i] == 0 then
            for _, entry in ipairs(allItemSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        end

        if not locations[i] or #locations[i] == 0 then
            for _, entry in ipairs(allCreatureSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        end

        if not locations[i] or #locations[i] == 0 then
            for _, entry in ipairs(allObjectSpawns) do
                if not entry.used and entry.spawns and #entry.spawns > 0 then
                    locations[i] = entry.spawns
                    entry.used = true
                    entry.line = i
                    break
                end
            end
        end
    end

    -- The game lists "Scarlet Crusader slain" once, the database lists every
    -- creature that counts for it (Questie: the objective's kill credits,
    -- item sources...). Only the first got its places; what is left over of a
    -- kind goes to the last objective of that kind, whose places are then
    -- the union of them all.
    local function addLeftovers(entries, kind)
        local target = lastOfKind[kind]
        if not target or not locations[target] then return end
        local merged
        for _, entry in ipairs(entries) do
            if not entry.used and entry.spawns and #entry.spawns > 0 then
                if not merged then
                    merged = {}
                    for _, loc in ipairs(locations[target]) do merged[#merged + 1] = loc end
                end
                for _, loc in ipairs(entry.spawns) do merged[#merged + 1] = loc end
                entry.used = true
                entry.line = target
            end
        end
        if merged then locations[target] = merged end
    end
    addLeftovers(allCreatureSpawns, "monster")
    addLeftovers(allObjectSpawns, "object")
    addLeftovers(allItemSpawns, "item")

    -- Which line each creature, object and item went to: the nameplates and
    -- the tooltips count the line the map shows (they took the database's
    -- order and could show another line's count)
    local owners = {npc = {}, object = {}, item = {}}
    for kind, list in pairs({npc = allCreatureSpawns, object = allObjectSpawns, item = allItemSpawns}) do
        for _, entry in ipairs(list) do
            if entry.line then
                for _, id in ipairs(entry.ids or {entry.id}) do owners[kind][id] = entry.line end
            end
        end
    end
    QM.objectiveOwners = QM.objectiveOwners or {}
    QM.objectiveOwners[questId] = owners

    -- Check triggerEnd
    if dbQuest.triggerEnd and dbQuest.triggerEnd[2] then
        local triggerLocs = {}
        for zoneId, coords in pairs(dbQuest.triggerEnd[2]) do
            local mapId = QM.DB:GetZoneMapId(zoneId)
            if mapId and coords then
                for _, coord in ipairs(coords) do
                    if coord[1] and coord[2] then
                        table.insert(triggerLocs, {x = (QM.DB:MapPoint(zoneId, coord[1], coord[2])), y = select(2, QM.DB:MapPoint(zoneId, coord[1], coord[2])), mapId = mapId})
                    end
                end
            end
        end
        if #triggerLocs > 0 then
            for i = 1, #quest.objectives do
                if not locations[i] or #locations[i] == 0 then
                    locations[i] = triggerLocs
                end
            end
        end
    end

    -- Check extraObjectives
    if dbQuest.extraObjectives then
        for _, extra in ipairs(dbQuest.extraObjectives) do
            if extra[1] then
                local extraLocs = {}
                for zoneId, coords in pairs(extra[1]) do
                    local mapId = QM.DB:GetZoneMapId(zoneId)
                    if mapId and coords then
                        for _, coord in ipairs(coords) do
                            if coord[1] and coord[2] then
                                table.insert(extraLocs, {x = (QM.DB:MapPoint(zoneId, coord[1], coord[2])), y = select(2, QM.DB:MapPoint(zoneId, coord[1], coord[2])), mapId = mapId})
                            end
                        end
                    end
                end
                if #extraLocs > 0 then
                    for i = 1, #quest.objectives do
                        if not locations[i] or #locations[i] == 0 then
                            locations[i] = extraLocs
                            break
                        end
                    end
                end
            end
        end
    end

    local hasAnyLocations = false
    for i = 1, #quest.objectives do
        if locations[i] and #locations[i] > 0 then
            hasAnyLocations = true
            break
        end
    end

    -- 2.74.1: no place for any objective is no place - not the quest giver's.
    -- The giver's place used to stand in for them: the arrow, the marker and
    -- the map sent the player back to the giver as "the objective" (Mazz_0690,
    -- "Snowbound": the snow is at the gate to Dun Morogh, the arrow pointed at
    -- Thelsamar). Questie shows nothing there either. What the game says
    -- (ReconcileObjectiveWithBlizzard) and what it told before (Discovery,
    -- below) still count.

    -- The database knows the quest but not where to go (changed objectives on a
    -- custom client, for instance). Anything the client itself reported wins
    -- over showing nothing.
    if not hasAnyLocations and QM.Discovery then
        local learned = QM.Discovery:GetObjectiveLocations(questId, #quest.objectives)
        if learned then
            for i = 1, #quest.objectives do
                if (not locations[i] or #locations[i] == 0) and learned[i] then
                    locations[i] = learned[i]
                end
            end
        end
    end

    -- Cache the result
    questLocationCache[questId] = locations
    questLocationCacheTime[questId] = now

    return locations
end

-- ============================================================================
-- Where the game itself says a quest leads
-- ============================================================================
-- The database comes from Classic Era; on WoW Forever a quest's place can
-- differ (the quest moved, its giver or creatures did). The game knows:
-- C_QuestLog.GetNextWaypoint gives the place of the quest's next step - the
-- open objective, or the hand-in once it is ready. Where the database has
-- one of its places near that point it stays as it is (nearest first among
-- its places); where it has none within a few hundred yards, it is out of
-- date for this quest and the game's point stands in for it. Found by
-- SushiCode on the Forever beta (QuestMasterCompanion, MIT), who gives the
-- game's point precedence everywhere; here only where the database
-- disagrees, so a quest with many spawns still goes to the nearest.
QM.BLIZZARD_DISAGREES = 300     -- yards: further from every place of ours than this (an objective's area)
-- A hand-in and a quest giver are one NPC, which the game's marker sits on: a place of ours that
-- far from it is wrong (SilentCipherX: "dead end and bad pins to quest givers and hand-ins" on the
-- Forever beta, where the database is from another version of the game)
QM.GAME_MARKER_DISAGREES = 60   -- yards

-- Settings > Map > "Follow the game's own markers"
function QM:FollowsGameMarkers()
    local map = self.db and self.db.profile and self.db.profile.map
    return not (map and map.followGameMarkers == false)
end
local BLIZZARD_POINT_HOLD = 5   -- seconds the game's answer is kept
local blizzardPoints = {}
local reconciled = {}

local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    if type(value) ~= "number" then return nil end
    return value
end

-- The game's next point for the quest, or nil
function QM:BlizzardQuestPoint(questId)
    if not (self.QL and self.QL.discovery and self.QL.discovery["C_QuestLog.GetNextWaypoint"]) then return nil end
    if type(questId) ~= "number" then return nil end
    local now = GetTime()
    local held = blizzardPoints[questId]
    if held and now - held.at < BLIZZARD_POINT_HOLD then return held.point end
    local ok, mapId, x, y = pcall(C_QuestLog.GetNextWaypoint, questId)
    local point
    if ok then
        mapId, x, y = Plain(mapId), Plain(x), Plain(y)
        if mapId and mapId > 0 and x and y and x > 0 and x < 1 and y > 0 and y < 1 then
            point = {x = x, y = y, mapId = mapId, fromBlizzard = true}
        end
    end
    blizzardPoints[questId] = {at = now, point = point}
    return point
end

-- How far apart two places are, in yards: nil when that cannot be told (no
-- map data), math.huge for another continent
function QM:YardsBetweenPlaces(a, b)
    local hbd = self.HBD
    if not (hbd and a and b and a.x and b.x) then return nil end
    local ax, ay, ai = hbd:GetWorldCoordinatesFromZone(a.x, a.y, a.mapId)
    local bx, by, bi = hbd:GetWorldCoordinatesFromZone(b.x, b.y, b.mapId)
    if not (ax and bx) then return nil end
    if ai ~= bi then return math.huge end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- Does any of our places lie near the game's point? Unknown counts as yes:
-- without the data to tell, ours stays.
function QM:PlacesAgreeWith(places, live, limit)
    limit = limit or self.BLIZZARD_DISAGREES
    for _, place in ipairs(places or {}) do
        local yards = self:YardsBetweenPlaces(place, live)
        if yards == nil or yards <= limit then return true end
    end
    return false
end

-- The objective locations, with the game's point in place of ours where
-- ours is out of date for the open objective
function QM:ReconcileObjectiveWithBlizzard(questId, locations)
    local quest = self.activeQuests and self.activeQuests[questId]
    if not quest or quest.isComplete == 1 or quest.isComplete == true or quest.isComplete == -1
        or quest.isFailed then return locations end
    local index
    for i, objective in ipairs(quest.objectives or {}) do
        if not objective.finished then index = i break end
    end
    if not index then return locations end
    local live = self:BlizzardQuestPoint(questId)
    if not live then return locations end
    if self:PlacesAgreeWith(locations and locations[index], live) then return locations end

    local held = reconciled[questId]
    if held and held.base == locations and held.index == index and held.x == live.x and held.y == live.y
        and held.mapId == live.mapId then
        return held.result
    end
    local merged = {}
    for i, list in pairs(locations or {}) do merged[i] = list end
    merged[index] = {live}
    reconciled[questId] = {base = locations, index = index, x = live.x, y = live.y, mapId = live.mapId, result = merged}
    return merged
end

-- Has the game's own point taken the place of the database's places for this
-- objective (the map icon check says so)
function QM:ObjectiveReplacedByGame(questId, index)
    local held = reconciled[questId]
    return held ~= nil and held.index == index
end

local RawObjectiveLocations = QM.GetQuestObjectiveLocationsFixed
function QM:GetQuestObjectiveLocationsFixed(questId)
    return self:ReconcileObjectiveWithBlizzard(questId, RawObjectiveLocations(self, questId))
end

-- ============================================================================
-- Helper Functions
-- ============================================================================

-- Defined in QuestMaster.lua (with the window after a hand-in); this copy replaced it at load and
-- is kept only for code that runs this file alone
if not QM.IsQuestCompleted then
    function QM:IsQuestCompleted(questId)
        if type(questId) ~= "number" or questId <= 0 then return false end
        local check = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
        if not check then return false end
        local ok, done = pcall(check, questId)
        return ok and done == true
    end
end

function QM:IsQuestActive(questId)
    return self.activeQuests and self.activeQuests[questId] ~= nil
end

-- Is a quest of this name in the log? Compared with the title the log shows
-- and with the database's name for each quest there (the same language as
-- the name asked about), ignoring case.
function QM:HasQuestNamed(name)
    if type(name) ~= "string" or name == "" then return false end
    name = name:lower()
    local DB = QM.DB
    local nameKey = DB and DB.questKeys and DB.questKeys.name
    for questId, quest in pairs(self.activeQuests or {}) do
        if type(quest.title) == "string" and quest.title:lower() == name then return true end
        local raw = nameKey and DB.questData and DB.questData[questId]
        local dbName = raw and raw[nameKey]
        if type(dbName) == "string" and dbName:lower() == name then return true end
    end
    return false
end

-- ============================================================================
-- Minimap Pins
-- ============================================================================

-- Match the world map while respecting explicit game and disc styles.
function QM:PaintMiniObjective(pin, questId, kind)
    local disc = self:MarkStyle() == "disc"
    local style = self:SymbolStyle()
    local astral = self.UI.IsAstral() and style ~= "wow"
    local art = (disc or astral) and self:ObjectiveMarkArt(kind)
    if art then
        local r, g, b = self:QuestMarkColor(questId)
        if not disc and style == "medal" then
            local size = MINIMAP_PIN_SIZE + 5
            pin:SetSize(size, size)
            ShowMedal(pin, art, self:MedalArt("medal_ring"), r, g, b, false, size)
        else
            ShowOwnSymbol(pin, art, r, g, b, 1)
        end
    elseif kind == "monster" or kind == "kill" then
        ShowGameSymbol(pin, ICON_OBJECTIVE_SKULL)
        pin.icon:SetVertexColor(1, 0.3, 0.3, 1)
    else
        ShowGameSymbol(pin, ICON_OBJECTIVE_DOT)
        pin.icon:SetVertexColor(1, 1, 0, 1)
    end
end

-- Keep animation cost independent of the number of nearby spawns.
function QM:RefreshMapMotion()
    local moving = self.UI.AnimationsOn()
    for _, blob in ipairs(activeAreaBlobs) do
        if not moving then blob.animGroup:Stop()
        elseif not blob.animGroup:IsPlaying() then blob.animGroup:Play() end
    end
    self:RefreshMinimapFocus()
    self:RefreshWorldFocus()
end

function QM:UpdateMinimapPins()
    -- Services close by (Townsfolk.lua) follow the same minimap switch
    if QM.Townsfolk then QM.Townsfolk:UpdateMinimap() end
    if not QM.db.profile.map.enableMinimap then
        self:ClearMinimapPins()
        return
    end

    for _, pin in ipairs(activeMinimapPins) do
        self:ReleaseMinimapPin(pin)
    end
    wipe(activeMinimapPins)

    local scale = (QM.db.profile.map.pinScale or 1) * 0.7
    local alpha = QM.db.profile.map.pinAlpha or 1
    -- Only the quest the arrow points to sticks to the rim when it is out of
    -- range. Every objective, turn-in and quest giver used to, and the rim
    -- turned into a ring of icons for things nowhere near.
    local floatOnEdge = QM.db.profile.map.minimapEdge ~= false
    local wp = self.currentWaypoint
    local target = wp and wp.questId

    -- The game's own objectives chosen: QuestMaster's step aside here too
    local ownQuests = self:ShowsOwnObjectives() and self:MapQuests() or {}
    for questId, quest in pairs(ownQuests) do
        if not quest.isComplete then
            local dbLocations = self:GetQuestObjectiveLocationsFixed(questId)
            if dbLocations then
                for i, objective in ipairs(quest.objectives) do
                    if not objective.finished and dbLocations[i] then
                        local closestLoc, closestDist = nil, math.huge

                        local selected = target == questId and (not wp.objectiveIndex or wp.objectiveIndex == i)
                        -- Match the world map even for rounded waypoint coordinates.
                        -- Fall back to the nearest spawn to the player outside that zone.
                        local bestTarget
                        for _, loc in ipairs(dbLocations[i]) do
                            local delta = selected and TargetDistanceSquared(wp, loc)
                            if delta and (not bestTarget or delta < bestTarget) then
                                bestTarget, closestLoc = delta, loc
                                if delta == 0 then break end
                            elseif not bestTarget then
                                local dist = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                                if dist and dist < closestDist then
                                    closestDist, closestLoc = dist, loc
                                end
                            end
                        end

                        if closestLoc and self:PlaceWithinMapFilter(closestLoc.x, closestLoc.y, closestLoc.mapId) then
                            local pin = self:GetMinimapPin()
                            pin:SetSize(MINIMAP_PIN_SIZE, MINIMAP_PIN_SIZE)
                            pin.pinData = {
                                questId = questId,
                                objectiveIndex = i,
                                x = closestLoc.x,
                                y = closestLoc.y,
                                mapId = closestLoc.mapId,
                                title = quest.title,
                                description = objective.text,
                            }

                            self:PaintMiniObjective(pin, questId, objective.type or "")
                            -- Settings > Map: the glow behind it on the minimap too (alwaysGlowMinimap)
                            QM:MinimapGlow(pin, QM.db.profile.map.markGlowMinimap and questId)

                            pin:SetScale(scale)
                            pin:SetAlpha(alpha)

                            self:PlaceMinimapPin("QuestMaster", pin, closestLoc.mapId, closestLoc.x, closestLoc.y,
                                floatOnEdge and selected)
                            table.insert(activeMinimapPins, pin)
                        end
                    end
                end
            end
        else
            local loc = QM:GetQuestTurnInLocation(questId)
            if loc then
                local pin = self:GetMinimapPin()
                pin:SetSize(MINIMAP_PIN_SIZE + 2, MINIMAP_PIN_SIZE + 2)
                pin.pinData = {
                    questId = questId,
                    x = loc.x,
                    y = loc.y,
                    mapId = loc.mapId,
                    title = ((QM.ShownTitle and QM:ShownTitle(questId, quest.title)) or quest.title) .. L["TURN_IN_SUFFIX"],
                    description = L["PIN_TOOLTIP_TURNIN_QUEST"],
                    objectiveIndex = 0, pinType = "turnin",
                }

                local askArt = self:OwnSymbol("quest_ask")
                local medalAsk = self:MedalArt("medal_ask")
                if medalAsk and self:MedalArt("medal_crest") then
                    pin:SetSize(MINIMAP_PIN_SIZE + 6, MINIMAP_PIN_SIZE + 6)
                    ShowMedal(pin, medalAsk, self:MedalArt("medal_crest"), 1, 0.82, 0.2, false, MINIMAP_PIN_SIZE + 6)
                elseif askArt then
                    ShowOwnSymbol(pin, askArt, 1, 0.82, 0.12, 1)
                else
                    ShowGameSymbol(pin, WOW_ASK)
                end

                pin:SetScale(scale)
                pin:SetAlpha(alpha)

                self:PlaceMinimapPin("QuestMaster", pin, loc.mapId, loc.x, loc.y, floatOnEdge and target == questId)
                table.insert(activeMinimapPins, pin)
            end
        end
    end

    -- The group's objectives, the nearest place of each (QM:PartyObjectiveQuests)
    if self:ShowsOwnObjectives() and QM.db.profile.map.showObjectivePins ~= false then
        pcall(self.AddPartyObjectiveMinimapPins, self, scale, alpha)
    end

    -- Quest givers (!) on the minimap, mirroring the world map pins
    if QM.db.profile.map.minimapAvailable ~= false
        and QM.db.profile.map.showAvailablePins ~= false then
        self:AddAvailableQuestMinimapPins(scale, alpha, floatOnEdge)
    end

    -- The patrols of the quests' creatures, dotted
    pcall(self.UpdatePatrolMinimap, self)
    if self.hoverMarks then self:LightHoverMarks("minimap") end     -- 3.29.0
    self:RefreshMinimapFocus()
end

-- ============================================================================
-- The group's objectives (Questie: Network/QuestiePartyObjectives.lua)
-- ============================================================================
-- What the others in a group of up to five still have to do, for quests the
-- player does not have (those are drawn as the player's own). From what
-- PartySync hears from them; only members online. A blue dot, smaller than the
-- player's own marks, at most PARTY_MAX_MARKS on a map, so a crowded zone in a
-- full group does not drown the map.
QM.PARTY_MAX_GROUP = 5
QM.PARTY_MAX_MARKS = 150

-- questId -> {title, needed = {[objectiveIndex] = {"Name 3/8", ...}}}
function QM:PartyObjectiveQuests()
    local out = {}
    local map = self.db and self.db.profile and self.db.profile.map
    if not map or map.showPartyObjectives == false then return out end
    local members = GetNumGroupMembers and GetNumGroupMembers() or 0
    if members == 0 or members > self.PARTY_MAX_GROUP then return out end
    for name, member in pairs(self.partyQuests or {}) do
        local online = not UnitIsConnected or UnitIsConnected(name)
        if online then
            for questId, quest in pairs(member.quests or {}) do
                if type(questId) == "number" and not quest.isComplete and not self:IsQuestActive(questId) then
                    for i, objective in ipairs(quest.objectives or {}) do
                        if not objective.finished then
                            local entry = out[questId]
                            if not entry then
                                entry = {title = quest.title, needed = {}}
                                out[questId] = entry
                            end
                            entry.needed[i] = entry.needed[i] or {}
                            local count = (objective.numNeeded or 0) > 0
                                and string.format(" %d/%d", objective.numGot or 0, objective.numNeeded) or ""
                            table.insert(entry.needed[i], name .. count)
                        end
                    end
                end
            end
        end
    end
    return out
end

local function PartyPin(pin, size)
    local art = QM:MedalArt("atlas_party")
    if art then
        size = size + 4
        pin:SetSize(size, size)
        ShowMedal(pin, art, QM:MedalArt("medal_ring"), 0.45, 0.7, 1, false, size)
        return
    end
    pin:SetSize(size, size)
    if pin.bg then
        pin.bg:SetSize(size + 4, size + 4)
        pin.bg:SetVertexColor(0, 0, 0, 0.55)
    end
    if pin.glow then pin.glow:SetSize(size + 10, size + 10) end
    HideRing(pin)
    pin.icon:SetTexCoord(0, 1, 0, 1)
    pin.icon:SetTexture(ICON_OBJECTIVE_DOT)
    pin.icon:SetVertexColor(0.45, 0.7, 1, 1)
end

function QM:AddPartyObjectivePins(currentMapId, scale, alpha)
    local drawn = 0
    for questId, entry in pairs(self:PartyObjectiveQuests()) do
        local places = self:GetQuestObjectiveLocationsFixed(questId)
        if places then
            for index, members in pairs(entry.needed) do
                local locs = places[index]
                if locs then
                    for _, loc in ipairs(self:ThinnedPlaces(locs, currentMapId, QM.MARK_SPACING or 3)) do
                        if drawn >= self.PARTY_MAX_MARKS then return drawn end
                        local pin = self:GetWorldMapPin()
                        PartyPin(pin, 11)
                        pin.pinData = {questId = questId, objectiveIndex = index, x = loc.x, y = loc.y, mapId = loc.mapId,
                            title = entry.title, members = members, pinType = "party"}
                        pin:SetScale(scale)
                        pin:SetAlpha(self:FadeOverPlayer((alpha or 1) * 0.85, loc.mapId, loc.x, loc.y))
                        if QM.PassMapClicks then QM.PassMapClicks(pin, self.IsWideMap ~= nil and self:IsWideMap(currentMapId) or false) end
                        if HBDPins then HBDPins:AddWorldMapIconMap("QuestMaster", pin, loc.mapId, loc.x, loc.y, 3) end
                        pin:Show()
                        table.insert(activeWorldPins, pin)
                        drawn = drawn + 1
                    end
                end
            end
        end
    end
    return drawn
end

function QM:AddPartyObjectiveMinimapPins(scale, alpha)
    for questId, entry in pairs(self:PartyObjectiveQuests()) do
        local places = self:GetQuestObjectiveLocationsFixed(questId)
        if places then
            for index, members in pairs(entry.needed) do
                local closest, closestDistance
                for _, loc in ipairs(places[index] or {}) do
                    local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                    if d and (not closestDistance or d < closestDistance) then closest, closestDistance = loc, d end
                end
                if closest and self:PlaceWithinMapFilter(closest.x, closest.y, closest.mapId) then
                    local pin = self:GetMinimapPin()
                    pin.pinData = {questId = questId, objectiveIndex = index, x = closest.x, y = closest.y,
                        mapId = closest.mapId, title = entry.title, description = table.concat(members, ", "),
                        pinType = "party"}
                    PartyPin(pin, MINIMAP_PIN_SIZE - 2)
                    pin:SetScale(scale)
                    pin:SetAlpha((alpha or 1) * 0.85)
                    self:PlaceMinimapPin("QuestMaster", pin, closest.mapId, closest.x, closest.y, false)
                    table.insert(activeMinimapPins, pin)
                end
            end
        end
    end
end

-- Show available quest givers on the minimap. Reuses the same cached scan the
-- world map uses, so this costs no extra database work.
function QM:AddAvailableQuestMinimapPins(scale, alpha, floatOnEdge)
    local currentMapId = C_Map.GetBestMapForUnit("player")
    if not currentMapId then return end

    local now = GetTime()
    local cached = availableQuestCache[currentMapId]
    if not cached or not availableQuestCacheTime[currentMapId]
       or (now - availableQuestCacheTime[currentMapId]) > AVAILABLE_QUEST_CACHE_TTL then
        cached = self:ScanAvailableQuestsForMap(currentMapId)
        availableQuestCache[currentMapId] = cached
        availableQuestCacheTime[currentMapId] = now
    end

    for _, data in ipairs(cached) do
        -- Re-check: the quest may have been picked up or finished since caching
        if not self:IsQuestCompleted(data.questId) and not self:IsQuestActive(data.questId)
                and not self:HiddenUnexplored(data.mapId, data.x, data.y) and not self:GiverKindHidden(data.questId) then
            local pin = self:GetMinimapPin()
            pin:SetSize(MINIMAP_PIN_SIZE + 2, MINIMAP_PIN_SIZE + 2)
            pin.pinData = {
                questId = data.questId,
                x = data.x,
                y = data.y,
                mapId = data.mapId,
                title = data.title,
                description = L["PIN_TOOLTIP_AVAILABLE_QUEST"],
                pinType = "available",
                level = data.level,
                isElite = data.isElite,
                lockReason = data.lockReason,
                starter = data.starter,
            }

            -- Daily, weekly and repeatable quests: a blue "!", as the game draws them
            local repeats = self:GetQuestRepeat(data.questId) ~= nil
            local bangArt = self:OwnSymbol("quest_bang")
            local medalBang = self:MedalArt("medal_bang")
            if medalBang and repeats and not data.locked then
                medalBang = self.UI.Icon("atlas_daily") or medalBang
            end
            if data.starter and medalBang then medalBang = self:MedalArt("medal_collect") or medalBang end
            if medalBang and self:MedalArt("medal_crest") then
                local r, g, b = 1, 0.82, 0.2
                local lockedGrey = true
                if data.locked then
                    local lr, lg, lb, grey = self:LockedColour(data.lockReason)
                    r, g, b, lockedGrey = lr, lg, lb, grey
                elseif repeats then r, g, b = 0.35, 0.65, 1 end
                pin:SetSize(MINIMAP_PIN_SIZE + 6, MINIMAP_PIN_SIZE + 6)
                ShowMedal(pin, medalBang, self:MedalArt("medal_crest"), r, g, b, data.locked and lockedGrey, MINIMAP_PIN_SIZE + 6)
            elseif bangArt then
                local r, g, b, a = GiverColour(data.locked, repeats)
                if data.locked then r, g, b = self:LockedColour(data.lockReason) end
                ShowOwnSymbol(pin, bangArt, r, g, b, a)
            else
                local lr, lg, lb, lgrey = self:LockedColour(data.lockReason)
                ShowGameSymbol(pin, repeats and WOW_BANG_DAILY or WOW_BANG, data.locked, (not lgrey) and lr or nil, lg, lb)
            end
            pin.pinData.repeatText = self:QuestRepeatText(data.questId)

            pin:SetScale(scale)
            pin:SetAlpha(alpha)

            -- Quest givers only when they are actually within minimap range
            self:PlaceMinimapPin("QuestMaster", pin, data.mapId, data.x, data.y, false)
            table.insert(activeMinimapPins, pin)
        end
    end
end

-- ============================================================================
-- Cleanup
-- ============================================================================

function QM:ClearWorldMapPins()
    if QM.Townsfolk then QM.Townsfolk:ClearPins() end
    self.worldPinGeneration = (self.worldPinGeneration or 0) + 1
    for _, pin in ipairs(activeWorldPins) do
        self:ReleaseWorldMapPin(pin)
    end
    wipe(activeWorldPins)

    for _, blob in ipairs(activeAreaBlobs) do
        self:ReleaseAreaBlob(blob)
    end
    wipe(activeAreaBlobs)

    for _, zone in ipairs(activeDangerZones) do
        self:ReleaseDangerZone(zone)
    end
    wipe(activeDangerZones)

    for _, line in ipairs(activePatrolLines) do
        self:ReleasePatrolLine(line)
    end
    wipe(activePatrolLines)
end

function QM:ClearMinimapPins()
    for _, pin in ipairs(activeMinimapPins) do
        self:ReleaseMinimapPin(pin)
    end
    wipe(activeMinimapPins)
    self:ReleasePatrolDots()
end

function QM:ClearAllMapPins()
    self:ClearWorldMapPins()
    self:ClearMinimapPins()
end

-- Refresh pooled artwork even when the map is closed. The minimap is
-- independent of the lazy world-map redraw.
function QM:RefreshMapTheme()
    if not self.mapPinsReady then return end
    local halo = self.UI.Icon("map_halo")
    local glow = halo or "Interface\\GLUES\\MODELS\\UI_MainMenu\\swordglow"
    for _, pin in ipairs(worldMapPinPool) do pin.glow:SetTexture(glow) end
    for _, pin in ipairs(minimapPinPool) do
        if pin.qmGlow then pin.qmGlow:SetTexture(glow) end
    end
    for _, blob in ipairs(areaBlobPool) do
        blob.texture:SetTexture(self.UI.Icon("quest_area") or "Interface\\AddOns\\QuestMaster\\Textures\\QuestArea")
        blob.glow:SetTexture(halo or "Interface\\GLUES\\Models\\UI_MainMenu_Cataclysm\\Circle")
    end
    if WorldMapFrame and WorldMapFrame:IsShown() then self:UpdateWorldMapPins() end
    self:UpdateMinimapPins()
end

function QM:UpdateMapPinSettings()
    self:UpdateMapPins()
end
