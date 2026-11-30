--[[
    QuestMaster World Map Placement (outside the game's map pins)

    The library that puts icons on the world map (HereBeDragons-Pins) hands the
    map a data provider and a pin pool of its own. That is how every addon with
    map icons does it - and it is where the game's gamepad mode trips: when the
    map opens, the game's map code walks its providers and pins, runs ours, and
    the next protected call it makes is refused ("Interface action failed
    because of an AddOn", the face buttons dead until a reload; reported by
    AlteredIgor, WoW Forever, gamepad mode).

    So where it matters this module puts the icons on the map's canvas itself,
    in a frame of QuestMaster's own: nothing is registered with the map, the
    map's tables are only read. Everywhere else the library does it as before.

    The module stands between the code that draws the pins (MapPins.lua,
    Townsfolk.lua) and the library: QM.HBDPins is this router. It answers the
    world map calls itself while the safe placement is on and hands every other
    call (the minimap, the vectors) to the library unchanged.

    On when: the game's gamepad mode is on (C_GamePad / "GamePadEnable"), or the
    player switched it on (Settings > World map). profile.map.gamepadSafe is
    nil = follow the gamepad mode, true = always, false = never.
]]

local addonName, QM = ...
local HBD = QM.HBD
local LibPins = QM.HBDPins

if not (HBD and LibPins) then return end

local Canvas = {}
QM.CanvasPins = Canvas

local WORLD_MAP_ID = 947

-- icon -> {ref, mapId, x, y, flag; px, py: where it was put on the map shown}
local icons = {}
local layer
local Reanchor, FitLayer

-- ----------------------------------------------------------------------------
-- When the safe placement is on
-- ----------------------------------------------------------------------------

local function GamepadModeOn()
    if QM.Gamepad and QM.Gamepad.IsOn then return QM.Gamepad.IsOn() end
    if C_GamePad and C_GamePad.IsEnabled then
        local ok, on = pcall(C_GamePad.IsEnabled)
        if ok and on then return true end
    end
    if GetCVar then
        local ok, value = pcall(GetCVar, "GamePadEnable")
        if ok and value == "1" then return true end
    end
    return false
end

function QM:UseCanvasPins()
    local map = self.db and self.db.profile and self.db.profile.map
    local choice = map and map.gamepadSafe
    if choice == true or choice == false then return choice end
    -- Following the game: the gamepad mode, or a library that was seen to put
    -- nothing on the map (Canvas:Verify)
    return GamepadModeOn() or self.libPinsBroken == true
end

-- ----------------------------------------------------------------------------
-- The canvas and our layer on it
-- ----------------------------------------------------------------------------

local function GetCanvas()
    local map = _G.WorldMapFrame
    if not map then return nil end
    if map.GetCanvas then
        local ok, canvas = pcall(map.GetCanvas, map)
        if ok and canvas then return canvas end
    end
    return (map.ScrollContainer and map.ScrollContainer.Child) or _G.WorldMapButton
end

-- Our frame, filling the canvas: the icons are placed on it, and it is the
-- only thing of ours that is a child of the canvas
local function GetLayer()
    local canvas = GetCanvas()
    if not canvas then return nil end
    if not layer then
        layer = CreateFrame("Frame", "QuestMasterWorldMapLayer", canvas)
        layer.qmCanvasW, layer.qmCanvasH = canvas:GetWidth(), canvas:GetHeight()
        layer:EnableMouse(false)
        layer:SetAllPoints(canvas)
        layer:SetFrameLevel(math.min((canvas:GetFrameLevel() or 1) + 100, 9000))
        -- A new map (its canvas has another size): every icon again. A new scale of the layer
        -- (FitLayer: its size in its own units changes with it) only moves them to their places.
        layer:SetScript("OnSizeChanged", function(self)
            local parent = self:GetParent()
            local cw, ch = parent and parent:GetWidth() or 0, parent and parent:GetHeight() or 0
            if cw ~= self.qmCanvasW or ch ~= self.qmCanvasH then
                self.qmCanvasW, self.qmCanvasH = cw, ch
                Canvas:Refresh()
            else
                Reanchor(self)
            end
        end)
        -- Runs only while the map is open (the layer is shown with the canvas): one number compared
        layer:SetScript("OnUpdate", function(self)
            if FitLayer(self) then Reanchor(self) end
        end)
    elseif layer:GetParent() ~= canvas then
        layer:SetParent(canvas)
        layer:ClearAllPoints()
        layer:SetAllPoints(canvas)
    end
    -- (before icons are placed: their places are counted in the layer's units)
    FitLayer(layer)
    return layer
end

-- ----------------------------------------------------------------------------
-- Where an icon goes on the map being shown (the library's rules: the map
-- itself; a parent zone, the continent, the world map as far as the flag
-- allows)
-- ----------------------------------------------------------------------------

local function Resolve(data, current)
    if data.mapId == current then return data.x, data.y end

    local flag = data.flag or 0
    if flag <= 0 then return nil end

    local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(data.x, data.y, data.mapId)
    if not wx then return nil end

    if current == WORLD_MAP_ID then
        if flag < 3 then return nil end
        return HBD:GetAzerothWorldMapCoordinatesFromWorld(wx, wy, instance)
    end

    local mapData = HBD.mapData
    local here = mapData[current]
    if not here or here.instance ~= instance then return nil end

    local types = (Enum and Enum.UIMapType) or {}
    local show = false
    local parent = mapData[data.mapId] and mapData[data.mapId].parent
    while parent and mapData[parent] do
        if parent == current then
            local kind = mapData[parent].mapType
            if flag >= 1 and (kind == types.Zone or kind == types.Dungeon or kind == types.Micro) then
                show = true
            elseif flag >= 2 and kind == types.Continent then
                show = true
            end
            break
        end
        parent = mapData[parent].parent
    end
    if not show then return nil end

    return HBD:GetZoneCoordinatesFromWorld(wx, wy, current)
end

-- Where an icon sits among the others on our layer. Every icon was made with
-- its own strata and level (marks HIGH 100, the quest areas BACKGROUND 10 ...);
-- put under one parent they all land on the parent's strata, one level up, and
-- are then drawn in the order they were made - the glow of an area made later
-- covers a mark made earlier, which washed the marks out wherever areas lie.
-- So the strata and level the icon had are noted once, and given back after
-- every SetParent, the level counted from our layer. What was BACKGROUND or LOW
-- takes the layer's strata (it would be under the map's own picture).
local BELOW = {BACKGROUND = true, LOW = true}
local function KeepOrder(icon, frame)
    if icon.qmStrata == nil and icon.GetFrameStrata and icon.GetFrameLevel then
        icon.qmStrata, icon.qmLevel = icon:GetFrameStrata(), icon:GetFrameLevel()
    end
    if icon.qmStrata == nil then return end
    if icon.SetFrameStrata then
        local layerStrata = frame.GetFrameStrata and frame:GetFrameStrata() or "MEDIUM"
        icon:SetFrameStrata(BELOW[icon.qmStrata] and layerStrata or icon.qmStrata)
    end
    if icon.SetFrameLevel then
        local base = frame.GetFrameLevel and frame:GetFrameLevel() or 0
        icon:SetFrameLevel(math.min(base + (icon.qmLevel or 1), 10000))
    end
end

-- ----------------------------------------------------------------------------
-- OpenMap's stitched map (2.76.2, Urzoth5822): its zoom runs from the whole world down to a
-- street, by the scale of the map's canvas - and our layer is a child of the canvas, so every
-- icon on it grew with the zoom, far past its size. The library's pins do not: the game gives
-- them 1 / the canvas's scale, times 1 to 1.2 by how far in the map is zoomed (HereBeDragons'
-- SetScalingLimits(1, 1.0, 1.2); MapCanvasPinMixin:ApplyCurrentScale). Our layer takes the same,
-- so the icons on it keep the size they have through the library, set by Settings > Map; their
-- places do not change (the layer still covers the canvas). Only while OpenMap shows its stitched
-- map (OpenMapAPI.IsStitched): Blizzard's own map stays as it was.
-- ----------------------------------------------------------------------------

local function OpenMapStitched()
    local api = _G.OpenMapAPI
    if type(api) ~= "table" or type(api.IsStitched) ~= "function" then return false end
    local ok, on = pcall(api.IsStitched)
    return ok and on == true
end

local function LayerScale()
    if not OpenMapStitched() then return 1 end
    local map = _G.WorldMapFrame
    if not (map and map.GetCanvasScale) then return 1 end
    local ok, canvasScale = pcall(map.GetCanvasScale, map)
    if not ok or type(canvasScale) ~= "number" or canvasScale <= 0 then return 1 end
    local zoom = 0
    if map.GetCanvasZoomPercent then
        local ok2, z = pcall(map.GetCanvasZoomPercent, map)
        if ok2 and type(z) == "number" then zoom = math.max(0, math.min(1, z)) end
    end
    return (1 + 0.2 * zoom) / canvasScale
end
Canvas.LayerScale = LayerScale

-- The layer's scale as it should be now; true when it was changed
function FitLayer(frame)
    if not (frame and frame.GetScale and frame.SetScale) then return false end
    local have = frame:GetScale() or 1
    -- (no OpenMap and nothing scaled: nothing to ask)
    if have == 1 and type(_G.OpenMapAPI) ~= "table" then return false end
    local want = LayerScale()
    if math.abs(have - want) <= want * 0.001 then return false end
    frame:SetScale(want)
    return true
end
Canvas.FitLayer = FitLayer

-- Each icon shown back to its place, from where it was put (the map and the place stay; only the
-- layer's units changed)
local function Anchor(icon, frame, x, y)
    local w, h = frame:GetWidth(), frame:GetHeight()
    if not (w and h and w > 0 and h > 0) then return false end
    icon:ClearAllPoints()
    -- An anchor's offset is counted in the icon's own scale: a scaled icon
    -- (Settings > Map > Mark size) set at x * w would sit x * w * scale
    -- from the corner - the size slider moved the marks instead of
    -- sizing them
    local scale = icon.GetScale and icon:GetScale() or 1
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    icon:SetPoint("CENTER", frame, "TOPLEFT", x * w / scale, -y * h / scale)
    return true
end

function Reanchor(frame)
    for icon, data in pairs(icons) do
        if data.px and icon:GetParent() == frame and icon:IsShown() then Anchor(icon, frame, data.px, data.py) end
    end
end

local function Place(icon, data, frame, current)
    local x, y = Resolve(data, current)
    local w, h = frame:GetWidth(), frame:GetHeight()
    data.px, data.py = nil, nil
    if x and y and w and h and w > 0 and h > 0 then
        if icon:GetParent() ~= frame then
            -- the icon's own strata and level, before the parent changes them
            if icon.qmStrata == nil and icon.GetFrameStrata and icon.GetFrameLevel then
                icon.qmStrata, icon.qmLevel = icon:GetFrameStrata(), icon:GetFrameLevel()
            end
            icon:SetParent(frame)
            KeepOrder(icon, frame)
        end
        Anchor(icon, frame, x, y)
        data.px, data.py = x, y
        icon:Show()
    else
        icon:Hide()
    end
end

local function CurrentMap()
    local map = _G.WorldMapFrame
    if not (map and map.IsShown and map:IsShown() and map.GetMapID) then return nil end
    return map:GetMapID()
end

-- Every icon again, for the map being shown (a map change, a new size)
function Canvas:Refresh()
    if not next(icons) then return end
    local current = CurrentMap()
    if not current then return end
    local frame = GetLayer()
    if not frame then return end
    for icon, data in pairs(icons) do
        Place(icon, data, frame, current)
    end
end

-- What the map icon check says about our layer and the icons on it
function Canvas:Describe()
    local n, placed, hidden = 0, 0, 0
    for icon in pairs(icons) do
        n = n + 1
        if icon:IsShown() then placed = placed + 1 else hidden = hidden + 1 end
    end
    local frame = layer
    if not frame then return string.format("no layer yet, %d icons registered", n) end
    local w, h = frame:GetSize()
    return string.format("layer %.0fx%.0f, level %d, strata %s, parent %s, shown %s; %d icons registered, %d shown, %d hidden",
        w or 0, h or 0, frame:GetFrameLevel() or 0, tostring(frame:GetFrameStrata()),
        tostring(frame:GetParent() and frame:GetParent():GetName()), tostring(frame:IsShown()), n, placed, hidden)
end

-- ----------------------------------------------------------------------------
-- When the library shows nothing: take over
-- ----------------------------------------------------------------------------
-- No icon of ours reached the map on some clients (the library could not hand
-- its provider to the map, or the map never showed the pins it was given). So
-- once the map is open it is looked at: icons that belong to the map being
-- shown and none of them on it - or no provider on the map at all - and
-- QuestMaster places the icons itself from then on, as in the gamepad mode.
-- The player can still choose either way (Settings > World map).
function Canvas:Verify()
    if QM.libPinsBroken or QM:UseCanvasPins() then return end
    local map = _G.WorldMapFrame
    if not (map and map.IsShown and map:IsShown()) then return end
    if not LibPins.WorldMapStatus then return end
    local ok, ready, total, expected, shown = pcall(LibPins.WorldMapStatus, LibPins)
    if not ok then ready, total, expected, shown = false, 1, 1, 0 end
    if total == 0 then return end
    if ready and (expected == 0 or shown > 0) then return end

    QM.libPinsBroken = true
    if QM.db and QM.db.profile and QM.db.profile.map and not QM.db.profile.map.libNoticeShown then
        QM.db.profile.map.libNoticeShown = true
        local L = QM.L
        print((L["MSG_PREFIX"] or "QuestMaster") .. " " .. (L["MAP_SELF_PLACED"] or ""))
    end
    -- everything again, through the router (which now places it itself)
    if QM.UpdateMapPins then pcall(QM.UpdateMapPins, QM) end
    if QM.Townsfolk and QM.Townsfolk.UpdateWorldMap then pcall(QM.Townsfolk.UpdateWorldMap, QM.Townsfolk) end
end

-- ----------------------------------------------------------------------------
-- The router: QM.HBDPins
-- ----------------------------------------------------------------------------

local Router = setmetatable({}, {__index = LibPins})

function Router:AddWorldMapIconMap(ref, icon, uiMapID, x, y, showFlag, frameLevel)
    if not QM:UseCanvasPins() then
        icons[icon] = nil
        return LibPins:AddWorldMapIconMap(ref, icon, uiMapID, x, y, showFlag, frameLevel)
    end
    if not ref or type(icon) ~= "table" or type(uiMapID) ~= "number"
            or type(x) ~= "number" or type(y) ~= "number" then
        return
    end

    -- Left over from the other way of placing it (the setting changed)
    LibPins:RemoveWorldMapIcon(ref, icon)

    local data = icons[icon] or {}
    data.ref, data.mapId, data.x, data.y, data.flag = ref, uiMapID, x, y, showFlag or 0
    icons[icon] = data

    local current = CurrentMap()
    if not current then return end
    local frame = GetLayer()
    if frame then Place(icon, data, frame, current) end
end

-- Minimap pins. The library places a pin at its offset from the player in the pin's OWN scale:
-- unless it divides by the pin's scale (our bundled copy does), a pin scaled to S sits at S times
-- its true distance and slides against the terrain as the player moves. Another addon's newer
-- copy of the library (HandyNotes, RareScanner) wins in LibStub and does not (kopl99), so the pin
-- is made to divide for itself whenever the library in use has not said it does.
local function GuardScale(icon)
    if type(icon) ~= "table" or icon.qmScaleGuard or not icon.SetPoint then return end
    icon.qmScaleGuard = true
    local raw = icon.SetPoint
    icon.SetPoint = function(self, point, relativeTo, relativePoint, x, y)
        if not LibPins.minimapScaleAware and relativeTo ~= nil and relativeTo == LibPins.Minimap
                and type(x) == "number" and type(y) == "number" then
            local scale = self.GetScale and self:GetScale() or 1
            if type(scale) == "number" and scale > 0 and scale ~= 1 then x, y = x / scale, y / scale end
        end
        return raw(self, point, relativeTo, relativePoint, x, y)
    end
end

function Router:AddMinimapIconWorld(ref, icon, ...)
    GuardScale(icon)
    return LibPins:AddMinimapIconWorld(ref, icon, ...)
end

function Router:AddMinimapIconMap(ref, icon, ...)
    GuardScale(icon)
    return LibPins:AddMinimapIconMap(ref, icon, ...)
end

function Router:RemoveWorldMapIcon(ref, icon)
    if icon then icons[icon] = nil end
    return LibPins:RemoveWorldMapIcon(ref, icon)
end

function Router:RemoveAllWorldMapIcons(ref)
    for icon, data in pairs(icons) do
        if data.ref == ref then
            icons[icon] = nil
            icon:Hide()
        end
    end
    return LibPins:RemoveAllWorldMapIcons(ref)
end

QM.HBDPins = Router

-- ----------------------------------------------------------------------------
-- The gamepad's cursor on the world map
-- ----------------------------------------------------------------------------
-- The game's gamepad cursor finds the map's own pins, not ours (in the gamepad
-- mode they are on our layer, not pins of the map - see above), so with a
-- controller they showed nothing. As Questie does (Modules\Map\GamepadMapHover.lua):
-- the icon nearest to the cursor, within the cursor's own reach, shows its
-- tooltip - on a tooltip of QuestMaster's own, as GameTooltip written from here
-- would carry our taint into the gamepad mode's windows. Only icons whose
-- tooltip code takes that tooltip (qmTooltipAware) are shown. The key binding
-- "Use the map mark under the cursor" clicks it (KeyBindings.lua).
local HOVER_EVERY = 0.05
local HOVER_REACH = 12    -- in the map's units, as far as the game's cursor reaches
local hover = {}
Canvas.hover = hover

-- Where the gamepad cursor is, in screen units: nil while it is hidden or the
-- client has no such cursor
function Canvas.CursorPosition()
    local map = _G.WorldMapFrame
    local scroll = map and map.ScrollContainer
    if not (scroll and scroll.GetGamepadCursorPosition) then return nil end
    local soft = _G.SoftCursor
    if soft and soft.IsShown and not soft:IsShown() then return nil end
    local ok, x, y = pcall(scroll.GetGamepadCursorPosition, scroll)
    if not ok or type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return nil end
    local scale = scroll.GetEffectiveScale and scroll:GetEffectiveScale() or 1
    return x * scale, y * scale, scale
end

-- The icon of ours nearest to a point on the screen, within reach (screen units)
function Canvas:IconAt(sx, sy, reach)
    local best, bestDistance
    for icon in pairs(icons) do
        if icon.qmTooltipAware and icon.IsVisible and icon:IsVisible()
                and (not icon.GetAlpha or (icon:GetAlpha() or 1) > 0) then
            local cx, cy = icon:GetCenter()
            if cx and cy then
                local scale = icon.GetEffectiveScale and icon:GetEffectiveScale() or 1
                local dx, dy = cx * scale - sx, cy * scale - sy
                local distance = dx * dx + dy * dy
                if distance <= reach * reach and (not bestDistance or distance < bestDistance) then
                    best, bestDistance = icon, distance
                end
            end
        end
    end
    return best
end

local function HoverWanted()
    local map = _G.WorldMapFrame
    if not (map and map.IsShown and map:IsShown()) then return false end
    if not (QM.Gamepad and QM.Gamepad.IsOn and QM.Gamepad.IsOn()) then return false end
    -- the right stick switches the game's gamepad tooltips off
    if GetCVarBool and GetCVarBool("GamepadDisableTooltips") then return false end
    return true
end

local function HoverTooltip()
    if not hover.tooltip then
        hover.tooltip = CreateFrame("GameTooltip", "QuestMasterGamepadMapTooltip", UIParent, "GameTooltipTemplate")
    end
    return hover.tooltip
end

function Canvas:HoverLeave()
    local icon = hover.icon
    hover.icon = nil
    if not icon then return end
    local leave = icon.GetScript and icon:GetScript("OnLeave")
    if leave then pcall(leave, icon, HoverTooltip()) end
    HoverTooltip():Hide()
end

function Canvas:HoverEnter(icon)
    hover.icon = icon
    local tooltip = HoverTooltip()
    local enter = icon.GetScript and icon:GetScript("OnEnter")
    if not (enter and pcall(enter, icon, tooltip)) then return end
    if tooltip:IsShown() then
        -- no mouse to anchor to: beside the icon
        if tooltip.SetAnchorType then tooltip:SetAnchorType("ANCHOR_RIGHT") end
        local key = GetBindingKey and GetBindingKey("QUESTMASTER_MAP_MARK")
        local L = QM.L
        tooltip:AddLine(string.format(L["PAD_MAP_MARK_HINT"] or "%s", key and (GetBindingText and GetBindingText(key) or key)
            or (L["PAD_MAP_MARK_UNBOUND"] or "")), 0.55, 0.8, 1, true)
        tooltip:Show()
    end
end

function Canvas:HoverUpdate()
    local icon
    if HoverWanted() then
        local sx, sy, scale = Canvas.CursorPosition()
        if sx then icon = self:IconAt(sx, sy, HOVER_REACH * scale) end
    end
    if icon ~= hover.icon then
        self:HoverLeave()
        if icon then self:HoverEnter(icon) end
    end
    return icon
end

-- The map opened: watch the cursor while it is open (and the gamepad is on)
function Canvas:StartHover()
    if not HoverWanted() then return end
    if not hover.frame then
        hover.frame = CreateFrame("Frame")
        hover.frame:SetScript("OnUpdate", function(frame, elapsed)
            hover.elapsed = (hover.elapsed or 0) + (elapsed or 0)
            if hover.elapsed < HOVER_EVERY then return end
            hover.elapsed = 0
            local map = _G.WorldMapFrame
            if not (map and map:IsShown()) then
                Canvas:HoverLeave()
                frame:Hide()
                return
            end
            Canvas:HoverUpdate()
        end)
    end
    hover.frame:Show()
end

-- The key binding: what a click on the icon under the cursor does. Returns
-- whether there was one.
function Canvas:UseHovered(button)
    local icon = hover.icon
    if not (icon and icon.IsVisible and icon:IsVisible()) then return false end
    local click = icon.GetScript and icon:GetScript("OnClick")
    if not click then return false end
    click(icon, button or "LeftButton")
    return true
end
