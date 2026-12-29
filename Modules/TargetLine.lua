--[[
    QuestMaster Target Line (2.78.0)
    --------------------------------
    A dotted line from the player to where the arrow points: on the minimap
    and on the world map (Settings > Navigation > Line to the target, each on
    its own; on for everyone).

    The line is straight - addons get no paths around houses or through
    doors - and only on the maps: the game lets addons draw nothing on the
    ground of the world. It shows the way only where the player and the
    target are on the same continent (the same instance of the world).

    Minimap: a dot every few yards from the player towards the target, given
    to HereBeDragons-Pins with world coordinates like the patrol dots: the
    library turns and moves them with the minimap and hides those past its
    rim. Drawn again when the player has moved a little or the target changed.

    World map: dots on a layer over the map's canvas, as many as fit the line
    on screen. The layer counters the canvas's zoom (Blizzard's and OpenMap's),
    so the dots keep their size and spacing at every zoom. Drawn again when
    the map, its zoom, the player or the target changed - only while the map
    is open (the layer's own OnUpdate).

    The colour is the arrow's (Settings > Navigation > Color).
]]

local addonName, QM = ...

QM.TargetLine = QM.TargetLine or {}
local TL = QM.TargetLine

TL.MINIMAP_STEP = 10      -- yards between the dots on the minimap
TL.MINIMAP_START = 8      -- the first one this far from the player (not on the player's own arrow)
TL.MINIMAP_REACH = 500    -- yards: the farthest a dot goes (the minimap hides those past its rim)
TL.MINIMAP_MAX = 60
TL.STOP_SHORT = 6         -- yards before the target: its own mark stands there
TL.MOVE_YARDS = 2         -- the player this far on: the minimap's dots again
TL.MAP_STEP = 11          -- the map's units between dots (a constant size on screen)
TL.MAP_MAX = 300
TL.MAP_START = 7          -- clear of the player's own arrow on the map
TL.DOT_MINIMAP, TL.DOT_MAP = 4, 5
TL.TICK = 0.2
TL.MAP_LEVEL = 600        -- above the map's canvas (2.79.5: +90 was under the quest areas)
TL.MAP_FRAME_LEVEL = 2010 -- 2.79.7: at least this - the map's pins and areas stand at about 2000

local DOT_ART = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\disc"

-- Use the two existing map clocks. Change only the last and next facet
-- between redraws, regardless of the total length of the route.
local function TrailArt()
    return QM.UI and QM.UI.Icon and QM.UI.Icon("atlas_trail") or DOT_ART
end

-- Track a facet by index instead of dividing the entire session time by
-- a changing dot count. Walking across a step boundary no longer makes the
-- highlight jump backwards. Only the leading edge and its wake change tint.
local mini, world = {field = "miniShine"}, {field = "mapShine"}
local function Shine(state, dots, count, art, r, g, b, alpha)
    local head, wake
    if count > 1 and art ~= DOT_ART and QM.UI.AnimationsOn() then
        local tick = math.floor(GetTime() / TL.TICK)
        if tick ~= state.tick then
            state.index = (state.index or 0) % count + 1
            state.tick = tick
        end
        if state.index > count then state.index = 1 end
        local dot = dots[state.index]
        head = dot.dot or dot.tex
        if state.index > 1 then
            local prior = dots[state.index - 1]
            wake = prior.dot or prior.tex
        end
    else
        state.index, state.tick = nil, nil
    end
    local last = TL[state.field]
    if last == head and state.wake == wake then return end
    if state.wake then state.wake:SetVertexColor(r, g, b, alpha) end
    if last and last ~= wake then last:SetVertexColor(r, g, b, alpha) end
    if wake then wake:SetVertexColor(0.5 + r * 0.5, 0.42 + g * 0.55, 0.21 + b * 0.6, 1) end
    if head then head:SetVertexColor(1, 0.97, 0.78, 1) end
    TL[state.field], state.wake = head, wake
end

local function Settings()
    return QM.db and QM.db.profile and QM.db.profile.arrow or nil
end

function TL:MinimapOn()
    local s = Settings()
    return s ~= nil and s.targetLineMinimap ~= false
end

function TL:MapOn()
    local s = Settings()
    return s ~= nil and s.targetLineMap ~= false
end

-- ----------------------------------------------------------------------------
-- The places of the dots (no frames: the tests ask these)
-- ----------------------------------------------------------------------------

-- Along the line from a to b: a dot `start` from a, then every `step`, up to
-- `reach` from a and `stopShort` before b; at most `max`. {{x, y}, ...}, and
-- the line's length.
-- The renderer uses these numbers directly. Along keeps its table-returning
-- interface for callers that need the individual positions.
local function Line(ax, ay, bx, by, start, step, reach, stopShort, max)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    if not (length > 0) or not (step and step > 0) then return 0, length end
    local last = length - (stopShort or 0)
    if reach and reach < last then last = reach end
    local count = math.floor((last - start) / step) + 1
    return math.max(0, math.min(count, max or 1000)), length, dx / length, dy / length
end

function TL.Along(ax, ay, bx, by, start, step, reach, stopShort, max)
    start = start or 0
    local count, length, ux, uy = Line(ax, ay, bx, by, start, step, reach, stopShort, max)
    local out = {}
    for i = 1, count do
        local d = start + (i - 1) * step
        out[i] = {ax + ux * d, ay + uy * d}
    end
    return out, length
end

-- ----------------------------------------------------------------------------
-- Where the player and the target are
-- ----------------------------------------------------------------------------

local function HBD() return QM.HBD end

function TL:PlayerWorld()
    local lib = HBD()
    if not lib then return nil end
    if QM.GetPlayerPosition then
        local x, y, mapId = QM:GetPlayerPosition()
        if x and y and mapId then
            local wx, wy, instance = lib:GetWorldCoordinatesFromZone(x, y, mapId)
            if wx then return wx, wy, instance end
        end
    end
    if lib.GetPlayerWorldPosition then
        local ok, wx, wy, instance = pcall(lib.GetPlayerWorldPosition, lib)
        if ok and wx then return wx, wy, instance end
    end
    return nil
end

-- The target in the world: the arrow's waypoint (0-1 on its map)
function TL:TargetWorld()
    local wp = QM.currentWaypoint
    local lib = HBD()
    if not (lib and type(wp) == "table" and type(wp.x) == "number" and type(wp.y) == "number"
            and type(wp.mapId) == "number") then
        return nil
    end
    local wx, wy, instance = lib:GetWorldCoordinatesFromZone(wp.x, wp.y, wp.mapId)
    if not wx then return nil end
    return wx, wy, instance
end

function TL:Color()
    if QM.ArrowColorRGB then
        local ok, r, g, b = pcall(QM.ArrowColorRGB, QM)
        if ok and r then return r, g, b end
    end
    return 1, 0.82, 0
end

-- ----------------------------------------------------------------------------
-- The minimap
-- ----------------------------------------------------------------------------

local minimapPool, miniUsed = {}, 0

local function MinimapDot(i)
    if minimapPool[i] then return minimapPool[i] end
    local frame = CreateFrame("Frame", nil, Minimap)
    frame:SetSize(TL.DOT_MINIMAP, TL.DOT_MINIMAP)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(6)          -- over the patrol dots (5), under the quest pins
    frame.shadow = frame:CreateTexture(nil, "BACKGROUND")
    frame.shadow:SetPoint("CENTER")
    frame.shadow:SetSize(TL.DOT_MINIMAP + 2, TL.DOT_MINIMAP + 2)
    frame.shadow:SetVertexColor(0, 0, 0, 0.6)
    frame.dot = frame:CreateTexture(nil, "ARTWORK")
    frame.dot:SetAllPoints()
    frame:Hide()
    minimapPool[i] = frame
    return frame
end

-- HereBeDragons updates an already registered world icon in place. Only
-- detach the unused tail on shortening, or all pins on release.
local function TrimMinimap(n)
    local pins = QM.HBDPins
    for i = n + 1, miniUsed do
        local dot = minimapPool[i]
        dot:Hide()
        if pins then pins:RemoveMinimapIcon("QuestMasterLine", dot) end
    end
    miniUsed = n
end

function TL:ReleaseMinimap()
    TrimMinimap(0)
    self.minimapKey, self.miniShine = nil, nil
    mini.wake, mini.tick, mini.index = nil, nil, nil
end

function TL:MinimapDotCount() return miniUsed end

function TL:UpdateMinimap()
    local pins = QM.HBDPins
    if not (self:MinimapOn() and pins and pins.AddMinimapIconWorld and Minimap and CreateFrame) then
        if miniUsed > 0 or self.minimapKey then self:ReleaseMinimap() end
        return
    end
    local tx, ty, tInstance = self:TargetWorld()
    local px, py, pInstance
    if tx then px, py, pInstance = self:PlayerWorld() end
    if not (px and tx) or pInstance ~= tInstance then
        if miniUsed > 0 or self.minimapKey then self:ReleaseMinimap() end
        return
    end
    local r, g, b = self:Color()
    local cx, cy = math.floor(px / self.MOVE_YARDS), math.floor(py / self.MOVE_YARDS)
    local art = TrailArt()
    if self.minimapKey and mini.instance == tInstance and mini.x == cx and mini.y == cy
        and mini.tx == tx and mini.ty == ty and mini.r == r and mini.g == g and mini.b == b
        and mini.art == art then
        Shine(mini, minimapPool, miniUsed, art, r, g, b, 0.95)
        return
    end
    local count, _, ux, uy = Line(px, py, tx, ty, self.MINIMAP_START, self.MINIMAP_STEP,
        self.MINIMAP_REACH, self.STOP_SHORT, self.MINIMAP_MAX)
    local size = self.DOT_MINIMAP + (art ~= DOT_ART and 1 or 0)
    for i = 1, count do
        local dot = MinimapDot(i)
        if dot.art ~= art then
            dot.art = art
            dot.dot:SetTexture(art)
            dot.shadow:SetTexture(art)
            dot:SetSize(size, size)
            dot.shadow:SetSize(size + 2, size + 2)
        end
        if dot.r ~= r or dot.g ~= g or dot.b ~= b or dot.dot == self.miniShine or dot.dot == mini.wake or i > miniUsed then
            dot.dot:SetVertexColor(r, g, b, 0.95)
            dot.r, dot.g, dot.b = r, g, b
        end
        local d = self.MINIMAP_START + (i - 1) * self.MINIMAP_STEP
        pins:AddMinimapIconWorld("QuestMasterLine", dot, tInstance, px + ux * d, py + uy * d, false)
    end
    TrimMinimap(count)
    mini.instance, mini.x, mini.y, mini.tx, mini.ty = tInstance, cx, cy, tx, ty
    mini.r, mini.g, mini.b, mini.art = r, g, b, art
    self.minimapKey, self.miniShine, mini.wake = true, nil, nil
    Shine(mini, minimapPool, miniUsed, art, r, g, b, 0.95)
end

-- ----------------------------------------------------------------------------
-- The world map
-- ----------------------------------------------------------------------------

local layer
local mapDots, mapUsed = {}, 0

-- 2.79.7: the map's own canvas first (GetCanvas, as the map's pins and RXP find it); an old
-- WorldMapButton only where there is no other
local function Canvas()
    local map = WorldMapFrame
    if not map then return nil end
    if map.GetCanvas then
        local ok, canvas = pcall(map.GetCanvas, map)
        if ok and canvas then return canvas end
    end
    if map.ScrollContainer and map.ScrollContainer.Child then return map.ScrollContainer.Child end
    return WorldMapButton
end
TL.Canvas = Canvas

-- The layer's frame level: the map's pins and quest areas stand at about 2000 whatever the
-- canvas's own level is (RXP draws its lines at 2010) - canvas + 600 was still under them
-- (rinnegan10 on 2.79.5). Never under the canvas + MAP_LEVEL it had.
function TL.LayerLevel(canvas)
    local base = (canvas and canvas.GetFrameLevel and canvas:GetFrameLevel()) or 1
    return math.min(math.max(base + TL.MAP_LEVEL, TL.MAP_FRAME_LEVEL), 9000)
end

-- How much bigger the canvas is drawn than the map's frame (its zoom): the
-- layer takes the opposite, so its dots keep one size on screen
local function CanvasZoom(canvas)
    local map = WorldMapFrame
    if not (canvas and map and canvas.GetEffectiveScale and map.GetEffectiveScale) then return 1 end
    -- (the canvas's own scale: not the layer's, which is the one being set)
    local c, m = canvas:GetEffectiveScale(), map:GetEffectiveScale()
    if type(c) ~= "number" or type(m) ~= "number" or c <= 0 or m <= 0 then return 1 end
    return c / m
end
TL.CanvasZoom = CanvasZoom

local function MapDot(i)
    local dot = mapDots[i]
    if dot then return dot end
    dot = {}
    dot.shadow = layer:CreateTexture(nil, "ARTWORK")
    dot.shadow:SetSize(TL.DOT_MAP + 2, TL.DOT_MAP + 2)
    dot.shadow:SetVertexColor(0, 0, 0, 0.55)
    dot.tex = layer:CreateTexture(nil, "OVERLAY")
    dot.tex:SetSize(TL.DOT_MAP, TL.DOT_MAP)
    dot.shadow:SetPoint("CENTER", dot.tex, "CENTER")
    mapDots[i] = dot
    return dot
end

function TL:ReleaseMap()
    for i = 1, mapUsed do
        mapDots[i].tex:Hide()
        mapDots[i].shadow:Hide()
    end
    mapUsed = 0
    self.mapKey, self.mapShine = nil, nil
    world.wake, world.tick, world.index = nil, nil, nil
end

function TL:MapDotCount() return mapUsed end

-- A point of the world on the map shown (0-1), nil when it is not on its continent
TL.WORLD_MAP_ID = 947
local function OnMap(lib, mapId, wx, wy, instance)
    -- 3.15.3 (TheSunnyMachine: the line did not show with OpenMap, for a moment while zooming):
    -- the world map of Azeroth - OpenMap's stitched map shows it - has no place of its own in the
    -- world; the library puts a point on it, as it does for the map's icons (MapCanvasPins)
    if mapId == TL.WORLD_MAP_ID then
        if type(lib.GetAzerothWorldMapCoordinatesFromWorld) ~= "function" then return nil end
        local x, y = lib:GetAzerothWorldMapCoordinatesFromWorld(wx, wy, instance)
        if type(x) ~= "number" or type(y) ~= "number" then return nil end
        return x, y
    end
    local _, _, mapInstance = lib:GetWorldCoordinatesFromZone(0.5, 0.5, mapId)
    if mapInstance == nil or mapInstance ~= instance then return nil end
    local x, y = lib:GetZoneCoordinatesFromWorld(wx, wy, mapId, true)
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return x, y
end

function TL:UpdateMap()
    if not layer then return end
    local lib = HBD()
    local map = WorldMapFrame
    local mapId = map and map.GetMapID and map:GetMapID()
    if not (self:MapOn() and lib and mapId) then
        if mapUsed > 0 or self.mapKey then self:ReleaseMap() end
        return
    end
    local canvas = layer:GetParent()
    local zoom = CanvasZoom(canvas)
    local want = 1 / zoom
    if math.abs((layer:GetScale() or 1) - want) > want * 0.001 then layer:SetScale(want) end
    local tx, ty, tInstance = self:TargetWorld()
    local px, py, pInstance
    if tx then px, py, pInstance = self:PlayerWorld() end
    local ax, ay, bx, by
    if px and tx and pInstance == tInstance then
        ax, ay = OnMap(lib, mapId, px, py, pInstance)
        bx, by = OnMap(lib, mapId, tx, ty, tInstance)
    end
    local w, h = layer:GetWidth(), layer:GetHeight()
    if not (ax and bx and w and h and w > 0 and h > 0) then
        if mapUsed > 0 or self.mapKey then self:ReleaseMap() end
        return
    end
    local r, g, b = self:Color()
    local key = string.format("%d:%.4f:%.4f:%.4f:%.4f:%.1f:%.1f:%.2f:%.2f:%.2f", mapId, ax, ay, bx, by, w, h, r, g, b)
    local art = TrailArt()
    if key == self.mapKey and self.mapArt == art then
        Shine(world, mapDots, mapUsed, art, r, g, b, 0.9)
        return
    end
    self.mapArt, self.mapShine, world.wake = art, nil, nil
    self.mapKey = key
    -- in the layer's units: x to the right, y down from its top edge
    ax, ay = ax * w, ay * h
    local count, _, ux, uy = Line(ax, ay, bx * w, by * h, self.MAP_START, self.MAP_STEP, nil,
        self.MAP_START, self.MAP_MAX)
    local n = 0
    for i = 1, count do
        local d = self.MAP_START + (i - 1) * self.MAP_STEP
        local x, y = ax + ux * d, ay + uy * d
        if x >= 0 and y >= 0 and x <= w and y <= h then
            n = n + 1
            local dot = MapDot(n)
            if dot.art ~= art then
                dot.art = art
                local size = self.DOT_MAP + (art ~= DOT_ART and 1 or 0)
                dot.tex:SetTexture(art)
                dot.tex:SetSize(size, size)
                dot.shadow:SetTexture(art)
                dot.shadow:SetSize(size + 2, size + 2)
            end
            dot.tex:ClearAllPoints()
            dot.tex:SetPoint("CENTER", layer, "TOPLEFT", x, -y)
            dot.tex:SetVertexColor(r, g, b, 0.9)
            if n > mapUsed then
                dot.tex:Show()
                dot.shadow:Show()
            end
        end
    end
    for i = n + 1, mapUsed do
        mapDots[i].tex:Hide()
        mapDots[i].shadow:Hide()
    end
    mapUsed = n
    Shine(world, mapDots, n, art, r, g, b, 0.9)
end

-- The layer over the map's canvas, made when the map is first open with the line on
function TL:EnsureLayer()
    local canvas = Canvas()
    if not (canvas and CreateFrame) then return nil end
    if not layer then
        layer = CreateFrame("Frame", "QuestMasterTargetLineLayer", canvas)
        layer:EnableMouse(false)
        layer:SetAllPoints(canvas)
        -- 2.79.5 (rinnegan10): above the map's areas and explored parts - with the target in the
        -- zone shown, the dots lay under the quest's own area and were not seen
        -- 2.79.7: and above the game's pins and areas (TL.LayerLevel), in the canvas's strata
        if canvas.GetFrameStrata and layer.SetFrameStrata then layer:SetFrameStrata(canvas:GetFrameStrata()) end
        layer:SetFrameLevel(TL.LayerLevel(canvas))
        local wait = 0
        layer:SetScript("OnUpdate", function(self, elapsed)
            wait = wait - (elapsed or 0)
            if wait > 0 then return end
            wait = TL.TICK
            local ok, err = pcall(TL.UpdateMap, TL)
            if not ok then
                self:SetScript("OnUpdate", nil)
                if geterrorhandler then geterrorhandler()(err) end
            end
        end)
    elseif layer:GetParent() ~= canvas then
        layer:SetParent(canvas)
        layer:ClearAllPoints()
        layer:SetAllPoints(canvas)
        if canvas.GetFrameStrata and layer.SetFrameStrata then layer:SetFrameStrata(canvas:GetFrameStrata()) end
        layer:SetFrameLevel(TL.LayerLevel(canvas))
        self.mapKey = nil
    end
    return layer
end

-- ----------------------------------------------------------------------------
-- The clock: the minimap's line, and the map's layer once the map opens
-- ----------------------------------------------------------------------------

function TL:Update()
    self:UpdateMinimap()
    local map = WorldMapFrame
    if self:MapOn() and map and map.IsShown and map:IsShown() then self:EnsureLayer() end
end

-- A setting changed: everything drawn again
function TL:Refresh()
    self.minimapKey, self.mapKey = nil, nil
    self:Update()
    if layer then self:UpdateMap() end
end

function TL:Initialize()
    if self.driver or not CreateFrame then return end
    self.driver = CreateFrame("Frame")
    local wait = 0
    self.driver:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - (elapsed or 0)
        if wait > 0 then return end
        wait = TL.TICK
        local ok, err = pcall(TL.Update, TL)
        -- an error once, to the game's error handler, and the clock stops: not
        -- the same error five times a second
        if not ok then
            TL.driver:SetScript("OnUpdate", nil)
            if geterrorhandler then geterrorhandler()(err) end
        end
    end)
end

TL:Initialize()
