--[[
    QuestMaster design selection
    ----------------------------
    The card in Settings > General where the player picks a design
    (Modules\Design.lua): the default look as it always was, and the three
    designs. Each shows a preview, a short description, whether its artwork
    is complete, and a clear mark on the one in use.

    The preview is the design's own picture when it has one (slot "preview");
    until then a small drawing from its colours - surface, accent, text, one
    highlighted goal - so the choice can be made before the artwork exists.

    A click chooses the design at once. In combat the tracker cannot be
    changed (it may hold a secure item button): the choice is kept and made
    when the fight is over, and the player is told.
]]

local addonName, QM = ...
local L = QM.L

QM.DesignPicker = QM.DesignPicker or {}
local Picker = QM.DesignPicker

local ROW_HEIGHT, ROW_GAP = 98, 8
local PREVIEW_W, PREVIEW_H = 144, 72
local DEFAULT_ROW_HEIGHT = 62

local function UI() return QM.UI end
local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end

-- The settings window's own palette: follows the skin and the colour theme
local COLORS

local function Colors()
    if not COLORS then COLORS = QM.UI.Palette() end
    return COLORS
end

-- ----------------------------------------------------------------------------
-- The preview
-- ----------------------------------------------------------------------------

-- The n-th piece of the drawing: made once, then only recoloured and moved
local function Rect(holder, n, layer, r, g, b, a, w, h, point, x, y)
    holder.parts = holder.parts or {}
    local t = holder.parts[n]
    if not t then
        t = holder:CreateTexture(nil, layer or "ARTWORK")
        holder.parts[n] = t
    end
    t:ClearAllPoints()
    t:SetColorTexture(r, g, b, a or 1)
    t:SetSize(w, h)
    t:SetPoint(point, holder, point, x or 0, y or 0)
    t:Show()
    return t
end

-- A small drawing of a window in the design's colours
local function DrawPreview(holder, def)
    local palette = def.palette or {}
    local look = def.look or {}
    local accent = (def.accent and def.accent.accent) or {0.95, 0.78, 0.25}
    local surface = look.surface or palette.bgDarkest or {0.05, 0.05, 0.06}
    local text = palette.textWhite or {0.95, 0.95, 0.97}
    local muted = palette.textMuted or {0.55, 0.55, 0.6}
    local tint = look.cardTint or {1, 1, 1}

    local n = 0
    local function Piece(...)
        n = n + 1
        return Rect(holder, n, ...)
    end

    local ui = UI()
    -- The window
    if ui and ui.NineSlice then
        holder.bg = holder.bg or ui.NineSlice(holder, Icon("card"), 6, nil, nil, "BACKGROUND", 0)
        holder.bg:SetColor(surface[1], surface[2], surface[3], 1)
        holder.edge = holder.edge or ui.NineSlice(holder, Icon("border"), 6, nil, nil, "BORDER", 0)
        local o = look.outline
        if o then holder.edge:SetColor(o[1], o[2], o[3], math.max(0.25, o[4] or 0.5))
        else holder.edge:SetColor(1, 1, 1, 0.12) end
    end

    if def.classic then
        -- Miniature of the guide sheet, quest list and docked XP bar.
        local width = PREVIEW_W - 12
        Piece("BORDER", 0.39, 0.11, 0.06, 1, width, 12, "TOPLEFT", 6, -5)
        Piece("ARTWORK", 1, 0.82, 0.36, 1, 42, 3, "TOPLEFT", 10, -9)
        Piece("BORDER", 0.90, 0.75, 0.50, 1, width, 16, "TOPLEFT", 6, -20)
        Piece("ARTWORK", 0.25, 0.13, 0.05, 1, 38, 3, "TOPLEFT", 10, -23)
        Piece("ARTWORK", 0.36, 0.22, 0.09, 1, 29, 2, "TOPLEFT", 10, -29)
        Piece("ARTWORK", 0.60, 0.12, 0.07, 1, 25, 8, "TOPRIGHT", -10, -24)
        Piece("BORDER", 0.34, 0.23, 0.13, 1, width, 6, "TOPLEFT", 6, -39)
        for i = 0, 1 do
            Piece("ARTWORK", 1, 0.83, 0.54, 1, 4, 3, "TOPLEFT", 10, -48-i*7)
            Piece("ARTWORK", 0.88, 0.83, 0.69, 1, 48-i*9, 3, "TOPLEFT", 18, -48-i*7)
        end
        Piece("ARTWORK", 0.30, 0.56, 1, 1, width * 0.8, 3, "TOPLEFT", 6, -63)
        return
    end

    -- The header: the emblem, the brand's line and the count, a rule
    local rule = look.headerRule or {1, 1, 1, 0.2}
    Piece("ARTWORK", accent[1], accent[2], accent[3], 1, 9, 9, "TOPLEFT", 7, -6)
    Piece("ARTWORK", text[1], text[2], text[3], 0.9, 44, 3, "TOPLEFT", 20, -8)
    Piece("ARTWORK", muted[1], muted[2], muted[3], 0.9, 12, 3, "TOPRIGHT", -18, -8)
    Piece("ARTWORK", rule[1], rule[2], rule[3], rule[4] or 0.5, PREVIEW_W - 12, 1, "TOPLEFT", 6, -17)
    -- the level: a bar
    Piece("ARTWORK", muted[1], muted[2], muted[3], 0.35, PREVIEW_W - 16, 2, "TOPLEFT", 8, -22)
    Piece("ARTWORK", accent[1], accent[2], accent[3], 0.9, 30, 2, "TOPLEFT", 8, -22)

    -- The goal: a plate with the title, a second line and the distance
    local o = look.cardOutline or {accent[1], accent[2], accent[3], 0.8}
    local plate = look.cardTrackedBase or 0.1
    Piece("BORDER", tint[1], tint[2], tint[3], math.min(1, plate * 2.4), PREVIEW_W - 16, 17, "TOPLEFT", 8, -28)
    Piece("ARTWORK", o[1], o[2], o[3], 1, PREVIEW_W - 16, 1, "TOPLEFT", 8, -28)
    Piece("ARTWORK", o[1], o[2], o[3], 1, PREVIEW_W - 16, 1, "TOPLEFT", 8, -44)
    Piece("ARTWORK", accent[1], accent[2], accent[3], 1, 7, 7, "TOPLEFT", 12, -33)
    Piece("ARTWORK", text[1], text[2], text[3], 0.95, 52, 3, "TOPLEFT", 24, -32)
    Piece("ARTWORK", muted[1], muted[2], muted[3], 0.9, 34, 2, "TOPLEFT", 24, -38)
    Piece("ARTWORK", accent[1], accent[2], accent[3], 0.9, 16, 6, "TOPRIGHT", -12, -34)

    -- What follows, then the others as thin lines
    local open = look.cardStyle == "open"
    Piece("BORDER", tint[1], tint[2], tint[3], open and 0 or math.min(1, (look.cardBase or 0.04) * 2.4), PREVIEW_W - 16, 11,
        "TOPLEFT", 8, -48)
    Piece("ARTWORK", text[1], text[2], text[3], 0.8, 40, 2, "TOPLEFT", 24, -52)
    Piece("ARTWORK", accent[1], accent[2], accent[3], 0.5, 14, 4, "TOPRIGHT", -12, -52)
    for i = 1, 2 do
        local top = -61 - (i - 1) * 5
        Piece("ARTWORK", text[1], text[2], text[3], 0.6, 36 + i * 6, 2, "TOPLEFT", 24, top)
        Piece("ARTWORK", accent[1], accent[2], accent[3], 0.4, 12, 3, "TOPRIGHT", -12, top)
    end
end

local function MakePreview(parent, def)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(PREVIEW_W, PREVIEW_H)
    holder.def = def
    holder.picture = holder:CreateTexture(nil, "ARTWORK")
    holder.picture:SetAllPoints()
    holder.picture:Hide()
    return holder
end

local function PaintPreview(holder)
    local def = holder.def
    local D = QM.Design
    local path
    if def.id and D and D.PreviewPath then path = D:PreviewPath(def.id) end
    if path then
        holder.picture:SetTexture(path)
        holder.picture:Show()
        for _, part in ipairs(holder.parts or {}) do part:Hide() end
        if holder.bg then holder.bg:Hide() end
        if holder.edge then holder.edge:Hide() end
    else
        holder.picture:Hide()
        if holder.bg then holder.bg:Show() end
        if holder.edge then holder.edge:Show() end
        DrawPreview(holder, def)
    end
end

-- ----------------------------------------------------------------------------
-- Rows
-- ----------------------------------------------------------------------------

local function Select(id)
    local D = QM.Design
    if not D then return end
    local ok, reason = D:Select(id)
    if not ok and reason == "combat" then
        print(L["MSG_PREFIX"] .. " " .. L["DESIGN_COMBAT"])
    end
    Picker.Refresh()
end

local function MakeRow(parent, def, y, height)
    local row = CreateFrame("Button", nil, parent)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    row:SetSize(parent.pickerWidth or 456, height)
    row.def = def
    local ui = UI()
    local colors = Colors()

    if ui and ui.NineSlice then
        row.surface = ui.NineSlice(row, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        row.surface:SetColor(1, 1, 1, 0.035)
        row.outline = ui.NineSlice(row, Icon("border"), 8, nil, nil, "BORDER", 0)
        row.outline:SetColor(1, 1, 1, 0.08)
    end

    local mount = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    ui.SetArt(mount, "folio_tab")
    mount:SetAllPoints()
    mount:SetAlpha(0.22)
    row.preview = MakePreview(row, def)
    row.preview:SetPoint("LEFT", row, "LEFT", 10, 0)

    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetFont(QM:GetFont(), 13, "")
    row.name:SetPoint("TOPLEFT", row.preview, "TOPRIGHT", 14, -2)
    row.name:SetJustifyH("LEFT")
    row.name:SetTextColor(colors.textWhite[1], colors.textWhite[2], colors.textWhite[3])

    row.state = row:CreateFontString(nil, "OVERLAY")
    row.state:SetFont(QM:GetFont(), 10, "")
    row.state:SetPoint("TOPRIGHT", row, "TOPRIGHT", -12, -10)
    row.state:SetJustifyH("RIGHT")

    row.desc = row:CreateFontString(nil, "OVERLAY")
    row.desc:SetFont(QM:GetFont(), 10, "")
    row.desc:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -5)
    row.desc:SetWidth((parent.pickerWidth or 456) - PREVIEW_W - 10 - 14 - 14)
    row.desc:SetJustifyH("LEFT")
    row.desc:SetJustifyV("TOP")
    row.desc:SetWordWrap(true)
    row.desc:SetTextColor(colors.textGray[1], colors.textGray[2], colors.textGray[3])

    -- The newest design is flagged (until it has been chosen)
    row.newTag = row:CreateFontString(nil, "OVERLAY")
    row.newTag:SetFont(QM:GetFont(), 10, "")
    row.newTag:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.newTag:SetTextColor(1, 0.55, 0.12)
    row.newTag:Hide()

    row.badge = row:CreateFontString(nil, "OVERLAY")
    row.badge:SetFont(QM:GetFont(), 9, "")
    row.badge:SetPoint("BOTTOMLEFT", row.preview, "BOTTOMRIGHT", 14, 0)
    row.badge:SetJustifyH("LEFT")

    row:SetScript("OnClick", function(self)
        Select(self.def.id)
        if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    end)
    row:SetScript("OnEnter", function(self)
        ui.ClassicGleam(self)
        if self.surface and not self.selected then self.surface:SetColor(1, 1, 1, 0.07) end
    end)
    row:SetScript("OnLeave", function(self)
        if self.surface and not self.selected then self.surface:SetColor(1, 1, 1, 0.035) end
    end)
    return row
end

-- The default look, as a plain description of what it is
local DEFAULT_DEF = {
    id = nil,
    palette = {},
    look = {},
}

function Picker.Refresh()
    local frame = Picker.frame
    if not frame then return end
    local D = QM.Design
    local active = D and D:Active() or nil
    local colors = Colors()
    local gold = colors.gold
    for _, row in ipairs(frame.rows) do
        local def = row.def
        local selected = (def.id == active)
        row.selected = selected
        row.name:SetText(def.title or "")
        row.desc:SetText(def.text or "")
        row.newTag:SetText(L["DESIGN_NEW"])
        row.newTag:SetShown(def.id == "halloween" and not selected)
        if row.surface then row.surface:SetColor(1, 1, 1, selected and 0.075 or 0.035) end
        if row.outline then
            if selected then row.outline:SetColor(gold[1], gold[2], gold[3], 0.85)
            else row.outline:SetColor(1, 1, 1, 0.08) end
        end
        if selected then
            row.state:SetText(L["DESIGN_ACTIVE"])
            row.state:SetTextColor(gold[1], gold[2], gold[3])
        else
            row.state:SetText(L["DESIGN_SELECT"])
            row.state:SetTextColor(colors.textMuted[1], colors.textMuted[2], colors.textMuted[3])
        end
        -- The artwork: complete, or what is still placeholder
        if def.id and D then
            local c = D:Completeness(def.id)
            if c.basics and c.present == c.total then
                row.badge:SetText(L["DESIGN_COMPLETE"])
                row.badge:SetTextColor(colors.success[1], colors.success[2], colors.success[3])
            elseif c.basics then
                row.badge:SetText(string.format(L["DESIGN_PARTIAL"], c.present, c.total))
                row.badge:SetTextColor(colors.textMuted[1], colors.textMuted[2], colors.textMuted[3])
            else
                row.badge:SetText(string.format(L["DESIGN_PLACEHOLDER"], c.have[1], c.need[1]))
                row.badge:SetTextColor(colors.warning[1], colors.warning[2], colors.warning[3])
            end
        else
            row.badge:SetText("")
        end
        PaintPreview(row.preview)
    end
    if frame.note then
        frame.note:SetText(L["DESIGN_NOTE"])
    end
end

-- Build the picker into `parent` (a card's content area); returns its height
function Picker.Build(parent, width)
    width = width or 456
    parent.pickerWidth = width
    local frame = {rows = {}}
    Picker.frame = frame
    local D = QM.Design

    local y = -2
    -- The default look
    local defaultDef = {id = nil, title = L["DESIGN_DEFAULT"], text = L["DESIGN_DEFAULT_DESC"],
        palette = DEFAULT_DEF.palette, look = DEFAULT_DEF.look}
    -- Its preview: the skin's own colours
    do
        local skin = QM.SKINS and QM.SKINS[(QM.db and QM.db.profile.skin) or QM.DEFAULT_SKIN] or {}
        if skin == QM.SKINS.astral then
            defaultDef.classic = true
            defaultDef.title = L["SKIN_ASTRAL"]
            defaultDef.text = L["ASTRAL_DESC"]
        end
        defaultDef.palette = {
            bgDarkest = skin.bgDarkest, textWhite = skin.textWhite, textMuted = skin.textMuted,
        }
        defaultDef.look = {surface = skin.bgDarkest and {skin.bgDarkest[1] * 0.85, skin.bgDarkest[2] * 0.85, skin.bgDarkest[3] * 0.85} or nil}
    end
    local row = MakeRow(parent, defaultDef, y, DEFAULT_ROW_HEIGHT)
    row.preview:SetScale(0.7)
    frame.rows[#frame.rows + 1] = row
    y = y - DEFAULT_ROW_HEIGHT - ROW_GAP

    for _, id in ipairs(D and D.ORDER or {}) do
        local def = D.LIST[id]
        local shown = {
            id = id, title = L[def.name], text = L[def.desc],
            palette = def.palette, look = def.look, accent = def.accent,
        }
        local r = MakeRow(parent, shown, y, ROW_HEIGHT)
        frame.rows[#frame.rows + 1] = r
        y = y - ROW_HEIGHT - ROW_GAP
    end

    -- What a design does and does not change
    frame.note = parent:CreateFontString(nil, "OVERLAY")
    frame.note:SetFont(QM:GetFont(), 9, "")
    frame.note:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, y - 2)
    frame.note:SetWidth(width - 4)
    frame.note:SetJustifyH("LEFT")
    frame.note:SetWordWrap(true)
    local colors = Colors()
    frame.note:SetTextColor(colors.textMuted[1], colors.textMuted[2], colors.textMuted[3])
    frame.note:SetText(L["DESIGN_NOTE"])
    y = y - 40

    if D and D.OnChange and not Picker.listening then
        Picker.listening = true
        D:OnChange(function() Picker.Refresh() end)
    end
    Picker.Refresh()
    return -y
end
