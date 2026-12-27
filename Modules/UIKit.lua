--[[
    QuestMaster UI kit
    ------------------
    Small building blocks shared by the tracker and the settings window.

    Why a scroll bar of our own: both windows used Blizzard's
    UIPanelScrollFrameTemplate. That template is built differently on every
    client generation - on WoW Forever's modern engine it drew a stray arrow,
    a lone grey square and a mismatched icon next to the settings, and a blue
    strip along the bottom of the tracker. This one is a plain ScrollFrame and
    four textures, and looks the same everywhere.
]]

local addonName, QM = ...

QM.UI = QM.UI or {}

-- ----------------------------------------------------------------------------
-- One set of colours for every window
-- ----------------------------------------------------------------------------
-- Each module takes its own copy: QM:ApplySkin and QM:ApplyTheme rewrite the
-- copies in place, so a skin or theme change reaches every window. Before,
-- five modules carried five hand-copied tables - the credits with different
-- values - and the theme reached only the tracker's.

local BASE = {
    gold = {0.95, 0.78, 0.25},
    goldDark = {0.65, 0.50, 0.15},
    goldBright = {1, 0.88, 0.45},
    success = {0.35, 0.85, 0.45},
    warning = {1, 0.75, 0.3},
    error = {0.95, 0.35, 0.35},
    blue = {0.35, 0.65, 0.95},
}

-- ----------------------------------------------------------------------------
-- Read-only defaults. Palette copies these before applying a skin.
for key, color in pairs(QM.SKINS[QM.DEFAULT_SKIN]) do BASE[key] = color end

-- QuestMaster's own icons
-- ----------------------------------------------------------------------------
-- Media\Icons\*.tga, made for the addon (Tools\convert_icons.ps1). White on
-- transparent, so they are tinted in game: gold when active, grey at rest,
-- whatever colour theme the player picked. Only the logo has its own colours.
-- Every name here must have its file - Tools\test_tracker.lua checks it: a
-- missing texture is drawn as a solid green square.

local ICON_DIR = "Interface\\AddOns\\QuestMaster\\Media\\Icons\\"
QM.UI.ICON_NAMES = {
    "go", "accept", "turnin", "objective", "done", "zone", "party", "info", "note",
    "skip", "navigate", "rebuild", "undo", "lock", "unlock", "search", "help", "settings",
    "sort", "quests", "xp", "rested", "time", "flag", "chain", "share", "abandon",
    "logo",
    -- Frames and soft shapes: rounded card and its outline (64x64, cut into
    -- nine), pill (64x32, cut into three), glow, drop shadow, ring, spark,
    -- divider (128x16), vertical gradient (32x64); the navigation arrow
    "card", "border", "pill", "glow", "shadow", "ring", "spark", "divider", "gradient",
    "navarrow",
    -- The card without its glass: all of its inside covering (a chosen window opacity, 2.79.8)
    "card_solid",
    -- The world marker's light: the shaft, the ring on the ground, the head
    -- with its open centre, the halo behind it (Modules\WorldMarker.lua)
    "marker_beam", "marker_ground", "marker_pin", "marker_flare",
    -- The marks of a quest objective on the world map: an axe (kill), a bag
    -- (collect), a gear (the rest); white with a dark outline, tinted per quest
    "mark_axe", "mark_bag", "mark_gear",
    "disc_slay", "disc_loot", "disc_object",
    -- On those marks: a crown for an elite creature, a sparkle for a rare one (2.61.0)
    "mark_elite", "mark_rare",
    -- Controls of QuestMaster's own instead of the game's (2.62.0)
    "plus", "minus", "close", "grip", "play", "stop", "coin", "link", "trophy", "brush",
    -- The focus button of a quest (2.63.0)
    "focus_on", "focus_off",
    -- The hub's class codex and dungeon journal (2.64.0)
    "codex", "dungeon",
    -- The kinds of quest in the tracker (2.38.0): a disc behind the symbol,
    -- tinted in the kind's colour, and a speech bubble (talk, hand over)
    "disc", "type_talk",
    -- The map's quest givers and hand-ins ("!" and "?") and one symbol for each
    -- kind of service (Modules\MapPins.lua, Modules\Townsfolk.lua): white with
    -- a dark outline, tinted in the game
    -- The medallions (the map's stylised look): a round ring (tinted per quest) and a scalloped
    -- one (gold), and the pictures on their dark discs
    "medal_ring", "medal_crest", "medal_kill", "medal_collect", "medal_use", "medal_explore", "medal_bang", "medal_ask", "medal_wing", "medal_mug", "medal_envelope", "medal_anvil", "medal_book", "medal_flask", "medal_apple", "medal_coin", "medal_gavel", "medal_horseshoe", "medal_ankh", "medal_arrow", "medal_crate", "medal_sword", "medal_stone", "medal_door",
    "quest_bang", "quest_ask", "svc_wing", "svc_mug", "svc_envelope", "svc_anvil", "svc_book", "svc_flask", "svc_apple", "svc_coin", "svc_gavel", "svc_horseshoe", "svc_ankh", "svc_arrow", "svc_crate", "svc_sword", "svc_stone", "svc_door",
    -- The places QuestMaster links to (coloured, not tinted)
    "discord", "twitch", "paypal",
}
QM.UI.ICONS = {}
for _, name in ipairs(QM.UI.ICON_NAMES) do QM.UI.ICONS[name] = ICON_DIR .. name end

-- Astral is the base skin. An explicitly selected illustrated design owns
-- its own silhouette, symbols and tracker spacing.
local astralDir = "Interface\\AddOns\\QuestMaster\\Media\\Astral\\"
local astralArt = {}
for _, name in ipairs({
    "accept", "arrival", "badge_collect", "badge_kill", "badge_use", "bearing",
    "bookmark", "border", "brush", "card", "chapter_rule", "close",
    "control", "days", "destination", "dial", "done", "flag",
    "flare", "focus_off", "focus_on", "folio", "go", "grip",
    "classic_kill", "classic_collect", "classic_use", "classic_explore", "classic_talk", "classic_escort", "classic_done",
    "folio_general", "folio_appearance", "folio_voice", "folio_tracker", "folio_guide", "folio_routes",
    "folio_auto", "folio_map", "folio_journal", "folio_stats", "folio_advanced", "folio_lens",
    "folio_story", "folio_days", "folio_people", "folio_seen", "folio_turn", "folio_gem",
    "folio_tab", "folio_oak", "folio_rule", "folio_spine", "folio_corner", "folio_curl",
    "guild_laurel", "guild_crypt", "guild_hunt", "guild_quill", "guild_shield", "guild_wing",
    "guild_hour", "guild_voice", "guild_road", "guild_satchel", "guild_portrait",
    "guild_slot", "guild_case", "guild_band", "guild_spark", "guild_warning",
    "classic_lance", "classic_crystal", "classic_crest", "classic_counter", "classic_scroll", "classic_light",
    "classic_voice", "classic_tool", "classic_disclosure",
    "classic_panel", "classic_field", "classic_thumb", "classic_check", "classic_ribbon",
    "book_forge", "book_crossing", "book_tab", "book_case", "book_field", "book_button",
    "book_box", "book_check", "book_clasp", "book_ribbon", "book_spine", "book_rule",
    "book_paper", "book_corner", "book_curl",
    "track_dusk", "track_frame", "track_chapter", "track_medal", "track_level", "track_focus",
    "track_ready", "track_rose", "track_vellum", "track_spark", "track_groove",
    "classic_hide", "classic_frame", "classic_title", "classic_zone",
    "classic_paper", "classic_button", "classic_seal", "classic_fold",
    "horizon", "info", "knob", "launcher", "level_ring", "logo",
    "atlas_ask", "atlas_bang", "atlas_daily", "atlas_crest", "atlas_ring", "atlas_focus",
    "atlas_collect", "atlas_kill", "atlas_use", "atlas_explore", "atlas_party", "atlas_trail",
    "mark_elite", "mark_rare",
    "map_halo", "mark_axe", "mark_bag", "mark_gear", "marker_beam", "marker_flare",
    "marker_ground", "marker_pin", "medal_ankh", "medal_anvil", "medal_apple", "medal_arrow",
    "medal_ask", "medal_bang", "medal_book", "medal_coin", "medal_collect", "medal_crate",
    "medal_crest", "medal_door", "medal_envelope", "medal_explore", "medal_flask", "medal_gavel",
    "medal_horseshoe", "medal_kill", "medal_mug", "medal_ring", "medal_stone", "medal_sword",
    "medal_use", "medal_wing", "minus", "navarrow", "navigate", "note",
    "party", "pass", "pill", "play", "plus", "quest_area", "quest_ask",
    "quest_bang", "quest_panel", "quests", "rebuild", "rested", "search",
    "section_band", "seen", "selection", "settings", "skip", "sort",
    "star", "starmap", "story", "svc_book", "switch_track", "time",
    "turnin", "type_talk", "undo", "window_bg", "window_frame", "xp",
    "xp_fill", "xp_trough", "zone",
}) do
    astralArt[name] = astralDir .. name
end
astralArt.card_solid = astralArt.card
astralArt.emblem = astralArt.logo

function QM.UI.IsAstral()
    if (QM.activeSkin or QM.DEFAULT_SKIN) ~= "astral" then return false end
    return not (QM.Design and QM.Design.Active and QM.Design:Active())
end

function QM.UI.Icon(name)
    if astralArt[name] and QM.UI.IsAstral() then return astralArt[name] end
    return QM.UI.ICONS[name]
end

-- A single non-interactive panorama. Bind to both edges so resizing
-- never leaves exposed seams. Keep a quiet area behind labels.
function QM.UI.Horizon(parent, height, opacity)
    local sky = parent:CreateTexture(nil, "BACKGROUND", nil, 3)
    QM.UI.SetArt(sky, "horizon")
    sky:SetPoint("TOPLEFT", 4, -4)
    sky:SetPoint("TOPRIGHT", -4, -4)
    sky:SetHeight(height)
    sky:SetAlpha(opacity or 0.55)
    return sky
end

local astralLook = {
    headerExtra = 8, titleExtra = 1, emblemSize = 28, brandHex = "FFE1A0",
    headerFill = false, frameInset = 10, textShadow = true,
    headerRest = {1, 0.84, 0.53}, headerAccent = {1, 0.97, 0.72}, headerRule = {0, 0, 0, 0},
    infoRule = {0.91, 0.66, 0.28, 0.42}, sectionExtra = 3,
    sectionTick = false, sectionName = {1, 0.80, 0.31}, sectionLine = {0.91, 0.65, 0.31, 0.38},
    sectionHover = {1, 0.95, 0.70}, accentHex = "FFD100",
    cardTint = {1, 0.64, 0.17}, cardBase = 0, cardLift = 0.085,
    cardTrackedBase = 0.13, cardTrackedLift = 0.065,
    titleColor = {1, 0.88, 0.54}, titleComplete = {0.54, 0.96, 0.41},
    cardPad = 4, rowGap = 2, guideCardAlpha = 0,
    outline = {1, 1, 1, 0}, shadowAlpha = 0.75,
    markerPin = 42, markerPinOpen = 4, markerBeam = {30, 112}, markerGround = {72, 36}, markerFlare = 78,
    markerLabel = {0.11, 0.07, 0.04, 0.94}, markerLabelText = {1, 0.92, 0.73},
}

-- An icon inside a line of text, tinted: |T...|t with its colour
function QM.UI.InlineIcon(name, size, r, g, b)
    local path = QM.UI.Icon(name)
    if not path then return "" end
    size = size or 12
    return string.format("|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", path, size, size,
        math.floor((r or 1) * 255 + 0.5), math.floor((g or 1) * 255 + 0.5), math.floor((b or 1) * 255 + 0.5))
end

-- A fresh copy of the shared colours, registered for skin and theme changes.
-- `themed` marks the windows a design (Modules\Design.lua) re-colours: the
-- tracker with its guide and route blocks, and settings. The others - journal,
-- dashboard, tour - keep following the skin and the colour theme.
function QM.UI.Palette(themed, extras)
    local palette = {}
    local skin = QM.SKINS[QM.activeSkin or QM.DEFAULT_SKIN]
    for key, base in pairs(BASE) do
        local c = skin[key] or base
        palette[key] = {c[1], c[2], c[3]}
    end
    for key, c in pairs(extras or {}) do palette[key] = {c[1], c[2], c[3]} end
    if QM.RegisterPalette then QM:RegisterPalette(palette, themed) end
    return palette
end

-- The colour a palette key has without any skin, theme or design
function QM.UI.BaseColor(key)
    local c = BASE[key]
    if not c then return nil end
    return c[1], c[2], c[3]
end
local UI = QM.UI

-- WoW's locale-aware lowercasing when available, with a Lua 5.1 fallback.
function UI.SearchText(value)
    return (strlower or string.lower)(tostring(value or ""))
end

-- ----------------------------------------------------------------------------
-- Design hooks
-- ----------------------------------------------------------------------------
-- A design (Settings > General > Design) may bring pictures of its own and
-- sets a few looks. Everything here answers with the default when no design
-- is active - and when Modules\Design.lua is not loaded at all.

-- A named picture: the active design's file when it has one, else
-- QuestMaster's own. New slots a design alone has (window_bg, emblem, ...)
-- answer nil without a design.
local panelArt = {quest_panel = true, destination = true, folio = true, selection = true, control = true}
function UI.Art(name)
    if panelArt[name] and not UI.IsAstral() then name = "card" end
    local design = QM.Design
    local path = design and design.AssetPath and design:AssetPath(name) or nil
    if path then return path end
    local icon = UI.Icon(name)
    if icon then return icon end
    -- the drawings of the kinds of quest: the cartographer's, for everyone
    return design and design.SharedPath and design.SharedPath(name) or nil
end

-- A reference the slice constructors take in place of a path: the picture is
-- looked up now, and again whenever the design changes (UI.RefreshArt)
function UI.ArtRef(name)
    return {art = name}
end

-- Pictures set through here follow the design. Weak keys: a texture that
-- is gone is gone.
local artRegistry = setmetatable({}, {__mode = "k"})

function UI.SetArt(texture, name)
    texture:SetTexture(UI.Art(name))
    artRegistry[texture] = name
    return texture
end

function UI.RegisterArt(object, name)
    artRegistry[object] = name
end

function UI.RefreshArt()
    for object, name in pairs(artRegistry) do
        object:SetTexture(UI.Art(name))
    end
end

-- One value of the active design's look; `default` when there is none, or
-- the design leaves it alone
function UI.Look(key, default)
    local design = QM.Design
    local look = design and design.ActiveLook and design:ActiveLook()
    if not look and UI.IsAstral() then look = astralLook end
    if look and look[key] ~= nil then return look[key] end
    return default
end

-- A text or glyph colour as the active design wants it (darker on a light
-- design); unchanged otherwise. Returns r, g, b[, a].
function UI.Tone(r, g, b, a)
    local design = QM.Design
    if design and design.Tone then return design:Tone(r, g, b, a) end
    return r, g, b, a
end

-- Which side a tooltip goes on, from a frame: to the right of it, as ever,
-- unless that would run off the screen or lie over the frame (a tracker at
-- the screen's right edge) - then to the left.
function UI.TooltipAnchor(frame)
    local right = frame and frame.GetRight and frame:GetRight()
    local ui = _G.UIParent
    local screen = ui and ui.GetRight and ui:GetRight()
    if type(right) ~= "number" or type(screen) ~= "number" then return "ANCHOR_RIGHT" end
    local scale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
    local uiScale = ui.GetEffectiveScale and ui:GetEffectiveScale() or 1
    -- A tooltip is up to 350 wide (an item's, a long quest summary)
    if right * scale + 380 > screen * uiScale then return "ANCHOR_LEFT" end
    return "ANCHOR_RIGHT"
end

-- A string with |cAARRGGBB colour codes, as the active design wants it
function UI.ToneText(text)
    local design = QM.Design
    if design and design.ToneText then return design:ToneText(text) end
    return text
end

-- The colour of a hairline or overlay that is white on a dark window
function UI.Ink()
    local design = QM.Design
    if design and design.Ink then return design:Ink() end
    return 1, 1, 1
end

-- The accent colour: the design's, else the colour theme's
function UI.Accent()
    local design = QM.Design
    local c = design and design.AccentColor and design:AccentColor()
    if not c then c = QM.currentTheme and QM.currentTheme.accent end
    c = c or {0.95, 0.78, 0.25}
    return c[1], c[2], c[3]
end

-- Is the accent the default gold? Then what was always gold stays exactly the gold
-- it was (several slightly different ones are in use).
function UI.IsDefaultAccent()
    local r, g, b = UI.Accent()
    return math.abs(r - 0.95) < 0.001 and math.abs(g - 0.78) < 0.001 and math.abs(b - 0.25) < 0.001
end

-- Colours that follow the theme (2.66.0): the given gold on the default theme, else the accent
function UI.Themed(r, g, b, a)
    if UI.IsDefaultAccent() then return r, g, b, a end
    local ar, ag, ab = UI.Accent()
    return ar, ag, ab, a
end

-- The same as a colour code for a line of text
function UI.AccentCode()
    if UI.IsDefaultAccent() then return "|cFFFFD700" end
    local r, g, b = UI.Accent()
    return string.format("|cFF%02X%02X%02X", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Windows that were made once and draw their colours and fonts at that moment: asked to
-- make themselves anew when the theme, the skin or the font changes (2.66.0)
UI.restylers = {}
function UI.OnRestyle(fn) UI.restylers[#UI.restylers + 1] = fn end
function UI.Restyle()
    for _, fn in ipairs(UI.restylers) do pcall(fn) end
    UI.ApplyWindowAlpha()
end

-- How much of the windows' background shows (2.79.6, Venatoris: "the settings window, the
-- journal and so on" - the tracker has its own): the settings, the journal, the hub, the
-- community window, the dashboard. Not chosen (nil): each window as it always was - the
-- glass, whose picture ("card") is itself only half covering, about 55% (UI.WINDOW_GLASS).
-- Chosen: that much of the window covers, really - 100% is solid (2.79.8: before, 100% was
-- the glass and still showed the world through it), on the same shape without the glass
-- ("card_solid": the card's edges, all of its inside covering).
UI.WINDOW_ALPHA_MIN = 0.2
UI.WINDOW_GLASS = 0.55
local windowSurfaces = setmetatable({}, {__mode = "k"})

-- The opacity the player chose (MIN..1), or nil: none chosen
function UI.WindowAlphaChoice()
    local profile = QM.db and QM.db.profile
    local v = tonumber(profile and profile.windowAlpha)
    if not v then return nil end
    if v < UI.WINDOW_ALPHA_MIN then v = UI.WINDOW_ALPHA_MIN elseif v > 1 then v = 1 end
    return v
end

-- The alpha a window's background is drawn with: its own (`base`) without a choice
function UI.WindowAlpha(base)
    return UI.WindowAlphaChoice() or base or 1
end

-- A window's background, coloured now and again when the opacity changes. The colour is
-- r, g, b - or a palette's colour table as `r`, read each time, so a skin changed since
-- is kept. `paint` is how to colour it (the object's SetColor; a backdrop's SetBackdropColor).
-- `art`: the glass picture the surface is drawn with ("card") - with a choice, its solid
-- twin ("card_solid") instead.
local function PaintWindow(object, c)
    local r, g, b = c[1], c[2], c[3]
    if type(r) == "table" then r, g, b = r[1], r[2], r[3] end
    local art = c[6]
    if art and object.SetTexture then
        local path = UI.Icon(UI.WindowAlphaChoice() and (art .. "_solid") or art) or UI.Icon(art)
        if path and object.qmWindowArt ~= path then
            object:SetTexture(path)
            object.qmWindowArt = path
        end
    end
    c[5](object, r, g, b, UI.WindowAlpha(c[4]))
end

function UI.WindowSurface(object, r, g, b, base, paint, art)
    if not object then return end
    paint = paint or object.SetColor
    if type(paint) ~= "function" then return end
    local c = {r, g, b, base, paint, art}
    windowSurfaces[object] = c
    PaintWindow(object, c)
end

function UI.ApplyWindowAlpha()
    for object, c in pairs(windowSurfaces) do pcall(PaintWindow, object, c) end
end

-- The font on everything of QuestMaster that already exists: a text keeps its size and
-- its outline. Only what has the old font: a language button keeps its own (2.66.0).
local function FontOnFrame(frame, old, new, seen)
    if seen[frame] then return end
    seen[frame] = true
    if frame.GetObjectType and frame:GetObjectType() == "EditBox" and frame.GetFont then
        local path, size, flags = frame:GetFont()
        if path == old and size then frame:SetFont(new, size, flags or "") end
    end
    if frame.GetRegions then
        for _, region in ipairs({frame:GetRegions()}) do
            if region.GetObjectType and region:GetObjectType() == "FontString" then
                local path, size, flags = region:GetFont()
                if path == old and size then region:SetFont(new, size, flags or "") end
            end
        end
    end
    if frame.GetChildren then
        for _, child in ipairs({frame:GetChildren()}) do FontOnFrame(child, old, new, seen) end
    end
end

function UI.RefreshFonts(old, new)
    if not (old and new) or old == new then return 0 end
    local seen, roots = {}, 0
    -- every window with a name of QuestMaster's, and the ones that can be resized
    for name, frame in pairs(_G) do
        if type(name) == "string" and (name:find("^QuestMaster") or name:find("^QM[A-Z]") or name == "SettingsFrame")
            and type(frame) == "table" and frame.GetObjectType and frame.GetChildren then
            FontOnFrame(frame, old, new, seen)
            roots = roots + 1
        end
    end
    for _, frame in ipairs(UI.resizables or {}) do FontOnFrame(frame, old, new, seen) end
    return roots
end

local WHEEL_STEP = 40

-- Give a plain ScrollFrame (created WITHOUT a template) a slim scroll bar,
-- mouse-wheel scrolling and a draggable thumb.
--
--   opts.width    bar width in pixels (default 4)
--   opts.gap      space between the scroll area and the bar (default 3)
--   opts.color    {r, g, b} of the thumb (default gold)
--   opts.fade     true: dim until the mouse is over the window
--
-- Returns the bar frame. bar:Refresh() recomputes it; it also refreshes
-- itself whenever the scroll range, the position or the size changes.
-- Scrolls a scroll frame - unless the game forbids it: the tracker's list is the parent of the
-- quest item buttons, which are secure, so in a fight it is protected and SetVerticalScroll is
-- refused ("ADDON_ACTION_BLOCKED ScrollFrame:SetVerticalScroll()", UIKit's scroll bar named in a
-- player's report). It waits for the end of the fight then (the bars refresh themselves).
-- Returns whether it scrolled.
local scrollBars = setmetatable({}, {__mode = "k"})
function UI.SetScroll(scrollFrame, value)
    if not scrollFrame then return false end
    if InCombatLockdown and InCombatLockdown() and scrollFrame.IsProtected and scrollFrame:IsProtected() then
        scrollFrame.qmScrollWaiting = true
        return false
    end
    scrollFrame:SetVerticalScroll(value)
    return true
end

-- made with the first bar (a file loaded without a frame API, as the logic tests do, has none)
local scrollWatcher
local function WatchScrollBars()
    if scrollWatcher or not CreateFrame then return end
    scrollWatcher = CreateFrame("Frame")
    scrollWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    scrollWatcher:SetScript("OnEvent", function()
        for scrollFrame, bar in pairs(scrollBars) do
            if scrollFrame.qmScrollWaiting then
                scrollFrame.qmScrollWaiting = nil
                if bar and bar.Refresh then bar:Refresh() end
            end
        end
    end)
end

function UI.AttachScrollBar(scrollFrame, opts)
    opts = opts or {}
    local width = opts.width or 4
    local color = opts.color or {UI.Accent()}

    local bar = CreateFrame("Frame", nil, scrollFrame:GetParent())
    bar:SetWidth(width)
    bar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", opts.gap or 3, 0)
    bar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", opts.gap or 3, 0)
    bar:EnableMouse(true)
    scrollBars[scrollFrame] = bar
    WatchScrollBars()

    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetAllPoints()
    bar.track:SetColorTexture(1, 1, 1, 0.06)
    -- A few pixels wide to look at, wider to click: a 3 px bar could hardly
    -- be hit with the gamepad mode's virtual cursor
    local reach = math.max(0, math.floor((12 - width) / 2))
    if bar.SetHitRectInsets then bar:SetHitRectInsets(-reach, -reach, 0, 0) end

    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(width)
    thumb:SetPoint("TOP", bar, "TOP", 0, 0)
    thumb:SetHeight(20)
    thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
    thumb.tex:SetAllPoints()
    thumb.tex:SetColorTexture(color[1], color[2], color[3], 0.55)
    if thumb.SetHitRectInsets then thumb:SetHitRectInsets(-reach, -reach, 0, 0) end
    bar.thumb = thumb

    local restAlpha = opts.fade and 0.35 or 0.8

    function bar:Refresh()
        local range = scrollFrame:GetVerticalScrollRange() or 0
        if range <= 0.5 then
            if scrollFrame:GetVerticalScroll() ~= 0 then UI.SetScroll(scrollFrame, 0) end
            self:Hide()
            return
        end
        self:Show()
        local current = scrollFrame:GetVerticalScroll() or 0
        if current > range then
            current = range
            UI.SetScroll(scrollFrame, range)
        end
        local trackHeight = self:GetHeight() or 0
        local view = scrollFrame:GetHeight() or 1
        if trackHeight <= 0 then return end
        local thumbHeight = math.min(trackHeight, math.max(16, trackHeight * view / (view + range)))
        thumb:SetHeight(thumbHeight)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", self, "TOP", 0, -(trackHeight - thumbHeight) * (current / range))
    end

    local function ScrollBy(delta)
        local range = scrollFrame:GetVerticalScrollRange() or 0
        local target = (scrollFrame:GetVerticalScroll() or 0) + delta
        UI.SetScroll(scrollFrame, math.max(0, math.min(range, target)))
        bar:Refresh()
    end
    bar.ScrollBy = ScrollBy

    scrollFrame:EnableMouseWheel(true)
    scrollFrame:SetScript("OnMouseWheel", function(_, delta) ScrollBy(-delta * WHEEL_STEP) end)
    bar:SetScript("OnMouseWheel", function(_, delta) ScrollBy(-delta * WHEEL_STEP) end)
    bar:EnableMouseWheel(true)
    scrollFrame:HookScript("OnScrollRangeChanged", function() bar:Refresh() end)
    scrollFrame:HookScript("OnVerticalScroll", function() bar:Refresh() end)
    scrollFrame:HookScript("OnSizeChanged", function() bar:Refresh() end)

    -- Click on the track: a page up or down.
    bar:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local _, cursorY = GetCursorPosition()
        cursorY = cursorY / (self:GetEffectiveScale() or 1)
        local thumbTop = thumb:GetTop() or 0
        local page = (scrollFrame:GetHeight() or 100) * 0.9
        ScrollBy(cursorY > thumbTop and -page or page)
    end)

    -- Drag the thumb.
    thumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local _, cursorY = GetCursorPosition()
        self.dragFrom = cursorY / (self:GetEffectiveScale() or 1)
        self.scrollFrom = scrollFrame:GetVerticalScroll() or 0
        self:SetScript("OnUpdate", function(s)
            if not IsMouseButtonDown("LeftButton") then
                s:SetScript("OnUpdate", nil)
                return
            end
            local _, y = GetCursorPosition()
            y = y / (s:GetEffectiveScale() or 1)
            local range = scrollFrame:GetVerticalScrollRange() or 0
            local free = (bar:GetHeight() or 1) - s:GetHeight()
            if free > 0 and range > 0 then
                local scroll = s.scrollFrom + (s.dragFrom - y) * range / free
                UI.SetScroll(scrollFrame, math.max(0, math.min(range, scroll)))
                bar:Refresh()
            end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)

    thumb:SetScript("OnEnter", function(self) self.tex:SetColorTexture(color[1], color[2], color[3], 0.95) end)
    thumb:SetScript("OnLeave", function(self) self.tex:SetColorTexture(color[1], color[2], color[3], 0.55) end)

    bar:SetAlpha(restAlpha)
    if opts.fade then
        -- Brighter while the mouse is anywhere over the window it belongs to
        local owner = scrollFrame:GetParent()
        owner:HookScript("OnEnter", function() bar:SetAlpha(1) end)
        owner:HookScript("OnLeave", function() bar:SetAlpha(restAlpha) end)
        scrollFrame:HookScript("OnEnter", function() bar:SetAlpha(1) end)
        scrollFrame:HookScript("OnLeave", function() bar:SetAlpha(restAlpha) end)
    end

    scrollFrame:HookScript("OnHide", function()
        thumb:SetScript("OnUpdate", nil)
        bar:Hide()
    end)
    scrollFrame:HookScript("OnShow", function() bar:Refresh() end)
    bar:Hide()
    return bar
end

-- Soft edges on a scroll area: where more lies above or below, the content
-- fades into the window instead of being cut off mid-line. Built from thin
-- strips of falling opacity: the gradient calls differ between client
-- generations (SetGradientAlpha is gone from the modern engine).
--
--   opts.height   fade height in pixels (default 18)
--   opts.color    function() -> r, g, b, a: the window's background colour
--                 and the opacity at the very edge (0: no fade)
--
-- Returns the fade; fade:Refresh() recomputes it. It also refreshes itself
-- whenever the scroll range or the position changes.

function UI.AttachScrollFade(scrollFrame, opts)
    opts = opts or {}
    local height = opts.height or 18
    local holder = CreateFrame("Frame", nil, scrollFrame:GetParent())
    holder:SetAllPoints(scrollFrame)
    holder:SetFrameLevel((scrollFrame:GetFrameLevel() or 1) + 5)
    if holder.EnableMouse then holder:EnableMouse(false) end

    -- The gradient texture is opaque at its top: as it is for the top edge,
    -- turned upside down for the bottom one
    local function Edge(top)
        local t = holder:CreateTexture(nil, "OVERLAY")
        t:SetTexture(UI.Icon("gradient"))
        t:SetHeight(height)
        if top then
            t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
            t:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)
        else
            t:SetTexCoord(0, 1, 1, 0)
            t:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
            t:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
        end
        t:Hide()
        return t
    end

    local fade = {holder = holder, top = Edge(true), bottom = Edge(false)}

    function fade:Refresh()
        local r, g, b, a = 0, 0, 0, 0
        if opts.color then r, g, b, a = opts.color() end
        local range = scrollFrame:GetVerticalScrollRange() or 0
        local pos = scrollFrame:GetVerticalScroll() or 0
        local showTop = a > 0 and range > 1 and pos > 1
        local showBottom = a > 0 and range > 1 and pos < range - 1
        self.top:SetVertexColor(r, g, b, a)
        self.top:SetShown(showTop)
        self.bottom:SetVertexColor(r, g, b, a)
        self.bottom:SetShown(showBottom)
        self.showTop, self.showBottom = showTop, showBottom
    end

    scrollFrame:HookScript("OnScrollRangeChanged", function() fade:Refresh() end)
    scrollFrame:HookScript("OnVerticalScroll", function() fade:Refresh() end)
    fade:Refresh()
    return fade
end

-- ----------------------------------------------------------------------------
-- Nine-slice: a frame from one texture cut into nine
-- ----------------------------------------------------------------------------
-- The corners keep their size, the edges and the centre stretch: one rounded
-- 64-pixel texture makes cards and pills of any size without squashed
-- corners. Texture coordinates only, no slice API, so it works on every
-- client.
--
--   corner   corner size on screen in pixels (a pill: half its height)
--   tx, ty   the texture's corner share across and down (default 0.25:
--            16 of 64 pixels; a 64x32 pill: 0.25 and 0.5)
--   rect     the region whose corners it fills (default: parent) - a hidden
--            texture placed anywhere inside the parent
-- The pooled tracker rows and both books repaint these frequently. Keep
-- the state on the slice and share methods across all instances. A repeated
-- paint needs neither a new colour table nor 3/9 calls into the client.
local Slice = {}
Slice.__index = Slice

function Slice:SetTexture(path)
    if self.path == path then return end
    for _, tex in ipairs(self.parts) do tex:SetTexture(path) end
    self.path = path
end

function Slice:SetColor(r, g, b, a)
    local c = self.color
    a = a or 1
    if c and c[1] == r and c[2] == g and c[3] == b and c[4] == a then return end
    for _, tex in ipairs(self.parts) do tex:SetVertexColor(r, g, b, a) end
    if not c then c = {}; self.color = c end
    c[1], c[2], c[3], c[4] = r, g, b, a
end

function Slice:SetShown(on)
    on = not not on
    if self.shown == on then return end
    for _, tex in ipairs(self.parts) do tex:SetShown(on) end
    self.shown = on
end
function Slice:Show() self:SetShown(true) end
function Slice:Hide() self:SetShown(false) end
function Slice:IsShown() return self.shown end
function Slice:SetAlpha(a)
    if a == self.alpha then return end
    for _, tex in ipairs(self.parts) do tex:SetAlpha(a) end
    self.alpha = a
end

local Nine = setmetatable({}, Slice)
Nine.__index = Nine
function Nine:SetCorner(px)
    if self.corner == px then return end
    local p = self.parts
    p[1]:SetSize(px, px)
    p[3]:SetSize(px, px)
    p[7]:SetSize(px, px)
    p[9]:SetSize(px, px)
    self.corner = px
end

function UI.NineSlice(parent, path, corner, tx, ty, layer, sublevel, rect)
    -- A reference (UI.ArtRef): follows the design
    local artName
    if type(path) == "table" then
        artName = path.art
        path = UI.Art(artName)
    end
    local slice = setmetatable({parts = {}, shown = true, path = path}, Nine)
    rect = rect or parent
    tx, ty = tx or 0.25, ty or 0.25
    local coords = {
        {0, tx, 0, ty},          {tx, 1 - tx, 0, ty},          {1 - tx, 1, 0, ty},
        {0, tx, ty, 1 - ty},     {tx, 1 - tx, ty, 1 - ty},     {1 - tx, 1, ty, 1 - ty},
        {0, tx, 1 - ty, 1},      {tx, 1 - tx, 1 - ty, 1},      {1 - tx, 1, 1 - ty, 1},
    }
    for i = 1, 9 do
        local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
        tex:SetTexture(path)
        tex:SetTexCoord(coords[i][1], coords[i][2], coords[i][3], coords[i][4])
        slice.parts[i] = tex
    end
    local p = slice.parts
    p[1]:SetPoint("TOPLEFT", rect, "TOPLEFT", 0, 0)
    p[3]:SetPoint("TOPRIGHT", rect, "TOPRIGHT", 0, 0)
    p[7]:SetPoint("BOTTOMLEFT", rect, "BOTTOMLEFT", 0, 0)
    p[9]:SetPoint("BOTTOMRIGHT", rect, "BOTTOMRIGHT", 0, 0)
    p[2]:SetPoint("TOPLEFT", p[1], "TOPRIGHT");    p[2]:SetPoint("BOTTOMRIGHT", p[3], "BOTTOMLEFT")
    p[8]:SetPoint("TOPLEFT", p[7], "TOPRIGHT");    p[8]:SetPoint("BOTTOMRIGHT", p[9], "BOTTOMLEFT")
    p[4]:SetPoint("TOPLEFT", p[1], "BOTTOMLEFT");  p[4]:SetPoint("BOTTOMRIGHT", p[7], "TOPRIGHT")
    p[6]:SetPoint("TOPLEFT", p[3], "BOTTOMLEFT");  p[6]:SetPoint("BOTTOMRIGHT", p[9], "TOPRIGHT")
    p[5]:SetPoint("TOPLEFT", p[1], "BOTTOMRIGHT"); p[5]:SetPoint("BOTTOMRIGHT", p[9], "TOPLEFT")

    slice:SetCorner(corner or 8)
    if artName then UI.RegisterArt(slice, artName) end
    return slice
end

local Three = setmetatable({}, Slice)
Three.__index = Three

-- A pill `width` wide and `height` high, its right end at `x` from the
-- right edge of `anchor` (the usual place: a chip at the end of a row)
function Three:PlaceRight(anchor, x, width, height)
    -- A row with a secure item button makes its window protected in a fight: nothing
    -- under it is moved or resized then (ADDON_ACTION_BLOCKED "SetWidth"); the pill is
    -- put right with the next drawing after the fight
    if InCombatLockdown and InCombatLockdown() and anchor and anchor.IsProtected and anchor:IsProtected() then
        return
    end
    local cap = height / 2
    self.mid:ClearAllPoints()
    self.mid:SetPoint("RIGHT", anchor, "RIGHT", -(x + cap), 0)
    self.mid:SetSize(math.max(0, width - height), height)
    self.left:SetWidth(cap)
    self.right:SetWidth(cap)
    self.width, self.height = width, height
end
function Three:SetCapWidth(w)
    self.left:SetWidth(w)
    self.right:SetWidth(w)
end
-- One row of an atlas of `rows` equal rows, one under the other (the four
-- states of a tab or a button): row 1 is the top one
function Three:SetRow(row, rows)
    if self.row == row and self.rows == rows then return end
    local cap = self.cap
    local v0, v1 = (row - 1) / rows, row / rows
    self.row, self.rows = row, rows
    self.left:SetTexCoord(0, cap, v0, v1)
    self.mid:SetTexCoord(cap, 1 - cap, v0, v1)
    self.right:SetTexCoord(1 - cap, 1, v0, v1)
end

-- Three-slice: a pill from the 64x32 pill texture - round caps, a stretched
-- middle. Textures only, on the owner itself (no extra frame that could
-- cover the owner's text). Place it through slice.mid (points and size);
-- the caps follow, each half as wide as the pill is high.
-- capShare: the part of the picture's width each round cap takes (a quarter
-- for the pill, less for a long plate)
function UI.ThreeSlice(owner, path, layer, sublevel, capShare)
    local artName
    if type(path) == "table" then
        artName = path.art
        path = UI.Art(artName)
    end
    local cap = capShare or 0.25
    local slice = setmetatable({shown = true, path = path, cap = cap}, Three)
    local function Part(l, r)
        local tex = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
        tex:SetTexture(path)
        tex:SetTexCoord(l, r, 0, 1)
        return tex
    end
    slice.left, slice.mid, slice.right = Part(0, cap), Part(cap, 1 - cap), Part(1 - cap, 1)
    slice.parts = {slice.left, slice.mid, slice.right}
    slice.left:SetPoint("TOPRIGHT", slice.mid, "TOPLEFT")
    slice.left:SetPoint("BOTTOMRIGHT", slice.mid, "BOTTOMLEFT")
    slice.right:SetPoint("TOPLEFT", slice.mid, "TOPRIGHT")
    slice.right:SetPoint("BOTTOMLEFT", slice.mid, "BOTTOMRIGHT")

    if artName then UI.RegisterArt(slice, artName) end
    return slice
end

-- ----------------------------------------------------------------------------
-- Motion
-- ----------------------------------------------------------------------------
-- Short, quiet animations through the client's own animation system, no
-- OnUpdate of our own. All of them stay off when the player switched
-- animations off (Tracker -> Appearance), and every call is safe without the
-- animation API: the element then simply appears as before.

function UI.AnimationsOn()
    local profile = QM.db and QM.db.profile
    return not (profile and profile.animations == false)
end

-- Both compasses use the short turn through north. Snap the last fraction
-- of a pixel so the smoothing tail does not keep rotating a stationary arrow.
function UI.BearingStep(current, target, elapsed, speed)
    if not current or current == target or not UI.AnimationsOn() then return target end
    local delta = (target - current + math.pi) % (2 * math.pi) - math.pi
    if math.abs(delta) < 0.0005 then return target end
    return current + delta * (1 - math.exp(-elapsed * speed))
end

-- One group per region and purpose, built once and replayed
local function Group(region, key, build)
    region.qmMotion = region.qmMotion or {}
    local ag = region.qmMotion[key]
    if ag == nil then
        ag = false
        if region.CreateAnimationGroup then
            local made = region:CreateAnimationGroup()
            if made then
                build(made)
                ag = made
            end
        end
        region.qmMotion[key] = ag
    end
    return ag or nil
end
UI.MotionGroup = Group

local function Alpha(ag, from, to, duration, order, delay)
    local a = ag:CreateAnimation("Alpha")
    if not a then return nil end
    if a.SetFromAlpha then a:SetFromAlpha(from); a:SetToAlpha(to) end
    a:SetDuration(duration)
    if order then a:SetOrder(order) end
    if delay and a.SetStartDelay then a:SetStartDelay(delay) end
    if a.SetSmoothing then a:SetSmoothing("OUT") end
    return a
end

local function Scale(ag, from, to, duration, order)
    local s = ag:CreateAnimation("Scale")
    if not s then return nil end
    if s.SetScaleFrom then
        s:SetScaleFrom(from, from)
        s:SetScaleTo(to, to)
    elseif s.SetScale then
        s:SetScale(to / from, to / from)
    end
    s:SetDuration(duration)
    if order then s:SetOrder(order) end
    if s.SetSmoothing then s:SetSmoothing("IN_OUT") end
    return s
end

local function Move(ag, x, y, duration, order, delay)
    local t = ag:CreateAnimation("Translation")
    if not t then return nil end
    t:SetOffset(x, y)
    t:SetDuration(duration)
    if order then t:SetOrder(order) end
    if delay and t.SetStartDelay then t:SetStartDelay(delay) end
    if t.SetSmoothing then t:SetSmoothing("OUT") end
    return t
end

-- A single travelling reflection on the crest, shield or parchment seal.
-- The owner is a pooled frame. Passing no anchor cancels a previous event.
function UI.TrackerSpark(owner, anchor)
    local spark = owner.trackerSpark
    if spark then
        local group = spark.qmMotion.tracker
        if group then group:Stop() end
        spark:Hide()
    end
    if not (anchor and UI.IsAstral() and UI.AnimationsOn()) then return end
    if not spark then
        spark = owner:CreateTexture(nil, "OVERLAY", nil, 5)
        owner.trackerSpark = spark
        spark:SetTexture(UI.Icon("track_spark"))
        spark:SetBlendMode("ADD")
        spark:SetSize(22, 11)
        spark:Hide()
    end
    local motion = Group(spark, "tracker", function(g)
        Alpha(g, 0, 0.96, 0.14, 1)
        Scale(g, 0.2, 1.15, 0.14, 1)
        Move(g, 5, 2, 0.14, 1)
        Alpha(g, 0.96, 0, 0.34, 2)
        Scale(g, 1.15, 0.4, 0.34, 2)
        Move(g, 9, -3, 0.34, 2)
        local function hide() spark:Hide() end
        g:SetScript("OnFinished", hide)
        g:SetScript("OnStop", hide)
    end)
    if motion then
        spark:ClearAllPoints()
        spark:SetPoint("CENTER", anchor, "TOP", -7, -2)
        spark:Show()
        motion:Play()
    end
end

-- A short reflection along the upper lip of a wide brass button.
function UI.ClassicGleam(button)
    local light = button.classicLight
    if not (UI.IsAstral() and UI.AnimationsOn() and button:GetWidth() >= 80) then
        if light then
            local motion = light.qmMotion.gleam
            if motion then motion:Stop() end
            light:Hide()
        end
        return
    end
    if not light then
        light = button:CreateTexture(nil, "OVERLAY", nil, 4)
        button.classicLight = light
        light:SetTexture(UI.Icon("classic_light"))
        light:SetBlendMode("ADD")
        light:SetSize(36, 9)
        light:Hide()
    end
    local motion = Group(light, "gleam", function(g)
        Alpha(g, 0, 0.85, 0.12, 1)
        light.sweepIn = Move(g, 16, 0, 0.12, 1)
        Alpha(g, 0.85, 0, 0.29, 2)
        light.sweepOut = Move(g, 24, 0, 0.29, 2)
        local function hide() light:Hide() end
        g:SetScript("OnFinished", hide)
        g:SetScript("OnStop", hide)
    end)
    if motion then
        motion:Stop()
        local travel = math.min(180, button:GetWidth() - 36)
        if light.travel ~= travel then
            light.travel = travel
            light:ClearAllPoints()
            light:SetPoint("CENTER", button, "TOP", -travel / 2, -3)
            if light.sweepIn then light.sweepIn:SetOffset(travel * 0.4, 0) end
            if light.sweepOut then light.sweepOut:SetOffset(travel * 0.6, 0) end
        end
        light:Show()
        motion:Play()
    end
end

-- Move a translucent paper highlight over the reading area. Its travel
-- changes on resize, but the texture and animation are shared by both directions.
function UI.TurnPage(card, direction, width)
    local curl = card.curl
    if curl then
        if curl.motion then curl.motion:Stop() end
        curl:Hide()
    end
    if not (direction and width and width > 64 and UI.IsAstral() and UI.AnimationsOn()) then return end
    if not curl then
        local overlay = CreateFrame("Frame", nil, card)
        overlay:SetAllPoints(card.scroll)
        overlay:SetFrameLevel(card:GetFrameLevel() + 16)
        overlay:EnableMouse(false)
        curl = overlay:CreateTexture(nil, "OVERLAY")
        card.curl = curl
        curl:SetTexture(UI.Icon("book_curl"))
        curl:Hide()
        curl.motion = Group(curl, "turn", function(g)
            curl.move = Move(g, 1, 0, 0.32, 1)
            Alpha(g, 0, 0.8, 0.09, 1)
            Alpha(g, 0.8, 0, 0.17, 1, 0.15)
            local function hide() curl:Hide() end
            g:SetScript("OnFinished", hide)
            g:SetScript("OnStop", hide)
        end)
    end
    if not (curl.motion and curl.move) then return end
    -- A narrower reflection on small pages. Keep the two ends of the
    -- sweep inside the reading area even when the window was resized.
    local breadth = math.max(48, math.min(124, math.floor(width * 0.22)))
    curl:SetWidth(breadth)
    local travel = (width - breadth) * direction
    curl:ClearAllPoints()
    curl:SetPoint("TOP", card.scroll, "TOP", travel / 2, 0)
    curl:SetPoint("BOTTOM", card.scroll, "BOTTOM", travel / 2, 0)
    if direction > 0 then curl:SetTexCoord(0, 1, 0, 1) else curl:SetTexCoord(1, 0, 0, 1) end
    curl.move:SetOffset(-travel, 0)
    curl:Show()
    curl.motion:Play()
end

-- Move only the knob. Its anchor already reflects the saved value, so a
-- cancelled animation or a second click always lands on the correct side.
function UI.SlideSwitch(knob, distance)
    if knob.switchMotion then knob.switchMotion:Stop() end
    if not UI.AnimationsOn() then return end
    local motion = Group(knob, "switch:" .. distance, function(g)
        Move(g, -distance, 0, 0.001, 1)
        Move(g, distance, 0, 0.15, 2)
    end)
    knob.switchMotion = motion
    if motion then motion:Play() end
end

-- A single expanding glint. Animate only the decorative texture so the
-- tracker never moves a hit target or a protected frame. Reuse it on redraw.
function UI.AstralFlare(owner, anchor, offset)
    local light = owner.astralLight
    if not (anchor and UI.IsAstral() and UI.AnimationsOn()) then
        if light then
            local group = light.qmMotion.flare
            if group then group:Stop() end
            light:Hide()
        end
        return
    end
    if not light then
        light = owner:CreateTexture(nil, "OVERLAY", nil, 4)
        owner.astralLight = light
        light:SetTexture(UI.Icon("flare"))
        light:SetBlendMode("ADD")
        light:SetSize(96, 12)
        light:Hide()
    end
    local group = Group(light, "flare", function(g)
        Alpha(g, 0, 0.88, 0.10, 1)
        Scale(g, 0.32, 1, 0.10, 1)
        Alpha(g, 0.88, 0, 0.36, 2)
        Scale(g, 1, 1.4, 0.36, 2)
        local function hide() light:Hide() end
        g:SetScript("OnFinished", hide)
        g:SetScript("OnStop", hide)
    end)
    if not group then return end
    group:Stop()
    light:ClearAllPoints()
    light:SetPoint("CENTER", anchor, "CENTER", offset or 0, 0)
    light:Show()
    group:Play()
end

-- Fade in, optionally sliding in from `slide` pixels to the right; `delay`
-- staggers a list of rows.
function UI.FadeIn(region, duration, slide, delay)
    if not (region and UI.AnimationsOn()) then return end
    local key = "fadein:" .. (slide or 0) .. ":" .. (delay or 0)
    local ag = Group(region, key, function(g)
        duration = duration or 0.2
        if delay and delay > 0 then
            -- Invisible while it waits its turn
            Alpha(g, 0, 0, delay, 1)
            Alpha(g, 0, 1, duration, 2)
        else
            Alpha(g, 0, 1, duration, 1)
        end
        if slide and slide ~= 0 then
            Move(g, slide, 0, 0.001, 1)
            Move(g, -slide, 0, duration, 2, nil)
        end
    end)
    if ag then
        ag:Stop()
        ag:Play()
    end
end

-- A short "pop": up a little and back - a count that went up, a tick
function UI.Pop(region, amount)
    if not (region and UI.AnimationsOn()) then return end
    local key = "pop:" .. (amount or 1.3)
    local ag = Group(region, key, function(g)
        Scale(g, 1, amount or 1.3, 0.12, 1)
        Scale(g, amount or 1.3, 1, 0.18, 2)
    end)
    if ag then
        ag:Stop()
        ag:Play()
    end
end

-- A slow breathing glow, looping until stopped: "this is where to go"
function UI.Breathe(region, low)
    if not region then return end
    if not UI.AnimationsOn() then
        UI.StopBreathe(region)
        return
    end
    local ag = Group(region, "breathe", function(g)
        Alpha(g, 1, low or 0.45, 0.9, 1)
        Alpha(g, low or 0.45, 1, 0.9, 2)
        if g.SetLooping then g:SetLooping("REPEAT") end
    end)
    if ag and not ag:IsPlaying() then ag:Play() end
end

function UI.StopBreathe(region)
    local ag = region and region.qmMotion and region.qmMotion.breathe
    if ag and ag:IsPlaying() then ag:Stop() end
end

-- A ring that spreads out and fades, again and again: "go here". The region
-- is the ring texture itself, hidden while nothing plays.
function UI.Ripple(region)
    if not region then return end
    if not UI.AnimationsOn() then
        UI.StopRipple(region)
        return
    end
    local running = region.qmMotion and region.qmMotion.ripple
    if running and running:IsPlaying() and region:IsShown() then return end
    local ag = Group(region, "ripple", function(g)
        Scale(g, 0.6, 2.2, 1.4, 1)
        Alpha(g, 0.7, 0, 1.4, 1)
        Alpha(g, 0, 0, 1.1, 2)    -- a pause before the next one
        if g.SetLooping then g:SetLooping("REPEAT") end
    end)
    if ag then
        region:Show()
        if not ag:IsPlaying() then ag:Play() end
    end
end

function UI.StopRipple(region)
    local ag = region and region.qmMotion and region.qmMotion.ripple
    if ag and ag:IsPlaying() then ag:Stop() end
    if region and region.Hide and region:IsShown() then region:Hide() end
end

-- A sparkle: flashes up big and fades - a quest just finished
function UI.Burst(region)
    if not (region and UI.AnimationsOn()) then return end
    local ag = Group(region, "burst", function(g)
        Alpha(g, 0, 1, 0.08, 1)
        Scale(g, 0.3, 1.2, 0.35, 1)
        Alpha(g, 1, 0, 0.45, 2)
        if g.SetScript then g:SetScript("OnFinished", function() region:Hide() end) end
    end)
    if ag then
        region:Show()
        ag:Stop()
        ag:Play()
    end
end

-- Only the reflection moves. Buttons and secure item slots stay put.
-- Reuse the same texture and motion for successive entries in a queue.
function UI.GuildFlash(owner, anchor)
    local spark = owner.qmSpark
    if spark then
        local motion = spark.qmMotion.reflection
        if motion then motion:Stop() end
        spark:Hide()
    end
    if not (anchor and UI.IsAstral() and UI.AnimationsOn()) then return end
    if not spark then
        spark = owner:CreateTexture(nil, "OVERLAY", nil, 6)
        owner.qmSpark = spark
        UI.SetArt(spark, "guild_spark")
        spark:SetBlendMode("ADD")
        spark:Hide()
    end
    local motion = Group(spark, "reflection", function(g)
        Alpha(g, 0, 0.96, 0.16, 1)
        Scale(g, 0.2, 1.15, 0.16, 1)
        Move(g, 5, 2, 0.16, 1)
        Alpha(g, 0.96, 0, 0.34, 2)
        Move(g, 11, -2, 0.34, 2)
        local function Hide() spark:Hide() end
        g:SetScript("OnFinished", Hide)
        g:SetScript("OnStop", Hide)
    end)
    if motion then
        local size = math.min(22, anchor:GetWidth() * 0.66)
        spark:SetSize(size, size)
        spark:ClearAllPoints()
        spark:SetPoint("CENTER", anchor, "TOP", -8, -4)
        spark:Show()
        motion:Play()
    end
end

-- Five short-lived notices share the top of the screen. Keep their solo
-- positions, append newcomers below visible notices, and close gaps on hide.
-- Dragging a window takes it out of automatic positioning for this session.
local notices = {}
local function ArrangeNotices()
    local nextTop = 0
    for _, frame in ipairs(notices) do
        local y = math.max(frame.qmNoticeTop, nextTop)
        if frame.qmNoticeY ~= y then
            frame.qmNoticeY = y
            frame:ClearAllPoints()
            frame:SetPoint("TOP", UIParent, "TOP", 0, -y)
        end
        nextTop = y + frame:GetHeight() + 8
    end
end

function UI.Notice(frame, top, draggable)
    frame.qmNoticeTop = top
    frame:SetPoint("TOP", UIParent, "TOP", 0, -top)
    local function Remove()
        for i, current in ipairs(notices) do
            if current == frame then
                table.remove(notices, i)
                ArrangeNotices()
                break
            end
        end
    end
    frame:HookScript("OnShow", function()
        if frame.qmNoticeTop then
            notices[#notices + 1] = frame
            ArrangeNotices()
        end
    end)
    frame:HookScript("OnHide", Remove)
    if draggable then
        frame:HookScript("OnDragStart", function()
            frame.qmNoticeTop = nil
            Remove()
        end)
        frame:HookScript("OnSizeChanged", function()
            if frame.qmNoticeTop and frame:IsShown() then ArrangeNotices() end
        end)
    end
end

-- Keep the original backing for other skins. ArtRef also handles a skin
-- change while a reusable window is hidden. No new frame or mouse region.
function UI.GuildCase(owner, corner)
    if not owner.qmCase then
        owner.qmCase = UI.NineSlice(owner, UI.ArtRef("guild_case"), corner or 11, nil, nil, "BACKGROUND", 1)
    end
    return owner.qmCase
end

function UI.GuildBand(owner, height, inset)
    local band = UI.ThreeSlice(owner, UI.ArtRef("guild_band"), "BACKGROUND", 4, 0.125)
    local cap = math.floor(height / 2)
    local margin = (inset or 4) + cap
    band.mid:SetPoint("TOPLEFT", owner, "TOPLEFT", margin, -(inset or 4))
    band.mid:SetPoint("TOPRIGHT", owner, "TOPRIGHT", -margin, -(inset or 4))
    band.mid:SetHeight(height)
    band:SetCapWidth(cap)
    return band
end

function UI.GuildBadge(owner, name, size, left, top)
    local badge = owner:CreateTexture(nil, "ARTWORK", nil, 3)
    UI.SetArt(badge, name)
    badge:SetSize(size, size)
    if top then badge:SetPoint("TOPLEFT", left, -top)
    else badge:SetPoint("LEFT", left, 0) end
    owner:HookScript("OnShow", function()
        if badge:IsShown() then UI.GuildFlash(owner, badge) end
    end)
    return badge
end

-- The tint of a symbol the design drew in colour: none (white); the colour
-- asked for otherwise
function UI.IconTint(texture, r, g, b, a)
    if UI.Look("iconsKeepColor", false) then
        texture:SetVertexColor(1, 1, 1, a or 1)
    else
        texture:SetVertexColor(r, g, b, a or 1)
    end
end

-- A 16px icon button for a window header: grey at rest, accent on hover,
-- with a tooltip. `icon` is a texture path, or a function(button) that draws
-- the icon itself (for shapes no client texture has).
function UI.HeaderButton(parent, icon, tooltipTitle, tooltipText, onClick, accent)
    -- The colours are asked for when used: a design may change them
    local fixedAccent = accent
    local function Accent()
        if fixedAccent then return fixedAccent end
        return UI.Look("headerAccent", {UI.Accent()})
    end
    local function Rest()
        local c = UI.Look("headerRest", nil)
        if c then return c end
        return {0.62, 0.62, 0.66}
    end

    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(18, 18)
    -- A 18 px button is hard to hit with the gamepad mode's cursor
    if QM.Gamepad then QM.Gamepad.Reach(btn, 6) end

    btn.hover = btn:CreateTexture(nil, "BACKGROUND")
    btn.hover:SetAllPoints()
    btn.hover:SetColorTexture(1, 1, 1, 0.08)
    btn.hover:Hide()

    btn.parts = {}
    if type(icon) == "function" then
        icon(btn)
    else
        btn.tex = btn:CreateTexture(nil, "ARTWORK")
        btn.tex:SetSize(14, 14)
        btn.tex:SetPoint("CENTER")
        if type(icon) == "table" and icon.art then
            UI.SetArt(btn.tex, icon.art)
        else
            btn.tex:SetTexture(icon)
        end
        btn.parts[1] = btn.tex
    end

    local function Tint(c)
        -- A design whose symbols are painted in colour: no tint over them
        local keep = UI.Look("iconsKeepColor", false)
        for _, part in ipairs(btn.parts) do
            if part.isShape then
                part:SetColorTexture(c[1], c[2], c[3], 1)
            elseif keep then
                part:SetVertexColor(1, 1, 1)
            else
                part:SetVertexColor(c[1], c[2], c[3])
            end
        end
    end
    btn.Tint = Tint
    btn.Rest = function() Tint(Rest()) end
    Tint(Rest())

    btn:SetScript("OnEnter", function(self)
        self.hover:Show()
        Tint(Accent())
        UI.Pop(self, 1.12)
        if tooltipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("|cFF" .. UI.Look("accentHex", "FFD700") .. tooltipTitle .. "|r")
            local text = tooltipText
            if type(text) == "function" then text = text() end
            if text then GameTooltip:AddLine(text, 0.75, 0.75, 0.75, true) end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hover:Hide()
        Tint(Rest())
        GameTooltip:Hide()
    end)
    if onClick then btn:SetScript("OnClick", onClick) end
    return btn
end

-- A flat bar drawn from a colour texture, marked so HeaderButton can tint it.
function UI.Shape(btn, w, h, x, y)
    local t = btn:CreateTexture(nil, "ARTWORK")
    t:SetSize(w, h)
    t:SetPoint("CENTER", x or 0, y or 0)
    t.isShape = true
    btn.parts[#btn.parts + 1] = t
    return t
end

-- ============================================================================
-- Resizing a window (2.30.0)
-- ============================================================================
-- Every window can be made bigger or smaller: a grip in its bottom right
-- corner, the size it was given kept per window (global.windowSizes[key]),
-- never below what its content needs (minW, minH). opts.onSize(frame, w, h)
-- lays the content out again: while the grip is dragged (at most every 0.05 s)
-- and once more when it is let go. A window laid out only by anchors needs no
-- onSize; one whose drawing makes new frames asks for it only when the grip
-- is let go (opts.live = false). Returns the grip.
local function Chain(frame, script, fn)
    local previous = frame:GetScript(script)
    frame:SetScript(script, function(...)
        if previous then previous(...) end
        fn(...)
    end)
end

-- ============================================================================
-- Controls of QuestMaster's own (2.62.0), in place of the game's templates:
-- UIPanelButtonTemplate, UIPanelCloseButton, InputBoxTemplate and
-- UIPanelScrollFrameTemplate. Each is a plain widget, so what the callers do with
-- a template's frame (SetSize, SetText, SetScript...) goes on working.
-- ============================================================================

local function Rounded(frame, r, g, b, a, outlineAlpha)
    local surface = UI.NineSlice(frame, UI.Icon("card"), 6, nil, nil, "BACKGROUND", 0)
    surface:SetColor(r, g, b, a)
    local outline
    if outlineAlpha then
        outline = UI.NineSlice(frame, UI.Icon("border"), 6, nil, nil, "BORDER", 0)
        outline:SetColor(1, 1, 1, outlineAlpha)
    end
    return surface, outline
end

-- A button with words. The light under the mouse is the HIGHLIGHT layer, which the
-- game shows by itself: a caller's own OnEnter cannot take it away.
function UI.PlainButton(parent)
    local btn = CreateFrame("Button", nil, parent)
    if UI.IsAstral() then
        Rounded(btn, 0.36, 0.16, 0.08, 0.30, 0.22)
    else
        Rounded(btn, 1, 1, 1, 0.085, 0.17)
    end
    btn.tool = UI.NineSlice(btn, UI.ArtRef("classic_tool"), 7, nil, nil, "BACKGROUND", 1)
    local lit = UI.NineSlice(btn, UI.Icon("card"), 6, nil, nil, "HIGHLIGHT", 0)
    local function Highlight()
        local r, g, b = UI.Accent()
        lit:SetColor(r, g, b, 0.24)
    end
    Highlight()
    btn:HookScript("OnEnter", function() Highlight(); UI.ClassicGleam(btn) end)
    local words = btn:CreateFontString(nil, "OVERLAY")
    words:SetFont(QM:GetFont(), 11, "")
    words:SetTextColor(0.92, 0.92, 0.94)
    words:SetPoint("CENTER")
    btn:SetFontString(words)
    btn:SetPushedTextOffset(1, -1)
    btn:HookScript("OnDisable", function() words:SetAlpha(0.4) end)
    btn:HookScript("OnEnable", function() words:SetAlpha(1) end)
    return btn
end

-- The cross in a window's corner
function UI.CloseButton(parent)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(22, 22)
    local cross = btn:CreateTexture(nil, "ARTWORK")
    cross:SetSize(12, 12)
    cross:SetPoint("CENTER")
    cross:SetTexture(UI.Icon("close"))
    btn.plate = UI.NineSlice(btn, UI.ArtRef("classic_tool"), 7, nil, nil, "BACKGROUND", 1)
    local function Tint()
        if UI.IsAstral() then cross:SetVertexColor(1, 0.84, 0.48)
        else cross:SetVertexColor(0.72, 0.72, 0.76) end
    end
    Tint()
    btn:HookScript("OnShow", Tint)
    local lit = btn:CreateTexture(nil, "HIGHLIGHT")
    lit:SetSize(12, 12)
    lit:SetPoint("CENTER")
    lit:SetTexture(UI.Icon("close"))
    lit:SetVertexColor(1, 0.35, 0.3)
    return btn
end

-- A skin-aware edge for persistent frames. ArtRef clears its texture
-- when Modern or an illustrated design replaces Astral, keeping the
-- original backdrop and its opacity controls underneath.
function UI.WindowTrim(frame, corner)
    if not frame.qmTrim then
        frame.qmTrim = UI.NineSlice(frame, UI.ArtRef("classic_frame"), corner or 12, nil, nil, "BORDER", 4)
    end
    return frame.qmTrim
end

-- Keep the end studs round even on the widest settings cards.
function UI.FolioBand(parent, name, inset, height, capWidth)
    local share = name == "track_chapter" and 0.25 or 0.125
    local band = UI.ThreeSlice(parent, UI.Icon(name), "BACKGROUND", 2, share)
    local cap = capWidth or 12
    local x = cap + (inset or 0)
    band.mid:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -(inset or 0))
    if height then
        band.mid:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -x, -(inset or 0))
        band.mid:SetHeight(height)
    else
        band.mid:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -x, inset or 0)
    end
    band:SetCapWidth(cap)
    return band
end

function UI.FolioSpine(parent, side, offset, width)
    local spine = parent:CreateTexture(nil, "BORDER", nil, 2)
    spine:SetTexture(UI.Icon("book_spine"))
    spine:SetWidth(width)
    spine:SetPoint("TOP", parent, "TOP" .. side, offset, -4)
    spine:SetPoint("BOTTOM", parent, "BOTTOM" .. side, offset, 4)
    return spine
end

-- Common furniture for the settings window and both journal layouts.
-- Their constructors run again on a skin change. The opacity controller
-- continues to own the background, independently of the brass trim.
function UI.ClassicWindow(frame, header, height, opacity, panorama)
    if not UI.IsAstral() then return end
    frame.surface:SetCorner(16)
    UI.WindowSurface(frame.surface, 1, 1, 1, opacity, nil, "classic_hide")
    frame.trim = UI.NineSlice(frame, UI.ArtRef("track_frame"), 20, nil, nil, "BORDER", 4)
    -- Artwork is dark behind the title, character name and window tools.
    local band = header:CreateTexture(nil, "BACKGROUND", nil, 3)
    band:SetPoint("TOPLEFT", header, "TOPLEFT", 10, -10)
    band:SetPoint("TOPRIGHT", header, "TOPRIGHT", -10, -10)
    band:SetHeight(height - 10)
    UI.SetArt(band, panorama or "book_crossing")
    frame.titleBand = band
end

-- Fit the red bevel without stretching its ends. The same slice is
-- used for close buttons, confirmation actions and journal tools.
function UI.ClassicAction(button, label)
    if not UI.IsAstral() then return end
    local plate = UI.ThreeSlice(button, UI.Icon("book_button"), "BACKGROUND", 2)
    local cap = math.min(10, math.floor(button:GetHeight() / 2))
    plate.mid:SetPoint("TOPLEFT", button, "TOPLEFT", cap, 0)
    plate.mid:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -cap, 0)
    plate:SetCapWidth(cap)
    button.classicAction = plate
    local function Paint()
        local shade = button.classicDown and 0.65 or button.classicOver and 1 or 0.88
        plate:SetColor(shade, shade, shade, 1)
        if label then label:SetTextColor(1, button.classicOver and 0.97 or 0.86, 0.40) end
    end
    button:HookScript("OnEnter", function()
        button.classicOver = true
        Paint()
        UI.ClassicGleam(button)
    end)
    button:HookScript("OnLeave", function() button.classicOver, button.classicDown = nil, nil; Paint() end)
    button:HookScript("OnMouseDown", function() button.classicDown = true; Paint() end)
    button:HookScript("OnMouseUp", function() button.classicDown = nil; Paint() end)
    Paint()
end

-- A one-line text field: what the template did for it, a font first of all
-- (an edit box without one throws an error at its first text)
function UI.InputBox(parent, fieldArt)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetFont(QM:GetFont(), 11, "")
    box:SetTextColor(0.92, 0.92, 0.94)
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    box:SetHeight(20)
    local surface, outline = Rounded(box, 0, 0, 0, 0.35, 0.22)
    box.field = UI.NineSlice(box, UI.ArtRef(fieldArt or "classic_field"), 7, nil, nil, "BACKGROUND", 2)
    if UI.IsAstral() then
        box:SetTextColor(1, 0.93, 0.76)
    end
    -- Hooks survive callers replacing the text selection scripts.
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
    box:HookScript("OnEditFocusGained", function()
        local r, g, b = UI.Accent()
        outline:SetColor(r, g, b, 0.95)
        surface:SetColor(0, 0, 0, 0.58)
    end)
    box:HookScript("OnEditFocusLost", function()
        outline:SetColor(1, 1, 1, 0.22)
        surface:SetColor(0, 0, 0, 0.35)
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

-- A scroll frame with the thin bar every other window of QuestMaster has
function UI.ScrollFrame(parent, name)
    local scroll = CreateFrame("ScrollFrame", name, parent)
    scroll.bar = UI.AttachScrollBar(scroll, {width = 4, gap = 4})
    return scroll
end

-- A corner to pull a window larger by
function UI.GripArt(grip)
    local path = UI.Icon("grip")
    grip:SetNormalTexture(path)
    grip:SetPushedTexture(path)
    grip:SetHighlightTexture(path)
    local rest = grip:GetNormalTexture()
    if rest then rest:SetVertexColor(0.7, 0.7, 0.74, 0.7) end
    local pressed = grip:GetPushedTexture()
    if pressed then pressed:SetVertexColor(UI.Accent()) end
    local lit = grip:GetHighlightTexture()
    if lit then
        local r, g, b = UI.Accent()
        lit:SetVertexColor(r, g, b, 0.7)
    end
end

function UI.MakeResizable(frame, opts)
    if not frame then return nil end
    if frame.qmGrip then return frame.qmGrip end
    opts = opts or {}
    local minW, minH = opts.minW or 300, opts.minH or 200
    local screenW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
    local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
    local maxW = math.max(minW, opts.maxW or screenW)
    local maxH = math.max(minH, opts.maxH or screenH)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    elseif frame.SetMinResize then
        frame:SetMinResize(minW, minH)
        if frame.SetMaxResize then frame:SetMaxResize(maxW, maxH) end
    end

    -- The size it was made with, for a reset; and the size it was last given
    frame.qmDefaultSize = {frame:GetWidth(), frame:GetHeight()}
    UI.resizables = UI.resizables or {}
    UI.resizables[#UI.resizables + 1] = frame
    frame.qmOnSize = opts.onSize
    local store
    if opts.key and QM.db and QM.db.global then
        QM.db.global.windowSizes = QM.db.global.windowSizes or {}
        store = QM.db.global.windowSizes
        local saved = store[opts.key]
        if type(saved) == "table" and tonumber(saved[1]) and tonumber(saved[2]) then
            frame:SetSize(math.max(minW, math.min(maxW, saved[1])), math.max(minH, math.min(maxH, saved[2])))
        end
    end

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", opts.gripX or -3, opts.gripY or 3)
    if grip.SetFrameLevel and frame.GetFrameLevel then grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 20) end
    UI.GripArt(grip)

    local lastLive = 0
    local function Laid(w, h)
        if opts.onSize then pcall(opts.onSize, frame, w or frame:GetWidth(), h or frame:GetHeight()) end
    end
    Chain(frame, "OnSizeChanged", function(_, w, h)
        if not frame.qmSizing or opts.live == false then return end
        local now = GetTime and GetTime() or 0
        if now - lastLive < 0.05 then return end
        lastLive = now
        Laid(w, h)
    end)
    local function Stop()
        if not frame.qmSizing then return end
        frame.qmSizing = false
        frame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(frame) end
        local w, h = frame:GetWidth(), frame:GetHeight()
        if store and w and h then store[opts.key] = {math.floor(w + 0.5), math.floor(h + 0.5)} end
        Laid(w, h)
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button and button ~= "LeftButton" then return end
        -- a protected window cannot be sized in a fight
        if InCombatLockdown and InCombatLockdown() and frame.IsProtected and frame:IsProtected() then return end
        frame.qmSizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", Stop)
    Chain(frame, "OnHide", Stop)
    grip:SetScript("OnEnter", function(self)
        if GameTooltip and QM.L and QM.L["WINDOW_RESIZE"] then
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:AddLine(QM.L["WINDOW_RESIZE"], 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    grip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    frame.qmGrip = grip
    frame.qmResizeStore = store and opts.key or nil
    return grip
end

-- The saved sizes back to the windows' own (Settings > Advanced: reset frame positions)
function UI.ForgetWindowSizes()
    if QM.db and QM.db.global then QM.db.global.windowSizes = {} end
    for _, frame in ipairs(UI.resizables or {}) do
        local size = frame.qmDefaultSize
        if size and size[1] and size[2] then
            frame:SetSize(size[1], size[2])
            if frame.qmOnSize then pcall(frame.qmOnSize, frame, size[1], size[2]) end
        end
    end
end
