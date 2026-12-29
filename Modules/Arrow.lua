--[[
    QuestMaster Arrow Module
    Premium HD Navigation Arrow with custom styling
    Features smooth animations, glow effects, and multiple arrow styles
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local L = QM.L
local HBD = QM.HBD

-- Arrow frame
local ArrowFrame = nil

-- Constants
local ARROW_SIZE = 52
local UPDATE_INTERVAL = 0.15  -- ~7fps data tick (distance/angle); visuals are smoothed per-frame
local AUTO_WAYPOINT_INTERVAL = 5.0  -- Check for better waypoint every 5 seconds

-- Smooth animation tuning (visuals run every frame via AnimateArrow)
local ROTATION_SMOOTH = 11    -- higher = snappier rotation, lower = floatier
local BOB_SPEED = 2.3         -- vertical float speed (idle life)
local BOB_AMOUNT = 2.5        -- vertical float distance in pixels
-- Custom QuestMaster artwork (replaces the old Blizzard minimap guide arrow).
-- "modern" follows the skin, while "classic" selects the original bevelled arrow.
local ARROW_TEX = "Interface\\AddOns\\QuestMaster\\Media\\arrow"
local ARROW_MODERN = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\navarrow"

local function ArrowTexture()
    local settings = QM.db and QM.db.profile and QM.db.profile.arrow
    if settings and settings.style == "classic" then return ARROW_TEX end
    -- A design may bring its own arrow (Modules\Design.lua)
    if QM.UI and QM.UI.Art then
        local design = QM.Design and QM.Design.AssetPath and QM.Design:AssetPath("navarrow")
        if design then return design end
    end
    return QM.UI.Icon("classic_lance") or QM.UI.Icon("navarrow") or ARROW_MODERN
end
QM.ArrowTexture = ArrowTexture

-- The size of the arrow's picture. A design's arrow may sit in a larger
-- square with empty margin (look key arrowSize says how large to draw it so
-- that the arrow itself is as big as the plain one); the "classic" style the
-- player picked is drawn as it always was.
local function ArrowSize()
    local settings = QM.db and QM.db.profile and QM.db.profile.arrow
    if settings and settings.style == "classic" then return ARROW_SIZE end
    if QM.UI and QM.UI.Look and QM.Design and QM.Design.AssetPath and QM.Design:AssetPath("navarrow") then
        return QM.UI.Look("arrowSize", ARROW_SIZE)
    end
    return ARROW_SIZE
end

-- The blade and inset share one pivot. Tint just the stone for alignment.
local function ApplyArrowArt(f)
    local astral = QM.UI.IsAstral() and QM.db.profile.arrow.style ~= "classic"
    f.astral = astral
    if f.eta then
        if astral then f.eta:SetTextColor(0.91, 0.79, 0.59)
        else f.eta:SetTextColor(0.78, 0.80, 0.85) end
    end
    if f.objective then
        if astral then f.objective:SetTextColor(1, 0.92, 0.74)
        else f.objective:SetTextColor(0.88, 0.88, 0.92) end
    end
    if astral then f.arrow:SetVertexColor(1, 1, 1) end
    f.aligned = false
    f.crystal:SetTexture(QM.UI.Icon("classic_crystal"))
    f.crystal:SetRotation(f.displayOrientation or 0)
    f.crystal:SetShown(astral and f.directionKnown and not f.checkmark:IsShown() or false)
    f.checkmark:SetTexture(QM.UI.Icon(astral and "arrival" or "done"))
    if astral then f.checkmark:SetVertexColor(1, 1, 1)
    else f.checkmark:SetVertexColor(0.35, 0.85, 0.45) end
end

local function ApplyArrowSize()
    if not ArrowFrame or not ArrowFrame.arrow then return end
    local size = ArrowSize()
    ArrowFrame.arrowContainer:SetSize(size, size)
    ArrowFrame.arrow:SetSize(size, size)
    ArrowFrame.crystal:SetSize(size, size)
    ArrowFrame.shadow:SetSize(size + 8, size + 8)
    ArrowFrame.checkmark:SetSize(math.min(size, ARROW_SIZE) * 0.7, math.min(size, ARROW_SIZE) * 0.7)
end
-- ARRIVAL_DISTANCE now uses QM.db.profile.arrow.arrivalDist (default: 10)

-- State
local lastUpdate = 0
local lastAutoUpdate = 0
local lastOrientation = 0
local lowerbound = math.pi / 64
local upperbound = 2 * math.pi - lowerbound
local lastZone = nil  -- Track zone changes for ETA reset

-- Pre-computed format strings (avoid repeated concatenation in DrawArrow)
local fmtDistKm, fmtDistYd, fmtDistM
local fmtEtaSec, fmtEtaMin, fmtEtaHr, etaLocale
local lastDistText = ""
local lastDistValue = -1
local lastDistMeters = false

-- The arrow's distance as text. The game counts in yards; with the distance unit set to meters
-- (Settings > Navigation > Display) it is converted (1 yard = 0.9144 m). From 1000 on in
-- kilometres, either way. (Alex21xx: "distances in meters, not only yards, on the waypoint".)
local function DistanceText(dist, meters)
    if meters then
        local m = dist * 0.9144
        if m >= 1000 then return string.format(fmtDistKm, m / 1000) end
        return string.format(fmtDistM, math.floor(m + 0.5))
    end
    if dist >= 1000 then return string.format(fmtDistKm, dist / 1000) end
    return string.format(fmtDistYd, dist)
end
QM.ArrowDistanceText = DistanceText

-- ============================================================================
-- HereBeDragons Coordinate Validation
-- ============================================================================

-- Validates and returns player world position, or nil if invalid
local function GetValidPlayerPosition()
    if not HBD then return nil, nil, nil end
    local x, y, instance = HBD:GetPlayerWorldPosition()
    if not x or not y or x == 0 or y == 0 then
        return nil, nil, nil
    end
    return x, y, instance
end

-- Validates and returns world coordinates from zone, or nil if invalid
local function GetValidWorldCoordinates(zoneX, zoneY, mapId)
    if not HBD or not zoneX or not zoneY or not mapId then
        return nil, nil, nil
    end
    local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(zoneX, zoneY, mapId)
    if not wx or not wy then
        return nil, nil, nil
    end
    return wx, wy, instance
end

-- Validates waypoint is reachable from current zone (same instance or connected)
local function IsWaypointReachable(waypointMapId, playerInstance)
    if not waypointMapId or not playerInstance then return false end
    -- Same instance is always reachable
    if waypointMapId == playerInstance then return true end
    -- For now, assume waypoints in different instances may still be reachable
    -- (continent transitions, portals, etc.)
    return true
end

-- 3.17.0: a target on another continent. The game's own next step of the quest's way, where it
-- gives one on this continent (looked at again every STEP_AGAIN seconds, not every frame).
local STEP_AGAIN = 1.5
function QM:GameStepToward(waypoint, instance)
    if waypoint and waypoint.source == "journalGiver" then return nil end
    if not (waypoint and waypoint.questId and C_QuestLog and C_QuestLog.GetNextWaypoint and HBD) then return nil end
    local now = GetTime and GetTime() or 0
    local cache = self.gameStep
    if cache and cache.waypoint == waypoint and cache.instance == instance and now - cache.at < STEP_AGAIN then
        return cache.wx, cache.wy
    end
    local wx, wy
    local ok, mapId, x, y = pcall(C_QuestLog.GetNextWaypoint, waypoint.questId)
    if ok and type(mapId) == "number" and type(x) == "number" and type(y) == "number"
        and not (issecretvalue and (issecretvalue(mapId) or issecretvalue(x) or issecretvalue(y))) then
        local ax, ay, ai = HBD:GetWorldCoordinatesFromZone(x, y, mapId)
        if ax and ai == instance then wx, wy = ax, ay end
    end
    self.gameStep = {waypoint = waypoint, instance = instance, at = now, wx = wx, wy = wy}
    return wx, wy
end

-- The continent a map is on, by name (up the map's parents)
local function ContinentName(mapId)
    if not (C_Map and C_Map.GetMapInfo and mapId) then return nil end
    local id = mapId
    for _ = 1, 8 do
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if not ok or type(info) ~= "table" then return nil end
        if Enum and Enum.UIMapType and info.mapType == Enum.UIMapType.Continent then return info.name end
        id = info.parentMapID
        if not id or id == 0 then return nil end
    end
    return nil
end

function QM:OtherContinentText(waypoint)
    if self._otherFor == waypoint and self._otherText then return self._otherText end
    local name = waypoint and ContinentName(waypoint.mapId)
    local text = (type(name) == "string" and name ~= "") and string.format(L["ARROW_OTHER_CONTINENT_N"], name)
        or L["ARROW_OTHER_CONTINENT"]
    self._otherFor, self._otherText = waypoint, text
    return text
end

-- Color presets for arrow
local ARROW_COLORS = {
    gold = {1, 0.82, 0},
    green = {0.2, 1, 0.3},
    blue = {0.3, 0.7, 1},
    red = {1, 0.3, 0.3},
    white = {1, 1, 1},
    purple = {0.7, 0.3, 1},
    cyan = {0, 1, 1},
}

-- The arrow's layer (Settings > Navigation > Window layer): above the game's
-- windows by default ("high"), or behind them like the tracker's choice.
local ARROW_STRATA = {background = "BACKGROUND", low = "LOW", medium = "MEDIUM", high = "HIGH"}

function QM:ArrowStrata()
    local key = QM.db and QM.db.profile and QM.db.profile.arrow and QM.db.profile.arrow.strata
    return ARROW_STRATA[key] or "HIGH"
end

function QM:ApplyArrowStrata()
    if ArrowFrame then ArrowFrame:SetFrameStrata(self:ArrowStrata()) end
end

-- ============================================================================
-- Arrow Creation - Clean Minimal Design
-- ============================================================================

function QM:InitializeArrow()
    -- Pre-compute format strings to avoid concatenation in DrawArrow hot path
    fmtDistKm = "%%.1f %s"
    fmtDistYd = "%%d %s"
    fmtDistKm = fmtDistKm:format(L["KILOMETERS"])
    fmtDistYd = fmtDistYd:format(L["YARDS"])
    fmtDistM = ("%%d %s"):format(L["METERS"] or "m")

    ArrowFrame = CreateFrame("Frame", "QuestMasterArrow", UIParent)
    ArrowFrame:SetSize(180, 80)
    ArrowFrame:SetPoint(
        QM.db.profile.arrow.point or "TOP",
        UIParent,
        QM.db.profile.arrow.point or "TOP",
        QM.db.profile.arrow.x or 0,
        QM.db.profile.arrow.y or -100
    )
    ArrowFrame.appliedScale = QM.db.profile.arrow.scale or 1.0
    ArrowFrame:SetFrameStrata(QM:ArrowStrata())
    ArrowFrame:SetClampedToScreen(true)
    ArrowFrame:EnableMouse(true)
    ArrowFrame:SetMovable(true)
    ArrowFrame:RegisterForDrag("LeftButton")

    -- Arrow container (no background, just holds the arrow)
    local arrowContainer = CreateFrame("Frame", nil, ArrowFrame)
    arrowContainer:SetSize(ArrowSize(), ArrowSize())
    arrowContainer:SetPoint("TOP", ArrowFrame, "TOP", 0, 0)
    ArrowFrame.arrowContainer = arrowContainer

    -- Drop shadow for depth (offset down-right, soft) - the main 3D cue
    local shadow = arrowContainer:CreateTexture(nil, "BACKGROUND", nil, -4)
    shadow:SetSize(ArrowSize() + 8, ArrowSize() + 8)
    shadow:SetPoint("CENTER", 2.5, -3)
    shadow:SetTexture(ArrowTexture())
    shadow:SetVertexColor(0, 0, 0, 0.45)
    ArrowFrame.shadow = shadow

    -- Main arrow texture - custom QuestMaster artwork (gradient + bevel baked in)
    local arrow = arrowContainer:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(ArrowSize(), ArrowSize())
    arrow:SetPoint("CENTER")
    arrow:SetTexture(ArrowTexture())
    arrow:SetVertexColor(0.2, 0.9, 0.3)  -- Green by default
    ArrowFrame.arrow = arrow
    ArrowFrame.crystal = arrowContainer:CreateTexture(nil, "OVERLAY", nil, 1)
    ArrowFrame.crystal:SetPoint("CENTER", arrow, "CENTER")
    ArrowFrame.crystal:SetSize(ArrowSize(), ArrowSize())

    -- Arrived checkmark
    local check = arrowContainer:CreateTexture(nil, "OVERLAY")
    check:SetSize(ARROW_SIZE * 0.7, ARROW_SIZE * 0.7)
    check:SetPoint("CENTER")
    check:Hide()
    ArrowFrame.checkmark = check

    -- Distance display - clean text with outline
    local dist = ArrowFrame:CreateFontString(nil, "OVERLAY")
    dist:SetFont(QM:GetFont(), 16, "OUTLINE")
    dist:SetPoint("TOP", arrowContainer, "BOTTOM", 0, 1)
    dist:SetTextColor(1, 1, 1)
    dist:SetText("--")
    dist:SetShadowOffset(1, -1.5)
    dist:SetShadowColor(0, 0, 0, 1)
    ArrowFrame.distance = dist

    -- ETA text (smaller, below distance)
    local eta = ArrowFrame:CreateFontString(nil, "OVERLAY")
    eta:SetFont(QM:GetFont(), 11, "OUTLINE")
    eta:SetPoint("TOP", dist, "BOTTOM", 0, -1)
    eta:SetTextColor(0.78, 0.80, 0.85)
    eta:SetText("")
    eta:SetShadowOffset(1, -1)
    eta:SetShadowColor(0, 0, 0, 0.8)
    ArrowFrame.eta = eta

    -- Objective text (optional, shows what you're going to)
    local obj = ArrowFrame:CreateFontString(nil, "OVERLAY")
    obj:SetFont(QM:GetFont(), 11, "OUTLINE")
    obj:SetPoint("TOP", eta, "BOTTOM", 0, -1)
    obj:SetWidth(180)
    obj:SetWordWrap(true)
    obj:SetTextColor(0.88, 0.88, 0.92)
    obj:SetText("")
    obj:SetShadowOffset(1, -1)
    obj:SetShadowColor(0, 0, 0, 0.8)
    ArrowFrame.objective = obj
    ApplyArrowArt(ArrowFrame)

    -- Glow layers removed by design - just the arrow + its drop shadow.
    -- Kept as inert hidden textures so other code paths stay safe.
    ArrowFrame.outerGlow = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.outerGlow:SetAlpha(0); ArrowFrame.outerGlow:Hide()
    ArrowFrame.innerGlow = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.innerGlow:SetAlpha(0); ArrowFrame.innerGlow:Hide()
    ArrowFrame.core = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.core:SetAlpha(0); ArrowFrame.core:Hide()
    ArrowFrame.trail = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.trail:SetAlpha(0); ArrowFrame.trail:Hide()
    ArrowFrame.checkBg = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.checkBg:SetAlpha(0)
    ArrowFrame.checkBg:Hide()
    ArrowFrame.highlight = arrowContainer:CreateTexture(nil, "BACKGROUND")
    ArrowFrame.highlight:SetAlpha(0)
    ArrowFrame.highlight:Hide()

    -- Movement speed tracking for ETA
    ArrowFrame.lastX = nil
    ArrowFrame.lastY = nil
    ArrowFrame.speeds = {}
    ArrowFrame.speedIndex = 1

    -- Dragging
    ArrowFrame:SetScript("OnDragStart", function(self)
        if not QM.db.profile.lockFrames then
            self:StartMoving()
        end
    end)

    ArrowFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end
        local point, _, _, x, y = self:GetPoint()
        QM.db.profile.arrow.point = point
        QM.db.profile.arrow.x = x
        QM.db.profile.arrow.y = y
    end)

    -- Store waypoint world coordinates
    ArrowFrame.targetWX = nil
    ArrowFrame.targetWY = nil
    ArrowFrame.targetInstance = nil

    -- Position sampling is independent of the render frame rate.
    ArrowFrame:SetScript("OnUpdate", function(self, elapsed)
        lastUpdate = lastUpdate + elapsed
        lastAutoUpdate = lastAutoUpdate + elapsed

        if lastUpdate >= UPDATE_INTERVAL then
            QM:DrawArrow(lastUpdate)
            lastUpdate = lastUpdate % UPDATE_INTERVAL
        end

        if lastAutoUpdate >= AUTO_WAYPOINT_INTERVAL then
            QM:AutoSelectBestWaypoint()
            lastAutoUpdate = 0
        end

        -- Smooth visuals every frame (rotation interpolation, bob, glow pulse)
        QM:AnimateArrow(elapsed)
    end)

    -- Tooltip
    ArrowFrame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("|cFFFFD700QuestMaster|r |cFFAAAAAA" .. L["ARROW_NAVIGATION"] .. "|r")
        if QM.currentWaypoint then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(QM.currentWaypoint.description or L["OBJECTIVE"], 1, 1, 1)
            if QM.currentWaypoint.questId then
                local quest = QM.activeQuests[QM.currentWaypoint.questId]
                if quest then
                    GameTooltip:AddLine(quest.title, 0.7, 0.7, 0.7)
                end
            end
        end
        GameTooltip:AddLine(" ")
        -- Dragging does nothing while frames are locked; say how to unlock
        -- instead of promising a drag that will not happen.
        if QM.db.profile.lockFrames then
            GameTooltip:AddLine("|cFF888888" .. L["ARROW_LOCKED_HINT"] .. "|r")
        else
            GameTooltip:AddLine("|cFF888888" .. L["LEFT_CLICK_DRAG"] .. "|r")
        end
        GameTooltip:AddLine("|cFF888888" .. L["RIGHT_CLICK_OPTIONS"] .. "|r")
        GameTooltip:Show()
    end)

    ArrowFrame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- Right-click menu
    ArrowFrame:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            QM:ShowArrowContextMenu()
        end
    end)

    QM.ArrowFrame = ArrowFrame
    -- Shown only if it is switched on (maliceftw: "Disabling the nav arrow doesn't work. On reload,
    -- it's back, though the toggle is still off")
    QM:UpdateArrowVisibility()

    -- Apply saved settings
    QM:UpdateArrowSettings()

    -- Initial selection follows the same preference as a map or zone refresh.
    C_Timer.After(2, function()
        QM:UpdateArrowTarget()
    end)
end

-- ============================================================================
-- Arrow Drawing - Premium HD
-- ============================================================================

-- Arrived at a place where the objective's creatures (or things) are, and
-- the objective still open: on to the nearest such place not yet visited,
-- round the whole area, then round again. Before, the arrow showed the way
-- once and sat on that one spot - with the mobs killed or gone, nothing said
-- where the others were (screenshot: Bastard der Moderfelle 3/5).
QM.visitedSpawns = {}
QM.AREA_RADIUS = 150     -- yards: the places of one area

local function SpawnKey(loc) return string.format("%d:%.4f:%.4f", loc.mapId or 0, loc.x or 0, loc.y or 0) end

function QM:NextSpawnPoint(waypoint)
    -- Setting the next place draws the arrow, which may ask again: once only
    if self.findingNextSpawn then return false end
    self.findingNextSpawn = true
    local ok, moved = pcall(self.NextSpawnPointNow, self, waypoint)
    self.findingNextSpawn = false
    if not ok then
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(moved) end
        return false
    end
    return moved
end

function QM:NextSpawnPointNow(waypoint)
    local questId, index = waypoint and waypoint.questId, waypoint and waypoint.objectiveIndex or 0
    if not questId or questId == 0 or index <= 0 then return false end
    local quest = self.activeQuests and self.activeQuests[questId]
    local objective = quest and quest.objectives and quest.objectives[index]
    if not objective or objective.finished then return false end
    local all = self.GetQuestObjectiveLocationsFixed and self:GetQuestObjectiveLocationsFixed(questId)
    local places = all and all[index]
    if type(places) ~= "table" or #places < 2 then return false end

    local key = questId .. ":" .. index
    -- The places the map shows (Questie's spread, MapPins.lua ThinnedPlaces),
    -- not the hundreds the database has: every mark is gone round, not every
    -- creature standing at the same spot. Kept while the database's list is
    -- the same one, so the round does not shift under the player.
    if self.ThinnedPlaces and #places > 40 and not (self.db and self.db.profile.map.allSpawnPoints == false) then
        self.tourPlaces = self.tourPlaces or {}
        local held = self.tourPlaces[key]
        if not (held and held.base == places and held.mapId == waypoint.mapId) then
            held = {base = places, mapId = waypoint.mapId,
                list = self:ThinnedPlaces(places, waypoint.mapId, self.MARK_SPACING or 2)}
            self.tourPlaces[key] = held
        end
        if #held.list >= 2 then places = held.list end
    end
    local visited = self.visitedSpawns[key] or {}
    self.visitedSpawns[key] = visited
    visited[SpawnKey(waypoint)] = true

    local function Nearest()
        local best, bestDist
        for _, loc in ipairs(places) do
            if not visited[SpawnKey(loc)] then
                local dist = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                -- the ones the player stands at count as visited too
                local arrive = (QM.db and QM.db.profile.arrow.arrivalDist) or 10
                if dist and dist < arrive then
                    visited[SpawnKey(loc)] = true
                elseif dist and (not bestDist or dist < bestDist) then
                    -- the nearest place not yet visited, however far: every
                    -- place of the objective is gone round until it is done
                    best, bestDist = loc, dist
                end
            end
        end
        return best
    end
    local nextPlace = Nearest()
    if not nextPlace then
        -- every place of the area visited: round again
        for k in pairs(visited) do visited[k] = nil end
        visited[SpawnKey(waypoint)] = true
        nextPlace = Nearest()
    end
    if not nextPlace then return false end

    local manual, fromGuide, guideKind = self.manualWaypoint, waypoint.fromGuide, waypoint.guideKind
    if not self:SetWaypoint(questId, index, nextPlace.x, nextPlace.y, nextPlace.mapId, waypoint.description, manual) then
        return false
    end
    local wp = self.currentWaypoint
    wp.fromGuide, wp.guideKind = fromGuide, guideKind
    wp.inArea = true             -- the arrow says it: in the area, the next place
    -- The guide's step goes along, so its distance is the arrow's
    if fromGuide and self.Guide and self.Guide.CurrentStep then
        local step = self.Guide:CurrentStep()
        if step and step.questId == questId and step.objIndex == index then
            step.x, step.y, step.mapId = nextPlace.x, nextPlace.y, nextPlace.mapId
            if self.Guide.Refresh then self.Guide:Refresh() end
        end
    end
    if ArrowFrame then ArrowFrame.waypointChanged = true end
    return true
end

-- At most max bytes of text, never half a letter (German umlauts, Russian,
-- Chinese take two or three bytes)
local function Shorten(text, max)
    if #text <= max then return text end
    local cut = max - 3
    while cut > 0 and text:byte(cut + 1) and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do
        cut = cut - 1
    end
    return text:sub(1, cut) .. "..."
end
QM.ArrowShorten = Shorten

-- The line under the distance: the quest's objective, live. It also runs
-- when the player is already at the target: DrawArrow leaves early there
-- and the line kept the last step's words (found by SushiCode,
-- QuestMasterCompanion).
-- The zone a waypoint is in, as the game names its map (cached: this runs
-- while the arrow is drawn)
local zoneNames = {}
local function ZoneOf(waypoint)
    local mapId = waypoint and waypoint.mapId
    if not mapId then return nil end
    local name = zoneNames[mapId]
    if name == nil then
        name = false
        if C_Map and C_Map.GetMapInfo then
            local ok, info = pcall(C_Map.GetMapInfo, mapId)
            if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
                name = info.name
            end
        end
        zoneNames[mapId] = name
    end
    return name or nil
end

local function DrawObjectiveText(self, waypoint)
    local f, settings = ArrowFrame, self.db.profile.arrow
    local zone = settings.showZone and ZoneOf(waypoint) or nil
    local text
    if settings.showObjective ~= false then
        local quest = self.activeQuests and self.activeQuests[waypoint.questId]
        local obj = quest and quest.objectives and quest.objectives[waypoint.objectiveIndex]
        text = obj and obj.text or waypoint.description or L["QUEST_OBJECTIVE"]
    end
    local prefix = text and waypoint.inArea and L["ARROW_IN_AREA"] or nil
    if f.objectiveDrawn and f.rawText == text and f.zoneText == zone and f.objectivePrefix == prefix then return end
    f.rawText, f.zoneText, f.objectivePrefix, f.objectiveDrawn = text, zone, prefix, true
    if not (text or zone) then f.objective:Hide(); return end
    local line = text and Shorten(text, 50) or ""
    if prefix then line = prefix .. " · " .. line end
    if zone then line = line .. (text and "\n" or "") .. "|cFF9FA3AD" .. zone .. "|r" end
    f.objective:SetText(line)
    f.objective:Show()
end

-- 2.73.0, after Shortest Path Forever's arrival sound (cjber, GPL-3.0): the map's own
-- ping (sound/interface/mapping.ogg) once on reaching a waypoint the arrow led to - not
-- for one set where the player already stands, not twice for the same place. Off unless
-- chosen (Settings > Arrow > Waypoints). Armed each frame the player is not there yet.
QM.ARRIVAL_SOUND_FILE = 567416
function QM:ArmArrivalSound(waypoint)
    self._armedWaypoint, self._armedX, self._armedY = waypoint, waypoint.x, waypoint.y
end

function QM:ArrivalSound(waypoint)
    if self._armedWaypoint ~= waypoint or self._armedX ~= waypoint.x or self._armedY ~= waypoint.y then
        return false
    end
    self._armedWaypoint = nil
    local arrow = self.db and self.db.profile and self.db.profile.arrow
    if not (arrow and arrow.arrivalSound == true and PlaySoundFile) then return false end
    pcall(PlaySoundFile, self.ARRIVAL_SOUND_FILE, "Master")
    return true
end

-- Clear the previous arrival state immediately when the client cannot
-- resolve the new destination. Never indicate a bearing without a vector.
local function DirectionUnavailable(f)
    f.directionKnown, f.hasTarget, f.aligned = false, false, false
    f.crystal:Hide()
    f.arrow:Hide()
    f.shadow:Hide()
    f.checkmark:Hide()
    f.checkBg:Hide()
    f.distance:SetShown(QM.db.profile.arrow.showDistance ~= false)
end

function QM:DrawArrow(elapsed)
    if not ArrowFrame or not ArrowFrame:IsShown() then return end

    local waypoint = self.currentWaypoint
    if not waypoint then
        -- No waypoint - show idle state
        ArrowFrame.directionKnown, ArrowFrame.aligned = false, false
        ArrowFrame.crystal:Hide()
        ArrowFrame.distance:SetShown(QM.db.profile.arrow.showDistance ~= false)
        ArrowFrame.targetOrientation = 0  -- smoothly settle pointing "up"
        ArrowFrame.hasTarget = true
        QM.UI.IconTint(ArrowFrame.arrow, 0.4, 0.4, 0.4)
        if ArrowFrame.distance:GetText() ~= "--" then ArrowFrame.distance:SetText("--") end
        ArrowFrame.objectiveDrawn = false
        local idle = "|cFF888888" .. L["NO_ACTIVE_OBJECTIVE"] .. "|r"
        if ArrowFrame.objective:GetText() ~= idle then ArrowFrame.objective:SetText(idle) end
        ArrowFrame.objective:SetShown(QM.db.profile.arrow.showObjective ~= false)
        self:ResetETATracking()
        ArrowFrame.arrow:Show()
        ArrowFrame.shadow:Show()
        ArrowFrame.checkmark:Hide()
        ArrowFrame.checkBg:Hide()
        return
    end

    -- Get player position in world coordinates (validated)
    local x, y, instance = GetValidPlayerPosition()
    if not x or not y then
        DirectionUnavailable(ArrowFrame)
        self:ResetETATracking()
        ArrowFrame.distance:SetText("|cFFFF0000?|r")
        return
    end

    -- Reset ETA tracking on zone/instance change
    if lastZone and lastZone ~= instance then
        QM:ResetETATracking()
    end
    lastZone = instance

    -- Get/cache target world coordinates (validated) - again whenever the
    -- waypoint is another one or its place changed, however that happened:
    -- the flag alone missed a waypoint changed in place
    if not ArrowFrame.targetWX or ArrowFrame.waypointChanged or ArrowFrame.targetFor ~= waypoint
        or ArrowFrame.targetX ~= waypoint.x or ArrowFrame.targetY ~= waypoint.y
        or ArrowFrame.targetMap ~= waypoint.mapId then
        ArrowFrame.targetWX, ArrowFrame.targetWY, ArrowFrame.targetInstance =
            GetValidWorldCoordinates(waypoint.x, waypoint.y, waypoint.mapId)
        ArrowFrame.targetFor, ArrowFrame.targetX, ArrowFrame.targetY, ArrowFrame.targetMap =
            waypoint, waypoint.x, waypoint.y, waypoint.mapId
        ArrowFrame.waypointChanged = false
    end

    local targetWX = ArrowFrame.targetWX
    local targetWY = ArrowFrame.targetWY
    local targetInstance = ArrowFrame.targetInstance

    if not targetWX or not targetWY then
        DirectionUnavailable(ArrowFrame)
        self:ResetETATracking()
        ArrowFrame.distance:SetText("|cFFFF0000?|r")
        return
    end

    -- Check if waypoint is reachable from current zone
    if not IsWaypointReachable(targetInstance, instance) then
        if not self._unknownText then self._unknownText = "|cFFFFFF00" .. L["UNKNOWN"] .. "|r" end
        DirectionUnavailable(ArrowFrame)
        self:ResetETATracking()
        ArrowFrame.distance:SetText(self._unknownText)
        return
    end

    -- 3.17.0 (user_4pkxjvgli68nh2y0: "if the quest is on another continent, you're never getting the
    -- waypoint to work"): a target on another continent has no direction from here - two continents'
    -- world coordinates do not meet, and the arrow showed a red "?". Where the game itself knows the
    -- next step of the quest's way (C_QuestLog.GetNextWaypoint: a boat, a portal, the road to it),
    -- the arrow leads there; where it does not, it says so in words and names the continent.
    if targetInstance and instance and targetInstance ~= instance then
        local sx, sy = self:GameStepToward(waypoint, instance)
        if sx then
            targetWX, targetWY = sx, sy
        else
            DirectionUnavailable(ArrowFrame)
            ArrowFrame.distance:SetText("|cFFFFFF00" .. self:OtherContinentText(waypoint) .. "|r")
            self:ResetETATracking()
            return
        end
    end

    -- Calculate direction and distance
    local angle, dist = HBD:GetWorldVector(instance, x, y, targetWX, targetWY)
    local facing = GetPlayerFacing()

    if not (angle and dist and facing) then
        DirectionUnavailable(ArrowFrame)
        self:ResetETATracking()
        ArrowFrame.distance:SetText("|cFFFF0000?|r")
        return
    end

    -- Calculate ETA based on movement
    if QM.db.profile.arrow.showETA then
        self:UpdateETA(x, y, dist, elapsed)
    else
        self:ResetETATracking()
    end

    -- Check if arrived (uses setting with fallback)
    local arrivalDist = QM.db and QM.db.profile.arrow.arrivalDist or 10
    if dist < arrivalDist then
        -- Creatures of an open objective: on to the next place of the area
        if self:NextSpawnPoint(waypoint) then return end
        if self.ArrivalSound then self:ArrivalSound(waypoint) end
        DrawObjectiveText(self, waypoint)
        ArrowFrame.arrow:Hide()
        ArrowFrame.shadow:Hide()
        local justArrived = not ArrowFrame.checkmark:IsShown()
        ArrowFrame.directionKnown, ArrowFrame.aligned = false, false
        ArrowFrame.crystal:Hide()
        ArrowFrame.checkmark:Show()
        if justArrived and ArrowFrame.astral then
            QM.UI.Pop(ArrowFrame.checkmark, 1.2)
            QM.UI.AstralFlare(ArrowFrame.arrowContainer, ArrowFrame.checkmark)
        end
        ArrowFrame.checkBg:Show()
        if QM.db.profile.arrow.showDistance ~= false then
            if not self._arrivedText then self._arrivedText = "|cFF00FF00" .. L["ARRIVED"] .. "|r" end
            ArrowFrame.distance:SetText(self._arrivedText)
            ArrowFrame.distance:Show()
        else
            ArrowFrame.distance:Hide()
        end
        ArrowFrame.eta:SetText("")

        -- Trigger next waypoint search
        lastAutoUpdate = AUTO_WAYPOINT_INTERVAL
        return
    end
    -- On the way, and clearly not there yet: arriving may ping (stepping back and forth
    -- at the edge does not)
    if dist > arrivalDist + 15 then self:ArmArrivalSound(waypoint) end

    -- Show arrow elements
    if ArrowFrame.astral and not ArrowFrame.directionKnown then
        QM.UI.FadeIn(ArrowFrame.crystal, 0.18)
    end
    ArrowFrame.directionKnown = true
    ArrowFrame.crystal:SetShown(ArrowFrame.astral)
    ArrowFrame.arrow:Show()
    ArrowFrame.shadow:Show()
    ArrowFrame.checkmark:Hide()
    ArrowFrame.checkBg:Hide()

    -- Calculate orientation and hand the target angle to the per-frame smoother.
    -- AnimateArrow() interpolates toward this every frame for fluid motion.
    local orientation = angle - facing
    lastOrientation = orientation
    ArrowFrame.targetOrientation = orientation
    ArrowFrame.hasTarget = true

    -- Distance display (check if enabled)
    if QM.db.profile.arrow.showDistance ~= false then
        dist = math.floor(dist)
        local meters = QM.db.profile.arrow.distanceUnit == "meters"
        -- Only update text if distance (or the unit) actually changed (avoids string alloc)
        if dist ~= lastDistValue or meters ~= lastDistMeters then
            lastDistValue, lastDistMeters = dist, meters
            lastDistText = DistanceText(dist, meters)
        end
        -- A temporary status (arrival, no position) can replace an unchanged distance.
        if ArrowFrame.distance:GetText() ~= lastDistText then ArrowFrame.distance:SetText(lastDistText) end
        ArrowFrame.distance:Show()
    else
        ArrowFrame.distance:Hide()
    end

    local r, g, b = self:ArrowAlignmentColor(orientation)
    if ArrowFrame.astral then
        ArrowFrame.arrow:SetVertexColor(1, 1, 1)
        ArrowFrame.crystal:SetVertexColor(0.16 + 0.84*r, 0.12 + 0.88*g, 0.08 + 0.92*b)
        if r == 0 and not ArrowFrame.aligned then
            QM.UI.Pop(ArrowFrame.crystal, 1.12)
            QM.UI.GuildFlash(ArrowFrame.arrowContainer, ArrowFrame.arrow)
        end
        ArrowFrame.aligned = r == 0
    else
        QM.UI.IconTint(ArrowFrame.arrow, r, g, b)
    end
    ArrowFrame.shadow:SetVertexColor(0, 0, 0, 0.45)

    DrawObjectiveText(self, waypoint)
end

-- Where the target lies, for places that show the way without being the
-- arrow (the tracker's line): the arrow's own arithmetic, asked directly - it
-- does not need the arrow to be on screen. Returns the direction relative to
-- where the player faces (radians, 0 = straight ahead, the arrow's rotation),
-- the distance in yards, and whether the player has arrived; or nil and why.
function QM:NavigationBearing()
    local waypoint = self.currentWaypoint
    if not waypoint then return nil, "none" end
    local x, y, instance = GetValidPlayerPosition()
    if not x or not y then return nil, "position" end
    local tx, ty, tInstance = GetValidWorldCoordinates(waypoint.x, waypoint.y, waypoint.mapId)
    if not tx or not ty then return nil, "target" end
    if not IsWaypointReachable(tInstance, instance) then return nil, "unreachable" end
    local angle, dist = HBD:GetWorldVector(instance, x, y, tx, ty)
    local facing = GetPlayerFacing and GetPlayerFacing()
    if not (angle and dist and facing) then return nil, "facing" end
    local arrival = QM.db and QM.db.profile.arrow.arrivalDist or 10
    return angle - facing, dist, dist < arrival
end

-- The colour the arrow takes for a direction: green when it is ahead, to red
-- when it is behind (the same steps as the arrow itself)
function QM:ArrowAlignmentColor(orientation)
    local a = math.abs(orientation or 0)
    while a > math.pi do a = a - 2 * math.pi end
    a = math.abs(a)
    if a < 0.15 then return 0, 1, 0.4 end
    if a < 0.4 then return 0.3, 1, 0.2 end
    if a < 0.8 then return 1, 0.95, 0 end
    if a < 1.3 then return 1, 0.6, 0 end
    if a < 2.0 then return 1, 0.3, 0 end
    return 1, 0.1, 0
end

-- The arrow's time of arrival text ("1m 12s"), as it shows it; "" where it
-- shows none
function QM:ArrowEtaText()
    local text = ArrowFrame and ArrowFrame.eta and ArrowFrame.eta.GetText and ArrowFrame.eta:GetText()
    return type(text) == "string" and text or ""
end

-- ============================================================================
-- Smooth Per-Frame Animation
-- Runs every frame (decoupled from the 7fps data tick) for fluid rotation
-- and a gentle float with a parallax drop shadow for depth.
-- ============================================================================

function QM:AnimateArrow(elapsed)
    local af = ArrowFrame
    if not af or not af:IsShown() then return end
    if not af.hasTarget or not af.arrow:IsShown() then return end

    local cur = QM.UI.BearingStep(af.displayOrientation, af.targetOrientation or 0, elapsed, ROTATION_SMOOTH)
    if cur ~= af.displayOrientation then
        af.displayOrientation = cur
        af.arrow:SetRotation(cur)
        if af.astral then af.crystal:SetRotation(cur) end
        af.shadow:SetRotation(cur)
    end

    -- Keep the float independent of rotation. The crystal follows the blade
    -- through its existing anchor. No anchor work at rest or in reduced motion.
    local bob = 0
    if af.directionKnown and QM.UI.AnimationsOn() then
        af.animTime = ((af.animTime or 0) + elapsed) % (2 * math.pi / BOB_SPEED)
        bob = math.sin(af.animTime * BOB_SPEED) * BOB_AMOUNT
        if af.lastBob and math.abs(bob - af.lastBob) < 0.12 then return end
    else
        af.animTime = nil
        if not af.lastBob or af.lastBob == 0 then return end
    end
    af.lastBob = bob
    af.arrow:SetPoint("CENTER", 0, bob)
    af.shadow:SetPoint("CENTER", 2.5, -3 + bob * 0.45)
end

-- ============================================================================
-- ETA Calculation
-- ============================================================================

-- Track time for accurate speed calculation
local ETA_STALE_AFTER = 1.5
local ETA_UPDATE_INTERVAL = 0.5  -- Update ETA every 0.5 seconds

function QM:UpdateETA(x, y, dist, elapsed)
    -- Initialize tracking data
    if not ArrowFrame.etaData then
        ArrowFrame.etaData = {
            lastX = x,
            lastY = y,
            lastTime = GetTime(),
            speeds = {},
            speedIndex = 1,
            lastETA = nil,
        }
        ArrowFrame.eta:SetText("")
        return
    end

    local data = ArrowFrame.etaData
    local currentTime = GetTime()
    local timeDelta = currentTime - data.lastTime

    -- Only update speed calculation every 0.5 seconds for accuracy
    if timeDelta < ETA_UPDATE_INTERVAL then
        -- Show cached ETA if available
        if data.lastETA and ArrowFrame.eta:GetText() ~= data.lastETA then
            ArrowFrame.eta:SetText(data.lastETA)
        end
        return
    end

    -- Calculate distance moved
    local dx = x - data.lastX
    local dy = y - data.lastY
    local moved = math.sqrt(dx * dx + dy * dy)

    -- Calculate speed (yards per second)
    local speed = 0
    if timeDelta > 0 then
        speed = moved / timeDelta
    end

    -- Update tracking data
    data.lastX = x
    data.lastY = y
    data.lastTime = currentTime

    -- Only store valid speeds (player is moving)
    if speed > 1 and speed < 500 then  -- Reasonable speed range (1-500 yd/s)
        data.lastMovement = currentTime
        data.speeds[data.speedIndex] = speed
        data.speedIndex = (data.speedIndex % 8) + 1  -- Keep last 8 samples
    elseif data.lastMovement and (speed >= 500 or currentTime - data.lastMovement >= ETA_STALE_AFTER) then
        -- Brief stops are common. After a longer pause or teleport discard the old pace.
        data.speeds, data.speedIndex, data.lastMovement = {}, 1, nil
    end

    -- Calculate average speed from samples (use ipairs-style loop, max 8 entries)
    local totalSpeed = 0
    local count = 0
    for idx = 1, 8 do
        local s = data.speeds[idx]
        if s and s > 1 then
            totalSpeed = totalSpeed + s
            count = count + 1
        end
    end

    if etaLocale ~= self.activeLocale then
        etaLocale = self.activeLocale
        fmtEtaSec, self._moveToCalcText = nil, nil
    end
    -- Display ETA (pre-computed format strings avoid concatenation)
    local etaText = ""
    if count > 0 and dist > 0 then
        local avgSpeed = totalSpeed / count
        local eta = dist / avgSpeed

        -- Sanity check
        if eta > 0 and eta < 36000 then  -- Max 10 hours
            if not fmtEtaSec then
                fmtEtaSec = "|cFFB8C6DA" .. L["ETA_SECONDS"] .. "|r"
                fmtEtaMin = "|cFFB8C6DA" .. L["ETA_MINUTES"] .. "|r"
                fmtEtaHr = "|cFFB8C6DA" .. L["ETA_HOURS"] .. "|r"
            end
            if eta < 60 then
                etaText = string.format(fmtEtaSec, math.floor(eta))
            elseif eta < 3600 then
                local mins = math.floor(eta / 60)
                local secs = math.floor(eta % 60)
                etaText = string.format(fmtEtaMin, mins, secs)
            else
                local hours = math.floor(eta / 3600)
                local mins = math.floor((eta % 3600) / 60)
                etaText = string.format(fmtEtaHr, hours, mins)
            end
        else
            etaText = ""
        end
    elseif count == 0 then
        -- No speed data yet - player might be standing still
        if not self._moveToCalcText then
            self._moveToCalcText = "|cFFADB9CC" .. L["MOVE_TO_CALCULATE"] .. "|r"
        end
        etaText = self._moveToCalcText
    end

    data.lastETA = etaText
    if ArrowFrame.eta:GetText() ~= etaText then ArrowFrame.eta:SetText(etaText) end
end

-- Reset ETA tracking when waypoint changes
function QM:ResetETATracking()
    if ArrowFrame then
        ArrowFrame.etaData = nil
        if ArrowFrame.eta and (ArrowFrame.eta:GetText() or "") ~= "" then ArrowFrame.eta:SetText("") end
    end
end

-- ============================================================================
-- Context Menu
-- ============================================================================

-- The arrow's place as text for the chat: the game's map pin link only goes
-- into a chat box that is open, and not every client shows it; the zone and
-- the coordinates always can be read - and "/qm way x y" takes them. The text
-- is put into the chat box (opened if it is not).
function QM:SharePositionInChat()
    local wp = self.currentWaypoint
    if not (wp and type(wp.x) == "number" and type(wp.y) == "number") then
        print(L["MSG_PREFIX"] .. " " .. L["SHARE_POSITION_NONE"])
        return false
    end
    local x, y = wp.x, wp.y
    if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end
    local zone
    if wp.mapId and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, wp.mapId)
        if ok and type(info) == "table" and type(info.name) == "string" then zone = info.name end
    end
    local text = string.format("%s%.1f, %.1f (/qm way %.1f %.1f)", zone and (zone .. " ") or "", x, y, x, y)
    local insert = _G.ChatEdit_InsertLink or (_G.ChatFrameUtil and _G.ChatFrameUtil.InsertLink)
    if insert and insert(text) then return true end
    local open = _G.ChatFrame_OpenChat or (_G.ChatFrameUtil and _G.ChatFrameUtil.OpenChat)
    if open then open(text) return true end
    print(L["MSG_PREFIX"] .. " " .. text)
    return false
end

function QM:ShowArrowContextMenu()
    -- Create a simple context menu (compatible with Classic)
    if not ArrowFrame.contextMenu then
        local menu = CreateFrame("Frame", "QuestMasterArrowContextMenu", ArrowFrame, "BackdropTemplate")
        menu:SetSize(160, 189)
        QM.UI.WindowTrim(menu, 10)
        menu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        menu:SetBackdropColor(select(1, QM:SkinColor("bgDarkest")), select(2, QM:SkinColor("bgDarkest")), select(3, QM:SkinColor("bgDarkest")), 0.95)
        menu:SetBackdropBorderColor(0.4, 0.35, 0.3, 1)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)

        -- Title
        local title = menu:CreateFontString(nil, "OVERLAY")
        title:SetFont(QM:GetFont(), 10, "OUTLINE")
        title:SetPoint("TOP", 0, -8)
        title:SetText(AccentCode() .. "QuestMaster|r")

        -- Buttons
        local buttonData = {
            {text = L["HIDE_ARROW"], func = function()
                QM.db.profile.arrow.enabled = false
                QM:UpdateArrowVisibility()
            end},
            {text = L["CLEAR_WAYPOINT"], func = function()
                QM:ClearWaypoint()
            end},
            {text = L["SHARE_POSITION_CHAT"], func = function()
                QM:SharePositionInChat()
            end},
            {text = L["FIND_NEAREST_AUTO"], func = function()
                -- Clear manual flag so auto-select can work again
                QM.manualWaypoint = false
                QM:AutoSelectBestWaypoint(true)
            end},
            -- Yards or meters, one click (its words follow what is on: see below)
            {unit = true, text = L["SWITCH_TO_METERS"], func = function()
                QM:ToggleDistanceUnit()
            end},
            {text = L["OPEN_SETTINGS"], func = function()
                QM:ToggleSettings()
            end},
            {text = L["CLOSE"], func = function() end},
        }

        local yOffset = -28
        for i, data in ipairs(buttonData) do
            local btn = CreateFrame("Button", nil, menu)
            btn:SetSize(150, 20)
            btn:SetPoint("TOP", 0, yOffset)

            btn.text = btn:CreateFontString(nil, "OVERLAY")
            btn.text:SetFont(QM:GetFont(), 9, "")
            btn.text:SetPoint("LEFT", 8, 0)
            btn.text:SetText(data.text)
            btn.text:SetTextColor(0.9, 0.9, 0.9)
            if data.unit then menu.unitButton = btn end

            btn:SetScript("OnEnter", function(self)
                self.text:SetTextColor(1, 0.85, 0)
            end)
            btn:SetScript("OnLeave", function(self)
                self.text:SetTextColor(0.9, 0.9, 0.9)
            end)
            btn:SetScript("OnClick", function()
                data.func()
                menu:Hide()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)

            yOffset = yOffset - 22
        end

        -- Close when clicking elsewhere.
        --
        -- This used to call the global MouseIsOver(), which is a helper from
        -- Blizzard's old FrameXML Lua, not an engine API. WoW Forever does not
        -- have it, so the call failed - and because it sits in OnUpdate it
        -- failed every frame (a player report showed 1600 errors), and the
        -- menu could never close. The frame method :IsMouseOver() is what the
        -- tracker's own menus already use (Tracker\Menu.lua, QuestTracker.lua)
        -- on the same clients, so this now does the same.
        --
        -- If a client had neither, the menu simply stops closing itself on an
        -- outside click. That is the safe direction: hiding on every click would
        -- also swallow clicks on the menu's own buttons, and it still has its
        -- Close button.
        local function IsCursorOver(frame)
            if frame.IsMouseOver then return frame:IsMouseOver() end
            if type(_G.MouseIsOver) == "function" then return _G.MouseIsOver(frame) end
            return nil
        end

        menu:SetScript("OnShow", function(self)
            self:SetScript("OnUpdate", function(s)
                if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then
                    if IsCursorOver(s) == false then
                        s:Hide()
                    end
                end
            end)
        end)

        -- Nothing to watch while hidden.
        menu:SetScript("OnHide", function(self)
            self:SetScript("OnUpdate", nil)
        end)

        menu:Hide()
        ArrowFrame.contextMenu = menu
    end

    -- Position and show
    local menu = ArrowFrame.contextMenu
    -- the unit line says what a click does
    if menu.unitButton then
        menu.unitButton.text:SetText(QM:DistanceInMeters() and L["SWITCH_TO_YARDS"] or L["SWITCH_TO_METERS"])
    end
    local cursorX, cursorY = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cursorX / scale, cursorY / scale)
    menu:Show()
end

-- ============================================================================
-- Auto Waypoint Selection
-- ============================================================================

-- Is the waypoint the player chose still theirs? A coordinate, a guide step
-- they picked, a quest still in the log - also while the log is being read
-- again: a zone change can leave activeQuests empty for a moment while the
-- client still has the quest (QuestMasterCompanion by SushiCode).
-- Only while there is still something to do there: an objective that is
-- done is not the player's choice any more - the arrow stayed on a full
-- "8/8" while the guide had long moved on (screenshot)
function QM:ManualWaypointHolds()
    local wp = self.currentWaypoint
    if not (self.manualWaypoint and wp) then return false end
    -- A giver is a place, even for an abandoned quest or one already handed in.
    if wp.source == "journalGiver" then return true end
    local questId = wp.questId
    if not questId or questId == 0 or wp.isManual then return true end
    -- The step of a route being played: its accept step has a quest that is
    -- not in the log yet, and that made the arrow drop it for some objective
    -- (found by SushiCode, QuestMasterCompanion). It is the route's until the
    -- route moves on or stops.
    if wp.fromRoute then
        local engine = QM.Routes and QM.Routes.Engine
        return engine ~= nil and engine.active ~= nil and not engine.active.paused
    end
    local quest = self.activeQuests and self.activeQuests[questId]
    local index = wp.objectiveIndex or 0
    if quest and index > 0 then
        local objective = quest.objectives and quest.objectives[index]
        return not (objective and objective.finished)
    end
    if wp.fromGuide then
        -- A pickup the player chose: until it is picked up
        if wp.guideKind == "ACCEPT" then
            return not quest and not (self.IsQuestCompleted and self:IsQuestCompleted(questId))
        end
        -- Another zone the guide pointed at: until the player is there
        if wp.guideKind == "ZONE" then
            local playerMap = self.GetPlayerPosition and select(3, self:GetPlayerPosition())
            return playerMap ~= wp.mapId
        end
        if not quest and not wp.guideKind then return true end
    end
    -- A quest giver picked on the map: until the quest is taken (it fell
    -- back to the nearest quest within seconds - the quest is not in the log)
    if wp.fromPin == "available" or wp.fromPin == "party" then
        return not (self.IsQuestCompleted and self:IsQuestCompleted(questId))
    end
    if quest then return true end
    if C_QuestLog and C_QuestLog.IsOnQuest then
        local ok, onQuest = pcall(C_QuestLog.IsOnQuest, questId)
        if ok and onQuest then return true end
    end
    return false
end

function QM:AutoSelectBestWaypoint(force)
    if not self.activeQuests then return end
    -- The player cleared the marker: it stays cleared until they choose a
    -- target (Crutchie)
    if self.waypointCleared then return end

    -- IMPORTANT: If auto-waypoint is disabled in settings and not forced, do nothing
    if QM.db.profile.auto.waypoint == false and not force then return end

    -- CRITICAL: ALWAYS respect manually set waypoints
    -- Only clear manual waypoint if the quest no longer exists (abandoned/completed)
    -- Capture currentWaypoint in local to avoid race condition
    -- A coordinate, a guide step the player picked (its quest is not in the
    -- log yet for an "accept"), a quest still in the log: kept
    local currentWP = self.currentWaypoint
    if self.manualWaypoint and currentWP then
        if self:ManualWaypointHolds() then return end
        -- The quest the player chose, its objective done: on to its next
        -- part - the next objective, then the hand-in - not to a quest of the
        -- arrow's choosing. A guide step goes back to the guide.
        local questId = currentWP.questId
        if questId and questId > 0 and not currentWP.fromGuide and self.activeQuests[questId]
            and self.SetWaypointForQuest then
            self:SetWaypointForQuest(questId)
            if self.currentWaypoint ~= currentWP and self:ManualWaypointHolds() then return end
        end
        -- Done, abandoned or handed in, or nothing known for its next part:
        -- the guide or the arrow chooses again
        self.manualWaypoint = false
        self.currentWaypoint = nil
    end

    -- With the guide on, the guide decides where the arrow points: one answer
    -- to "what next" instead of two that disagree.
    if self.Guide and self.Guide.ArrowStep then
        if self.Guide.FollowPlayer and self.Guide:ArrowStep() then self.Guide:FollowPlayer() end
        if self.Guide.PickupsFirst and self.Guide:ArrowStep() then self.Guide:PickupsFirst() end
        local step = self.Guide:ArrowStep()
        if step then
            local wp = self.currentWaypoint
            local same = wp and wp.fromGuide and wp.questId == step.questId
                and (wp.objectiveIndex or 0) == (step.objIndex or 0)
                and ((wp.inArea and step.kind == "OBJECTIVE") or (wp.x == step.x and wp.y == step.y))
            if not same then self.Guide:SetWaypointToCurrent(true) end
            return
        end
    end

    -- A quest the game is running a timer on goes first (the player's own
    -- choice, a manual waypoint, was handled above and still wins)
    local timedQuests
    local timerSetting = QM.db.profile.questTimer
    if timerSetting and timerSetting.enabled ~= false and timerSetting.priority ~= false
            and not self._noTimedPriority and self.QL and self.QL.GetTimedQuests then
        timedQuests = self.QL.GetTimedQuests(self.activeQuests)
        if timedQuests and next(timedQuests) == nil then timedQuests = nil end
    end

    -- If we already have a waypoint and it's not manual, check if still valid
    -- Re-capture currentWaypoint for this block (may have changed)
    currentWP = self.currentWaypoint
    -- The target is not on the timed quest: it is not kept just for being
    -- valid
    local timedElsewhere = false
    if timedQuests and currentWP and not (currentWP.questId and timedQuests[currentWP.questId]) then
        for questId in pairs(timedQuests) do
            local timedQuest = self.activeQuests[questId]
            if timedQuest and not timedQuest.isFailed then timedElsewhere = true break end
        end
    end
    -- 2.69.0: a target that is still good is kept - unless, on this regular check (every few
    -- seconds), something else is clearly nearer (see below, after the search). It was kept
    -- whatever turned up on the way: a quest taken or an objective reached on the walk to a far
    -- target waited until that target was done.
    local sticky
    if not force and not timedElsewhere and currentWP and not self.manualWaypoint then
        local quest = self.activeQuests[currentWP.questId]
        if quest then
            -- If quest is now complete, switch to turn-in (don't keep objective waypoint)
            if quest.isComplete then
                if currentWP.objectiveIndex == 0 then
                    sticky = currentWP -- Already pointing to turn-in, keep it
                end
                -- Quest complete but pointing to objective - need to switch to turn-in
                -- Fall through to find turn-in waypoint
            else
                -- Quest not complete - check if objective waypoint still valid
                if currentWP.objectiveIndex > 0 then
                    local obj = quest.objectives and quest.objectives[currentWP.objectiveIndex]
                    if obj and not obj.finished then
                        sticky = currentWP -- Objective not finished yet
                    end
                end
            end
        end
    end

    -- New tables every time. They were reused "to avoid garbage" - but the
    -- chosen one became the current waypoint, and the next search wrote its
    -- candidates straight into it: the arrow, told nothing had changed (the
    -- table compared with itself), kept steering to the old place while the
    -- world marker went to the new one (screenshot: 620 m one way, 588 m
    -- another, after a quest was done).
    local bestWP = {}
    local bestTurnInWP = {}

    local bestDistance = math.huge
    local foundBest = false
    local foundTurnIn = false
    local bestTurnInDist = math.huge
    -- The nearest place of a quest with a running timer
    local bestTimedWP = {}
    local bestTimedDist = math.huge
    local foundTimed = false

    -- Single loop: check both turn-ins and incomplete objectives
    local prioritizeTurnIn = QM.db.profile.auto.prioritizeTurnIn

    for questId, quest in pairs(self.activeQuests) do
        -- Inline: check if all objectives are finished
        local isFinished = quest.isComplete == 1 or quest.isComplete == true
        if quest.isComplete == -1 or quest.isFailed then
            isFinished = false
        elseif not isFinished and quest.objectives and #quest.objectives > 0 then
            isFinished = true
            for _, obj in ipairs(quest.objectives) do
                if not obj.finished then isFinished = false break end
            end
        end

        if isFinished then
            -- Quest complete - check for turn-in location
            do
                local loc = self:GetQuestTurnInLocation(questId)
                local locs = loc and {loc}
                if locs then
                    local dist = self:GetDistanceToPoint(locs[1].x, locs[1].y, locs[1].mapId)
                    if dist then
                        -- Track best turn-in separately for prioritization
                        if dist < bestTurnInDist then
                            bestTurnInDist = dist
                            foundTurnIn = true
                            bestTurnInWP.questId = questId
                            bestTurnInWP.objectiveIndex = 0
                            bestTurnInWP.x = locs[1].x
                            bestTurnInWP.y = locs[1].y
                            bestTurnInWP.mapId = locs[1].mapId
                            bestTurnInWP.description = "|cFF00FF00" .. L["TURN_IN"] .. ":|r " .. quest.title
                        end
                        if timedQuests and timedQuests[questId] and dist < bestTimedDist then
                            bestTimedDist = dist
                            foundTimed = true
                            bestTimedWP.questId = questId
                            bestTimedWP.objectiveIndex = 0
                            bestTimedWP.x = locs[1].x
                            bestTimedWP.y = locs[1].y
                            bestTimedWP.mapId = locs[1].mapId
                            bestTimedWP.description = "|cFF00FF00" .. L["TURN_IN"] .. ":|r " .. quest.title
                        end
                        -- Also track overall best
                        if dist < bestDistance then
                            bestDistance = dist
                            foundBest = true
                            bestWP.questId = questId
                            bestWP.objectiveIndex = 0
                            bestWP.x = locs[1].x
                            bestWP.y = locs[1].y
                            bestWP.mapId = locs[1].mapId
                            bestWP.description = "|cFF00FF00" .. L["TURN_IN"] .. ":|r " .. quest.title
                        end
                    end
                end
            end
        else
            -- Quest incomplete - check objectives
            local locs = self:GetQuestObjectiveLocationsFixed(questId)
            if locs then
                for i, obj in ipairs(quest.objectives) do
                    if not obj.finished and locs[i] and #locs[i] > 0 then
                        for _, loc in ipairs(locs[i]) do
                            local dist = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                            if dist and timedQuests and timedQuests[questId] and dist < bestTimedDist then
                                bestTimedDist = dist
                                foundTimed = true
                                bestTimedWP.questId = questId
                                bestTimedWP.objectiveIndex = i
                                bestTimedWP.x = loc.x
                                bestTimedWP.y = loc.y
                                bestTimedWP.mapId = loc.mapId
                                bestTimedWP.description = obj.text or quest.title
                            end
                            if dist and dist < bestDistance then
                                bestDistance = dist
                                foundBest = true
                                bestWP.questId = questId
                                bestWP.objectiveIndex = i
                                bestWP.x = loc.x
                                bestWP.y = loc.y
                                bestWP.mapId = loc.mapId
                                bestWP.description = obj.text or quest.title
                            end
                        end
                    end
                end
            end
        end
    end

    -- The guard above was let go for a timed quest, and none of its places
    -- is known: nothing to go to, so the target that was there stays as it
    -- would have (asked again without the timers)
    if timedElsewhere and not foundTimed then
        self._noTimedPriority = true
        pcall(self.AutoSelectBestWaypoint, self, force)
        self._noTimedPriority = nil
        return
    end

    -- The regular check, with a target that is still good: it stays unless another quest's
    -- objective or hand-in is CLEARLY nearer - 40 % of the way and 40 yards or more - so the
    -- arrow does not flip between two things about as far off. Another place of the same
    -- objective is not "another target" (the arrow walks round those itself, see above), and
    -- a running timer keeps what it has.
    if sticky then
        if foundTimed then return end
        local pick, pickDist
        if prioritizeTurnIn and foundTurnIn then
            pick, pickDist = bestTurnInWP, bestTurnInDist
        elseif foundBest then
            pick, pickDist = bestWP, bestDistance
        end
        if not pick then return end
        if pick.questId == sticky.questId and pick.objectiveIndex == sticky.objectiveIndex then return end
        local keepDist = self:GetDistanceToPoint(sticky.x, sticky.y, sticky.mapId)
        -- no distance to the kept target (another map): anything on this one is nearer
        if keepDist and not (pickDist < keepDist * 0.6 and keepDist - pickDist >= 40) then return end
    end

    -- A running timer outranks the other settings: it is the one thing that
    -- cannot wait
    if foundTimed then
        self:SetNewWaypoint(bestTimedWP)
        return
    end

    -- If prioritizing turn-ins and we found one, use it
    if prioritizeTurnIn and foundTurnIn then
        self:SetNewWaypoint(bestTurnInWP)
        return
    end

    if foundBest then
        self:SetNewWaypoint(bestWP)
    else
        self.currentWaypoint = nil
        if ArrowFrame then
            ArrowFrame.waypointChanged = true
        end
    end
end

function QM:SetNewWaypoint(waypoint)
    -- Check if waypoint actually changed (another table counts as changed)
    if not self.currentWaypoint or self.currentWaypoint ~= waypoint or
       self.currentWaypoint.x ~= waypoint.x or
       self.currentWaypoint.y ~= waypoint.y or
       self.currentWaypoint.mapId ~= waypoint.mapId then
        ArrowFrame.waypointChanged = true
        lastDistValue = -1  -- Reset distance text cache for new waypoint
        -- Reset ETA tracking for new waypoint
        self:ResetETATracking()
    end
    self.currentWaypoint = waypoint
end

-- ============================================================================
-- Visibility Controls
-- ============================================================================

function QM:UpdateArrowVisibility()
    if not ArrowFrame then return end
    if QM.db.profile.arrow.enabled and QM.db.profile.enabled then
        ArrowFrame:Show()
    else
        ArrowFrame:Hide()
    end
    -- 3.15.3: switched off just now (any of its switches: settings, tracker menu, minimap, key)
    local on = QM.db.profile.arrow.enabled and true or false
    if self.arrowWasOn and not on and self.OfferPointersOff then self:OfferPointersOff() end
    self.arrowWasOn = on
end

-- 3.15.3 (user_zu58olauwmljfsfs: "I turned it off, but it still shows up whenever I click on
-- something on the map"): the arrow is one of three things that point the way - the marker in the
-- world and the game's waypoint pin on the map have switches of their own (Settings > Navigation,
-- Settings > Map). The arrow switched off asks once whether they go too; nothing changes unasked.
function QM:OfferPointersOff()
    local arrow = self.db and self.db.profile and self.db.profile.arrow
    if not arrow or arrow.pointersAsked then return false end
    local WM = self.WorldMarker
    local marker = WM and WM.Supported and WM.Supported() and arrow.worldMarker ~= false
    local pin = C_Map and C_Map.SetUserWaypoint and arrow.mapWaypoint ~= false
    if not (marker or pin) then return false end
    if not (StaticPopupDialogs and StaticPopup_Show) then return false end
    arrow.pointersAsked = true
    StaticPopupDialogs["QUESTMASTER_POINTERS_OFF"] = {
        text = L["ARROW_OFF_OTHERS"],
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() QM:PointersOff() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("QUESTMASTER_POINTERS_OFF")
    return true
end

function QM:PointersOff()
    local arrow = self.db.profile.arrow
    arrow.worldMarker = false
    arrow.mapWaypoint = false
    local WM = self.WorldMarker
    if WM and WM.OnPinSettingChanged then pcall(WM.OnPinSettingChanged, WM) end
    print(L["MSG_PREFIX"] .. " " .. L["ARROW_OFF_OTHERS_DONE"])
end

function QM:UpdateArrowSettings()
    if not ArrowFrame then return end

    -- The style the player picked (Arrow tab)
    ApplyArrowArt(ArrowFrame)
    ArrowFrame.arrow:SetTexture(ArrowTexture())
    ArrowFrame.shadow:SetTexture(ArrowTexture())
    ApplyArrowSize()

    local scale = QM.db.profile.arrow.scale or 1.0
    -- The saved offsets are in the arrow's own scale: a new size would move the
    -- arrow (TOP, -100 at 150 percent is 150 down). They are converted, so the
    -- arrow stays where it is and only grows.
    local before = ArrowFrame.appliedScale
    if before and before ~= scale and scale > 0 then
        local arrow = QM.db.profile.arrow
        arrow.x = (arrow.x or 0) * before / scale
        arrow.y = (arrow.y or -100) * before / scale
    end
    ArrowFrame.appliedScale = scale
    ArrowFrame:SetScale(scale)

    local alpha = QM.db.profile.arrow.alpha or 1.0
    ArrowFrame:SetAlpha(alpha)

    -- Apply color
    self:SetArrowColor(QM.db.profile.arrow.color or "gold")

    -- Apply position
    ArrowFrame:ClearAllPoints()
    ArrowFrame:SetPoint(
        QM.db.profile.arrow.point or "TOP",
        UIParent,
        QM.db.profile.arrow.point or "TOP",
        QM.db.profile.arrow.x or 0,
        QM.db.profile.arrow.y or -100
    )
end

-- The colour a name stands for (Settings > Navigation > Color)
local function ArrowColorOf(colorName)
    local color
    if colorName == "class" then
        local _, class = UnitClass("player")
        local classColor = RAID_CLASS_COLORS[class]
        if classColor then
            color = {classColor.r, classColor.g, classColor.b}
        else
            color = ARROW_COLORS.gold
        end
    elseif colorName == "gold" and QM.Design and QM.Design.Active and QM.Design:Active() and QM.UI then
        -- The default colour is the accent of the design that is on; a colour
        -- the player picked stays
        local r, g, b = QM.UI.Accent()
        color = {r, g, b}
    else
        color = ARROW_COLORS[colorName] or ARROW_COLORS.gold
    end
    return color
end

-- 2.78.0: the arrow's colour as numbers (the line to the target takes it)
function QM:ArrowColorRGB()
    local arrow = QM.db and QM.db.profile and QM.db.profile.arrow
    local color = ArrowColorOf(arrow and arrow.color or "gold")
    return color[1], color[2], color[3]
end

function QM:SetArrowColor(colorName)
    if not ArrowFrame or not ArrowFrame.arrow then return end

    local color = ArrowColorOf(colorName)

    -- Apply to arrow textures
    if not ArrowFrame.astral then QM.UI.IconTint(ArrowFrame.arrow, color[1], color[2], color[3]) end

    -- Apply to glows with reduced intensity
    if ArrowFrame.outerGlow then
        ArrowFrame.outerGlow:SetVertexColor(color[1], color[2], color[3])
    end
    if ArrowFrame.innerGlow then
        ArrowFrame.innerGlow:SetVertexColor(color[1] * 0.7, color[2] * 0.7, color[3] * 0.7)
    end
    if ArrowFrame.trail then
        ArrowFrame.trail:SetVertexColor(color[1] * 0.8, color[2] * 0.8, color[3] * 0.8)
    end
    if ArrowFrame.shadow then
        ArrowFrame.shadow:SetVertexColor(0, 0, 0, 0.5)
    end
end

-- A design was chosen (or left): its picture and accent
function QM:RefreshArrowTheme()
    if ArrowFrame and ArrowFrame.arrow then self:UpdateArrowSettings() end
end

function QM:UpdateArrow()
    self:UpdateArrowVisibility()
    -- A new target first, then drawn: the other way round every new waypoint
    -- was measured once against the old target's place - and, standing at
    -- that place, the arrow took itself for arrived again and again (C stack
    -- overflow in NextSpawnPoint)
    if ArrowFrame then
        ArrowFrame.waypointChanged = true
    end
    self:DrawArrow(0)
end

function QM:UpdateArrowTarget()
    self:AutoSelectBestWaypoint()
end

function QM:SelectBestWaypoint()
    self:AutoSelectBestWaypoint(true)
end

-- Keep compatibility
function QM:UpdateArrowRotation()
    self:DrawArrow(0)
end
