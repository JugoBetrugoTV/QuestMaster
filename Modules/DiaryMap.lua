--[[
    QuestMaster Diary - the map of a day (3.16.0)
    ---------------------------------------------
    The zone's own picture on the page beside the story, and on it what the day was:

      the way        a pen line over the map, light where the day began and darker
                     where it ended, with a small arrow now and then for the direction
      the stops      numbered rings at the places it stayed, the numbers the story's
                     paragraphs begin with; the longer the stay the bigger the ink pool
                     under it
      the fights     a rust stain where it fought, bigger and darker the longer, fights in
                     one place running into one stain
      the deaths     a red cross
      the rest       a small sign for each: a quest taken "!", handed in "?", a vendor's
                     coin, a lesson "+", a level, a place discovered, a flight (a dashed
                     line from where it took off to where it came down), the hearthstone,
                     a rest, something gathered or found, a boss, the dungeon's door
      hover          each sign says what it is, where and for how long (a tooltip)

    The map moves: the mouse wheel zooms, a drag pans, the arrows beside it show the next map
    the day was on (a flight, a dungeon, another zone).

    Drawn from the game's own map tiles (C_Map.GetMapArtLayers / GetMapArtLayerTextures), lines
    (CreateLine) and discs: nothing touches the world map's frame. Where a call is missing the
    part that needs it is left out.

    3.22.0 (the author: "the map is wrong - do it like the diary addon"): the zone's explored
    areas drawn over its plain base, as on the world map (and those not explored yet as
    Settings > Map > World map shows them); never larger than the art's own pixels ("closer only
    blurs"); a continent the day stayed in one zone of shown as that zone (S.ArtOf); the picture
    as a card on the page - a paper margin, a shadow, a thin rule - with only the stops' numbers
    on it: the map's name, the sums and the arrows to the next map under it.

    The idea (the way as ink, the stops as pools, the fights as stains, the marks) is Social
    Diary's (github.com/social-diary/social_diary, GPL-3.0, its journal maps); none of its code
    or art is used - every line here is QuestMaster's own.
]]

local addonName, QM = ...
local L = QM.L
local Diary = QM.Diary
if not (Diary and Diary.Story) then return end
local S = Diary.Story

local function Pass(ok, ...) if not ok then return nil end return ... end
local function Call(fn, ...) if type(fn) ~= "function" then return nil end return Pass(pcall(fn, ...)) end
local function G(name) return _G[name] end
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local DISC = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\disc"
local COIN = "Interface\\Icons\\INV_Misc_Coin_01"

S.MAP_ZOOM_MIN, S.MAP_ZOOM_MAX = 0.5, 6
S.MAP_MARKS_MAX = 150
S.MAP_NATIVE = 1      -- 3.22.0: one art pixel to one pixel at most; closer only blurs
S.MAP_MAT = 5         -- the paper margin round the picture

local INK = {0.16, 0.10, 0.05}
local RUST = {0.62, 0.22, 0.08}
local BLOOD = {0.72, 0.10, 0.08}
local PAPER = {0.93, 0.86, 0.70}
local STOCK = {0.88, 0.82, 0.68}    -- the card the picture is printed on
local WARM = {0.97, 0.91, 0.78}     -- the picture's colours, a little drawn out and warmed

-- The picture as printed on old paper: its colours a little drawn out and warmed (a dimmed area
-- by `dim`, an {r, g, b} it is multiplied with)
local function Paper(tex, dim)
    if tex.SetDesaturation then tex:SetDesaturation(0.35)
    elseif tex.SetDesaturated then tex:SetDesaturated(false) end
    local r, g, b = WARM[1], WARM[2], WARM[3]
    if dim then r, g, b = r * dim[1], g * dim[2], b * dim[3] end
    tex:SetVertexColor(r, g, b, 1)
end
S.PaperTint = Paper

-- How a mark looks: a glyph, a coin, or a dot (small, big); the colours are ink
local STYLE = {
    accept = {glyph = "!", color = {0.80, 0.58, 0.05}},
    turnin = {glyph = "?", color = {0.80, 0.58, 0.05}},
    shop = {icon = COIN},
    learn = {glyph = "+", color = {0.15, 0.35, 0.75}},
    level = {glyph = "*", color = {0.85, 0.68, 0.10}, size = 18},
    explore = {dot = {0.20, 0.50, 0.22}},
    flight = {dot = {0.22, 0.38, 0.68}},
    land = {dot = {0.22, 0.38, 0.68}, small = true},
    hearth = {dot = {0.48, 0.28, 0.68}},
    home = {dot = {0.48, 0.28, 0.68}},
    rest = {dot = {0.18, 0.52, 0.52}},
    gather = {dot = {0.42, 0.52, 0.18}},
    find = {dot = {0.60, 0.54, 0.38}, small = true},
    boss = {dot = {0.50, 0.08, 0.08}, big = true},
    dungeon = {dot = {0.30, 0.30, 0.34}, big = true},
    rare = {dot = {0.88, 0.48, 0.08}, big = true},
    fight = {hit = true},
    death = {hit = true},
}
S.MARK_STYLE = STYLE

local function Font() return QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF" end

-- ----------------------------------------------------------------- what the frame is made of
local function PaintControl(button, over)
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then
        button.bg:SetTexture(QM.UI.Icon("classic_button"))
        local shade = over and 1 or 0.84
        button.bg:SetVertexColor(shade, shade, shade, 1)
    else
        button.bg:SetVertexColor(1, 1, 1, 1)
        if over then button.bg:SetColorTexture(0.30, 0.20, 0.08, 0.85)
        else button.bg:SetColorTexture(0.10, 0.07, 0.04, 0.62) end
    end
end

local function Control(parent, glyph, tipKey, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    PaintControl(b, false)
    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetFont(Font(), 14, "")
    b.label:SetPoint("CENTER", 0, 1)
    b.label:SetTextColor(0.96, 0.90, 0.72)
    b.label:SetText(glyph)
    if b.SetFrameLevel and parent.GetFrameLevel then b:SetFrameLevel((parent:GetFrameLevel() or 1) + 8) end
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        PaintControl(self, true)
        if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then QM.UI.Pop(self.label, 1.18) end
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L[tipKey], 1, 1, 1)
            if tipKey == "MAP_ZOOM_IN" then GameTooltip:AddLine(L["MAP_DRAG_HINT"], 0.8, 0.8, 0.8, true) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        PaintControl(self, false)
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    return b
end

function S:MakeMap(parent, w, h)
    local m = CreateFrame("Frame", nil, parent)
    -- 3.18.0: a size of its own (the journal window's page is narrower than the book's)
    m.mapW, m.mapH = w or self.MAP_W, h or self.MAP_H
    m:SetSize(m.mapW, m.mapH)
    -- 3.22.0: a card - a shadow under it, a paper margin, the picture inside (only that part clips)
    m.shadow = m:CreateTexture(nil, "BACKGROUND", nil, -2)
    m.shadow:SetPoint("TOPLEFT", m, "TOPLEFT", 3, -3)
    m.shadow:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", 3, -3)
    m.shadow:SetColorTexture(0, 0, 0, 0.38)
    m.bg = m:CreateTexture(nil, "BACKGROUND", nil, -1)
    m.bg:SetAllPoints()
    m.bg:SetColorTexture(STOCK[1], STOCK[2], STOCK[3], 1)
    m.port = CreateFrame("Frame", nil, m)
    m.port:SetPoint("TOPLEFT", m, "TOPLEFT", S.MAP_MAT, -S.MAP_MAT)
    m.port:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -S.MAP_MAT, S.MAP_MAT)
    if m.port.SetClipsChildren then m.port:SetClipsChildren(true) end
    m.paper = m.port:CreateTexture(nil, "BACKGROUND")
    m.paper:SetAllPoints()
    m.paper:SetColorTexture(PAPER[1] * 0.8, PAPER[2] * 0.8, PAPER[3] * 0.8, 1)
    m.canvas = CreateFrame("Frame", nil, m.port)
    m.tiles, m.overlays, m.lines, m.discs, m.signs = {}, {}, {}, {}, {}
    S:MakeDecor(m)
    -- under the card: the map's name, and what the day held
    m.caption = m:CreateFontString(nil, "OVERLAY")
    m.caption:SetFont(Font(), 11, "")
    m.caption:SetPoint("TOPLEFT", m, "BOTTOMLEFT", 0, -7)
    m.caption:SetPoint("RIGHT", m, "RIGHT", -56, 0)
    m.caption:SetJustifyH("LEFT")
    if m.caption.SetWordWrap then m.caption:SetWordWrap(false) end
    m.legend = m:CreateFontString(nil, "OVERLAY")
    m.legend:SetFont(Font(), 10, "")
    m.legend:SetPoint("TOPLEFT", m.caption, "BOTTOMLEFT", 0, -3)
    m.legend:SetTextColor(0.55, 0.52, 0.46)
    -- the buttons: zoom on the picture, the next map under it
    m.zoomIn = Control(m, "+", "MAP_ZOOM_IN", function() S:ZoomMap(m, 1.4) end)
    m.zoomOut = Control(m, "-", "MAP_ZOOM_OUT", function() S:ZoomMap(m, 1 / 1.4) end)
    m.prev = Control(m, "<", "MAP_PREV", function() S:StepMap(m, -1) end)
    m.next = Control(m, ">", "MAP_NEXT", function() S:StepMap(m, 1) end)
    m.zoomIn:SetPoint("TOPRIGHT", m, "TOPRIGHT", -9, -9)
    m.zoomOut:SetPoint("TOPRIGHT", m, "TOPRIGHT", -9, -34)
    m.next:SetPoint("TOPRIGHT", m, "BOTTOMRIGHT", 0, -4)
    m.prev:SetPoint("RIGHT", m.next, "LEFT", -4, 0)
    -- the mouse: the wheel zooms, a drag moves
    if m.EnableMouse then m:EnableMouse(true) end
    if m.EnableMouseWheel then m:EnableMouseWheel(true) end
    m:SetScript("OnMouseWheel", function(_, delta) S:ZoomMap(m, delta > 0 and 1.25 or 0.8) end)
    m:SetScript("OnMouseDown", function(_, button)
        if button and button ~= "LeftButton" then return end
        S:DragStart(m)
    end)
    m:SetScript("OnMouseUp", function() S:DragStop(m) end)
    m:SetScript("OnHide", function() S:DragStop(m) end)
    m:Hide()
    return m
end

-- 3.17.0: what makes it a map on paper and not a screenshot: darkened, worn edges (three fainter strips
-- on each side), a rim in ink, a compass in the corner. 3.22.0: the edges softer, the rim a thin
-- rule; the cartouche gone (the page says the day, the line under the card what it held)
function S:MakeDecor(m)
    local port = m.port or m
    local deco = CreateFrame("Frame", nil, port)
    deco:SetAllPoints(port)
    if deco.SetFrameLevel and port.GetFrameLevel then deco:SetFrameLevel((port:GetFrameLevel() or 1) + 3) end
    m.deco = deco
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then
        for _, corner in ipairs({"TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT"}) do
            local fitting = deco:CreateTexture(nil, "OVERLAY", nil, 1)
            fitting:SetTexture(QM.UI.Icon("folio_corner"))
            fitting:SetSize(19, 19)
            fitting:SetPoint(corner)
            local u = corner:find("RIGHT") and 1 or 0
            local v = corner:find("BOTTOM") and 1 or 0
            fitting:SetTexCoord(u, 1-u, v, 1-v)
        end
    end
    local EDGE = {{4, 0.22}, {10, 0.11}, {18, 0.05}}
    for _, spec in ipairs(EDGE) do
        local size, alpha = spec[1], spec[2]
        for side = 1, 4 do
            local t = deco:CreateTexture(nil, "ARTWORK")
            t:SetColorTexture(0.16, 0.09, 0.03, alpha)
            if side == 1 then t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT"); t:SetWidth(size)
            elseif side == 2 then t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT"); t:SetWidth(size)
            elseif side == 3 then t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); t:SetHeight(size)
            else t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); t:SetHeight(size) end
        end
    end
    -- the rim: one line of ink round the picture
    for side = 1, 4 do
        local t = deco:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(INK[1], INK[2], INK[3], 0.6)
        if side == 1 then t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT"); t:SetWidth(1)
        elseif side == 2 then t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT"); t:SetWidth(1)
        elseif side == 3 then t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); t:SetHeight(1)
        else t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); t:SetHeight(1) end
    end
    -- the compass: a cross with its north marked, in the lower right
    m.compass = {}
    if deco.CreateLine then
        local function Cross(x1, y1, x2, y2, thick)
            local line = deco:CreateLine(nil, "OVERLAY")
            line:SetThickness(thick)
            line:SetColorTexture(INK[1], INK[2], INK[3], 0.7)
            line:SetStartPoint("BOTTOMRIGHT", port, x1, y1)
            line:SetEndPoint("BOTTOMRIGHT", port, x2, y2)
            m.compass[#m.compass + 1] = line
        end
        Cross(-22, 12, -22, 34, 1.5)
        Cross(-33, 23, -11, 23, 1.5)
        Cross(-22, 34, -25, 28, 1.5)
        Cross(-22, 34, -19, 28, 1.5)
    end
    m.north = deco:CreateFontString(nil, "OVERLAY")
    m.north:SetFont(Font(), 10, "")
    m.north:SetTextColor(INK[1], INK[2], INK[3], 0.85)
    m.north:SetPoint("BOTTOM", port, "BOTTOMRIGHT", -22, 36)
    m.north:SetText("N")
end

-- What a stretch held: fights, quests, deaths, flights - from what each scene sums up
local function Sums(scenes)
    local fights, quests, deaths, flights = 0, 0, 0, 0
    for _, scene in ipairs(scenes) do
        for _, n in pairs(scene.kills or {}) do fights = fights + n end
        quests = quests + #(scene.acc or {})
        deaths = deaths + (scene.deaths or 0)
        if scene.flewTo then flights = flights + 1 end
    end
    return fights, quests, deaths, flights
end
S.MapSums = Sums

-- ----------------------------------------------------------------- moving it
local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function S:ZoomMap(m, factor)
    if not (m and m.sitting) then return end
    local view = m.view or {}
    m.view = view
    view.zoom = Clamp((view.zoom or 1) * factor, S.MAP_ZOOM_MIN, S.MAP_ZOOM_MAX)
    self:DrawMap(m, m.sitting)
end

function S:StepMap(m, dir)
    if not (m and m.sitting) then return end
    local maps = S.Maps(m.sitting)
    if #maps < 2 then return end
    local i = (m.mapIndex or 1) + dir
    if i < 1 then i = #maps elseif i > #maps then i = 1 end
    m.mapIndex, m.view = i, nil
    self:DrawMap(m, m.sitting)
end

local function Cursor(m)
    if not GetCursorPosition then return 0, 0 end
    local x, y = GetCursorPosition()
    local scale = (m.GetEffectiveScale and m:GetEffectiveScale()) or 1
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    return (x or 0) / scale, (y or 0) / scale
end

function S:DragStart(m)
    if not (m and m.layout) then return end
    local x, y = Cursor(m)
    m.drag = {x = x, y = y, cx = m.layout.cx, cy = m.layout.cy, wait = 0}
    m:SetScript("OnUpdate", function(_, elapsed)
        local d = m.drag
        if not d then return end
        d.wait = d.wait - (elapsed or 0)
        if d.wait > 0 then return end
        d.wait = 0.03
        local nx, ny = Cursor(m)
        local l = m.layout
        if not l then return end
        local view = m.view or {}
        m.view = view
        view.cx = Clamp(d.cx - (nx - d.x) / l.cw, 0, 1)
        view.cy = Clamp(d.cy + (ny - d.y) / l.ch, 0, 1)
        S:DrawMap(m, m.sitting)
    end)
end

function S:DragStop(m)
    if m then
        m.drag = nil
        m:SetScript("OnUpdate", nil)
    end
end

-- ----------------------------------------------------------------- the pools
local function Disc(m, i)
    local t = m.discs[i]
    if not t then
        t = m.canvas:CreateTexture(nil, "ARTWORK", nil, 1)
        t:SetTexture(DISC)
        m.discs[i] = t
    end
    return t
end

local function Line(m, i)
    local line = m.lines[i]
    if not line then
        if not m.canvas.CreateLine then return nil end
        line = m.canvas:CreateLine(nil, "ARTWORK", nil, 3)
        m.lines[i] = line
    end
    return line
end

local function Sign(m, i)
    local b = m.signs[i]
    if not b then
        b = CreateFrame("Button", nil, m.canvas)
        b:SetSize(14, 14)
        b.dot = b:CreateTexture(nil, "OVERLAY")
        b.dot:SetTexture(DISC)
        b.dot:SetPoint("CENTER")
        b.icon = b:CreateTexture(nil, "OVERLAY")
        b.icon:SetPoint("CENTER")
        b.glyph = b:CreateFontString(nil, "OVERLAY")
        b.glyph:SetFont(Font(), 14, "OUTLINE")
        b.glyph:SetPoint("CENTER", 0, -1)
        b.ring = b:CreateTexture(nil, "BACKGROUND")
        b.ring:SetTexture(DISC)
        b.ring:SetPoint("CENTER")
        b.num = b:CreateFontString(nil, "OVERLAY")
        b.num:SetFont(Font(), 10, "")
        b.num:SetPoint("CENTER", 0, 0)
        b:SetScript("OnEnter", function(self)
            local tip = self.tip
            if not (tip and GameTooltip and GameTooltip.SetOwner) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            for n, text in ipairs(tip) do
                if n == 1 then GameTooltip:AddLine(text, 1, 1, 1) else GameTooltip:AddLine(text, 0.82, 0.82, 0.82, true) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end end)
        m.signs[i] = b
    end
    b.dot:Hide(); b.icon:Hide(); b.glyph:SetText(""); b.ring:Hide(); b.num:SetText("")
    return b
end

-- ----------------------------------------------------------------- what a mark says
local function Clock(t) return (date and date("%H:%M", t)) or "" end

local function MarkTip(mk)
    local tip = {L["MAP_KIND_" .. string.upper(mk.k)] or mk.k}
    if mk.s and mk.s ~= "" then tip[#tip + 1] = mk.s end
    if mk.k == "fight" then
        tip[#tip + 1] = string.format(L["MAP_FIGHT_DETAIL"], mk.n or 1, Diary.Duration(mk.d or 0))
    end
    if mk.t then tip[#tip + 1] = Clock(mk.t) end
    return tip
end

-- ----------------------------------------------------------------- the picture
-- A pen stroke from a to b on the canvas
local function Stroke(m, n, r, g, b, a, thick, x1, y1, x2, y2)
    local line = Line(m, n)
    if not line then return n end
    line:SetThickness(thick)
    line:SetColorTexture(r, g, b, a)
    line:SetStartPoint("TOPLEFT", m.canvas, x1, -y1)
    line:SetEndPoint("TOPLEFT", m.canvas, x2, -y2)
    line:Show()
    return n + 1
end

-- The same numbers every time for one place: a stain is not a circle but it does not move either
local function Jitter(seed, i) return ((seed * 7919 + i * 104729) % 1000) / 1000 - 0.5 end

-- 3.22.0: the explored areas over the zone's base, tile by tile (as the world map's own exploration
-- layer lays them: a tile's last column and row cut from a file of the next power of two)
local function FileSize(pixels)
    local size = 16
    while size < pixels do size = size * 2 end
    return size
end

local function Overlay(m, n)
    local tex = m.overlays[n]
    if not tex then
        tex = m.canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
        m.overlays[n] = tex
    end
    return tex
end

-- One area: w x h art pixels at ox, oy, its files row by row; returns the overlays used
local function DrawArea(m, used, scale, tw, th, w, h, ox, oy, file, dim)
    local cols, rows = math.ceil(w / tw), math.ceil(h / th)
    for row = 1, rows do
        local ph = (row < rows) and th or (h - th * (rows - 1))
        local fh = (row < rows) and th or FileSize(ph)
        for col = 1, cols do
            local id = file((row - 1) * cols + col)
            if id and id ~= 0 then
                local pw = (col < cols) and tw or (w - tw * (cols - 1))
                local fw = (col < cols) and tw or FileSize(pw)
                used = used + 1
                local tex = Overlay(m, used)
                tex:ClearAllPoints()
                tex:SetPoint("TOPLEFT", m.canvas, "TOPLEFT", (ox + tw * (col - 1)) * scale, -(oy + th * (row - 1)) * scale)
                tex:SetSize(pw * scale, ph * scale)
                if tex.SetTexCoord then tex:SetTexCoord(0, pw / fw, 0, ph / fh) end
                tex:SetTexture(id, nil, nil, "TRILINEAR")
                Paper(tex, dim)
                tex:Show()
            end
        end
    end
    return used
end

function S:DrawAreas(m, map, scale, tw, th)
    local used = 0
    local EI = G("C_MapExplorationInfo")
    local explored = EI and EI.GetExploredMapTextures and Call(EI.GetExploredMapTextures, map)
    for _, info in ipairs(type(explored) == "table" and explored or {}) do
        local ids = info.fileDataIDs
        if type(ids) == "table" and not info.isShownByMouseOver and info.textureWidth and info.textureHeight then
            used = DrawArea(m, used, scale, tw, th, info.textureWidth, info.textureHeight, info.offsetX or 0, info.offsetY or 0,
                function(i) return ids[i] end)
        end
    end
    -- the areas not explored yet, as the world map shows them here (Settings > Map > World map)
    local R = QM.MapReveal
    local mode = R and R.Mode and R:Mode() or "off"
    if mode ~= "off" and R.Unexplored then
        local dim = mode == "tint" and R.TINT or nil
        for _, ov in ipairs(R:Unexplored(map) or {}) do
            local w, h = ov[1], ov[2]
            if w and h and #ov - 4 == math.ceil(w / tw) * math.ceil(h / th) then
                used = DrawArea(m, used, scale, tw, th, w, h, ov[3] or 0, ov[4] or 0, function(i) return ov[4 + i] end, dim)
            end
        end
    end
    for i = used + 1, #m.overlays do m.overlays[i]:Hide() end
    return used
end

function S:DrawMap(m, sitting)
    if not m then return false end
    if not sitting then m:Hide(); return false end
    if m.sid ~= sitting.id then m.sid, m.mapIndex, m.view = sitting.id, 1, nil end
    m.sitting = sitting
    if m.bg and m.legend and QM.UI and QM.UI.IsAstral then
        if QM.UI.IsAstral() then
            m.bg:SetTexture(QM.UI.Icon("classic_hide"))
            m.legend:SetTextColor(0.36, 0.23, 0.12)
            m.caption:SetTextColor(0.27, 0.14, 0.06)
        else
            m.bg:SetColorTexture(STOCK[1], STOCK[2], STOCK[3], 1)
            m.legend:SetTextColor(0.55, 0.52, 0.46)
        end
        for _, button in ipairs({m.prev, m.next, m.zoomIn, m.zoomOut}) do PaintControl(button, false) end
    end
    if S.FreshArt then S.FreshArt(sitting) end
    local maps = S.Maps(sitting)
    local map = maps[m.mapIndex or 1] or maps[1]
    local CM = G("C_Map")
    local layers = map and CM and CM.GetMapArtLayers and Call(CM.GetMapArtLayers, map)
    local layer = layers and layers[1]
    local files = map and CM and CM.GetMapArtLayerTextures and Call(CM.GetMapArtLayerTextures, map, 1)
    if not (layer and type(files) == "table" and #files > 0) then
        m:Hide()
        if m.caption then m.caption:SetText("") end
        if m.legend then m.legend:SetText("") end
        return false
    end
    local W, H = layer.layerWidth or 1002, layer.layerHeight or 668
    local tw, th = layer.tileWidth or 256, layer.tileHeight or 256
    local mat = m.port and S.MAP_MAT or 0
    local FW, FH = (m.mapW or self.MAP_W) - 2 * mat, (m.mapH or self.MAP_H) - 2 * mat

    -- where a point written down lies on this map (a continent's points carried over to its zone)
    local function At(from, x, y)
        if S.Place then return S.Place(sitting, from, map, x, y) end
        if from == map and type(x) == "number" and type(y) == "number" then return x, y end
        return nil
    end

    -- the part of the map shown: what the day covered, fitted to the frame, then the player's zoom and move;
    -- 3.22.0: never past the art's own pixels (the whole frame filled first, where the art is smaller)
    local x1, y1, x2, y2 = S.Bounds(sitting, map)
    local bw, bh = (x2 - x1) * W, (y2 - y1) * H
    local fit = math.min(FW / math.max(1, bw), FH / math.max(1, bh))
    local cover = math.max(FW / W, FH / H)
    local native = math.max(cover, S.MAP_NATIVE)
    fit = Clamp(fit, cover, native)
    local view = m.view or {}
    local scale = Clamp(fit * (view.zoom or 1), cover, native)
    -- the zoom as it came out: a wheel turned on past the edge does nothing, and turning back works at once
    if view.zoom then view.zoom = Clamp(scale / fit, S.MAP_ZOOM_MIN, S.MAP_ZOOM_MAX) end
    local cw, ch = W * scale, H * scale
    local cx = view.cx or (x1 + x2) / 2
    local cy = view.cy or (y1 + y2) / 2
    local ox = math.max(math.min(FW / 2 - cx * cw, 0), FW - cw)
    local oy = math.max(math.min(FH / 2 - cy * ch, 0), FH - ch)
    m.layout = {cw = cw, ch = ch, cx = cx, cy = cy, scale = scale}
    m.canvas:ClearAllPoints()
    m.canvas:SetPoint("TOPLEFT", m.port or m, "TOPLEFT", ox, -oy)
    m.canvas:SetSize(cw, ch)

    -- the picture, tile by tile
    local cols = math.ceil(W / tw)
    for i, file in ipairs(files) do
        local tex = m.tiles[i]
        if not tex then tex = m.canvas:CreateTexture(nil, "BACKGROUND", nil, 1); m.tiles[i] = tex end
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", m.canvas, "TOPLEFT", col * tw * scale, -row * th * scale)
        tex:SetSize(tw * scale, th * scale)
        tex:SetTexture(file, nil, nil, "TRILINEAR")
        Paper(tex)
        tex:Show()
    end
    for i = #files + 1, #m.tiles do m.tiles[i]:Hide() end
    -- and over it the areas explored (3.22.0: without them a zone is its bare outline)
    self:DrawAreas(m, map, scale, tw, th)

    -- what there is to draw on this map: the stops (where they lie here) and the marks
    local numbers = S.Stops(sitting)
    local marks, scenes = {}, {}
    for _, scene in ipairs(sitting.scenes or {}) do
        local sx, sy = At(scene.map, scene.x, scene.y)
        if sx then scenes[#scenes + 1] = {scene = scene, x = sx, y = sy} end
        for _, mk in ipairs(scene.marks or {}) do
            local mx, my = At(mk.map or scene.map, mk.x, mk.y)
            if mx then marks[#marks + 1] = {mk = mk, k = mk.k, x = mx, y = my, t = mk.t, n = mk.n, d = mk.d} end
        end
    end
    table.sort(marks, function(a, b) return (a.t or 0) < (b.t or 0) end)

    -- the pools of ink under the stops: the longer the stay, the bigger and darker
    local d = 0
    for _, at in ipairs(scenes) do
        local scene = at.scene
        local stay = (scene.t2 or 0) - (scene.t1 or 0)
        if stay >= 20 then
            local size = 12 + math.min(30, math.sqrt(stay) * 1.6)
            local bad = (scene.deaths or 0) > 0 or scene.close
            local seed = math.floor((scene.t1 or 0) % 997)
            for i = 1, 3 do
                d = d + 1
                local t = Disc(m, d)
                local s2 = size * (0.8 + 0.25 * i / 3)
                t:SetSize(s2, s2 * 0.82)
                t:ClearAllPoints()
                t:SetPoint("CENTER", m.canvas, "TOPLEFT", at.x * cw + Jitter(seed, i) * size * 0.35, -at.y * ch + Jitter(seed, i + 3) * size * 0.3)
                local c = bad and BLOOD or INK
                t:SetVertexColor(c[1], c[2], c[3], 0.15)
                t:Show()
            end
        end
    end
    -- the stains of the fights: rust, bigger and darker with the time fought
    for _, at in ipairs(marks) do
        if at.k == "fight" then
            local size = 10 + math.min(34, math.sqrt(at.d or 5) * 3.2)
            local seed = math.floor((at.x * 1000 + at.y * 733) % 997)
            local alpha = math.min(0.55, 0.28 + (at.n or 1) * 0.04)
            for i = 1, 4 do
                d = d + 1
                local t = Disc(m, d)
                local s2 = size * (i == 1 and 1 or 0.55 + 0.2 * i / 4)
                t:SetSize(s2, s2 * 0.85)
                t:ClearAllPoints()
                local jx = i == 1 and 0 or Jitter(seed, i) * size * 0.7
                local jy = i == 1 and 0 or Jitter(seed, i + 5) * size * 0.6
                t:SetPoint("CENTER", m.canvas, "TOPLEFT", at.x * cw + jx, -at.y * ch + jy)
                t:SetVertexColor(RUST[1], RUST[2], RUST[3], alpha * (i == 1 and 0.8 or 0.6))
                t:Show()
            end
        end
    end
    for i = d + 1, #m.discs do m.discs[i]:Hide() end

    -- the way: lighter at the start, darker at the end, with a small arrow now and then
    local n = 1
    local ways = {}
    for from, pts in pairs(sitting.trail or {}) do
        local here = {}
        for i = 1, #pts - 1, 2 do
            local px, py = At(from, pts[i], pts[i + 1])
            if px then here[#here + 1] = px; here[#here + 1] = py end
        end
        if #here >= 4 then ways[#ways + 1] = here end
    end
    for _, pts in ipairs(ways) do
        local total = math.max(1, (#pts - 2) / 2)
        local seg = 0
        for i = 1, #pts - 3, 2 do
            seg = seg + 1
            local ax, ay, bx, by = pts[i] * cw, pts[i + 1] * ch, pts[i + 2] * cw, pts[i + 3] * ch
            n = Stroke(m, n, INK[1], INK[2], INK[3], 0.35 + 0.55 * (seg / total), 2, ax, ay, bx, by)
            if seg % 16 == 0 then
                local ang = atan2(by - ay, bx - ax)
                for _, side in ipairs({2.6, -2.6}) do
                    n = Stroke(m, n, INK[1], INK[2], INK[3], 0.85, 1.5, bx, by, bx + math.cos(ang + side) * 6, by + math.sin(ang + side) * 6)
                end
            end
        end
    end
    -- a flight: dashed from where it took off to where it came down
    local took
    for _, at in ipairs(marks) do
        if at.k == "flight" then took = at
        elseif at.k == "land" and took then
            local fx, fy, tx, ty = took.x * cw, took.y * ch, at.x * cw, at.y * ch
            local len = math.sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
            local steps = math.min(60, math.floor(len / 12))
            for k = 0, steps - 1 do
                local a, b = k / steps, (k + 0.55) / steps
                n = Stroke(m, n, 0.22, 0.38, 0.68, 0.85, 2, fx + (tx - fx) * a, fy + (ty - fy) * a, fx + (tx - fx) * b, fy + (ty - fy) * b)
            end
            took = nil
        end
    end
    -- a cross where it died
    for _, at in ipairs(marks) do
        if at.k == "death" then
            local px, py = at.x * cw, at.y * ch
            n = Stroke(m, n, BLOOD[1], BLOOD[2], BLOOD[3], 0.95, 3, px - 6, py - 6, px + 6, py + 6)
            n = Stroke(m, n, BLOOD[1], BLOOD[2], BLOOD[3], 0.95, 3, px - 6, py + 6, px + 6, py - 6)
        end
    end
    for i = n, #m.lines do m.lines[i]:Hide() end

    -- the signs, and over them the numbers of the stops
    local used = 0
    local function Place(x, y, level)
        used = used + 1
        local b = Sign(m, used)
        b:ClearAllPoints()
        b:SetPoint("CENTER", m.canvas, "TOPLEFT", x * cw, -y * ch)
        if b.SetFrameLevel and m.canvas.GetFrameLevel then b:SetFrameLevel((m.canvas:GetFrameLevel() or 1) + level) end
        b:Show()
        return b
    end
    local shownMarks = 0
    for _, at in ipairs(marks) do
        local style = STYLE[at.k]
        if style and shownMarks < S.MAP_MARKS_MAX then
            shownMarks = shownMarks + 1
            local b = Place(at.x, at.y, 6)
            local size = style.size or 14
            b:SetSize(size, size)
            if style.icon then
                b.icon:SetTexture(style.icon); b.icon:SetSize(13, 13); b.icon:Show()
            elseif style.glyph then
                b.glyph:SetText(style.glyph)
                local c = style.color
                b.glyph:SetTextColor(c[1], c[2], c[3])
            elseif style.dot then
                local s2 = style.small and 6 or (style.big and 12 or 9)
                b.dot:SetSize(s2, s2)
                b.dot:SetVertexColor(style.dot[1], style.dot[2], style.dot[3], 0.95)
                b.dot:Show()
            elseif at.k == "fight" then
                b:SetSize(math.min(40, 10 + math.sqrt(at.d or 5) * 3), math.min(40, 10 + math.sqrt(at.d or 5) * 3))
            end
            b.tip = MarkTip(at.mk)
        end
    end
    for _, at in ipairs(scenes) do
        local scene = at.scene
        local number = numbers[scene]
        if number then
            local b = Place(at.x, at.y, 12)
            b:SetSize(20, 20)
            b.ring:SetSize(19, 19)
            b.ring:SetVertexColor(INK[1], INK[2], INK[3], 0.95)
            b.ring:Show()
            b.dot:SetSize(15, 15)
            b.dot:SetVertexColor(PAPER[1], PAPER[2], PAPER[3], 1)
            b.dot:Show()
            b.num:SetText(tostring(number))
            b.num:SetTextColor(INK[1], INK[2], INK[3])
            local f, q, d2, fl = Sums({scene})
            b.tip = {string.format(L["MAP_STOP_TIP"], number, tostring(scene.area or "")),
                Diary.Duration((scene.t2 or 0) - (scene.t1 or 0)),
                string.format(L["MAP_LEGEND"], f, q, d2, fl)}
        end
    end
    for i = used + 1, #m.signs do m.signs[i]:Hide() end

    -- under the card: the map's name (and which of how many), what the day held, the arrows to the next map
    m.prev:SetShown(#maps > 1)
    m.next:SetShown(#maps > 1)
    if m.caption.SetPoint then m.caption:SetPoint("RIGHT", m, "RIGHT", #maps > 1 and -56 or 0, 0) end
    local f, q, d2, fl = Sums(sitting.scenes or {})
    if m.legend then m.legend:SetText(string.format(L["MAP_LEGEND"], f, q, d2, fl)) end
    local info = CM and CM.GetMapInfo and Call(CM.GetMapInfo, map)
    local name = info and info.name
    local caption = name and string.format(L["STORY_MAP_CAPTION"], name) or ""
    if #maps > 1 and caption ~= "" then caption = string.format(L["MAP_CAPTION_N"], caption, m.mapIndex or 1, #maps) end
    m.caption:SetText(caption)
    m:Show()
    return true
end
