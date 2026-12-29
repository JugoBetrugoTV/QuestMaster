--[[
    QuestMaster - zone levels on the continent map (2.88.0)
    -------------------------------------------------------
    The idea from Polestar (fitzforge/polestar, its world map zone info); the
    code and the numbers are QuestMaster's own: worked out from our creature
    data (QuestieDB's, as the rest of QuestMaster's).

    Each zone's level band = the 10th to the 90th percentile of the levels of
    its hostile normal creatures (not friendly to any side, not elite), each
    counted once per spawn point - so a few odd ones (a level 1 critter, a
    level 60 dragon) do not stretch it. Worked out once, the first time a
    continent map is shown.

    On a continent map: the zone's name and band at the zone's middle, coloured
    as a quest of that level would be for this character.

    Settings > Map, World map card: "Zone levels on the continent map" (map.zoneLevels).
    Nothing here has been seen in a game client.
]]

local addonName, QM = ...

local Z = {}
QM.ZoneLevels = Z

Z.LOW, Z.HIGH = 0.10, 0.90
Z.MIN_SPAWNS = 8          -- a zone with fewer counted creatures gets no band
Z.labels = {}

function Z:IsOn()
    local m = QM.db and QM.db.profile and QM.db.profile.map
    return not (m and m.zoneLevels == false)
end

-- The value at a share of a sorted, weighted list {{level, weight}, ...}
local function Percentile(sorted, total, share)
    local want, seen = total * share, 0
    for _, e in ipairs(sorted) do
        seen = seen + e[2]
        if seen >= want then return e[1] end
    end
    return sorted[#sorted] and sorted[#sorted][1]
end
Z.Percentile = Percentile

-- areaId -> {low, high, count}, from the creature data
function Z:Compute()
    if self.bands then return self.bands end
    local DB = QM.DB
    local bands = {}
    if not (DB and DB.npcData and DB.npcKeys) then self.bands = bands return bands end
    local K = DB.npcKeys
    local byZone = {}
    for _, row in pairs(DB.npcData) do
        local rank = tonumber(row[K.cRank or 6]) or 0
        local friendly = row[K.cFriendlyTo or 13]
        local low, high = tonumber(row[K.cLvlMin or 4]), tonumber(row[K.cLvlMax or 5])
        local spawns = row[K.cLocations or 7]
        if rank == 0 and (friendly == nil or friendly == "" or friendly == 0) and low and high and low > 1
                and type(spawns) == "table" then
            local level = (low + high) / 2
            for areaId, places in pairs(spawns) do
                local n = type(places) == "table" and #places or 0
                if n > 0 then
                    local z = byZone[areaId]
                    if not z then z = {list = {}, total = 0}; byZone[areaId] = z end
                    z.list[#z.list + 1] = {level, n}
                    z.total = z.total + n
                end
            end
        end
    end
    for areaId, z in pairs(byZone) do
        if z.total >= self.MIN_SPAWNS then
            table.sort(z.list, function(a, b) return a[1] < b[1] end)
            local low = math.floor(Percentile(z.list, z.total, self.LOW) + 0.5)
            local high = math.floor(Percentile(z.list, z.total, self.HIGH) + 0.5)
            bands[areaId] = {low = low, high = math.max(low, high), count = z.total}
        end
    end
    self.bands = bands
    return bands
end

-- uiMapId -> band, for the zones the area table knows
function Z:ByMap()
    if self.byMap then return self.byMap end
    local out = {}
    local DB = QM.DB
    for areaId, band in pairs(self:Compute()) do
        local mapId = DB and DB.GetZoneMapId and DB:GetZoneMapId(areaId)
        if mapId and not out[mapId] then out[mapId] = band end
    end
    self.byMap = out
    return out
end

function Z.BandText(band)
    if band.low == band.high then return tostring(band.low) end
    return band.low .. "-" .. band.high
end

-- The zones of a continent map: {mapId, name, x, y (0-1 on it), band}
function Z:Places(continentId)
    local list = {}
    if not (C_Map and C_Map.GetMapRectOnMap and C_Map.GetMapInfo) then return list end
    for mapId, band in pairs(self:ByMap()) do
        local info = C_Map.GetMapInfo(mapId)
        if info and info.parentMapID == continentId then
            local ok, left, right, top, bottom = pcall(C_Map.GetMapRectOnMap, mapId, continentId)
            if ok and left and right and top and bottom then
                list[#list + 1] = {mapId = mapId, name = info.name, x = (left + right) / 2, y = (top + bottom) / 2, band = band}
            end
        end
    end
    return list
end

local function IsContinent(mapId)
    local info = mapId and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    local types = Enum and Enum.UIMapType
    return info ~= nil and types ~= nil and info.mapType == types.Continent
end
Z.IsContinent = IsContinent

local function Canvas()
    local map = _G.WorldMapFrame
    if not map then return nil end
    if map.GetCanvas then
        local ok, canvas = pcall(map.GetCanvas, map)
        if ok and canvas then return canvas end
    end
    return map.ScrollContainer and map.ScrollContainer.Child or _G.WorldMapButton
end

function Z:Layer()
    local canvas = Canvas()
    if not (canvas and CreateFrame) then return nil end
    if not self.layer then
        self.layer = CreateFrame("Frame", nil, canvas)
        self.layer:EnableMouse(false)
    end
    if self.layer:GetParent() ~= canvas then self.layer:SetParent(canvas) end
    self.layer:ClearAllPoints()
    self.layer:SetAllPoints(canvas)
    self.layer:SetFrameLevel(math.min(((canvas.GetFrameLevel and canvas:GetFrameLevel()) or 1) + 50, 9000))
    return self.layer
end

local function HideLabel(label)
    label:Hide()
    if label.plate then label.plate:Hide() end
end

function Z:HideLabels()
    for _, label in ipairs(self.labels) do HideLabel(label) end
end

function Z:Draw()
    local map = _G.WorldMapFrame
    local mapId = map and map.GetMapID and map:GetMapID()
    if not (self:IsOn() and map and map.IsShown and map:IsShown() and IsContinent(mapId)) then
        self:HideLabels()
        return 0
    end
    local layer = self:Layer()
    if not layer then return 0 end
    local width, height = layer:GetWidth() or 0, layer:GetHeight() or 0
    if width <= 0 or height <= 0 then return 0 end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local places = self:Places(mapId)
    for i, p in ipairs(places) do
        local label = self.labels[i]
        if not label then
            label = layer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            label:SetJustifyH("CENTER")
            self.labels[i] = label
        end
        local mid = (p.band.low + p.band.high) / 2
        local c = QM.GetQuestDifficultyColor and QM:GetQuestDifficultyColor(math.floor(mid + 0.5)) or {r = 1, g = 0.82, b = 0}
        if type(c) ~= "table" then c = {r = 1, g = 0.82, b = 0} end
        label:SetText(string.format("%s\n%s", tostring(p.name), Z.BandText(p.band)))
        label:SetTextColor(c.r or 1, c.g or 0.82, c.b or 0)
        label:ClearAllPoints()
        label:SetPoint("CENTER", layer, "TOPLEFT", p.x * width, -p.y * height)
        if QM.UI.IsAstral() and not label.plate then
            local plate = QM.UI.ThreeSlice(layer, QM.UI.ArtRef("classic_zone"), "BACKGROUND", 1)
            plate.mid:SetPoint("TOPLEFT", label, "TOPLEFT", 0, 5)
            plate.mid:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 0, -5)
            plate:SetCapWidth(9)
            plate:SetColor(1, 1, 1, 0.87)
            label.plate = plate
        end
        if label.plate then label.plate:Show() end
        label:Show()
    end
    for i = #places + 1, #self.labels do HideLabel(self.labels[i]) end
    return #places
end

function Z:Initialize()
    if self.started then return end
    local map = _G.WorldMapFrame
    if not (map and hooksecurefunc) then return end
    self.started = true
    map:HookScript("OnShow", function() pcall(Z.Draw, Z) end)
    if map.SetMapID then hooksecurefunc(map, "SetMapID", function() pcall(Z.Draw, Z) end) end
    if map.OnMapChanged then hooksecurefunc(map, "OnMapChanged", function() pcall(Z.Draw, Z) end) end
end

-- the world map is the game's own: there at the login
if CreateFrame then
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:SetScript("OnEvent", function() Z:Initialize() end)
end
