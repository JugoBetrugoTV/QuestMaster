--[[
    QuestMaster - the world map without fog of war (3.12.0)
    -------------------------------------------------------
    The areas this character has not explored yet are drawn on the world map:
    as they are ("on"), dimmed so the explored ones still stand out ("tint",
    the default) or not at all ("off") - Settings > Map > World map.

    The data (Database\<version>\MapReveal.lua) is the game's own: its tables
    WorldMapOverlay and WorldMapOverlayTile, built by Tools\build_map_reveal.py
    from wago.tools. It is keyed by the map's art: an overlay is drawn only on
    a map whose art is that very one (C_Map.GetMapArtID), and only where the
    game has not drawn it as explored already. What the game draws stays the
    game's; these are textures of our own on the map's exploration layer,
    redrawn after the game's own (hooksecurefunc on the pin's RefreshOverlays).

    The idea is Polestar's and every map addon's; the code is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L

local Reveal = {}
QM.MapReveal = Reveal

Reveal.TINT = {0.62, 0.62, 0.68}   -- an area not explored yet, dimmed
Reveal.MODES = {"tint", "on", "off"}

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end

function Reveal:Mode()
    local map = QM.db and QM.db.profile and QM.db.profile.map
    local mode = map and map.reveal
    if mode == "on" or mode == "off" or mode == "tint" then return mode end
    return "tint"
end

-- "w:h:x:y" - how an explored texture and an overlay of the data are matched
function Reveal.Key(w, h, x, y)
    return string.format("%d:%d:%d:%d", tonumber(w) or 0, tonumber(h) or 0, tonumber(x) or 0, tonumber(y) or 0)
end

-- The overlays of a map not explored yet: {overlay, ...}
function Reveal:Unexplored(mapID)
    local data = QM.MapRevealData
    if not (data and mapID and C_Map and C_Map.GetMapArtID) then return {} end
    local art = Call(C_Map.GetMapArtID, mapID)
    local overlays = art and data[art]
    if type(overlays) ~= "table" then return {} end
    local explored = {}
    local EI = C_MapExplorationInfo
    local list = EI and EI.GetExploredMapTextures and Call(EI.GetExploredMapTextures, mapID) or nil
    for _, info in ipairs(list or {}) do
        explored[Reveal.Key(info.textureWidth, info.textureHeight, info.offsetX, info.offsetY)] = true
    end
    local out = {}
    for _, ov in ipairs(overlays) do
        if not explored[Reveal.Key(ov[1], ov[2], ov[3], ov[4])] then out[#out + 1] = ov end
    end
    return out
end

-- The size of a texture file holding `pixels` (a power of two, at least 16)
local function FileSize(pixels)
    local size = 16
    while size < pixels do size = size * 2 end
    return size
end
Reveal.FileSize = FileSize

local function Acquire(pin, n)
    pin.qmReveal = pin.qmReveal or {}
    local tex = pin.qmReveal[n]
    if not tex then
        tex = pin:CreateTexture(nil, "ARTWORK", nil, 0)
        pin.qmReveal[n] = tex
    end
    return tex
end

-- Draw the map's unexplored overlays on the exploration pin (after the game drew its own)
function Reveal:Draw(pin)
    if not pin then return 0 end
    local used = 0
    local mode = self:Mode()
    local map = pin.GetMap and pin:GetMap()
    local mapID = map and map.GetMapID and map:GetMapID()
    if mode ~= "off" and mapID then
        local tileW, tileH = 256, 256
        local layers = C_Map and C_Map.GetMapArtLayers and Call(C_Map.GetMapArtLayers, mapID)
        local container = map.GetCanvasContainer and map:GetCanvasContainer()
        local index = container and container.GetCurrentLayerIndex and container:GetCurrentLayerIndex() or 1
        local layer = layers and (layers[index] or layers[1])
        if layer then tileW, tileH = layer.tileWidth or tileW, layer.tileHeight or tileH end
        local r, g, b = 1, 1, 1
        if mode == "tint" then r, g, b = self.TINT[1], self.TINT[2], self.TINT[3] end
        for _, ov in ipairs(self:Unexplored(mapID)) do
            local w, h, x, y = ov[1], ov[2], ov[3], ov[4]
            local cols, rows = math.ceil(w / tileW), math.ceil(h / tileH)
            -- the tiles as the data has them (a client of another tile size: not drawn)
            if #ov - 4 == cols * rows then
                for row = 1, rows do
                    local ph = (row < rows) and tileH or (h - tileH * (rows - 1))
                    local fh = (row < rows) and tileH or FileSize(ph)
                    for col = 1, cols do
                        local file = ov[4 + (row - 1) * cols + col]
                        if file and file > 0 then
                            local pw = (col < cols) and tileW or (w - tileW * (cols - 1))
                            local fw = (col < cols) and tileW or FileSize(pw)
                            used = used + 1
                            local tex = Acquire(pin, used)
                            tex:ClearAllPoints()
                            tex:SetSize(pw, ph)
                            tex:SetTexCoord(0, pw / fw, 0, ph / fh)
                            tex:SetPoint("TOPLEFT", pin, "TOPLEFT", x + tileW * (col - 1), -(y + tileH * (row - 1)))
                            tex:SetTexture(file, nil, nil, "TRILINEAR")
                            tex:SetVertexColor(r, g, b, 1)
                            tex:Show()
                        end
                    end
                end
            end
        end
    end
    for n = used + 1, #(pin.qmReveal or {}) do pin.qmReveal[n]:Hide() end
    return used
end

-- ----------------------------------------------------------------- the hook
function Reveal:HookPins()
    local frame = _G.WorldMapFrame
    if not (frame and frame.EnumeratePinsByTemplate) then return false end
    local any = false
    for pin in frame:EnumeratePinsByTemplate("MapExplorationPinTemplate") do
        any = true
        if not pin.qmRevealHooked and type(pin.RefreshOverlays) == "function" and hooksecurefunc then
            pin.qmRevealHooked = true
            hooksecurefunc(pin, "RefreshOverlays", function(p) pcall(Reveal.Draw, Reveal, p) end)
        end
        pcall(self.Draw, self, pin)
    end
    return any
end

-- The setting changed: drawn again on an open map
function Reveal:Refresh()
    pcall(self.HookPins, self)
end

function Reveal:Initialize()
    if self.started or not CreateFrame then return end
    self.started = true
    local function Attach()
        local frame = _G.WorldMapFrame
        if frame and frame.HookScript and not self.attached then
            self.attached = true
            frame:HookScript("OnShow", function() pcall(Reveal.HookPins, Reveal) end)
        end
        pcall(self.HookPins, self)
    end
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("PLAYER_LOGIN")
    watch:RegisterEvent("ADDON_LOADED")
    watch:SetScript("OnEvent", function(_, event, name)
        if event == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" then Attach() end
    end)
end

Reveal:Initialize()
