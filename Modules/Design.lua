--[[
    QuestMaster designs
    -------------------
    Four complete looks for the tracker, its guide and route blocks, the
    arrow and the world marker, chosen in Settings > General > Design - next
    to everything that was there before, which stays as it is:

      journal       Classic quest journal: warm dark leather, fine brass
                    frames, cream writing, a compass emblem
      fantasy       Open fantasy interface: airy, painted patches, no closed
                    frames, a lot of the game world, gold for the goal
      cartographer  Light cartographer's journal: parchment with dark ink,
                    bronze frames, deep turquoise for the active way
      halloween     Cursed quest book: charred wood, bone, thorns and rusted
                    iron, a pumpkin, a skull and a lantern on the frame, cold
                    green ghost light (the frame comes in pieces, see the
                    look key frameStyle)

    What is NOT touched. The old looks - the skins (surface colours), the
    colour themes (accent) and the window style (glass / minimal) - are
    separate settings and stay so. A design is a fourth, optional layer: with
    none chosen (the default, and what every existing profile has) nothing in
    this file does anything and every window is drawn as before. Choosing a
    design never changes `skin`, `theme` or any value of the tracker; its own
    values live in profile.designs[id] (see TrackerSettings).

    What a design is made of:
      palette   surface and text colours, for the "themed" windows only
                (tracker, guide and route block); settings, journal and the
                other windows keep the skin
      accent    its own accent colour
      look      a few named values the drawing code asks for (UI.Look)
      layout    the tracker values it starts with (first use only)
      pictures  files in Media\Designs\<folder>\, found through the
                manifest there (see below)

    Pictures. A Lua addon cannot ask whether a file exists, so each design's
    folder has a manifest.lua listing the files that are there - written by
    Tools\build_design_assets.ps1, which also turns the PNG sources into the
    TGA files the game loads. A picture the manifest does not list is simply
    not used: the default one is drawn instead, and the design shows as
    "placeholder graphics" in the selection until its first package
    (package = 1 in SLOTS) is complete.
]]

local addonName, QM = ...
local L = QM.L
local unpack = unpack or table.unpack

QM.Design = QM.Design or {}
local Design = QM.Design

QM.DesignManifest = QM.DesignManifest or {}

local ROOT = "Interface\\AddOns\\QuestMaster\\Media\\Designs\\"

-- ============================================================================
-- The pictures a design may bring
-- ============================================================================
-- id = the name the code asks for (UI.Art) = the file's name, without
-- extension. `package`: 1 = the basics that make a design usable, 2 = details,
-- 3 = extras. The sizes, scaling and prompts of every one are in
-- Tools\design_assets_spec.lua (a test holds the two lists together).
Design.SLOTS = {
    -- package 1: the basics that make a design usable
    {id = "window_bg",    package = 1},                                   -- the tracker's surface (nine-slice)
    {id = "window_frame", package = 1, designs = {"journal", "cartographer"}},   -- the frame around it
    {id = "emblem",       package = 1, designs = {"journal", "fantasy", "cartographer"}},   -- header: the compass
    {id = "card",         package = 1},                                   -- one quest's card (nine-slice)
    {id = "goal_plate",   package = 1},                                   -- behind the current goal (nine-slice)
    {id = "section_band", package = 1, designs = {"cartographer"}},       -- the ribbon behind a section's name
    {id = "divider",      package = 1},                                   -- a hairline with ornament
    {id = "pill",         package = 1, designs = {"journal"}},            -- distance chips (three-slice)
    {id = "ring",         package = 1, designs = {"journal", "cartographer"}},   -- the circle before a quest
    -- what a quest is about, drawn (the cartographer's rows and goal card)
    {id = "cat_kill",     package = 1, designs = {"cartographer"}},
    {id = "cat_collect",  package = 1, designs = {"cartographer"}},
    {id = "cat_use",      package = 1, designs = {"cartographer"}},
    {id = "cat_explore",  package = 1, designs = {"cartographer"}},
    {id = "cat_talk",     package = 1, designs = {"cartographer"}},
    -- package 2: details
    {id = "corner_tl",    package = 2, designs = {"journal", "cartographer"}},
    {id = "corner_tr",    package = 2, designs = {"journal", "cartographer"}},
    {id = "corner_bl",    package = 2, designs = {"journal", "cartographer"}},
    {id = "corner_br",    package = 2, designs = {"journal", "cartographer"}},
    {id = "header_band",  package = 2, designs = {"fantasy"}},            -- behind the header (three-slice)
    {id = "goal_marker",  package = 2, designs = {}},                     -- (no design asks for it)
    {id = "navarrow",     package = 2},                                   -- the arrow's picture
    {id = "go",           package = 2},                                   -- navigation symbols
    {id = "turnin",       package = 2},
    {id = "accept",       package = 2},
    {id = "objective",    package = 2},
    {id = "navigate",     package = 2},
    {id = "flag",         package = 2},
    {id = "done",         package = 2},
    {id = "zone",         package = 2},
    {id = "quests",       package = 2},
    {id = "settings",     package = 2},
    {id = "sort",         package = 2},
    -- the halloween design: a frame in pieces (edges tile, corners keep their
    -- size) and ornaments that stand out over it
    {id = "frame_top",    package = 1, designs = {"halloween"}},
    {id = "frame_bottom", package = 1, designs = {"halloween"}},
    {id = "frame_left",   package = 1, designs = {"halloween"}},
    {id = "frame_right",  package = 1, designs = {"halloween"}},
    {id = "frame_corner_tl", package = 1, designs = {"halloween"}},
    {id = "frame_corner_tr", package = 1, designs = {"halloween"}},
    {id = "frame_corner_bl", package = 1, designs = {"halloween"}},
    {id = "frame_corner_br", package = 1, designs = {"halloween"}},
    {id = "orn_pumpkin",  package = 1, designs = {"halloween"}},
    {id = "orn_skull",    package = 1, designs = {"halloween"}},
    {id = "orn_lantern",  package = 1, designs = {"halloween"}},
    {id = "orn_hand_l",   package = 1, designs = {"halloween"}},
    {id = "orn_hand_r",   package = 1, designs = {"halloween"}},
    {id = "header_plate", package = 1, designs = {"halloween"}},          -- behind the title (three-slice)
    {id = "xp_trough",    package = 1, designs = {"halloween"}},          -- the XP bar's groove (three-slice)
    {id = "xp_fill",      package = 1, designs = {"halloween"}},          -- its fill
    {id = "tab_atlas",    package = 2, designs = {"halloween"}},          -- four tab states, one under the other
    {id = "button_atlas", package = 2, designs = {"halloween"}},          -- four button states
    -- the world marker's pictures (the arrow's is "navarrow" above)
    {id = "marker_beam",   package = 2, designs = {"halloween"}},
    {id = "marker_ground", package = 2, designs = {"halloween"}},
    {id = "marker_pin",    package = 2, designs = {"halloween"}},
    {id = "marker_flare",  package = 2, designs = {"halloween"}},
    -- more symbols of the set
    {id = "close",        package = 3, designs = {"halloween"}},
    {id = "minimize",     package = 3, designs = {"halloween"}},
    {id = "pause",        package = 3, designs = {"halloween"}},
    {id = "play",         package = 3, designs = {"halloween"}},
    {id = "back",         package = 3, designs = {"halloween"}},
    {id = "next",         package = 3, designs = {"halloween"}},
    {id = "stats",        package = 3, designs = {"halloween"}},
    {id = "info",         package = 3, designs = {"halloween"}},
    {id = "lock",         package = 3, designs = {"halloween"}},
    -- package 3: optional
    {id = "shadow",       package = 3},                                   -- the window's shadow (nine-slice)
    {id = "border",       package = 3, designs = {"journal", "fantasy", "cartographer"}},   -- hairline of cards (nine-slice)
    {id = "preview",      package = 3},                                   -- the picture in the design selection
}

local SLOT = {}
for _, slot in ipairs(Design.SLOTS) do SLOT[slot.id] = slot end

-- Does design `id` ask for this picture? (Some are for one design only.)
function Design.Applies(slot, id)
    if not slot.designs then return true end
    for _, design in ipairs(slot.designs) do
        if design == id then return true end
    end
    return false
end

-- ============================================================================
-- The designs
-- ============================================================================
-- Colours are {r, g, b}. `palette` keys are those of QM.SKINS plus the
-- extras of the UI kit's base palette (success, warning ...). `look` is read
-- through UI.Look(key, default); every key is documented where it is read.

Design.ORDER = {"journal", "fantasy", "cartographer", "halloween"}

Design.LIST = {
    journal = {
        id = "journal", folder = "journal",
        name = "DESIGN_JOURNAL", desc = "DESIGN_JOURNAL_DESC",
        light = false,
        palette = {
            bgDarkest = {0.105, 0.070, 0.045}, bgDark = {0.130, 0.090, 0.060},
            bgMedium = {0.170, 0.120, 0.080}, bgLight = {0.230, 0.170, 0.110},
            bgCard = {0.140, 0.100, 0.065},
            border = {0.62, 0.48, 0.24}, borderLight = {0.78, 0.62, 0.32},
            textWhite = {0.96, 0.92, 0.80}, textGray = {0.80, 0.74, 0.60}, textMuted = {0.62, 0.56, 0.44},
            success = {0.58, 0.80, 0.40}, warning = {0.95, 0.72, 0.30}, error = {0.90, 0.38, 0.32},
        },
        accent = {accent = {0.88, 0.70, 0.30}, accentDark = {0.60, 0.45, 0.18}, accentBright = {1.00, 0.85, 0.50}},
        look = {
            surface = {0.105, 0.070, 0.045},
            outline = {0.70, 0.54, 0.26, 0.85},
            shadowAlpha = 0.65,
            headerRest = {0.74, 0.64, 0.46}, headerAccent = {1.00, 0.85, 0.50}, accentHex = "FFD98A",
            brandHex = "F2E3B8",
            headerRule = {0.70, 0.54, 0.26, 0.55},
            sectionStyle = "rule", sectionTick = false, headerCalm = true,
            sectionName = {0.90, 0.82, 0.62}, sectionHover = {1.00, 0.95, 0.80},
            sectionLine = {0.70, 0.54, 0.26, 0.55},
            cardTint = {0.96, 0.84, 0.62}, cardBase = 0.05, cardLift = 0.04,
            cardTrackedBase = 0.10, cardTrackedLift = 0.04,
            cardOutline = {0.88, 0.70, 0.30, 0.65},
            cardStyle = "plate",
            infoRule = {0.70, 0.54, 0.26, 0.30},
            headerExtra = 16, sectionExtra = 2, cardPad = 3, rowGap = 5,
            -- the layout of the mockup
            listLayout = "journal", rowIcon = "ring", navGlyph = true, navGlyphRows = false,
            xpSplit = true, titleExtra = 3, thenCount = 1, emblemSize = 38,
            markerLabel = {0.105, 0.07, 0.045, 0.88}, markerLabelText = {0.96, 0.92, 0.80},
        },
        defaults = {tracker = {alpha = 0.96}, guide = {stepsShown = 3}},
    },

    fantasy = {
        id = "fantasy", folder = "fantasy",
        name = "DESIGN_FANTASY", desc = "DESIGN_FANTASY_DESC",
        light = false,
        palette = {
            bgDarkest = {0.045, 0.060, 0.085}, bgDark = {0.060, 0.078, 0.105},
            bgMedium = {0.090, 0.112, 0.145}, bgLight = {0.140, 0.165, 0.205},
            bgCard = {0.075, 0.095, 0.125},
            border = {0.55, 0.50, 0.38}, borderLight = {0.72, 0.66, 0.50},
            textWhite = {0.97, 0.95, 0.89}, textGray = {0.80, 0.80, 0.78}, textMuted = {0.60, 0.62, 0.62},
            success = {0.45, 0.85, 0.55}, warning = {1.00, 0.78, 0.35}, error = {0.95, 0.42, 0.40},
        },
        accent = {accent = {1.00, 0.80, 0.30}, accentDark = {0.72, 0.54, 0.16}, accentBright = {1.00, 0.90, 0.55}},
        look = {
            surface = {0.045, 0.060, 0.085},
            outline = {1, 1, 1, 0},
            shadowAlpha = 0.30,
            textShadow = true,
            headerRest = {0.70, 0.74, 0.78}, headerAccent = {1.00, 0.90, 0.55}, accentHex = "FFE58C",
            brandHex = "FFE9A8",
            headerRule = {1.00, 0.80, 0.30, 0.35},
            sectionStyle = "rule", headerCalm = true,
            sectionName = {0.96, 0.88, 0.62}, sectionHover = {1.00, 0.96, 0.82},
            sectionLine = {1.00, 0.80, 0.30, 0.40},
            cardTint = {0.80, 0.90, 1.00}, cardBase = 0.0, cardLift = 0.07,
            cardTrackedBase = 0.10, cardTrackedLift = 0.05,
            cardOutline = {1.00, 0.80, 0.30, 0.55},
            cardStyle = "open",
            infoRule = {1.00, 0.80, 0.30, 0.20},
            headerExtra = 14, sectionExtra = 4, cardPad = 4, rowGap = 8,
            listLayout = "journal", rowIcon = "glyph", navGlyph = true, navGlyphRows = true,
            sectionIcon = "flag", sectionIconColor = {1.00, 0.82, 0.35}, sectionBandText = {1.00, 0.93, 0.70},
            xpSplit = true, titleExtra = 4, thenCount = 1, emblemSize = 40,
            markerLabel = {0.03, 0.04, 0.06, 0.60}, markerLabelText = {0.97, 0.95, 0.89},
            goalPlateAlpha = 0.82,
            -- the brush band is navy; the window is slate: toward the window
            headerBandTint = {1.00, 0.90, 0.60, 0.85},
        },
        defaults = {tracker = {alpha = 0.55, showBorder = false}, guide = {stepsShown = 3}},
    },

    cartographer = {
        id = "cartographer", folder = "cartographer",
        name = "DESIGN_CARTOGRAPHER", desc = "DESIGN_CARTOGRAPHER_DESC",
        light = true,
        -- (2.6.2: the parchment was too bright - a good deal darker now, the ink
        -- a little softer; the writing still holds 4.5:1 against it)
        palette = {
            bgDarkest = {0.77, 0.70, 0.56}, bgDark = {0.73, 0.66, 0.52},
            bgMedium = {0.67, 0.59, 0.45}, bgLight = {0.81, 0.75, 0.63},
            bgCard = {0.79, 0.72, 0.59},
            border = {0.50, 0.34, 0.16}, borderLight = {0.60, 0.43, 0.21},
            textWhite = {0.18, 0.13, 0.08}, textGray = {0.28, 0.21, 0.14}, textMuted = {0.36, 0.28, 0.19},
            success = {0.12, 0.40, 0.18}, warning = {0.50, 0.30, 0.04}, error = {0.62, 0.15, 0.12},
            blue = {0.10, 0.28, 0.55},
        },
        accent = {accent = {0.05, 0.34, 0.36}, accentDark = {0.04, 0.25, 0.27}, accentBright = {0.08, 0.45, 0.47}},
        look = {
            surface = {0.77, 0.70, 0.56},
            -- what the pictures of this design are tinted with (window, cards)
            artTint = {0.80, 0.75, 0.66},
            outline = {0.50, 0.34, 0.15, 0.90},
            shadowAlpha = 0.45,
            headerRest = {0.38, 0.30, 0.20}, headerAccent = {0.05, 0.34, 0.36}, accentHex = "0D5659",
            brandHex = "2A1D10",
            headerRule = {0.50, 0.34, 0.15, 0.55},
            sectionStyle = "band", headerCalm = true,
            sectionName = {0.22, 0.15, 0.09}, sectionHover = {0.05, 0.36, 0.38},
            sectionLine = {0.50, 0.34, 0.15, 0.55},
            cardTint = {0.90, 0.84, 0.72}, cardBase = 0.36, cardLift = 0.10,
            cardTrackedBase = 0.52, cardTrackedLift = 0.09,
            cardOutline = {0.07, 0.42, 0.44, 0.80},
            cardStyle = "plate",
            infoRule = {0.50, 0.34, 0.15, 0.35},
            headerExtra = 18, sectionExtra = 4, cardPad = 3, rowGap = 6,
            listLayout = "journal", rowIcon = "category", navGlyph = true, navGlyphRows = true,
            sectionIcon = "go", sectionIconColor = {0.96, 0.93, 0.82}, sectionBandText = {0.96, 0.93, 0.82},
            xpSplit = true, titleExtra = 4, thenCount = 1, emblemSize = 44,
            markerLabel = {0.77, 0.70, 0.56, 0.97}, markerLabelText = {0.18, 0.13, 0.08},
        },
        defaults = {tracker = {alpha = 0.97}, guide = {stepsShown = 3}},
    },

    halloween = {
        id = "halloween", folder = "halloween",
        name = "DESIGN_HALLOWEEN", desc = "DESIGN_HALLOWEEN_DESC",
        light = false,
        palette = {
            bgDarkest = {0.063, 0.071, 0.059}, bgDark = {0.082, 0.090, 0.075},
            bgMedium = {0.125, 0.133, 0.110}, bgLight = {0.175, 0.180, 0.155},
            bgCard = {0.098, 0.106, 0.090},
            border = {0.45, 0.31, 0.18}, borderLight = {0.65, 0.47, 0.26},
            textWhite = {0.898, 0.875, 0.816}, textGray = {0.78, 0.77, 0.71}, textMuted = {0.60, 0.60, 0.57},
            success = {0.46, 0.79, 0.30}, warning = {0.84, 0.675, 0.33}, error = {0.88, 0.36, 0.28},
        },
        accent = {accent = {0.84, 0.675, 0.33}, accentDark = {0.60, 0.46, 0.20}, accentBright = {0.96, 0.80, 0.45}},
        look = {
            surface = {0.063, 0.071, 0.059},
            outline = {1, 1, 1, 0},
            shadowAlpha = 0.70,
            textShadow = true,
            headerRest = {0.72, 0.68, 0.58}, headerAccent = {0.96, 0.80, 0.45}, accentHex = "D6AC54",
            brandHex = "D6AC54",
            headerRule = {0.45, 0.31, 0.18, 0},
            sectionStyle = "rule", sectionTick = false, headerCalm = true,
            sectionName = {0.85, 0.80, 0.65}, sectionHover = {0.96, 0.90, 0.72},
            sectionLine = {0.45, 0.31, 0.18, 0.75},
            cardTint = {1, 1, 1}, cardBase = 0.55, cardLift = 0.12,
            cardTrackedBase = 0.90, cardTrackedLift = 0.06,
            cardOutline = {0.46, 0.79, 0.30, 0.55},
            cardStyle = "plate",
            infoRule = {0.45, 0.31, 0.18, 0.30},
            headerExtra = 24, sectionExtra = 3, cardPad = 3, rowGap = 4,
            listLayout = "journal", rowIcon = "glyph", navGlyph = true, navGlyphRows = false,
            sectionIcon = "go", sectionIconColor = {0.85, 0.70, 0.40},
            xpSplit = true, titleExtra = 4, thenCount = 1,
            markerLabel = {0.063, 0.071, 0.059, 0.90}, markerLabelText = {0.898, 0.875, 0.816},
            -- the stage layout (Modules\TrackerStage.lua): the tracker as the
            -- mock-up draws it - tabs, one prominent card for the current
            -- step, counters and buttons in a footer. headerHeight: how high
            -- the header is in all (the plate and the line under it);
            -- headerPlate = {room to its left, room to its right, height}: the
            -- plate holds the title alone, the buttons stand beside it;
            -- headerFill false: no line under the header
            stage = true, headerHeight = 66, headerPlate = {46, 44, 46}, headerFill = false,
            subtitleSize = 10,
            -- the marker's and the arrow's pictures have empty margin round
            -- the motif: how large to draw them (Modules\WorldMarker.lua,
            -- Modules\Arrow.lua)
            markerPin = 118, markerPinOpen = 20, markerFlare = 170,
            markerGround = {150, 75}, markerBeam = {60, 250},
            arrowSize = 76,
            -- what only this design asks for:
            --   frameStyle "pieces": four tiled edges and four corners instead of
            --   one picture; frameInset: how far the content sits inside the
            --   window (the wood is 20 px thick); ornaments: the pumpkin, the
            --   skull, the lantern and the hands over the frame
            frameStyle = "pieces", frameInset = 20, ornaments = true,
            noEmblem = true, headerSubtitle = "HALLOWEEN_SUBTITLE",
            -- the symbols are painted in colour: no tint over them
            iconsKeepColor = true,
            -- the marker is a skull: no quest symbol in it
            markerNoIcon = true,
            markerKeepColor = true,
            xpArt = true,
        },
        -- tall enough for the tabs, the card and the footer (Modules\TrackerStage.lua)
        defaults = {tracker = {alpha = 0.97, width = 360, height = 560, fontSize = 11}, guide = {stepsShown = 4}},
    },
}

-- ============================================================================
-- Which design is on
-- ============================================================================

local function Profile()
    return QM.db and QM.db.profile
end

-- The id of the active design; nil for the default look (what a profile
-- without the setting has). An unknown id - a design a newer version of the
-- addon had - counts as none, and is left in the profile.
function Design:Active()
    local profile = Profile()
    local id = profile and profile.design
    -- "none" is the dark look chosen (3.5.0); nil the default - the dark look too since 3.7.0
    if type(id) == "string" and Design.LIST[id] then return id end
    return nil
end

-- 3.5.0: the one look every window follows. "paper" (a light design: dark ink on parchment) or
-- "dark" (the look as it was, and the dark designs); the surface colour a window is drawn with
function Design:IsLight()
    local def = self:Def()
    return def ~= nil and def.light == true
end

function Design:Surface()
    local def = self:Def()
    local c = def and def.palette and def.palette.bgDarkest
    if c then return c[1], c[2], c[3] end
    if QM.SkinColor then return QM:SkinColor("bgDarkest") end
    return 0.035, 0.038, 0.048
end

function Design:Def(id)
    return Design.LIST[id or self:Active() or ""]
end

function Design:ActiveLook()
    local def = self:Def()
    return def and def.look or nil
end

function Design:AccentColor()
    local def = self:Def()
    return def and def.accent and def.accent.accent or nil
end

-- ----------------------------------------------------------------------------
-- Pictures
-- ----------------------------------------------------------------------------

function Design:HasAsset(id, name)
    local def = Design.LIST[id]
    local manifest = QM.DesignManifest[def and def.folder or ""]
    return manifest ~= nil and manifest[name] == true
end

-- The drawings of what a quest is about (kill, collect, use, explore, talk)
-- were the light cartographer's; every design - and the default look - uses
-- them now, from that folder, where it has none of its own.
local SHARED = {cat_kill = true, cat_collect = true, cat_use = true, cat_explore = true, cat_talk = true}
function Design.SharedPath(name)
    if not SHARED[name] then return nil end
    local def = Design.LIST.cartographer
    if not (def and QM.DesignManifest[def.folder] and QM.DesignManifest[def.folder][name] == true) then return nil end
    return ROOT .. def.folder .. "\\" .. name
end

-- The path of the active design's picture `name`, or nil (not in its folder)
function Design:AssetPath(name)
    local id = self:Active()
    if not id or not SLOT[name] then return nil end
    if not self:HasAsset(id, name) then return nil end
    return ROOT .. Design.LIST[id].folder .. "\\" .. name
end

-- The picture shown in the selection (slot "preview"), whether or not the
-- design is the active one; nil when the folder has none
function Design:PreviewPath(id)
    local def = Design.LIST[id]
    if not def or not self:HasAsset(id, "preview") then return nil end
    return ROOT .. def.folder .. "\\" .. "preview"
end

-- How complete a design's pictures are: counts by package, and whether its
-- first package (the basics) is all there
function Design:Completeness(id)
    local result = {have = {0, 0, 0}, need = {0, 0, 0}, missing = {}, basics = true}
    local total = 0
    for _, slot in ipairs(Design.SLOTS) do
        if Design.Applies(slot, id) then
            local p = slot.package
            total = total + 1
            result.need[p] = result.need[p] + 1
            if self:HasAsset(id, slot.id) then
                result.have[p] = result.have[p] + 1
            else
                result.missing[#result.missing + 1] = slot.id
                if p == 1 then result.basics = false end
            end
        end
    end
    result.total = total
    result.present = result.have[1] + result.have[2] + result.have[3]
    return result
end

-- ----------------------------------------------------------------------------
-- Colours
-- ----------------------------------------------------------------------------

-- A text or glyph colour for the active design. Dark designs leave it. On a
-- light one a colour is turned into ink of the same hue: the brighter it was,
-- the darker it becomes (white text -> near black; the dim grey of a hint ->
-- a mid brown), always dark enough for parchment (a test holds 4.5:1).
function Design:Tone(r, g, b, a)
    local def = self:Def()
    if not (def and def.light) then return r, g, b, a end
    r, g, b = r or 1, g or 1, b or 1
    local y = 0.299 * r + 0.587 * g + 0.114 * b
    local target = math.min(0.30, math.max(0.07, 0.62 - 0.55 * y))
    local factor = y > 0.001 and (target / y) or 1
    local function C(v)
        local out = v * factor
        if y <= 0.001 then out = target end
        return math.min(1, math.max(0, out))
    end
    return C(r), C(g), C(b), a
end

-- A string with |cAARRGGBB colour codes: each one toned (light designs only)
function Design:ToneText(text)
    local def = self:Def()
    if not (def and def.light) or type(text) ~= "string" or not text:find("|c", 1, true) then return text end
    return (text:gsub("|c(%x%x)(%x%x)(%x%x)(%x%x)", function(a, r, g, b)
        local tr, tg, tb = self:Tone(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255)
        return string.format("|c%s%02X%02X%02X", a,
            math.floor(tr * 255 + 0.5), math.floor(tg * 255 + 0.5), math.floor(tb * 255 + 0.5))
    end))
end

-- The colour of a hairline or overlay that is white on a dark window
function Design:Ink()
    local def = self:Def()
    if def and def.light then return 0.20, 0.13, 0.06 end
    return 1, 1, 1
end

-- ----------------------------------------------------------------------------
-- Palettes: the themed windows take the design's colours
-- ----------------------------------------------------------------------------

local touched = {}      -- palette keys a design wrote, to put back later

-- Called after QM:ApplySkin and QM:ApplyTheme: those write the skin and the
-- colour theme into every palette. The themed ones get the design on top; a
-- design that is gone leaves them with the skin's values again.
-- 3.6.0: the keys of the settings window's palette a design does not name, made from the ones it
-- does - the sidebar a shade darker than the window, the switches in the design's success colour
function Design.FullPalette(def)
    if not def then return nil end
    if def.full then return def.full end
    local p = {}
    for key, c in pairs(def.palette) do p[key] = c end
    local light = def.light == true
    local function Mul(c, k) return {math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k)} end
    p.sidebarBg = p.sidebarBg or Mul(p.bgDarkest, light and 0.93 or 0.80)
    p.sidebarHover = p.sidebarHover or (light and Mul(p.bgDarkest, 0.86) or p.bgMedium)
    p.sidebarActive = p.sidebarActive or (light and Mul(p.bgDarkest, 0.78) or p.bgLight)
    p.textBright = p.textBright or (light and Mul(p.textWhite, 0.7) or {1, 1, 1})
    p.textDark = p.textDark or (light and Mul(p.bgDarkest, 0.7) or {0.3, 0.3, 0.3})
    p.enabled = p.enabled or p.success
    p.enabledDark = p.enabledDark or Mul(p.success, 0.65)
    p.disabled = p.disabled or (light and Mul(p.bgDarkest, 0.72) or {0.35, 0.35, 0.4})
    p.borderGold = p.borderGold or p.border
    def.full = p
    return p
end

function Design:ReapplyPalettes()
    local lists = QM.themedPalettes
    if not lists then return end
    local def = self:Def()
    local full = self.FullPalette(def)
    local keys = {}
    if def then
        for key in pairs(full) do keys[key] = true end
    end
    for key in pairs(touched) do keys[key] = keys[key] or false end

    for _, palette in ipairs(lists) do
        for key, wanted in pairs(keys) do
            local target = palette[key]
            if target then
                if wanted then
                    local c = full[key]
                    target[1], target[2], target[3] = c[1], c[2], c[3]
                elseif not (QM.SKINS and QM.SKINS[QM.activeSkin or QM.DEFAULT_SKIN] and QM.SKINS[QM.activeSkin or QM.DEFAULT_SKIN][key]) then
                    -- A key only the design had: back to the base value, else to what the palette came with
                    local r, g, b
                    if QM.UI and QM.UI.BaseColor then r, g, b = QM.UI.BaseColor(key) end
                    local first = not r and QM.paletteOriginals and QM.paletteOriginals[palette]
                    if first and first[key] then r, g, b = first[key][1], first[key][2], first[key][3] end
                    if r then target[1], target[2], target[3] = r, g, b end
                end
            end
        end
        -- The accent
        if def and def.accent then
            if palette.gold then palette.gold[1], palette.gold[2], palette.gold[3] = unpack(def.accent.accent) end
            if palette.goldDark then palette.goldDark[1], palette.goldDark[2], palette.goldDark[3] = unpack(def.accent.accentDark) end
            if palette.goldBright then palette.goldBright[1], palette.goldBright[2], palette.goldBright[3] = unpack(def.accent.accentBright) end
        end
    end
    touched = {}
    if def then
        for key in pairs(full) do touched[key] = true end
    end
end

-- ============================================================================
-- Values of the design: the tracker's layout, kept apart
-- ============================================================================
-- These tracker settings belong to the design that is on: its own copy, made
-- when it was first chosen (from the design's starting values, else from
-- what the profile has). Changing one while a design is on changes the
-- design's copy and leaves the profile - and the default look - alone.
local SCOPED = {
    width = true, height = true, alpha = true, bgAlpha = true, fontSize = true,
    displayMode = true, windowStyle = true, showBorder = true, fitHeight = true,
    showProgressBar = true,
    -- showQuestText is NOT here: one switch for every design (it was a copy
    -- per design, so the quest text was there in one design and not in another)
}
Design.SCOPED_KEYS = SCOPED
-- ... and the guide's: how many stops it previews
local SCOPED_GUIDE = {stepsShown = true}
Design.SCOPED_GUIDE_KEYS = SCOPED_GUIDE

local function Store(create)
    local id = Design:Active()
    if not id then return nil end
    local profile = Profile()
    profile.designs = profile.designs or {}
    local entry = profile.designs[id]
    if not entry then
        if not create then return nil end
        entry = {tracker = {}, guide = {}}
        profile.designs[id] = entry
    end
    entry.tracker = entry.tracker or {}
    entry.guide = entry.guide or {}
    return entry
end

-- The design's starting values go into its own store, once
function Design:Seed(id)
    local profile = Profile()
    if not (profile and Design.LIST[id]) then return end
    profile.designs = profile.designs or {}
    local entry = profile.designs[id]
    if entry and entry.seeded then return end
    entry = entry or {tracker = {}, guide = {}}
    entry.tracker = entry.tracker or {}
    entry.guide = entry.guide or {}
    local defaults = Design.LIST[id].defaults or {}
    for key, value in pairs(defaults.tracker or {}) do
        if entry.tracker[key] == nil then entry.tracker[key] = value end
    end
    for key, value in pairs(defaults.guide or {}) do
        if entry.guide[key] == nil then entry.guide[key] = value end
    end
    entry.seeded = true
    profile.designs[id] = entry
end

local trackerProxy = setmetatable({}, {
    __index = function(_, key)
        local base = QM.db.profile.tracker
        if SCOPED[key] then
            local entry = Store(false)
            local value = entry and entry.tracker[key]
            if value ~= nil then return value end
        end
        return base[key]
    end,
    __newindex = function(_, key, value)
        if SCOPED[key] then
            local entry = Store(true)
            if entry then entry.tracker[key] = value; return end
        end
        QM.db.profile.tracker[key] = value
    end,
})

-- The tracker's settings table. The profile's own while no design is on.
function QM:TrackerSettings()
    if not (QM.db and QM.db.profile) then return nil end
    if not Design:Active() then return QM.db.profile.tracker end
    return trackerProxy
end

local guideProxy = setmetatable({}, {
    __index = function(_, key)
        local base = QM.db.profile.guide
        if SCOPED_GUIDE[key] then
            local entry = Store(false)
            local value = entry and entry.guide[key]
            if value ~= nil then return value end
        end
        return base[key]
    end,
    __newindex = function(_, key, value)
        if SCOPED_GUIDE[key] then
            local entry = Store(true)
            if entry then entry.guide[key] = value; return end
        end
        QM.db.profile.guide[key] = value
    end,
})

-- The guide's settings table, the same way
function QM:GuideSettings()
    if not (QM.db and QM.db.profile) then return nil end
    if not Design:Active() then return QM.db.profile.guide end
    return guideProxy
end

-- ============================================================================
-- Choosing
-- ============================================================================

local changeCallbacks = {}

-- fn(id) is called after the design changed
function Design:OnChange(fn)
    changeCallbacks[#changeCallbacks + 1] = fn
end

local function TrackerLocked()
    -- In combat the tracker may hold a secure item button; its windows cannot
    -- be changed then (see QM:UpdateTracker)
    if not (InCombatLockdown and InCombatLockdown()) then return false end
    local frame = QM.TrackerFrame
    return frame ~= nil and frame.IsProtected ~= nil and frame:IsProtected() == true
end

-- Everything that carries the design, drawn again
function Design:Refresh()
    local profile = Profile()
    if not profile then return end
    self.applied = self:Active()
    if QM.ApplySkin then QM:ApplySkin(profile.skin or QM.DEFAULT_SKIN) end
    if QM.ApplyTheme then QM:ApplyTheme(profile.theme or "gold") end
    self:ReapplyPalettes()
    if QM.RefreshTrackerTheme then QM:RefreshTrackerTheme() end
    if QM.RefreshArrowTheme then QM:RefreshArrowTheme() end
    if QM.RefreshMapTheme then QM:RefreshMapTheme() end
    if QM.RefreshWorldMarkerTheme then QM:RefreshWorldMarkerTheme() end
    if QM.UpdateTracker then QM:UpdateTracker() end
    if QM.UpdateInfoBar then QM:UpdateInfoBar() end
    if QM.RefreshSettingsTheme then QM:RefreshSettingsTheme() end
    -- 3.6.0: the settings window in the new look (a moment later: the click that chose it is in it)
    -- (several changes in one moment: one rebuild)
    if QM.RebuildSettingsWindow and not self.rebuildPending then
        if C_Timer and C_Timer.After then
            self.rebuildPending = true
            C_Timer.After(0, function()
                Design.rebuildPending = nil
                pcall(QM.RebuildSettingsWindow, QM)
            end)
        else
            pcall(QM.RebuildSettingsWindow, QM)
        end
    end
end

-- Choose a design by id; nil or "" for the default look. Returns true when it
-- is on now, false and a reason when it had to wait ("combat") or the id is
-- unknown ("unknown").
function Design:Select(id)
    local profile = Profile()
    if not profile then return false, "nodb" end
    if id == "" then id = nil end
    if id ~= nil and not Design.LIST[id] then return false, "unknown" end
    if id == self:Active() then
        -- (the dark look chosen while the parchment came as the default: written down)
        if id == nil and profile.design ~= "none" then profile.design = "none" end
        return true
    end
    if TrackerLocked() then
        self.pending = {id = id}
        self:WatchCombat()
        return false, "combat"
    end
    if id then self:Seed(id) end
    -- 3.5.0: the dark look is a choice of its own ("none"): nil is the parchment, the default
    profile.design = id or "none"
    self.pending = nil
    self:Refresh()
    for _, fn in ipairs(changeCallbacks) do pcall(fn, id) end
    return true
end

-- A skin switch also changes the tracker geometry. Defer that work when
-- its secure item buttons make the window protected.
function Design:SelectSkin(id)
    local profile = Profile()
    if not profile or not QM.SKINS[id] then return end
    profile.skin = id
    if TrackerLocked() then
        self.skinPending = true
        self:WatchCombat()
        return
    end
    self:Refresh()
end

-- A change asked for in combat, made when the fight is over
function Design:WatchCombat()
    if self.waiter or not CreateFrame then return end
    local waiter = CreateFrame("Frame")
    self.waiter = waiter
    waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
    waiter:SetScript("OnEvent", function(frame)
        frame:UnregisterAllEvents()
        Design.waiter = nil
        local pending, skinPending = Design.pending, Design.skinPending
        Design.skinPending = nil
        if pending then
            Design.pending = nil
            Design:Select(pending.id)
            print(L["MSG_PREFIX"] .. " " .. L["DESIGN_APPLIED_AFTER_COMBAT"])
        end
        if skinPending and Profile() and QM.activeSkin ~= Profile().skin then Design:Refresh() end
    end)
end

-- The profile changed (another one chosen, copied, reset): its design - or
-- the lack of one - is put on. Nothing happens while both profiles have none.
function Design:OnProfileChanged()
    local profile = Profile()
    if not profile then return end
    local now = self:Active()
    if now == self.applied and QM.activeSkin == (profile.skin or QM.DEFAULT_SKIN) then return end
    if now then self:Seed(now) end
    self:Refresh()
end

-- At login, after the skin and the colour theme
-- The default look is QuestMaster's own and stays so unless the player changes
-- it. The designs are advertised instead: a line in the chat at the first
-- three logins on a character that has none chosen, a "NEW" on the newest in
-- the selection, and an entry in the view menu (QM:ViewMenuItems).
function Design:Announce()
    local global = QM.db and QM.db.global
    if not global then return end
    local shown = tonumber(global.designAdShown) or 0
    if shown >= 3 or self:Active() then return end
    global.designAdShown = shown + 1
    if C_Timer and C_Timer.After then
        C_Timer.After(10, function() print(L["MSG_PREFIX"] .. " " .. L["DESIGN_AD"]) end)
    end
end

function QM:InitializeDesign()
    Design:Announce()
    local id = Design:Active()
    if id then
        Design:Seed(id)
        Design:Refresh()
    end
end
