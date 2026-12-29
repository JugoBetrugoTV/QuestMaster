--[[
    QuestMaster Coordinate Display
    ------------------------------
    A small movable readout of the player's position, plus the cursor position
    while the world map is open.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local L = QM.L

local CoordFrame = nil

local UPDATE_INTERVAL = 0.2
local elapsedSinceUpdate = 0

-- Avoid rebuilding the same string every tick
local lastX, lastY = -1, -1

local function FormatCoords(x, y)
    return string.format("%.1f, %.1f", x * 100, y * 100)
end

function QM:InitializeCoordinates()
    if CoordFrame then return end

    CoordFrame = CreateFrame("Frame", "QuestMasterCoordFrame", UIParent, "BackdropTemplate")
    CoordFrame:SetSize(110, 22)
    CoordFrame:SetPoint(
        QM.db.profile.coordinates.point or "TOP",
        UIParent,
        QM.db.profile.coordinates.point or "TOP",
        QM.db.profile.coordinates.x or 0,
        QM.db.profile.coordinates.y or -220
    )
    CoordFrame:SetFrameStrata("MEDIUM")
    CoordFrame:SetClampedToScreen(true)
    CoordFrame:EnableMouse(true)
    CoordFrame:SetMovable(true)
    CoordFrame:RegisterForDrag("LeftButton")

    CoordFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    local r, g, b = 0.035, 0.038, 0.048
    if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
    CoordFrame:SetBackdropColor(r, g, b, 0.85)
    CoordFrame:SetBackdropBorderColor(0.30, 0.27, 0.22, 0.9)

    CoordFrame.plate = QM.UI.NineSlice(CoordFrame, QM.UI.ArtRef("classic_field"), 7, nil, nil, "BORDER", 2)
    CoordFrame.text = CoordFrame:CreateFontString(nil, "OVERLAY")
    CoordFrame.text:SetFont(QM:GetFont(), 11, "")
    CoordFrame.text:SetPoint("CENTER")
    CoordFrame.text:SetTextColor(0.95, 0.95, 0.97)
    CoordFrame.text:SetText("--, --")

    CoordFrame:SetScript("OnDragStart", function(self)
        if not QM.db.profile.lockFrames then self:StartMoving() end
    end)
    CoordFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end
        local point, _, _, x, y = self:GetPoint()
        QM.db.profile.coordinates.point = point
        QM.db.profile.coordinates.x = x
        QM.db.profile.coordinates.y = y
    end)

    CoordFrame:SetScript("OnUpdate", function(_, elapsed)
        elapsedSinceUpdate = elapsedSinceUpdate + elapsed
        if elapsedSinceUpdate < UPDATE_INTERVAL then return end
        elapsedSinceUpdate = 0
        QM:UpdateCoordinates()
    end)

    QM.CoordFrame = CoordFrame
    self:UpdateCoordinateVisibility()
    self:InitializeMapCoordinates()
    self:StartCoordinateTickers()
end

function QM:UpdateCoordinates()
    if not CoordFrame or not CoordFrame:IsShown() then return end

    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId then
        CoordFrame.text:SetText("--, --")
        return
    end

    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then
        CoordFrame.text:SetText("--, --")
        return
    end

    local x, y = pos:GetXY()
    if not x or not y or (x == 0 and y == 0) then
        CoordFrame.text:SetText("--, --")
        return
    end

    -- Only touch the FontString when the displayed value actually changes
    local rx, ry = math.floor(x * 1000), math.floor(y * 1000)
    if rx ~= lastX or ry ~= lastY then
        lastX, lastY = rx, ry
        CoordFrame.text:SetText(FormatCoords(x, y))
    end
end

function QM:UpdateCoordinateVisibility()
    if not CoordFrame then return end
    if QM.db.profile.coordinates and QM.db.profile.coordinates.enabled then
        CoordFrame:Show()
    else
        CoordFrame:Hide()
    end
end

-- ============================================================================
-- Map and minimap coordinates
-- Same idea as Questie: the minimap keeps its zone text and gets the position
-- prefixed, the world map shows player and cursor position. Written against
-- our own settings and frames.
-- ============================================================================

local MapCoordFrame = nil
local MAP_INTERVAL = 0.1

-- Refresh timer for the world map readout, alive only while the map is open
local mapTicker = nil

local function StopMapTicker()
    if mapTicker then
        mapTicker:Cancel()
        mapTicker = nil
    end
end

local function StartMapTicker()
    if mapTicker or not (C_Timer and C_Timer.NewTicker) then return end
    mapTicker = C_Timer.NewTicker(MAP_INTERVAL, function()
        QM:UpdateMapCoordinates()
    end)
end

-- Remembered so disabling the option can put the original text back
local minimapTextHooked = false

local function Precision()
    local p = QM.db.profile.coordinates.precision
    if type(p) ~= "number" then p = 1 end
    return math.max(0, math.min(2, p))
end

local function FormatPair(x, y)
    local fmt = "%." .. Precision() .. "f, %." .. Precision() .. "f"
    return string.format(fmt, x * 100, y * 100)
end

-- Player position on the map they are actually standing in
local function PlayerPosition()
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId then return nil end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if not x or not y or (x == 0 and y == 0) then return nil end
    return x, y
end

-- Cursor position relative to the open world map canvas
local function CursorPosition()
    if not WorldMapFrame or not WorldMapFrame:IsVisible() then return nil end
    local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
    if not canvas then return nil end

    local cx, cy = GetCursorPosition()
    local scale = canvas:GetEffectiveScale()
    if not cx or not cy or not scale or scale == 0 then return nil end

    local left, top = canvas:GetLeft(), canvas:GetTop()
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    if not left or not top or not width or not height or width == 0 or height == 0 then
        return nil
    end

    local x = (cx / scale - left) / width
    local y = (top - cy / scale) / height
    -- Outside the canvas is not an error, just nothing to show
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return x, y
end

function QM:UpdateMinimapCoordinates()
    if not MinimapZoneText then return end

    if not QM.db.profile.coordinates.showOnMinimap then
        if minimapTextHooked then
            MinimapZoneText:SetText(GetMinimapZoneText and GetMinimapZoneText() or "")
            minimapTextHooked = false
        end
        return
    end

    local x, y = PlayerPosition()
    local zone = GetMinimapZoneText and GetMinimapZoneText() or ""
    local text = x and ("(" .. FormatPair(x, y) .. ") " .. zone) or zone
    -- Four times a second: set only when it reads differently
    if text ~= MinimapZoneText:GetText() then MinimapZoneText:SetText(text) end
    if x then minimapTextHooked = true end
end

function QM:UpdateMapCoordinates()
    if not MapCoordFrame then return end

    if not QM.db.profile.coordinates.showOnMap or not WorldMapFrame or not WorldMapFrame:IsVisible() then
        MapCoordFrame:Hide()
        return
    end

    if MapCoordFrame.apartFromMap then
        local mapScale, uiScale = WorldMapFrame:GetEffectiveScale(), UIParent:GetEffectiveScale()
        if mapScale and uiScale and uiScale > 0 and mapScale > 0 then
            MapCoordFrame:SetScale(mapScale / uiScale)
        end
    end
    local classic = QM.UI.IsAstral()
    if classic ~= MapCoordFrame.classic then
        MapCoordFrame.classic = classic
        if classic and not MapCoordFrame.band then
            MapCoordFrame.band = QM.UI.FolioBand(MapCoordFrame, "folio_oak")
            local compass = MapCoordFrame:CreateTexture(nil, "ARTWORK")
            compass:SetSize(19, 19)
            compass:SetPoint("LEFT", 10, 0)
            compass:SetTexture(QM.UI.Icon("folio_guide"))
            MapCoordFrame.compass = compass
        end
        if MapCoordFrame.band then
            MapCoordFrame.band:SetShown(classic)
            MapCoordFrame.compass:SetShown(classic)
        end
        MapCoordFrame.text:ClearAllPoints()
        MapCoordFrame.text:SetPoint("CENTER", classic and 10 or 0, 0)
        MapCoordFrame:SetHeight(classic and 27 or 20)
        MapCoordFrame.lastText = nil
    end

    local parts = {}
    local px, py = PlayerPosition()
    if px then
        table.insert(parts, AccentCode() .. L["COORD_PLAYER"] .. ":|r " .. FormatPair(px, py))
    end
    local cx, cy = CursorPosition()
    if cx then
        table.insert(parts, (classic and "|cFFFFDEA0" or "|cFF88CCFF") .. L["COORD_CURSOR"] .. ":|r " .. FormatPair(cx, cy))
    end

    if #parts == 0 then MapCoordFrame:Hide(); return end
    local text = table.concat(parts, "   ")
    if text ~= MapCoordFrame.lastText then
        MapCoordFrame.lastText = text
        MapCoordFrame.text:SetText(text)
        MapCoordFrame:SetWidth(classic and math.ceil(MapCoordFrame.text:GetStringWidth()) + 48 or 300)
    end
    if not MapCoordFrame:IsShown() then
        MapCoordFrame:Show()
        if classic then QM.UI.FadeIn(MapCoordFrame, 0.18, 5) end
    end
end

function QM:InitializeMapCoordinates()
    if MapCoordFrame or not WorldMapFrame then return end

    -- Where the game's gamepad mode is on (or the player asked for it) the
    -- readout is not a child of the map: the map's own code goes through its
    -- children when it opens, and that ended in "action blocked". It hangs on
    -- the screen instead and follows the map's bottom edge; the map's scale
    -- is handed over in UpdateMapCoordinates.
    local apart = QM.UseCanvasPins and QM:UseCanvasPins()
    MapCoordFrame = CreateFrame("Frame", "QuestMasterMapCoords", apart and UIParent or WorldMapFrame)
    MapCoordFrame.apartFromMap = apart and true or false
    MapCoordFrame:EnableMouse(false)
    MapCoordFrame:SetSize(300, 20)
    MapCoordFrame:SetFrameStrata("TOOLTIP")
    MapCoordFrame:SetPoint("BOTTOM", WorldMapFrame, "BOTTOM", 0, 8)

    MapCoordFrame.text = MapCoordFrame:CreateFontString(nil, "OVERLAY")
    MapCoordFrame.text:SetFont(QM:GetFont(), 12, "OUTLINE")
    MapCoordFrame.text:SetPoint("CENTER")
    MapCoordFrame.text:SetTextColor(0.95, 0.95, 0.97)

    -- This readout cannot drive itself: OnUpdate never runs on a hidden frame,
    -- and the readout starts hidden and hides itself whenever the map is closed
    -- or the option is off. So the refresh is driven from the world map's own
    -- show/hide instead, and only while the map is actually open.
    WorldMapFrame:HookScript("OnShow", function()
        StartMapTicker()
        QM:UpdateMapCoordinates()
    end)
    WorldMapFrame:HookScript("OnHide", function()
        StopMapTicker()
        MapCoordFrame:Hide()
    end)

    MapCoordFrame:Hide()

    -- The map can already be open when a /reload happens
    if WorldMapFrame:IsVisible() then
        StartMapTicker()
        QM:UpdateMapCoordinates()
    end
end

-- The standalone readout only ticks while it is shown, so the minimap text is
-- driven by its own timer instead - it has to work with the readout disabled.
local minimapTicker = nil

function QM:StartCoordinateTickers()
    if minimapTicker or not C_Timer or not C_Timer.NewTicker then return end
    minimapTicker = C_Timer.NewTicker(0.25, function()
        if QM.db and QM.db.profile and QM.db.profile.coordinates then
            QM:UpdateMinimapCoordinates()
        end
    end)
end

-- ============================================================================
-- /way, written as for TomTom (2.73.0)
-- ============================================================================
-- After Shortest Path Forever's Core/Way.lua (cjber, GPL-3.0): `[#mapID] [zone] x y
-- [title]`, x and y from 0 to 100. With no map and no zone, the point is on the map the
-- player stands on. A decimal comma reads as a point, and a comma straight after x
-- separates it from y ("45,2 61,8", "45.2, 61.8"). Guides and websites print TomTom's
-- /way lines; "/qm way" takes them, and so does /way itself while nothing else has it.

-- Zone names folded: lower case, no spaces or punctuation ("dunmorogh", "dun morogh")
local function FoldName(name)
    return (string.lower(tostring(name or "")):gsub("[%s%p]", ""))
end

-- Every map under the continent the player stands on, by folded name (built on the
-- first /way that names a zone, once it found any)
local wayZones
local function WayZones()
    if wayZones then return wayZones end
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo and C_Map.GetMapChildrenInfo) then return {} end
    local root = C_Map.GetBestMapForUnit("player")
    local info = root and C_Map.GetMapInfo(root)
    while info and info.parentMapID and info.parentMapID ~= 0 do
        local parent = C_Map.GetMapInfo(info.parentMapID)
        if not parent then break end
        root, info = info.parentMapID, parent
    end
    local ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local found = {}
    local ok, children = pcall(C_Map.GetMapChildrenInfo, root, nil, true)
    for _, child in ipairs(ok and children or {}) do
        local key = FoldName(child.name)
        local held = found[key]
        -- A city and a micro map can share a name; the zone is the one meant
        if key ~= "" and (not held or (held.mapType ~= ZONE and child.mapType == ZONE)) then
            found[key] = child
        end
    end
    if next(found) then wayZones = found end
    return found
end
QM.WayZonesForTests = function(reset) if reset then wayZones = nil end return WayZones() end

-- The map a zone name means: its exact name, else the one zone it begins, else the one
-- zone it is part of ("barrens"). nil and why not.
local function ZoneMap(name)
    local key, list = FoldName(name), WayZones()
    if list[key] then return list[key].mapID end
    local matches = {}
    for _, inside in ipairs({false, true}) do
        for folded, info in pairs(list) do
            local at = key ~= "" and folded:find(key, 1, true)
            if at and (inside or at == 1) then matches[#matches + 1] = info.name end
        end
        if matches[1] then break end
    end
    if #matches == 1 then return list[FoldName(matches[1])].mapID end
    if #matches > 1 then
        table.sort(matches)
        return nil, string.format(L["WAY_ZONE_AMBIGUOUS"], name, table.concat(matches, ", "))
    end
    return nil, string.format(L["WAY_NO_ZONE"], name)
end

-- "45", "45.5", "45." and ".5", from 0 to 100
local function Percent(token)
    local value = token and (token:match("^%d+%.?%d*$") or token:match("^%.%d+$")) and tonumber(token)
    if value and value >= 0 and value <= 100 then return value end
    return nil
end

-- The map, the point on it (0-1) and the title a /way line names; or nil and why not
function QM:ParseWay(message)
    message = tostring(message or ""):gsub("(%d)[%.,]%s+(%d)", "%1 %2")
    local tokens = {}
    for token in message:gmatch("%S+") do tokens[#tokens + 1] = (token:gsub("(%d),(%d)", "%1.%2")) end
    local mapId, at
    local id = tokens[1] and tokens[1]:match("^#(%d+)$")
    if id then
        mapId, at = tonumber(id), 2
        if not (mapId and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)) then
            return nil, nil, nil, nil, string.format(L["WAY_NO_MAP"], tokens[1])
        end
    else
        -- The zone is every word before the first two numbers
        for index = 1, #tokens - 1 do
            if Percent(tokens[index]) and Percent(tokens[index + 1]) then at = index break end
        end
        if not at then return nil, nil, nil, nil, L["MSG_INVALID_COORDS"] end
        if at > 1 then
            local err
            mapId, err = ZoneMap(table.concat(tokens, " ", 1, at - 1))
            if not mapId then return nil, nil, nil, nil, err end
        else
            mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            if not mapId then return nil, nil, nil, nil, L["MSG_NO_MAP"] end
        end
    end
    local x, y = Percent(tokens[at]), Percent(tokens[at + 1])
    if not (x and y) then return nil, nil, nil, nil, L["MSG_INVALID_COORDS"] end
    local title = table.concat(tokens, " ", at + 2)
    return mapId, x / 100, y / 100, title ~= "" and title or nil
end

-- /way of our own, at login, once every addon has loaded - only while TomTom is not
-- there and no other addon (Shortest Path Forever, Polestar, ...) has a /way
function QM:WaySlashTaken()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(loaded) == "function" then
        local ok, isLoaded = pcall(loaded, "TomTom")
        if ok and isLoaded then return true end
    end
    for key, value in pairs(_G) do
        if type(key) == "string" and type(value) == "string" and key ~= "SLASH_QUESTMASTERWAY1"
            and key:find("^SLASH_") and value:lower() == "/way" then
            return true
        end
    end
    return false
end

function QM:ClaimWaySlash()
    if self.WaySlashTaken and self:WaySlashTaken() or type(SlashCmdList) ~= "table" then return false end
    _G.SLASH_QUESTMASTERWAY1 = "/way"
    SlashCmdList.QUESTMASTERWAY = function(msg) QM:HandleWayCommand(msg) end
    return true
end
