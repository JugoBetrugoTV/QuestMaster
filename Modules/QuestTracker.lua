--[[
    QuestMaster Quest Tracker Module
    Displays tracked quests grouped by zone
    Collapsible zones and quests
    Modern premium design matching Settings UI
]]

local addonName, QM = ...
local L = QM.L

-- Quest log API through the compatibility layer (Compat.lua) - see the note
-- there: these are globals on Classic/TBC/MoP and C_QuestLog on WoW Forever.
local QL = QM.QL
local GetNumQuestLogEntries = QL.GetNumQuestLogEntries
local GetQuestLogTitle = QL.GetQuestLogTitle
local SelectQuestLogEntry = QL.SelectQuestLogEntry
local GetQuestID = QL.GetQuestID
local ExpandQuestHeader = QL.ExpandQuestHeader
local CollapseQuestHeader = QL.CollapseQuestHeader
local IsQuestWatched = QL.IsQuestWatched
local SetAbandonQuest = QL.SetAbandonQuest
local AbandonQuest = QL.AbandonQuest
local GetQuestLogPushable = QL.GetQuestLogPushable
local QuestLogPushQuest = QL.QuestLogPushQuest
local GetQuestLogSpecialItemInfo = QL.GetQuestLogSpecialItemInfo

-- ============================================================================
-- Quest item button: the database fallback
-- ============================================================================

local GetItemSpell_ = (C_Item and C_Item.GetItemSpell) or _G.GetItemSpell
local GetItemCount_ = (C_Item and C_Item.GetItemCount) or _G.GetItemCount

local function ItemIcon(itemID)
    if C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
        if ok and icon then return icon end
    end
    if _G.GetItemIcon then
        local ok, icon = pcall(_G.GetItemIcon, itemID)
        if ok and icon then return icon end
    end
    if _G.GetItemInfoInstant then
        local ok, _, _, _, _, icon = pcall(_G.GetItemInfoInstant, itemID)
        if ok and icon then return icon end
    end
    return 134400   -- question mark
end

-- An item this quest uses, found in the bags. For clients whose quest log
-- does not report one (GetQuestLogSpecialItemInfo missing or silent - WoW
-- Forever may be one; see the in-game test list).
--
-- Candidates come from QuestMaster's own database, in this order: the item
-- the quest hands out, other items it requires, then its objective items.
-- An item is only offered when it is in the bags AND has a "Use:" effect, so
-- ten wolf pelts never become a button. Returns "item:ID", icon, ID.
local function QuestItemFromDatabase(questId)
    if not (GetItemSpell_ and GetItemCount_ and QM.DB and QM.DB.GetQuest) then return nil end
    local ok, quest = pcall(QM.DB.GetQuest, QM.DB, questId)
    if not ok or type(quest) ~= "table" then return nil end

    local candidates = {}
    local function add(value)
        if type(value) == "number" and value > 0 then
            candidates[#candidates + 1] = value
        elseif type(value) == "table" then
            -- Objective entries are {itemID, text}; lists are plain IDs.
            if type(value[1]) == "number" and type(value[2]) ~= "number" then
                candidates[#candidates + 1] = value[1]
            else
                for _, v in ipairs(value) do add(v) end
            end
        end
    end
    add(quest.startItem)
    add(quest.requiredItems)
    if type(quest.objectives) == "table" then add(quest.objectives[3]) end

    for _, itemID in ipairs(candidates) do
        local okCount, count = pcall(GetItemCount_, itemID)
        if okCount and type(count) == "number" and count > 0 then
            local okSpell, spell = pcall(GetItemSpell_, itemID)
            if okSpell and spell then
                return "item:" .. itemID, ItemIcon(itemID), itemID
            end
        end
    end
    return nil
end
QM.QuestItemFromDatabase = QuestItemFromDatabase

local TrackerFrame = nil

-- Frame pools
local questFramePool = {}
local objectiveFramePool = {}
local zoneHeaderPool = {}

-- Collapse state storage
local collapsedZones = {}
local collapsedQuests = {}
-- What each quest showed at the last drawing (folded or not): the menu's "fold / unfold" asks this
local foldedShown = {}

-- ============================================================================
-- Design System - Matching Settings UI
-- ============================================================================

local DESIGN = QM.UI.Palette(true)

-- Theme color presets (expanded)
local THEMES = {
    gold = {accent = {0.95, 0.78, 0.25}, accentDark = {0.65, 0.50, 0.15}, accentBright = {1, 0.88, 0.45}},
    blue = {accent = {0.35, 0.65, 0.95}, accentDark = {0.2, 0.4, 0.7}, accentBright = {0.5, 0.8, 1}},
    green = {accent = {0.35, 0.85, 0.45}, accentDark = {0.2, 0.55, 0.3}, accentBright = {0.5, 1, 0.6}},
    red = {accent = {0.95, 0.35, 0.35}, accentDark = {0.65, 0.2, 0.2}, accentBright = {1, 0.5, 0.5}},
    purple = {accent = {0.7, 0.45, 0.95}, accentDark = {0.45, 0.25, 0.65}, accentBright = {0.85, 0.6, 1}},
    orange = {accent = {1, 0.55, 0.15}, accentDark = {0.7, 0.35, 0.1}, accentBright = {1, 0.7, 0.3}},
    teal = {accent = {0.25, 0.85, 0.8}, accentDark = {0.15, 0.55, 0.5}, accentBright = {0.4, 1, 0.95}},
    pink = {accent = {0.95, 0.45, 0.7}, accentDark = {0.65, 0.25, 0.45}, accentBright = {1, 0.6, 0.8}},
    silver = {accent = {0.75, 0.78, 0.82}, accentDark = {0.5, 0.52, 0.55}, accentBright = {0.9, 0.92, 0.95}},
    bronze = {accent = {0.8, 0.55, 0.3}, accentDark = {0.55, 0.35, 0.18}, accentBright = {0.95, 0.7, 0.45}},
}

-- Make themes accessible globally for other modules
QM.THEMES = THEMES

-- Apply theme colors and refresh all UI elements
function QM:ApplyTheme(themeName)
    local theme = THEMES[themeName] or THEMES.gold
    local bright = theme.accentBright or theme.accent

    -- Every window's palette, rewritten in place - not only this file's: the
    -- guide, the route block and the dashboard stayed gold whatever theme was
    -- chosen. Copies, never the preset's own tables, which this would change.
    local function Set(c, src) c[1], c[2], c[3] = src[1], src[2], src[3] end
    for _, palette in ipairs(QM.palettes or {}) do
        if palette.gold then Set(palette.gold, theme.accent) end
        if palette.goldDark then Set(palette.goldDark, theme.accentDark) end
        if palette.goldBright then Set(palette.goldBright, bright) end
    end
    -- A design, if one is on, has its own accent in its windows
    if QM.Design and QM.Design.ReapplyPalettes then QM.Design:ReapplyPalettes() end

    -- Store current theme colors globally for other modules
    QM.currentTheme = {
        accent = {theme.accent[1], theme.accent[2], theme.accent[3]},
        accentDark = {theme.accentDark[1], theme.accentDark[2], theme.accentDark[3]},
        accentBright = {bright[1], bright[2], bright[3]},
    }

    -- The tracker window recolours its own parts
    if QM.RefreshTrackerTheme then QM:RefreshTrackerTheme() end

    -- Refresh Arrow if it exists
    if QM.RefreshArrowTheme then
        QM:RefreshArrowTheme()
    end

    -- Refresh Map pins if function exists
    if QM.RefreshMapTheme then
        QM:RefreshMapTheme()
    end

    -- Refresh Settings panel if it exists
    if QM.RefreshSettingsTheme then
        QM:RefreshSettingsTheme()
    end
    -- 2.66.0: the windows that draw their colours once
    if QM.UI and QM.UI.Restyle then QM.UI.Restyle() end
end

-- Get scaled value based on screen resolution (only for very high res)
local function GetScaledValue(baseValue)
    local screenHeight = select(2, GetPhysicalScreenSize()) or 1080
    if screenHeight > 1440 then
        return math.floor(baseValue * (screenHeight / 1440) + 0.5)
    end
    return baseValue
end

-- Constants (increased spacing for better readability)
-- Whether the active design lays the list out as the mockups do: a goal
-- card, what comes next, the other quests as lines. Without a design - or
-- with one that says nothing - the list is what it always was.
--
-- 3.25.0: the focus switch holds in those designs too. Off there is a key of
-- its own (focusDesignOff), so a player who never touched the switch keeps the
-- design's goal card; focusLayout stays the switch for the look without one.
local function DesignJournal()
    return QM.UI and QM.UI.Look and QM.UI.Look("listLayout", nil) == "journal" or false
end

local function JournalLayout()
    local t = QM.db and QM.db.profile and QM.db.profile.tracker
    if DesignJournal() then return not (t and t.focusDesignOff == true) end
    -- The same layout for the look without a design: Settings > Tracker > Display options
    return t and t.focusLayout == true or false
end

-- What the focus switches show and set (the settings, the tracker's view menu, the tour)
function QM:FocusLayoutOn()
    return JournalLayout()
end

function QM:SetFocusLayout(on)
    local t = self.db and self.db.profile and self.db.profile.tracker
    if not t then return end
    t.focusLayout = on and true or false
    if DesignJournal() then
        t.focusDesignOff = (not on) or nil
    end
end

-- 1929 -> "1,929"
local function Grouped(n)
    n = math.floor(tonumber(n) or 0)
    local text = tostring(n)
    local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- A value of the active design's look; the second argument when none is on.
-- (UI is defined further down, so asked through QM.UI here.)
local function UI_Look(key, default)
    if QM.UI and QM.UI.Look then return QM.UI.Look(key, default) end
    return default
end

local ZONE_HEADER_HEIGHT = 24
local QUEST_HEIGHT = 22
local OBJECTIVE_HEIGHT = 18
local PADDING = 6

-- Compact mode constants
local COMPACT_QUEST_HEIGHT = 15
local COMPACT_OBJECTIVE_HEIGHT = 13
local COMPACT_PADDING = 2
-- Dense (2.42.0, the default): everything the roomy layout shows, closer together -
-- about a sixth less height for a quest with three objectives. The minimal layout
-- ("compact") leaves things out; this one does not.
local DENSE_QUEST_HEIGHT = 19
local DENSE_OBJECTIVE_HEIGHT = 16

-- Font sizes
local FONT_HEADER = 12
local FONT_ZONE = 10
local FONT_QUEST = 10
local FONT_OBJECTIVE = 9
local FONT_SMALL = 9
local FONT_COMPACT = 8

-- Dynamic font size from settings (used for runtime updates)
local function GetFontSize()
    if QM.db and QM.db.profile and QM.db.profile.tracker then
        -- Through the design's own values where one is on (Modules\Design.lua)
        local t = QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker
        return t.fontSize or 9
    end
    return 9
end

-- Row heights scale with the configured font size, otherwise larger text
-- overflows its row. The values at the default size (9) match the old
-- fixed constants, so nothing changes for people who never touch it.
local function ScaledHeight(base, extra)
    local fs = GetFontSize()
    return math.max(base, fs + extra)
end

-- Fixed-width columns (distance, progress, icons) were sized for the default
-- 9pt font; at 20pt "18/30" and "1.2k yd" no longer fit and were cut off.
-- They grow with the font now, never below the old sizes.
local function Col(base)
    local fs = GetFontSize()
    return math.floor(base * math.max(1, fs / 9) + 0.5)
end

local function GetZoneHeaderHeight() return ScaledHeight(ZONE_HEADER_HEIGHT, 15) end
local function HeaderHeight()
    -- A design that draws the header as a plate with a line under it says how
    -- high all of it is (look key headerHeight)
    local fixed = UI_Look("headerHeight", nil)
    if fixed and QM.Stage and QM.Stage:Wanted() then return fixed end
    return math.max(28, GetFontSize() + 16) + UI_Look("headerExtra", 0)
end
local function GetQuestHeight(compact, dense)
    if compact then return ScaledHeight(COMPACT_QUEST_HEIGHT, 6) end
    -- never lower than the quest's symbol (Col(16), it grows with the font)
    if dense then return math.max(ScaledHeight(DENSE_QUEST_HEIGHT, 10), Col(16) + 2) end
    return ScaledHeight(QUEST_HEIGHT, 13)
end
local function GetObjectiveHeight(compact, dense)
    if compact then return ScaledHeight(COMPACT_OBJECTIVE_HEIGHT, 4) end
    -- the count's thin bar under it still inside the line
    if dense then return math.max(ScaledHeight(DENSE_OBJECTIVE_HEIGHT, 7), Col(10) + 4) end
    return ScaledHeight(OBJECTIVE_HEIGHT, 9)
end

-- ============================================================================
-- Helper Functions
-- ============================================================================

-- Distance text and colour. These lived as thin wrappers in a Tracker\
-- folder next to this file, together with older copies of half the functions
-- below - copies this file silently replaced, because it loads last. One
-- definition each, here, is what the tracker actually runs.
QM.Tracker = QM.Tracker or {}
local function FormatDistance(yards, compact)
    if not yards then return "" end
    return QM:FormatDistance(yards, compact)
end
local function DistanceColor(yards)
    return QM:GetDistanceColor(yards)
end
function QM.Tracker:FormatDistanceCompact(yards) return FormatDistance(yards, true) end
function QM.Tracker:FormatDistanceFull(yards) return FormatDistance(yards, false) end
function QM.Tracker:GetDistanceColor(yards) return DistanceColor(yards) end

-- Cut to `limit` characters, not bytes: a byte cut splits umlauts, Cyrillic
-- and CJK in half and prints garbage.
-- Longer than `maxChars` characters: the first maxChars - 3 plus "...".
local function Utf8Truncate(text, maxChars)
    if type(text) ~= "string" then return text end
    local starts = {}
    for pos in text:gmatch("()[^\128-\191]") do
        starts[#starts + 1] = pos
        if #starts > maxChars then break end
    end
    if #starts <= maxChars then return text end
    return text:sub(1, starts[maxChars - 2] - 1) .. "..."
end
QM.Utf8Truncate = Utf8Truncate

-- +/- for collapsing, and the check mark
local TEX_EXPAND = QM.UI.Icon("plus")
local TEX_COLLAPSE = QM.UI.Icon("minus")
local TEX_CHECK = QM.UI.Icon("done")   -- white, tinted green where it is used

-- Get progress color based on completion percentage
-- Not started is grey - nothing is wrong, so nothing is red. Under way warms
-- from amber towards green; done is the design's green.
local function GetProgressColor(current, required)
    if not current or not required or required == 0 then return 0.8, 0.8, 0.8 end
    local pct = current / required
    if pct >= 1 then return 0.35, 0.85, 0.45 end
    if pct <= 0 then return 0.55, 0.56, 0.6 end
    local r1, g1, b1 = 1, 0.72, 0.3
    local r2, g2, b2 = 0.62, 0.9, 0.4
    return r1 + (r2 - r1) * pct, g1 + (g2 - g1) * pct, b1 + (b2 - b1) * pct
end

-- Zone names come from the client (C_Map.GetMapInfo), in its language. A
-- hand-written English table used to sit here, shifted by several places
-- against the real map IDs (1436, Westfall, was listed as "Darkshore"), so
-- zone statistics were filed under the wrong zones.
local function MapName(mapId)
    if not (mapId and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapId)
    return ok and info and info.name or nil
end

-- ============================================================================
-- The tracker window (rebuilt 2026-09-28)
-- ============================================================================
--[[
    One rule runs through this window: its width comes from ONE place - the
    window's own size, which is always set explicitly - and nothing is ever
    measured from a frame that may be hidden.

    The window it replaces read its row width from the scroll area. When the
    tracker was minimised, the scroll area was squeezed to a negative height;
    the client then reports its width as 0, and after restoring every row was
    0 pixels wide - quest titles, headers and objectives were gone, only the
    icons at the left edge still drew.

    Here:
      - InnerWidth() is computed from the window's width, and the content
        frame is given that width explicitly (the guide and route blocks read
        it);
      - every row is anchored to BOTH sides of the content frame, so it
        follows the width by itself, also while the window is being resized;
      - minimising hides the body (info bar + list) as one frame and shrinks
        the window; nothing is squeezed.

    Layout, top to bottom:
        header    book, title, quest count  ...  5 icon buttons
        body
          info bar   XP/h | rested | level time ...        zone
          list       sections > quests > lines (objectives, timer, party,
                     turn-in NPC), then the guide / route block
        resize grip
]]

local UI = QM.UI

local EDGE_DEFAULT = 3      -- window border to header and body
-- ... or more where a design's frame is thick (look key frameInset)
local function Edge() return math.max(EDGE_DEFAULT, UI.Look("frameInset", EDGE_DEFAULT)) end
local GUTTER = 10           -- room on the right of the list for the slim bar
local WHITE = "Interface\\Buttons\\WHITE8x8"

-- The tracker's settings: the profile's own, or - while a design is on - the
-- same with the design's own copy of the layout values on top (Design.lua)
local function Settings()
    if QM.TrackerSettings then return QM:TrackerSettings() or QM.db.profile.tracker end
    return QM.db.profile.tracker
end

-- The session's numbers in the tracker (Settings > Tracker > Info bar "Statistics in the
-- tracker", off since 2.30.0): the chips for XP per hour, rested XP, time on the level,
-- reputation and zone progress, and the fold-out under the bar. Off, they are in the
-- journal (Statistics > Session) and a click on the bar opens it; the bar, the turn-ins
-- and the warnings stay.
local function StatsInTracker() return Settings().sessionStats == true end
QM.TrackerStatsShown = StatsInTracker

-- Whether a quest starts folded while the player has not chosen: the journal layout's other
-- quests (journalFold), and in the plain list every quest but the one the arrow points at
-- (tracker.foldOthers) once the list has more than three. One ready to hand in, a failed one
-- and the arrow's own stay open; with no arrow quest in the log nothing is folded.
-- With tracker.accordion (2.33.0) one quest is open at a time, in every layout and however
-- many quests there are: the one the arrow points at (a left-click puts it there); the
-- rest are folded. A quest the arrow cannot go to is open after its click until the arrow
-- moves to another quest. While the arrow is on something not in the log (the guide's next
-- quest giver), the quest clicked last stays the open one (2.33.1). With no arrow quest in
-- the log and nothing clicked the rules below decide.
local FOLD_FREE = 3
local accordionPick   -- {questId, arrow = the arrow's quest at the click}
local function AccordionFocus()
    if Settings().accordion == false then return nil end
    local wp = QM.currentWaypoint
    local focus = wp and wp.questId
    local pick = accordionPick
    local inLog = focus and QM.activeQuests and QM.activeQuests[focus]
    if pick and (pick.arrow == focus or not inLog) and QM.activeQuests and QM.activeQuests[pick.questId] then
        return pick.questId
    end
    accordionPick = nil
    if focus and QM.activeQuests and QM.activeQuests[focus] then return focus end
    return nil
end
local function FoldedByDefault(quest, variant, total)
    local t = Settings()
    if variant == "hero" then return false end
    local open = AccordionFocus()
    if open then return quest.id ~= open end
    if variant == "next" then return false end
    if variant == "other" then return t.journalFold == true end
    if variant or t.foldOthers ~= true or (total or 0) <= FOLD_FREE then return false end
    local wp = QM.currentWaypoint
    local focus = wp and wp.questId
    if not focus or not (QM.activeQuests and QM.activeQuests[focus]) then return false end
    if quest.id == focus or quest.isComplete or quest.isFailed then return false end
    return true
end

-- "minimal": no window or card surfaces, only the text - with a shadow so it
-- stays readable over the game world.
local function IsMinimal() return Settings().windowStyle == "minimal" end
local function Shadow(...)
    -- Also where the surface is nearly gone: the writing then lies on the
    -- game world itself and needs its edge (report: "I want to see the
    -- wording clearly" with the opacity turned down)
    local t = Settings()
    local clear = (t.alpha or t.bgAlpha or 0.9) < 0.5
    -- Or the player asked for it (Window > "Shadow behind the writing")
    local on = IsMinimal() or UI.Look("textShadow", false) or clear or t.textShadow == true
    local flags = QM:TrackerTextFlags()
    for i = 1, select("#", ...) do
        local fs = select(i, ...)
        if fs and fs.SetShadowOffset then
            fs:SetShadowOffset(on and 1 or 0, on and -1 or 0)
            fs:SetShadowColor(0, 0, 0, on and 0.95 or 0)
        end
        -- The outline (Window > "Outline for the writing"), set on the font
        -- the row has just been given
        if fs and fs.GetFont and fs.SetFont then
            local path, size, current = fs:GetFont()
            if path and size and (current or "") ~= flags then fs:SetFont(path, size, flags) end
        end
    end
end

-- The outline of the tracker's writing: none, thin, thick. One place, so the
-- list, the header, the info bar and the guide block draw it the same.
function QM:TrackerTextFlags()
    local outline = Settings().textOutline
    if outline == "thick" then return "THICKOUTLINE" end
    if outline == "thin" then return "OUTLINE" end
    return ""
end

-- The width rows lay out in: the window's width minus borders and gutter.
local function InnerWidth()
    if not TrackerFrame then return 200 end
    return math.max(120, math.floor((TrackerFrame:GetWidth() or 250) - 2 * Edge() - 2 - GUTTER))
end
QM.TrackerInnerWidth = InnerWidth

local function WindowWidth()
    return TrackerFrame and TrackerFrame:GetWidth() or 250
end

-- ----------------------------------------------------------------------------
-- Backdrop: the skin's panel, the configured opacity, border on or off
-- ----------------------------------------------------------------------------

-- Glass: a rounded surface and hairline from QuestMaster's own frame
-- artwork, a soft shadow beneath. Built once, shown only in that style.
local function WindowArt()
    if TrackerFrame.surface then return end
    -- The surface is swapped by ApplyWindowBackdrop (a design's window_bg);
    -- the hairline and the shadow follow the design's pictures by name
    TrackerFrame.surface = UI.NineSlice(TrackerFrame, UI.Icon("card"), 8, nil, nil, "BACKGROUND", -8)
    TrackerFrame.outline = UI.NineSlice(TrackerFrame, UI.ArtRef("border"), 8, nil, nil, "BORDER", -8)
    local shadow = CreateFrame("Frame", nil, TrackerFrame)
    shadow:SetPoint("TOPLEFT", TrackerFrame, "TOPLEFT", -14, 14)
    shadow:SetPoint("BOTTOMRIGHT", TrackerFrame, "BOTTOMRIGHT", 14, -14)
    shadow:SetFrameLevel(math.max(0, (TrackerFrame:GetFrameLevel() or 1) - 1))
    if shadow.EnableMouse then shadow:EnableMouse(false) end
    TrackerFrame.shadow = shadow
    TrackerFrame.shadowSlice = UI.NineSlice(shadow, UI.ArtRef("shadow"), 28, nil, nil, "BACKGROUND", -8)
end

-- What a design adds to the window, from its own pictures: the frame, the
-- four corners, the header band, the emblem. Only what the design has is
-- drawn; without a design (or without the picture) none of it exists.
local CORNER_NAMES = {"corner_tl", "corner_tr", "corner_bl", "corner_br"}
local CORNER_POINTS = {{"TOPLEFT", -5, 5}, {"TOPRIGHT", 5, 5}, {"BOTTOMLEFT", -5, -5}, {"BOTTOMRIGHT", 5, -5}}

-- The design's inset, applied to the header and the body: the window's
-- content sits this far inside (the thick frame of a design needs room)
local function ApplyInset()
    local f = TrackerFrame
    if not (f and f.header and f.body) then return end
    local e = Edge()
    if f.insetApplied == e then return end
    f.insetApplied = e
    f.header:ClearAllPoints()
    f.header:SetPoint("TOPLEFT", f, "TOPLEFT", e, -e)
    f.header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -e, -e)
    f.body:ClearAllPoints()
    f.body:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -1)
    f.body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
end

-- A frame of pieces (look key frameStyle = "pieces"): four edges that tile
-- and four corners of a fixed size, 12 px of the wood standing out over the
-- window's edge and 20 px of it inside. Textures only - nothing here takes
-- a click.
local FRAME_OUT, FRAME_IN, FRAME_CORNER, FRAME_TILE = 12, 20, 64, 128

local function FrameTexture(f, name)
    f.framePieces = f.framePieces or {}
    local tex = f.framePieces[name]
    if not tex then
        tex = f:CreateTexture(nil, "OVERLAY", nil, 1)
        f.framePieces[name] = tex
    end
    return tex
end

local function WrapTexture(tex, path)
    -- Repeat where the client can: the edge strips are tiled
    if not pcall(tex.SetTexture, tex, path, "REPEAT", "REPEAT") then tex:SetTexture(path) end
end

local function FramePieces(show)
    local f = TrackerFrame
    if not show then
        for _, tex in pairs(f.framePieces or {}) do tex:Hide() end
        return
    end
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    local key = w .. "x" .. h
    local fresh = not f.framePieces
    local top = FrameTexture(f, "top")
    local bottom = FrameTexture(f, "bottom")
    local left = FrameTexture(f, "left")
    local right = FrameTexture(f, "right")
    local c = FRAME_CORNER
    if fresh or f.piecesFor ~= key then
        f.piecesFor = key
        local run = FRAME_OUT + FRAME_IN
        top:ClearAllPoints()
        top:SetPoint("TOPLEFT", f, "TOPLEFT", c - FRAME_OUT, FRAME_OUT)
        top:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -(c - FRAME_OUT), -FRAME_IN)
        bottom:ClearAllPoints()
        bottom:SetPoint("TOPLEFT", f, "BOTTOMLEFT", c - FRAME_OUT, FRAME_IN)
        bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(c - FRAME_OUT), -FRAME_OUT)
        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", f, "TOPLEFT", -FRAME_OUT, -(c - FRAME_OUT))
        left:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", FRAME_IN, c - FRAME_OUT)
        right:ClearAllPoints()
        right:SetPoint("TOPLEFT", f, "TOPRIGHT", -FRAME_IN, -(c - FRAME_OUT))
        right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", FRAME_OUT, c - FRAME_OUT)
        local across = math.max(1, w - 2 * (c - FRAME_OUT)) / FRAME_TILE
        local down = math.max(1, h - 2 * (c - FRAME_OUT)) / FRAME_TILE
        top:SetTexCoord(0, across, 0, 1)
        bottom:SetTexCoord(0, across, 0, 1)
        left:SetTexCoord(0, 1, 0, down)
        right:SetTexCoord(0, 1, 0, down)
    end
    WrapTexture(top, UI.Art("frame_top"))
    WrapTexture(bottom, UI.Art("frame_bottom"))
    WrapTexture(left, UI.Art("frame_left"))
    WrapTexture(right, UI.Art("frame_right"))
    for _, tex in ipairs({top, bottom, left, right}) do tex:Show() end

    -- The corners, each its own picture
    local corners = {
        {"tl", "TOPLEFT", -FRAME_OUT, FRAME_OUT}, {"tr", "TOPRIGHT", FRAME_OUT, FRAME_OUT},
        {"bl", "BOTTOMLEFT", -FRAME_OUT, -FRAME_OUT}, {"br", "BOTTOMRIGHT", FRAME_OUT, -FRAME_OUT},
    }
    for _, spec in ipairs(corners) do
        local tex = FrameTexture(f, spec[1])
        if fresh or not tex.placed then
            tex.placed = true
            tex:SetSize(c, c)
            tex:ClearAllPoints()
            tex:SetPoint(spec[2], f, spec[2], spec[3], spec[4])
        end
        tex:SetTexture(UI.Art("frame_corner_" .. spec[1]))
        tex:Show()
    end
end

-- The ornaments stand out over the frame: a pumpkin, a skull, a lantern, two
-- hands. They are drawn on a frame of their own above everything else in the
-- window (a texture of the window itself would lie under the header), which
-- takes no mouse.  size = the size on screen; the point is the picture's own
-- corner, put at the window's.
--
-- The pumpkin, the skull and the lantern are cut down to their motif when the
-- design's pictures are built (docs\halloween_theme\build_halloween_assets.py:
-- the motif sits at the top left of a canvas of the next power of two);
-- `coord` is the part of the picture that is motif. The sizes are those of
-- the motif on screen: the pumpkin's face about 65 px across, the skull's
-- about 40 (and no lower than the plate's top: its jaw ends above the title),
-- the proportion the mock-up has against a window of this width.
local ORNAMENTS = {
    {art = "orn_pumpkin", w = 140, h = 151, coord = {0, 0.78125, 0, 0.84375}, point = "TOPLEFT",  x = -32, y = 46},
    {art = "orn_skull",   w = 120, h = 120, coord = {0, 0.78125, 0, 0.78125}, point = "TOP",      x = 25,  y = 66},
    {art = "orn_lantern", w = 88,  h = 161, coord = {0, 0.6875, 0, 0.62890625}, point = "TOPRIGHT", x = 54, y = -70},
    {art = "orn_hand_l",  w = 92,  h = 92, point = "BOTTOMLEFT",  x = -38, y = -18},
    {art = "orn_hand_r",  w = 92,  h = 92, point = "BOTTOMRIGHT", x = 38,  y = -18},
}

local function Ornaments(show)
    local f = TrackerFrame
    local layer = f.ornamentLayer
    if not show then
        if layer then layer:Hide() end
        return
    end
    if not layer then
        -- A new frame under a protected one cannot be made in a fight; the
        -- design is only chosen out of combat, and a later pass makes it
        if InCombatLockdown and InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
        layer = CreateFrame("Frame", nil, f)
        layer:SetAllPoints(f)
        layer:SetFrameLevel((f:GetFrameLevel() or 1) + 40)
        if layer.EnableMouse then layer:EnableMouse(false) end
        layer.parts = {}
        for i, spec in ipairs(ORNAMENTS) do
            local tex = layer:CreateTexture(nil, "OVERLAY", nil, i)
            tex:SetSize(spec.w, spec.h)
            tex:SetPoint(spec.point, f, spec.point, spec.x, spec.y)
            layer.parts[i] = tex
        end
        f.ornamentLayer = layer
    end
    for i, spec in ipairs(ORNAMENTS) do
        local path = UI.Art(spec.art)
        layer.parts[i]:SetTexture(path)
        if spec.coord then
            layer.parts[i]:SetTexCoord(spec.coord[1], spec.coord[2], spec.coord[3], spec.coord[4])
        end
        layer.parts[i]:SetShown(path ~= nil)
    end
    layer:Show()
end

-- The title plate, the small line under the title, the room the emblem took
local function HeaderArt(minimal)
    local f = TrackerFrame
    local header = f.header
    local plate = (not minimal) and UI.Art("header_plate") or nil
    -- A design may draw the plate round the title alone (look key headerPlate
    -- = {room to the left, room to the right, height}): the line under the
    -- title then has the space below it, and the buttons stand beside it
    local geo = plate and QM.Stage and QM.Stage:Wanted() and UI.Look("headerPlate", nil) or nil
    local plateH = geo and geo[3] or (header:GetHeight() or 50)
    local cap = 0
    if plate then
        if not header.plateArt then
            header.plateArt = UI.ThreeSlice(header, plate, "BACKGROUND", 0, 0.1875)
        end
        header.plateArt:SetTexture(plate)
        header.plateArt:SetColor(1, 1, 1, 1)
        -- The caps keep the picture's proportion: 96 of 128 pixels
        cap = math.floor(plateH * 0.75)
        header.plateArt:SetCapWidth(cap)
        header.plateArt.mid:ClearAllPoints()
        if geo then
            header.plateArt.mid:SetPoint("TOPLEFT", header, "TOPLEFT", geo[1] + cap, 0)
            header.plateArt.mid:SetPoint("BOTTOMRIGHT", header, "TOPRIGHT", -(geo[2] + cap), -plateH)
        else
            header.plateArt.mid:SetPoint("TOPLEFT", header, "TOPLEFT", cap, 0)
            header.plateArt.mid:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -cap, 0)
        end
        header.plateArt:Show()
    elseif header.plateArt then
        header.plateArt:Hide()
    end

    -- The emblem's room: none in a design with no emblem
    local noEmblem = UI.Look("noEmblem", false)
    f.iconGlow:ClearAllPoints()
    if noEmblem then
        if geo then
            -- a little below the plate's middle: the skull hangs over its top
            f.iconGlow:SetPoint("LEFT", header, "TOPLEFT", geo[1] + cap + 4, -(plateH / 2 + 3))
        else
            f.iconGlow:SetPoint("LEFT", header, "LEFT", plate and math.floor(cap * 0.55) or 8, 0)
        end
        f.iconGlow:SetSize(1, 18)
        header.icon:Hide()
    else
        f.iconGlow:SetPoint("LEFT", header, "LEFT", 4, 0)
        header.icon:Show()
    end

    -- The line under the title (a season, say)
    local key = UI.Look("headerSubtitle", nil)
    header.title:ClearAllPoints()
    if key and not minimal then
        if not header.subtitle then
            header.subtitle = header:CreateFontString(nil, "OVERLAY")
            header.subtitle:SetFont(QM:GetFont(), 8, "")
        end
        header.subtitle:SetFont(QM:GetFont(), UI.Look("subtitleSize", 8), QM:TrackerTextFlags())
        header.subtitle:SetText(L[key] or "")
        local g = DESIGN.gold
        header.subtitle:SetTextColor(g[1], g[2], g[3], 0.9)
        header.subtitle:ClearAllPoints()
        if geo then
            -- centred under the plate, in a line of its own
            header.title:SetPoint("LEFT", f.iconGlow, "RIGHT", 5, 0)
            header.subtitle:SetPoint("TOP", header, "TOP", (geo[1] - geo[2]) / 2, -(plateH + 3))
        else
            header.title:SetPoint("LEFT", f.iconGlow, "RIGHT", 5, 6)
            header.subtitle:SetPoint("TOPLEFT", header.title, "BOTTOMLEFT", 1, -1)
        end
        header.subtitle:Show()
    else
        header.title:SetPoint("LEFT", f.iconGlow, "RIGHT", 5, 0)
        if header.subtitle then header.subtitle:Hide() end
    end

    -- The buttons stay off the plate's ornamented ends
    header.minimize:ClearAllPoints()
    if geo then
        header.minimize:SetPoint("TOPRIGHT", header, "TOPRIGHT", -2, -math.floor((plateH - 18) / 2))
    else
        header.minimize:SetPoint("RIGHT", header, "RIGHT", plate and -math.floor(cap * 0.5) or -2, 0)
    end
end

local function SetHeaderEmblem(f, header, minimal, span)
    -- Crop the painted sky symmetrically at narrow widths. Lower opacity
    -- keeps the title legible where the tool buttons meet the sunset.
    local sky = UI.IsAstral() and not minimal and f.combatLook ~= "roll"
    if sky then
        if not header.dusk then
            header.dusk = header:CreateTexture(nil, "BACKGROUND", nil, 2)
            header.dusk:SetTexture(UI.Icon("track_dusk"))
            header.dusk:SetAllPoints(header)
        end
        local dusk = header.dusk
        local share = math.max(0.55, math.min(1, (span - Edge() * 2) / (header:GetHeight() * 8)))
        local opacity = span < 360 and 0.42 or span < 440 and 0.68 or 1
        if dusk.share ~= share then
            dusk.share = share
            dusk:SetTexCoord((1 - share) / 2, (1 + share) / 2, 0, 1)
        end
        if dusk.opacity ~= opacity then
            dusk.opacity = opacity
            dusk:SetAlpha(opacity)
        end
        if not dusk:IsShown() then dusk:Show() end
    elseif header.dusk and header.dusk:IsShown() then
        header.dusk:Hide()
    end
    if not sky or not UI.AnimationsOn() then UI.TrackerSpark(header, nil) end
    local crest = sky and span >= 300
    local emblem = crest and UI.Icon("classic_crest") or UI.IsAstral() and UI.Icon("classic_seal") or UI.Art("emblem")
    local size = emblem and UI.Look("emblemSize", 24) or 18
    header.icon:SetTexture(emblem or UI.Icon("logo"))
    local width = crest and size * 2 or size
    header.icon:SetSize(width, size)
    f.iconGlow:SetSize(width, size)
end

local function DesignArt(minimal)
    local f = TrackerFrame
    local header = f.header
    if not header then return end

    -- Where a design's frame is thick the content sits further in
    ApplyInset()
    -- The frame in pieces and the ornaments: not in the minimal style, not
    -- while the window is rolled up to its header
    local pieces = (not minimal) and not f.minimized and UI.Look("frameStyle", nil) == "pieces"
        and UI.Art("frame_top") ~= nil
    FramePieces(pieces)
    Ornaments(pieces and UI.Look("ornaments", false) and Settings().ornaments ~= false)

    -- The frame around the whole window
    local framePath = (not minimal) and UI.Art("window_frame") or nil
    if UI.IsAstral() then
        framePath = not minimal and Settings().showBorder ~= false and UI.Icon("track_frame") or nil
    end
    if framePath then
        if not f.frameArt then f.frameArt = UI.NineSlice(f, framePath, 28, nil, nil, "BORDER", 2) end
        local corner = UI.IsAstral() and 20 or 28
        if f.frameArt.corner ~= corner then f.frameArt:SetCorner(corner) end
        f.frameArt:SetTexture(framePath)
        f.frameArt:SetColor(1, 1, 1, 1)
        f.frameArt:Show()
    elseif f.frameArt then
        f.frameArt:Hide()
    end

    -- The corners
    f.cornerArt = f.cornerArt or {}
    for i, name in ipairs(CORNER_NAMES) do
        local path = (not minimal) and UI.Art(name) or nil
        local tex = f.cornerArt[i]
        if path then
            if not tex then
                tex = f:CreateTexture(nil, "OVERLAY", nil, 3)
                tex:SetSize(34, 34)
                local p = CORNER_POINTS[i]
                tex:SetPoint(p[1], f, p[1], p[2], p[3])
                f.cornerArt[i] = tex
            end
            tex:SetTexture(path)
            tex:Show()
        elseif tex then
            tex:Hide()
        end
    end

    -- The band behind the header
    local bandPath = not minimal and not UI.IsAstral() and UI.Art("header_band") or nil
    if bandPath then
        if not header.bandArt then
            header.bandArt = UI.ThreeSlice(header, bandPath, "BACKGROUND", 1)
            header.bandArt.mid:SetPoint("TOPLEFT", header, "TOPLEFT", 12, 0)
            header.bandArt.mid:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -12, 0)
            header.bandArt:SetCapWidth(12)
        end
        header.bandArt:SetTexture(bandPath)
        -- A design may bring the picture's colour into line with its surface
        local tint = UI.Look("headerBandTint", nil)
        if tint then header.bandArt:SetColor(tint[1], tint[2], tint[3], tint[4]) else header.bandArt:SetColor(1, 1, 1, 1) end
        header.bandArt:Show()
    elseif header.bandArt then
        header.bandArt:Hide()
    end

    -- The emblem in place of the logo, and the colours of the rules
    SetHeaderEmblem(f, header, minimal, WindowWidth())
    local rule = UI.Look("headerRule", nil) or {1, 1, 1, 0.07}
    f.accent:SetColorTexture(rule[1], rule[2], rule[3], rule[4])
    local info = f.infoBar
    if info and info.separator then
        local infoRule = UI.Look("infoRule", nil) or {1, 1, 1, 0.05}
        info.separator:SetColorTexture(infoRule[1], infoRule[2], infoRule[3], infoRule[4])
    end
    local ir, ig, ib = UI.Ink()
    if header.countBg then header.countBg:SetColor(ir, ig, ib, 0.08) end
    HeaderArt(minimal)
end

local function HideWindowArt()
    if not TrackerFrame.surface then return end
    TrackerFrame.surface:Hide()
    TrackerFrame.outline:Hide()
    TrackerFrame.shadowSlice:Hide()
    DesignArt(true)
end

local function ApplyWindowBackdrop()
    if not TrackerFrame then return end
    -- Rolled up by the combat rule: the surface stays away until the fight ends
    if TrackerFrame.combatLook == "roll" then HideWindowArt() return end
    local t = Settings()
    local alpha = t.alpha or t.bgAlpha or 0.9
    local border = t.showBorder ~= false
    if TrackerFrame.scrollFade then TrackerFrame.scrollFade:Refresh() end
    if IsMinimal() then
        TrackerFrame:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
        TrackerFrame:SetBackdropColor(0, 0, 0, 0)
        TrackerFrame:SetBackdropBorderColor(0, 0, 0, 0)
        HideWindowArt()
    else
        -- Glass: the square backdrop stays, empty; the rounded surface, its
        -- hairline and the shadow are drawn from the frame artwork
        TrackerFrame:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
        TrackerFrame:SetBackdropColor(0, 0, 0, 0)
        TrackerFrame:SetBackdropBorderColor(0, 0, 0, 0)
        WindowArt()
        -- A design's own surface picture, else the card shape in the
        -- skin's colour (what was always drawn)
        local art = UI.IsAstral() and UI.Icon("classic_hide") or UI.Art("window_bg")
        local want = art or UI.Icon("card")
        if TrackerFrame.surface.path ~= want then
            TrackerFrame.surface:SetTexture(want)
            TrackerFrame.surface:SetCorner(UI.IsAstral() and 16 or (art and 24 or 8))
        end
        if art then
            local tint = UI.Look("artTint", nil)
            if tint then
                TrackerFrame.surface:SetColor(tint[1], tint[2], tint[3], alpha)
            else
                TrackerFrame.surface:SetColor(1, 1, 1, alpha)
            end
        else
            local look = UI.Look("surface", nil)
            if look then
                TrackerFrame.surface:SetColor(look[1], look[2], look[3], alpha)
            else
                local r, g, b = QM:SkinColor("bgDarkest")
                TrackerFrame.surface:SetColor(r * 0.85, g * 0.85, b * 0.85, alpha)
            end
        end
        TrackerFrame.surface:Show()
        local o = UI.Look("outline", nil)
        if o then
            TrackerFrame.outline:SetColor(o[1], o[2], o[3], border and o[4] or 0)
        else
            TrackerFrame.outline:SetColor(1, 1, 1, border and QM:SkinOutline(0.1) or 0)
        end
        TrackerFrame.outline:Show()
        TrackerFrame.shadowSlice:SetColor(0, 0, 0, UI.Look("shadowAlpha", 0.55) * alpha)
        TrackerFrame.shadowSlice:Show()
        DesignArt(false)
    end
    -- The header's switch shows the panel only while the style is glass
    local styleBtn = TrackerFrame.header and TrackerFrame.header.styleBtn
    if styleBtn and styleBtn.panel then
        for _, part in ipairs(styleBtn.panel) do part:SetShown(not IsMinimal()) end
    end
end

-- ----------------------------------------------------------------------------
-- Row pools
-- ----------------------------------------------------------------------------

local pools = {header = {}, quest = {}, line = {}, para = {}}
-- The old names, still used by the theme and distance code
questFramePool, objectiveFramePool, zoneHeaderPool = pools.quest, pools.line, pools.header
-- the quest rows, for Modules\TrackerExtras.lua (fading their buttons). Its own
-- name: QM:TrackerQuestRows (below) is a method and took the old one over, so
-- the fading got a function and failed every frame (2.29.0, TBC Anniversary)
QM.TrackerQuestPool = pools.quest

local function Acquire(kind, create)
    local pool = pools[kind]
    for _, f in ipairs(pool) do
        if not f.inUse then
            f.inUse = true
            return f
        end
    end
    local f = create()
    f.inUse = true
    pool[#pool + 1] = f
    return f
end

local function ReleaseAll()
    for _, pool in pairs(pools) do
        for _, f in ipairs(pool) do
            f.inUse = false
            -- Rows holding a secure item button cannot be hidden in combat
            if not (f:IsProtected() and InCombatLockdown()) then
                f:Hide()
                f:ClearAllPoints()
            end
        end
    end
end

-- 3.21.0: the space between a quest's name and its objectives
local TITLE_GAP = 2

-- Put a row at y (pixels from the top), stretched between the content's two
-- edges with the given insets.
local function Place(f, y, height, left, right)
    local content = TrackerFrame.content
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", content, "TOPLEFT", left or 0, -y)
    f:SetPoint("TOPRIGHT", content, "TOPRIGHT", -(right or 0), -y)
    f:SetHeight(height)
    f.layoutY, f.layoutHeight = y, height
    f:Show()
end

-- ----------------------------------------------------------------------------
-- Drawn chevron: ">" collapsed, "v" open - two short rotated bars
-- ----------------------------------------------------------------------------

local function MakeChevron(parent, anchor)
    local c = {anchor = anchor, owner = parent}
    c.a = parent:CreateTexture(nil, "ARTWORK")
    c.b = parent:CreateTexture(nil, "ARTWORK")
    return c
end

local function SetChevron(c, collapsed, size, r, g, b, a)
    size = size or 7
    -- The classic fold control is a brass square with a plus or minus.
    -- Reset both strokes when switching a pooled row back to another skin.
    if UI.IsAstral() and c.quest then
        -- A quiet gold arrow on each quest. Only group-level folds have
        -- a metal box. Keep the same button and hit area on every skin.
        if not c.arrow then
            c.arrow = c.owner:CreateTexture(nil, "ARTWORK")
            c.arrow:SetTexture(UI.Icon("classic_disclosure"))
            c.arrow:SetPoint("CENTER", c.anchor, "CENTER")
            c.arrow:SetSize(11, 11)
        end
        c.arrow:SetRotation(collapsed and 0 or -math.pi / 2)
        c.arrow:SetVertexColor(1, 0.81, 0.46, a or 0.76)
        c.arrow:Show()
        c.a:Hide()
        c.b:Hide()
        c.collapsed = collapsed
        return
    elseif c.arrow then
        c.arrow:Hide()
        c.a:Show()
        c.b:Show()
    end
    if UI.IsAstral() then
        if not c.box then
            c.box = c.owner:CreateTexture(nil, "ARTWORK", nil, -1)
            c.box:SetPoint("CENTER", c.anchor, "CENTER")
        end
        c.box:SetSize(size + 7, size + 7)
        c.box:SetTexture(UI.Icon("classic_fold"))
        c.box:Show()
        for _, bar in ipairs({c.a, c.b}) do
            bar:ClearAllPoints()
            bar:SetRotation(0)
            bar:SetColorTexture(1, 0.88, 0.56, a or 1)
            bar:SetPoint("CENTER", c.anchor, "CENTER")
        end
        c.a:SetSize(size, 1.5)
        c.b:SetSize(1.5, size)
        c.b:SetShown(collapsed and true or false)
        c.collapsed = collapsed
        return
    elseif c.box then
        c.box:Hide()
        c.b:Show()
    end
    -- No colour given: the window's ink (white on a dark window, brown on parchment)
    if r == nil then r, g, b = UI.Ink() end
    local h = size * 0.35
    for _, bar in ipairs({c.a, c.b}) do
        bar:SetSize(size, 1.5)
        bar:SetColorTexture(r or 1, g or 1, b or 1, a or 0.55)
        bar:ClearAllPoints()
    end
    if collapsed then
        c.a:SetPoint("CENTER", c.anchor, "CENTER", 0, h)
        c.b:SetPoint("CENTER", c.anchor, "CENTER", 0, -h)
    else
        c.a:SetPoint("CENTER", c.anchor, "CENTER", -h, 0)
        c.b:SetPoint("CENTER", c.anchor, "CENTER", h, 0)
    end
    c.a:SetRotation(math.rad(-45))
    c.b:SetRotation(math.rad(45))
    c.collapsed = collapsed
end
-- the stage layout's statistics bar draws one, too (Modules\TrackerStage.lua)
QM.Tracker.MakeChevron, QM.Tracker.SetChevron = MakeChevron, SetChevron

-- ----------------------------------------------------------------------------
-- Flashes: a line lights up when its count goes up, a card when its quest
-- can be handed in. Kept per quest, not per row - rows are pooled and change
-- hands on every update.
-- ----------------------------------------------------------------------------

local FLASH_TIME = 0.9
local lastSeen = {}     -- questId -> {complete = bool, [objIndex] = count}
local flashUntil = {}   -- "questId" or "questId:objIndex" -> when it ends

local function FlashOnUpdate(self)
    local left = (self.flashUntil or 0) - GetTime()
    if left <= 0 or not UI.AnimationsOn() then
        self.flash:Hide()
        self:SetScript("OnUpdate", nil)
        return
    end
    self.flash:SetAlpha(left / FLASH_TIME)
end

local poppedFor = {}   -- key -> the flash it already popped for

-- Returns true once per flash: the moment it began
local function ShowFlash(f, key)
    local untilTime = key and flashUntil[key]
    if untilTime and untilTime > GetTime() then
        if UI.AnimationsOn() then
            f.flashUntil = untilTime
            f.flash:Show()
            f:SetScript("OnUpdate", FlashOnUpdate)
            FlashOnUpdate(f)
        else
            f.flash:Hide()
            f:SetScript("OnUpdate", nil)
        end
        if poppedFor[key] ~= untilTime then
            poppedFor[key] = untilTime
            return true
        end
    else
        if key then
            flashUntil[key] = nil
            poppedFor[key] = nil
        end
        f.flash:Hide()
        f:SetScript("OnUpdate", nil)
    end
    return false
end

local function ObjectiveCount(obj)
    return obj.current or (obj.finished and 1 or 0)
end

-- What changed since the last update. Nothing flashes on the first sight of
-- a quest: after a login, a reload or accepting it.
local function NoteProgress(quest)
    local seen = lastSeen[quest.id]
    local now = GetTime()
    local advanced = false
    if seen then
        if quest.isComplete and not seen.complete then
            flashUntil[tostring(quest.id)] = now + FLASH_TIME
        end
        for i, obj in ipairs(quest.objectives or {}) do
            if seen[i] and ObjectiveCount(obj) > seen[i] then
                advanced = true
                flashUntil[quest.id .. ":" .. i] = now + FLASH_TIME
            end
        end
    else
        seen = {}
        lastSeen[quest.id] = seen
    end
    seen.complete = quest.isComplete and true or false
    for i, obj in ipairs(quest.objectives or {}) do
        seen[i] = ObjectiveCount(obj)
    end
    return advanced
end

-- ----------------------------------------------------------------------------
-- Card: the surface behind one quest and its lines, with a colour stripe
-- ----------------------------------------------------------------------------

pools.card = {}

local CARD_CORNER = 6

local function CreateCardFrame()
    local f = CreateFrame("Frame", nil, TrackerFrame.content)
    f.isCard = true
    -- Rounded, from the frame artwork (cut into nine, any size)
    f.surface = UI.NineSlice(f, UI.ArtRef("quest_panel"), CARD_CORNER, nil, nil, "BACKGROUND", 0)
    f.outline = UI.NineSlice(f, UI.ArtRef("border"), CARD_CORNER, nil, nil, "BORDER", 1)
    f.outline:Hide()
    -- Only a hairline between entries. It belongs to the pooled card, so
    -- expanding objectives moves the rule together with the last line.
    f.rule = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.rule:SetPoint("BOTTOMLEFT", 12, 0)
    f.rule:SetPoint("BOTTOMRIGHT", -8, 0)
    f.rule:SetHeight(1)
    f.rule:SetColorTexture(0.82, 0.63, 0.36, 0.13)
    f.rule:Hide()
    -- The colour bar, inset from the rounded corners
    f.strip = f:CreateTexture(nil, "ARTWORK")
    f.strip:SetWidth(2)
    f.strip:SetPoint("TOPLEFT", 1, -CARD_CORNER)
    f.strip:SetPoint("BOTTOMLEFT", 1, CARD_CORNER)
    -- How far the whole quest is, as a thin line along the card's foot
    f.progress = CreateFrame("StatusBar", nil, f)
    f.progress:SetHeight(2)
    f.progress:SetPoint("BOTTOMLEFT", CARD_CORNER, 1)
    f.progress:SetPoint("BOTTOMRIGHT", -CARD_CORNER, 1)
    f.progress:SetStatusBarTexture(WHITE)
    f.progress:SetMinMaxValues(0, 1)
    -- the track the line runs in: without it a little progress looked like
    -- a stray underline under the level (2.38.0)
    f.progress.track = f.progress:CreateTexture(nil, "BACKGROUND")
    f.progress.track:SetAllPoints()
    f.progress.track:SetColorTexture(1, 1, 1, 0.07)
    f.progress:Hide()
    f.flash = UI.NineSlice(f, UI.ArtRef("card"), CARD_CORNER, nil, nil, "BORDER", 0)
    f.flash:Hide()
    -- The selected quest (the arrow's): a wash in the accent behind the card (2.31.0)
    f.selWash = UI.NineSlice(f, UI.ArtRef("card"), CARD_CORNER, nil, nil, "BACKGROUND", 1)
    f.selWash:Hide()
    return f
end

local hoveredCard   -- the card under the mouse, kept through a repaint

local function PaintCard(card, hover)
    if not card then return end
    if hover then hoveredCard = card elseif hoveredCard == card then hoveredCard = nil end
    -- The tracked quest: a lighter neutral surface (its stripe is gold).
    -- A gold wash read as brown on the dark window.
    local base, lift = UI.Look("cardBase", 0.03), UI.Look("cardLift", 0.03)
    if card.tracked then
        base, lift = UI.Look("cardTrackedBase", 0.065), UI.Look("cardTrackedLift", 0.035)
    end
    -- Minimal: no surface, only a faint one under the mouse
    if IsMinimal() then base, lift = 0, 0.05 end
    local tint = UI.Look("cardTint", nil)
    -- Keep ordinary rows quiet. Only the active destination and completed
    -- quests have an inlay.
    local astral = UI.IsAstral()
    local inlay = astral and not card.variant and not IsMinimal()
        and (card.tracked and "track_focus" or card.ready and "track_ready")
    local path = inlay and UI.Icon(inlay) or UI.Art(astral and "card" or "quest_panel")
    if card.surface.path ~= path then card.surface:SetTexture(path) end
    card.surface:SetCorner(inlay and 9 or CARD_CORNER)
    if inlay then
        card.surface:SetColor(1, 1, 1, hover and 1 or (card.tracked and 0.83 or 0.62))
    elseif tint then
        card.surface:SetColor(tint[1], tint[2], tint[3], hover and (base + lift) or base)
    else
        card.surface:SetColor(1, 1, 1, hover and (base + lift) or base)
    end
    -- The quest the arrow points at: an outline in the accent, and since 2.31.0 a wash
    -- behind it and a wider stripe, so the selected quest is seen at a glance
    local goal = (card.tracked or card.variant == "hero") and not IsMinimal()
    if goal and not UI.IsAstral() then
        local o = UI.Look("cardOutline", nil)
        if o then
            card.outline:SetColor(o[1], o[2], o[3], o[4])
        else
            card.outline:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.75)
        end
        card.outline:Show()
    else
        card.outline:Hide()
    end
    if card.selWash then
        if card.tracked and not UI.IsAstral() then
            local a = UI.Look("cardTrackedWash", 0.11) * (IsMinimal() and 0.7 or 1)
            card.selWash:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], hover and a + 0.04 or a)
            card.selWash:Show()
        else
            card.selWash:Hide()
        end
    end
    if card.strip then card.strip:SetWidth(card.tracked and 3 or 2) end
    -- A design's marker at the goal's left edge
    local markerPath = goal and UI.Art("goal_marker") or nil
    if markerPath then
        if not card.marker then
            card.marker = card:CreateTexture(nil, "OVERLAY", nil, 2)
            card.marker:SetSize(18, 18)
            card.marker:SetPoint("LEFT", card, "LEFT", -7, 0)
        end
        card.marker:SetTexture(markerPath)
        card.marker:Show()
    elseif card.marker then
        card.marker:Hide()
    end
    -- A design's plate behind the current goal
    local platePath = goal and UI.Art("goal_plate") or nil
    if platePath then
        if not card.plate then card.plate = UI.NineSlice(card, platePath, 20, nil, nil, "BACKGROUND", 1) end
        card.plate:SetTexture(platePath)
        card.plate:SetColor(1, 1, 1, UI.Look("goalPlateAlpha", 1))
        card.plate:Show()
    elseif card.plate then
        card.plate:Hide()
    end
    -- The collapse arrow only where it is needed: on hover, or on a quest
    -- that is collapsed (so it can be opened again)
    -- (Settings > Tracker "fade the fold buttons" dims it further while the mouse is
    -- away: Modules\TrackerExtras.lua multiplies its fade with this)
    local row = card.row
    if row and row.collapseBtn then
        row.chevronAlpha = (hover or row.collapsed) and 1 or 0
        local extras = QM.TrackerExtras
        local fade = (extras and Settings().fadeFoldButtons and extras.alpha) or 1
        row.collapseBtn:SetAlpha(row.chevronAlpha * fade)
    end
    -- 3.21.0: the focus button like the fold arrow - there on the quest in focus, else under the mouse
    local focus = row and row.focusBtn
    if focus and focus:IsShown() then
        focus.rest = focus.on and 1 or (hover and 0.55 or 0)
        focus.icon:SetAlpha(focus.rest)
    end
end

-- The card's paint for the row's own buttons in other files (the voice button)
QM.Tracker.PaintCard = PaintCard

-- ----------------------------------------------------------------------------
-- Section header
-- ----------------------------------------------------------------------------

local function CreateSectionHeader()
    -- No filled bar: a small-caps label, a coloured tick, the count, and a
    -- hairline running to the edge.
    local f = CreateFrame("Button", nil, TrackerFrame.content)
    f:EnableMouse(true)
    if f.RegisterForClicks then f:RegisterForClicks("AnyUp") end

    f.collapse = f:CreateFontString(nil, "OVERLAY")
    f.collapse:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.collapse:SetPoint("LEFT", 4, 0)
    f.collapse:SetWidth(10)
    f.collapse:SetText("")
    f.chevron = MakeChevron(f, f.collapse)

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetSize(3, 12)
    f.accent:SetPoint("LEFT", f.collapse, "RIGHT", 4, 0)

    -- A soft wash of the section's colour behind it, fading to the right, so
    -- where a section starts is seen at a glance (2.46.0: the headers were
    -- grey small words and easy to miss). The picture is opaque at its top:
    -- turned to fade from the left edge to the right one.
    f.wash = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    f.wash:SetTexture(UI.Icon("gradient"))
    f.wash:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
    f.wash:SetPoint("TOPLEFT", 2, -1)
    f.wash:SetPoint("BOTTOMRIGHT", -2, 1)

    -- A design's symbol in place of the tick (Header)
    f.icon = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.icon:SetSize(10, 10)
    f.icon:SetPoint("LEFT", f.collapse, "RIGHT", 4, 0)
    f.icon:Hide()

    f.name = f:CreateFontString(nil, "OVERLAY")
    f.name:SetFont(QM:GetFont(), FONT_ZONE, "")
    f.name:SetPoint("LEFT", f.accent, "RIGHT", 6, 0)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)
    f.name:SetTextColor(0.78, 0.79, 0.83)

    f.count = f:CreateFontString(nil, "OVERLAY")
    f.count:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.count:SetPoint("RIGHT", -4, 0)
    f.count:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])

    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetPoint("LEFT", f.name, "RIGHT", 8, 0)
    f.line:SetPoint("RIGHT", f.count, "LEFT", -8, 0)
    UI.SetArt(f.line, "divider")
    f.line:SetVertexColor(1, 1, 1, 0.22)

    local function Toggle(self)
        if not self.key then return end
        local now = GetTime()
        if self.lastToggle and now - self.lastToggle < 0.3 then return end
        self.lastToggle = now
        collapsedZones[self.key] = not collapsedZones[self.key]
        local medal = self.medal and self.medal:IsShown() and self.medal
        local key = self.key
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        QM:UpdateTracker()
        if medal and self.key == key and medal:IsShown() then
            UI.Pop(medal, 1.13)
            UI.TrackerSpark(self, medal)
        end
    end
    f:SetScript("OnClick", Toggle)
    f:SetScript("OnMouseDown", function(self, button) if button == "LeftButton" then Toggle(self) end end)
    f:SetScript("OnEnter", function(self)
        local h = UI.Look("sectionHover", {1, 1, 1})
        self.name:SetTextColor(h[1], h[2], h[3])
        SetChevron(self.chevron, self.chevron.collapsed, 7, h[1], h[2], h[3], 1)
    end)
    f:SetScript("OnLeave", function(self)
        local n = self.nameColor or UI.Look("sectionName", {0.78, 0.79, 0.83})
        local ir, ig, ib = UI.Ink()
        local on = self.band and self.band.shown and UI.Look("sectionBandText", nil)
        if on then n, ir, ig, ib = on, on[1], on[2], on[3] end
        self.name:SetTextColor(n[1], n[2], n[3])
        SetChevron(self.chevron, self.chevron.collapsed, 7, ir, ig, ib)
    end)
    return f
end

-- The strip behind a section's name, where the design has one: it takes the
-- place of the hairline
local function SectionBand(f)
    local path = UI.Look("sectionStyle", nil) == "band" and UI.Art("section_band") or nil
    local classic = UI.IsAstral() and not IsMinimal()
    if classic then
        path = UI.Icon("track_chapter")
        if not f.medal then
            f.medal = f:CreateTexture(nil, "ARTWORK", nil, -1)
            f.medal:SetTexture(UI.Icon("track_medal"))
            f.medal:SetPoint("RIGHT", f, "RIGHT", -3, 0)
        end
    end
    if f.medal then
        local shown = classic and (f.count:GetText() or "") ~= ""
        if shown then
            local size = math.max(21, GetFontSize() + 10)
            f.medal:SetSize(math.max(size, (f.count:GetStringWidth() or 0) + 10), size)
        end
        if not shown or f.medalKey ~= f.key or not UI.AnimationsOn() then UI.TrackerSpark(f, nil) end
        f.medalKey = f.key
        f.medal:SetShown(shown)
        f.count:ClearAllPoints()
        if classic then f.count:SetPoint("CENTER", f.medal, "CENTER")
        else f.count:SetPoint("RIGHT", -4, 0) end
    end
    if path then
        if not f.band then
            f.band = UI.ThreeSlice(f, path, "BACKGROUND", 0)
            f.band.mid:SetPoint("TOPLEFT", f, "TOPLEFT", 10, 0)
            f.band.mid:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 0)
            f.band:SetCapWidth(10)
        end
        f.band:SetTexture(path)
        f.band:SetColor(1, 1, 1, 1)
        f.band:Show()
        f.line:Hide()
        -- Writing on the ribbon: its own colour (the ribbon is dark)
        local on = UI.Look("sectionBandText", nil)
        if on then
            f.name:SetTextColor(on[1], on[2], on[3])
            f.count:SetTextColor(on[1], on[2], on[3], 0.9)
            if f.chevron then SetChevron(f.chevron, f.chevron.collapsed, 7, on[1], on[2], on[3], 0.9) end
        end
    elseif f.band and f.band.shown then
        f.band:Hide()
        f.line:Show()
    end
end

-- ----------------------------------------------------------------------------
-- Quest row
-- ----------------------------------------------------------------------------

-- The tracker's layer. "Normal" sits above the game's windows (the quest
-- log, the macros) and covered them (report: "can the frame strata be
-- pushed back?"); "low" puts it behind them, "background" behind everything.
QM.STRATA = {background = "BACKGROUND", low = "LOW", medium = "MEDIUM", high = "HIGH"}
function QM:TrackerStrata()
    local key = QM.db and QM.db.profile.tracker.strata
    return QM.STRATA[key] or "MEDIUM"
end

-- Applied now; in combat the protected window cannot change layer, so it
-- waits for the end of the fight (PLAYER_REGEN_ENABLED)
function QM:ApplyTrackerStrata()
    if not TrackerFrame then return end
    if InCombatLockdown and InCombatLockdown() and TrackerFrame:IsProtected() then
        self.trackerStrataPending = true
        return
    end
    self.trackerStrataPending = false
    TrackerFrame:SetFrameStrata(self:TrackerStrata())
end

-- A click that opens the quest's details and its map (the game's own quest
-- window): chosen in Settings > Tracker, a modifier click by default so the
-- plain click stays what it was. nil: this click does not.
-- "modifier": instead of setting the waypoint; "plain": besides it.
function QM:ClickOpensQuestLog()
    local mode = QM.db and QM.db.profile.tracker.openQuestLog or "ctrl"
    if mode == "click" then return "plain" end
    if mode == "ctrl" and IsControlKeyDown and IsControlKeyDown() then return "modifier" end
    if mode == "alt" and IsAltKeyDown and IsAltKeyDown() then return "modifier" end
    return nil
end

-- The game's quest window on this quest, with the map beside it. As Questie
-- does it: the modern quest log takes a quest ID; a client with the
-- standalone quest log (or an addon replacing it) gets the entry selected
-- and the window shown. Not in combat: those windows are protected then.
-- What a click does, as the tooltip says it: by the mode of "Open the quest
-- log" (the lines used to be the same whatever it was set to). The idea is
-- Crutchie's (QuestMaster Tweaks). isObjective: the line of an objective.
function QM:ClickHintLines(isObjective)
    local mode = self.db and self.db.profile.tracker.openQuestLog or "ctrl"
    local waypoint = isObjective and L["CLICK_OBJECTIVE_WAYPOINT"] or L["CLICK_SET_WAYPOINT"]
    local lines = {}
    if mode == "click" then
        lines[1] = isObjective and L["CLICK_OBJECTIVE_WAYPOINT_AND_LOG"] or L["CLICK_SET_WAYPOINT_AND_LOG"]
    else
        lines[1] = waypoint
        if mode == "ctrl" then lines[2] = L["CLICK_CTRL_OPEN_LOG"]
        elseif mode == "alt" then lines[2] = L["CLICK_ALT_OPEN_LOG"] end
    end
    lines[#lines + 1] = L["CLICK_LINK_QUEST"]
    lines[#lines + 1] = L["CLICK_MORE_OPTIONS"]
    return lines
end

local function AddClickHints(isObjective)
    GameTooltip:AddLine(" ")
    for _, line in ipairs(QM:ClickHintLines(isObjective)) do
        GameTooltip:AddLine("|cFF888888" .. line .. "|r")
    end
end

-- The map to look at for a quest: where its arrow points, else where the game
-- says its next step is, else our own place for it, else the player's map.
function QM:QuestMapId(questId)
    local wp = self.currentWaypoint
    if wp and wp.questId == questId and type(wp.mapId) == "number" then return wp.mapId end
    if self.BlizzardQuestPoint then
        local point = self:BlizzardQuestPoint(questId)
        if point and type(point.mapId) == "number" then return point.mapId end
    end
    local quest = self.activeQuests and self.activeQuests[questId]
    local places
    if quest and (quest.isComplete == 1 or quest.isComplete == true) then
        places = self.GetQuestTurnInLocations and self:GetQuestTurnInLocations(questId)
    elseif self.GetQuestObjectiveLocationsFixed then
        local byObjective = self:GetQuestObjectiveLocationsFixed(questId)
        if type(byObjective) == "table" then
            for i = 1, 24 do
                if type(byObjective[i]) == "table" and byObjective[i][1] then places = byObjective[i] break end
            end
        end
    end
    if type(places) == "table" and places[1] and type(places[1].mapId) == "number" then
        return places[1].mapId
    end
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, here = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and type(here) == "number" then return here end
    end
    return nil
end

-- The world map, at the quest's map. Not in combat (the map is a protected
-- window then). Tried in turn: the game's OpenWorldMap, showing the frame as
-- a UI panel, showing the frame itself; then the map is pointed at the quest.
-- Says so when none of it opened the map - it used to do nothing, silently.
-- What takes the place of opening a window of the game where the game refuses
-- it (Modules\Gamepad.lua): the quest is the arrow's target and the game's
-- tracked quest, and one line says to open the window with the player's own
-- button. Said once in half a minute.
function QM:PadOpenHint(questId)
    if questId and self.SetWaypointForQuest then pcall(self.SetWaypointForQuest, self, questId, true) end
    local now = GetTime and GetTime() or 0
    if not self.padHintAt or now - self.padHintAt > 30 then
        self.padHintAt = now
        print(L["MSG_PREFIX"] .. " " .. L["PAD_OPEN_HINT"])
        print(L["MSG_PREFIX"] .. " " .. L["PAD_OPEN_HINT2"])
    end
    return false
end

-- Can the map be opened by the game's own C call (C_Map.OpenWorldMap, retail engine: WoW Forever,
-- Mists) instead of the Lua functions that leave it tainted? Classic Era has no such call and no
-- such protection; there the old way stays.
function QM:MapOpensSafely()
    return C_Map ~= nil and type(C_Map.OpenWorldMap) == "function"
end

function QM:ShowQuestOnMap(questId)
    if InCombatLockdown and InCombatLockdown() then
        print(L["MSG_PREFIX"] .. " " .. L["OPEN_LOG_COMBAT"])
        return false
    end
    if QM.Gamepad and not QM.Gamepad.CanOpenWindows() then return self:PadOpenHint(questId) end
    return self:OpenWorldMapTo(questId and self:QuestMapId(questId) or nil)
end

-- The world map, opened on a map (nil: where the game opens it). Shared by
-- the quest menus and the Route Studio; the caller has checked the fight and
-- the controller mode (ShowQuestOnMap above, Studio:ShowOnMap).
function QM:OpenWorldMapTo(mapId)
    if QM.Gamepad and QM.Gamepad.BeginOpen then QM.Gamepad.BeginOpen() end
    local frame = _G.WorldMapFrame
    local function IsOpen() return frame and frame.IsShown and frame:IsShown() or false end
    -- The game's own C call: it opens the map and the map's own handler (WORLD_MAP_OPEN) points it,
    -- so nothing of the map's state is written by QuestMaster. The Lua ways - OpenWorldMap,
    -- WorldMapFrame:SetMapID, QuestMapFrame_OpenToQuestDetails - leave WorldMapFrame.mapID written
    -- by an addon; the map stays tainted until /reload, and the next time it is opened or refreshed
    -- in a fight the game refuses Button:SetPassThroughButtons() on its quest pins and names
    -- QuestMaster (a player: "every minute ... after: Open in quest log"). NaowhForever and the
    -- HandyNotes plugins found and fixed the same; Questie still opens the map the Lua way.
    if QM:MapOpensSafely() then
        pcall(C_Map.OpenWorldMap, mapId)
        return true
    end
    if mapId and type(_G.OpenWorldMap) == "function" then pcall(_G.OpenWorldMap, mapId) end
    if not IsOpen() and frame then
        if type(_G.ShowUIPanel) == "function" then pcall(_G.ShowUIPanel, frame) end
        if not IsOpen() and frame.Show then pcall(frame.Show, frame) end
    end
    -- A method of the map called from our code taints what the map reads
    -- afterwards; in the game's gamepad mode that ended in "action blocked".
    -- The game's own OpenWorldMap above already points the map there.
    local padMode = QM.Gamepad and QM.Gamepad.IsOn()
    if IsOpen() and mapId and frame.SetMapID and not (padMode and type(_G.OpenWorldMap) == "function") then
        pcall(frame.SetMapID, frame, mapId)
    end
    if not IsOpen() then
        print(L["MSG_PREFIX"] .. " " .. L["SHOW_ON_MAP_FAILED"])
        return false
    end
    return true
end

-- Open the quest log on a quest. The modern quest log (the map with its quest
-- panel) takes a quest ID; a client with the standalone quest log (or an addon
-- replacing it) gets the entry selected and the window shown. Not in combat:
-- those windows are protected then. Where neither can be opened the map is
-- shown instead, with a word about it - a click that does nothing and says
-- nothing is what players reported.
function QM:OpenQuestLog(questId)
    if not questId then return false end
    if InCombatLockdown and InCombatLockdown() then
        print(L["MSG_PREFIX"] .. " " .. L["OPEN_LOG_COMBAT"])
        return false
    end
    if QM.Gamepad and not QM.Gamepad.CanOpenWindows() then return self:PadOpenHint(questId) end
    if QM.Gamepad and QM.Gamepad.BeginOpen then QM.Gamepad.BeginOpen() end
    local standalone = _G.QuestLogExFrame or _G.ClassicQuestLog or _G.QuestLogFrame
    local opened = false
    -- The map with its quest panel, opened by the game's own C call, with the quest selected and
    -- tracked through C calls as well: no state of the map written by QuestMaster (see
    -- ShowQuestOnMap). The quest's own details page is opened only where the player asked for it
    -- (Settings > Tracker > "Open the quest's own page"), because that way, Blizzard's
    -- QuestMapFrame_OpenToQuestDetails run from an addon, taints the map.
    local detailsPage = Settings().questDetailsPage == true
    if not standalone and not detailsPage and QM:MapOpensSafely() then
        if C_QuestLog and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, questId) end
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then pcall(C_SuperTrack.SetSuperTrackedQuestID, questId) end
        pcall(C_Map.OpenWorldMap, self:QuestMapId(questId))
        return true
    end
    if _G.QuestMapFrame_OpenToQuestDetails and not standalone then
        local ok = pcall(_G.QuestMapFrame_OpenToQuestDetails, questId)
        local map = _G.WorldMapFrame
        -- The call can return without any window: look
        opened = ok and (not map or not map.IsShown or map:IsShown())
    elseif standalone then
        local index = QL.LogIndexForQuestID and QL.LogIndexForQuestID(questId) or self:FindQuestLogIndex(questId)
        if index and QL.SelectQuestLogEntry then QL.SelectQuestLogEntry(index) end
        if not standalone:IsShown() and _G.ShowUIPanel then pcall(_G.ShowUIPanel, standalone) end
        if _G.QuestLog_UpdateQuestDetails then pcall(_G.QuestLog_UpdateQuestDetails) end
        if _G.QuestLog_Update then pcall(_G.QuestLog_Update) end
        opened = standalone:IsShown() and true or false
    end
    if opened then return true end
    if self:ShowQuestOnMap(questId) then
        print(L["MSG_PREFIX"] .. " " .. L["OPEN_LOG_NONE"])
    end
    return false
end

local function QuestRow_OnClick(self, button)
    local q = self.questData
    if not q then return end
    if button == "RightButton" then
        QM:ShowQuestContextMenu(self)
    elseif IsShiftKeyDown() then
        QM:LinkQuestToChat(q.id)
    else
        local opens = QM:ClickOpensQuestLog()
        if opens == "modifier" then
            QM:OpenQuestLog(q.id)
        else
            -- The quest clicked opens: what the player folded is let go, so that the list's own
            -- rule decides - the quest the arrow goes to is open. One the arrow cannot go to is
            -- opened all the same.
            collapsedQuests[q.id] = nil
            -- One open at a time (2.33.0): what the player opened or folded by hand is let go,
            -- the quest clicked opens and the one before folds
            local accordion = Settings().accordion ~= false
            if accordion then
                for id in pairs(collapsedQuests) do collapsedQuests[id] = nil end
                accordionPick = nil
            end
            QM:SetWaypointForQuest(q.id, true)
            local wp = QM.currentWaypoint
            if accordion and wp and wp.questId == q.id then
                -- the guide may take the arrow on to a quest giver: this one stays open
                -- until the arrow goes to another quest in the log (2.33.1)
                accordionPick = {questId = q.id, arrow = q.id}
            elseif not (wp and wp.questId == q.id) then
                -- the arrow stays where it was (it cannot go to this one): this one is the
                -- open one until the arrow moves
                if accordion then
                    accordionPick = {questId = q.id, arrow = wp and wp.questId}
                else
                    collapsedQuests[q.id] = false
                end
            end
            -- Drawn now, and only for a click: the quest opens and its line "show quest text" (which
            -- belongs to the quest the arrow is on) moves to it. Another arrow target on its own
            -- (the arrow choosing) is still only repainted - rows moving under the mouse made the
            -- next click go astray.
            if QM.UpdateTracker then QM:UpdateTracker() end
            if opens == "plain" then QM:OpenQuestLog(q.id) end
        end
    end
end

-- ----------------------------------------------------------------------------
-- "What to do": one tooltip section for the tracker and the guide
-- ----------------------------------------------------------------------------
-- Built from our own data. SetHyperlink("quest:ID") depends on the client's
-- quest cache and its link format, and often showed no more than the title.

local function EnglishClient()
    local locale = GetLocale and GetLocale() or "enUS"
    return locale == "enUS" or locale == "enGB"
end

-- The database's one-line summary ("Kill 10 Kobold Vermin and return to ..."),
-- on English clients only: it is English, like the database's NPC names.
function QM:QuestSummaryText(questId)
    if not (QM.DB and QM.DB.GetQuest) then return nil end
    if not (EnglishClient() or (QM.DB.IsLocalized and QM.DB:IsLocalized())) then return nil end
    local q = QM.DB:GetQuest(questId)
    local text = q and q.description
    if type(text) == "string" and text ~= "" then return text end
    return nil
end

-- Adds to GameTooltip (already owned): the summary, then the objectives as
-- the quest log has them - the client's language, live counts - or, once
-- finished, whom to hand it in to. focusIndex marks one objective.
function QM:AddQuestTaskLines(questId, focusIndex)
    if not questId then return end
    local summary = self:QuestSummaryText(questId)
    if summary then
        GameTooltip:AddLine(summary, 0.85, 0.85, 0.88, true)
    end
    local quest = self.activeQuests and self.activeQuests[questId]
    if not quest then return end
    if quest.isComplete then
        local who = self:GetTurnInText(questId)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["TOOLTIP_READY"], 0.4, 0.87, 0.47)
        if who then GameTooltip:AddLine("|cFFFFD700" .. L["TURN_IN_TO"] .. "|r " .. who, 1, 1, 1, true) end
    elseif quest.objectives and #quest.objectives > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["TOOLTIP_TO_DO"], 1, 0.82, 0.27)
        for i, obj in ipairs(quest.objectives) do
            local text = obj.text or obj.description or "?"
            local r, g, b = 0.88, 0.88, 0.9
            if obj.finished then
                r, g, b = 0.45, 0.85, 0.5
            elseif i == focusIndex then
                r, g, b = 1, 0.82, 0.27
            end
            GameTooltip:AddLine((obj.finished and "+ " or "- ") .. text, r, g, b, true)
        end
    end
end

local function QuestRow_OnEnter(self)
    local q = self.questData
    if not q then return end
    -- Hidden by the combat rule (alpha only, in a fight): no tooltip either
    if TrackerFrame and TrackerFrame.combatHidden then return end
    if QM.HighlightQuestMarks then QM:HighlightQuestMarks(q.id) end     -- 3.29.0: its marks on the maps lit
    GameTooltip:SetOwner(self, UI.TooltipAnchor(self))
    local lv = q.level and ("  |cFF888888[" .. q.level .. "]|r") or ""
    local shownTitle = (QM.ShownTitle and QM:ShownTitle(q.id, q.title)) or q.title
    local heading = (shownTitle or L["UNKNOWN"]) .. lv
    if QM.WithQuestId then heading = QM:WithQuestId(heading, q.id) or heading end
    GameTooltip:AddLine(heading, 1, 0.82, 0.27, true)
    -- What kind of quest it is, in its colour: the badges' legend (2.38.0)
    if QM.TrackerKindStyle and QM.TrackerKindStyle() == "badge" then
        local kind = QM:QuestKind(q)
        local c = QM.QUEST_KINDS[kind].color
        GameTooltip:AddLine(L["QUEST_KIND_" .. string.upper(kind)], c[1], c[2], c[3])
    end
    -- Names in another language than the client's, and this quest is not in
    -- the database (a new WoW Forever quest, learned from the client): its
    -- words can only come in the client's language
    if QM.DataLocale and QM.DataLocale.OwnNames and QM.DataLocale:OwnNames()
        and QM.DB and QM.DB.GetQuest and not QM.DB:GetQuest(q.id) then
        GameTooltip:AddLine(L["TT_CLIENT_LANGUAGE_ONLY"], 0.55, 0.75, 1, true)
    end
    -- 2.77.2 (Lokir): the game's countdown of a timed quest, as the tracker's line says it
    local countdown = QM.TrackerCountdownText and not q.isFailed
        and QM.TrackerCountdownText(q.id, q.logIndex or q.index)
    if countdown then GameTooltip:AddLine(countdown, 1, 1, 1) end
    QM:AddQuestTaskLines(q.id)
    -- What it gives
    local reward = QM.QuestRewardText and QM:QuestRewardText(q)
    if reward then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L["TT_REWARD"], reward, 1, 1, 1, 1, 1, 1)
    end

    if QM.db.profile.questTimer.enabled and QM.db.profile.questTimer.showInTooltip then
        local duration = QM:GetQuestDuration(q.id)
        if duration then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["TIME_ON_QUEST"], "|cFFFFD700" .. QM:FormatQuestDuration(duration) .. "|r", 1, 1, 1)
        end
    end
    if QM.GetQuestChainInfo then
        local pos, total, prevTitle, nextTitle = QM:GetQuestChainInfo(q.id)
        if pos and total and total > 1 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["QUEST_CHAIN"], string.format("|cFFFFD700%d / %d|r", pos, total), 1, 1, 1)
            if prevTitle then
                GameTooltip:AddLine("|cFF888888" .. L["CHAIN_PREVIOUS"] .. ":|r " .. prevTitle, 0.7, 0.7, 0.7, true)
            end
            if nextTitle then
                GameTooltip:AddLine("|cFF888888" .. L["CHAIN_NEXT"] .. ":|r " .. nextTitle, 0.7, 0.7, 0.7, true)
            end
        end
    end
    local dist = QM:GetNearestObjectiveDistance(q.id)
    if dist and dist < 99999 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("|cFFAAD4FF%s:|r %s", L["DISTANCE_TO_OBJECTIVE"], QM:FormatDistance(dist)))
    end
    local note = QM:GetQuestNote(q.id)
    if note and note ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cFF88CCFF" .. L["NOTE"] .. "|r")
        GameTooltip:AddLine("|cFFFFFFFF" .. note .. "|r", 1, 1, 1, true)
    end
    AddClickHints(false)
    GameTooltip:Show()
end

local itemButtonCounter = 0

local function CreateQuestRow()
    local f = CreateFrame("Button", nil, TrackerFrame.content)
    f.qmTrackerRow = true
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", QuestRow_OnClick)
    -- Hover lights the whole card, not just this line
    f:SetScript("OnEnter", function(self)
        PaintCard(self.card, true)
        QuestRow_OnEnter(self)
    end)
    f:SetScript("OnLeave", function(self)
        PaintCard(self.card, false)
        GameTooltip:Hide()
        if QM.ClearQuestMarks then QM:ClearQuestMarks() end
    end)

    f.highlight = f:CreateTexture(nil, "HIGHLIGHT")
    f.highlight:SetAllPoints()
    f.highlight:SetColorTexture(1, 1, 1, 0)

    -- The quest the arrow points to: a gold bar and a faint wash
    f.selectedGlow = f:CreateTexture(nil, "BACKGROUND")
    f.selectedGlow:SetAllPoints()
    f.selectedGlow:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.07)
    f.selectedGlow:Hide()
    f.selectedBar = f:CreateTexture(nil, "ARTWORK")
    f.selectedBar:SetWidth(2)
    f.selectedBar:SetPoint("TOPLEFT", 0, 0)
    f.selectedBar:SetPoint("BOTTOMLEFT", 0, 0)
    f.selectedBar:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.9)
    f.selectedBar:Hide()

    -- Focus on this quest (2.63.0, as Questie's tracker has it)
    f.focusBtn = CreateFrame("Button", nil, f)
    f.focusBtn:RegisterForClicks("LeftButtonUp")
    f.focusBtn.icon = f.focusBtn:CreateTexture(nil, "ARTWORK")
    f.focusBtn.icon:SetAllPoints()
    f.focusBtn:Hide()
    f.focusBtn:SetScript("OnEnter", function(self)
        PaintCard(self:GetParent().card, true)
        self.icon:SetAlpha(1)
        GameTooltip:SetOwner(self, UI.TooltipAnchor(self))
        local qid = self:GetParent().questId
        GameTooltip:AddLine(L[(qid and QM:FocusedQuest() == qid) and "UNFOCUS_QUEST" or "FOCUS_QUEST"], 1, 1, 1)
        GameTooltip:AddLine(L["FOCUS_QUEST_TIP"], 0.75, 0.75, 0.78, true)
        GameTooltip:Show()
    end)
    f.focusBtn:SetScript("OnLeave", function(self)
        local row = self:GetParent()
        PaintCard(row.card, row.IsMouseOver and row:IsMouseOver() or false)
        self.icon:SetAlpha(self.rest or 1)
        GameTooltip:Hide()
    end)
    f.focusBtn:SetScript("OnClick", function(self)
        local qid = self:GetParent().questId
        if qid then QM:ToggleFocusQuest(qid) end
    end)

    f.collapseBtn = CreateFrame("Button", nil, f)
    f.collapseBtn:RegisterForClicks("LeftButtonUp")
    f.collapseBtn.chevron = MakeChevron(f.collapseBtn, f.collapseBtn)
    f.collapseBtn.chevron.quest = true
    -- On the arrow the mouse has left the row (WoW says so): the card stays lit, or the
    -- arrow it shows only on hover went away right under the mouse
    f.collapseBtn:SetScript("OnEnter", function(self)
        PaintCard(self:GetParent().card, true)
        SetChevron(self.chevron, self.chevron.collapsed, 6, nil, nil, nil, 1)
    end)
    f.collapseBtn:SetScript("OnLeave", function(self)
        local row = self:GetParent()
        PaintCard(row.card, row.IsMouseOver and row:IsMouseOver() or false)
        SetChevron(self.chevron, self.chevron.collapsed, 6)
    end)
    f.collapseBtn:SetScript("OnClick", function(self)
        local qid = self:GetParent().questId
        if not qid then return end
        local state = collapsedQuests[qid]
        -- In the journal layout the other quests start folded: nothing was
        -- chosen yet, and a click opens them
        if state == nil and self:GetParent().foldedByDefault then state = true end
        collapsedQuests[qid] = not state
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        QM:UpdateTracker()
    end)

    -- Level badge (a tinted box with the level), or a dot, or a check mark
    f.status = f:CreateTexture(nil, "ARTWORK")
    f.levelText = f:CreateFontString(nil, "OVERLAY")
    f.levelText:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.levelText:SetPoint("CENTER", f.status, "CENTER", 0, 0)
    f.checkIcon = f:CreateTexture(nil, "OVERLAY")
    f.checkIcon:SetPoint("CENTER", f.status, "CENTER", 0, 0)
    UI.SetArt(f.checkIcon, "done")
    UI.IconTint(f.checkIcon, DESIGN.success[1], DESIGN.success[2], DESIGN.success[3])
    f.checkIcon:Hide()
    f.spark = f:CreateTexture(nil, "OVERLAY", nil, 3)
    f.spark:SetTexture(QM.UI.Icon("spark"))
    f.spark:SetSize(30, 30)
    f.spark:SetPoint("CENTER", f.checkIcon, "CENTER", 0, 0)
    f.spark:SetVertexColor(1, 0.92, 0.55)
    f.spark:Hide()

    f.noteIcon = f:CreateTexture(nil, "ARTWORK")
    f.noteIcon:SetTexture(QM.UI.Icon("note"))
    f.noteIcon:SetVertexColor(0.4, 0.7, 1)
    f.noteIcon:Hide()

    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(QM:GetFont(), FONT_QUEST, "")
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.distance = f:CreateFontString(nil, "OVERLAY")
    f.distance:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.distance:SetJustifyH("RIGHT")
    f.distance:SetWordWrap(false)
    f.distChip = UI.ThreeSlice(f, UI.ArtRef("pill"), "BACKGROUND", 1)
    f.distChip:Hide()

    f.turnInIcon = f:CreateTexture(nil, "ARTWORK")
    UI.SetArt(f.turnInIcon, "turnin")
    f.turnInIcon:Hide()

    -- What the journal layout adds (Modules\Design.lua): a ring or symbol
    -- before the title, a second line, the count, the arrow before the
    -- distance. Hidden unless a design asks for them.
    f.rowRing = f:CreateTexture(nil, "ARTWORK", nil, 0)
    f.rowRing:Hide()
    f.rowIcon = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.rowIcon:Hide()
    -- the disc behind the kind's symbol (2.38.0)
    f.kindDisc = f:CreateTexture(nil, "ARTWORK", nil, -1)
    f.kindDisc:Hide()
    f.sub = f:CreateFontString(nil, "OVERLAY")
    f.sub:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)
    f.sub:Hide()
    f.count = f:CreateFontString(nil, "OVERLAY")
    f.count:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.count:SetJustifyH("RIGHT")
    f.count:SetWordWrap(false)
    f.count:Hide()
    f.navGlyph = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.navGlyph:Hide()

    -- Secure button for a usable quest item. A global name each: MoP
    -- Classic's secure templates did not work reliably without one.
    -- 3.12.0: with the items' own bar (Modules\TrackerItemBar.lua) the row holds a plain button
    -- that never shows - a secure one would protect the tracker in a fight again
    itemButtonCounter = itemButtonCounter + 1
    if QM.ItemBar and QM.ItemBar:Active() then
        f.itemButton = CreateFrame("Button", nil, f)
    else
        f.itemButton = CreateFrame("Button", "QuestMasterItemBtn" .. itemButtonCounter, f, "SecureActionButtonTemplate")
    end
    f.itemButton:SetAttribute("type", "item")
    -- The click is taken on release, as it is registered. Modern clients take
    -- a secure button's action on the press by default (ActionButtonUseKey-
    -- Down) and ignored the release: the item could not be used from the
    -- tracker, only from the quest log. Older clients do not know the
    -- attribute and take no notice.
    f.itemButton:SetAttribute("useOnKeyDown", false)
    f.itemButton:RegisterForClicks("AnyUp")
    f.itemButton.bg = f.itemButton:CreateTexture(nil, "BACKGROUND")
    f.itemButton.bg:SetAllPoints()
    f.itemButton.bg:SetColorTexture(0, 0, 0, 0.6)
    f.itemButton.icon = f.itemButton:CreateTexture(nil, "ARTWORK")
    f.itemButton.icon:SetPoint("CENTER")
    f.itemButton.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.itemButton.border = f.itemButton:CreateTexture(nil, "OVERLAY")
    f.itemButton.border:SetAllPoints()
    f.itemButton.border:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0)
    f.itemButton.cooldown = CreateFrame("Cooldown", nil, f.itemButton, "CooldownFrameTemplate")
    f.itemButton.cooldown:SetAllPoints(f.itemButton.icon)
    if f.itemButton.cooldown.SetDrawEdge then f.itemButton.cooldown:SetDrawEdge(false) end
    f.itemButton:SetScript("OnEnter", function(self)
        PaintCard(self:GetParent().card, true)
        self.border:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.25)
        if self.itemLink then
            GameTooltip:SetOwner(self, UI.TooltipAnchor(self))
            GameTooltip:SetHyperlink(self.itemLink)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cFF00FF00" .. L["CLICK_TO_USE_ITEM"] .. "|r")
            GameTooltip:Show()
        end
    end)
    f.itemButton:SetScript("OnLeave", function(self)
        local row = self:GetParent()
        PaintCard(row.card, row.IsMouseOver and row:IsMouseOver() or false)
        self.border:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0)
        GameTooltip:Hide()
    end)
    f.itemButton:Hide()

    return f
end

-- [questId] = distance, as worked out last (the layout's and the walking player's)
local questDistCache = {}  -- [questId] = distance

-- The quest's distance: turn-in for a finished quest, nearest objective else
local function QuestDistance(quest)
    if quest.isComplete then
        local dist = quest.turnInDistance
        if not dist or dist >= 99999 then
            local loc = QM:GetQuestTurnInLocation(quest.id)
            if loc then dist = QM:GetDistanceToPoint(loc.x, loc.y, loc.mapId) end
        end
        return dist
    end
    local dist = quest.objectiveDistance
    if not dist or dist >= 99999 then dist = QM:GetNearestObjectiveDistance(quest.id) end
    return dist
end

local function SetDistanceText(f, dist)
    local t = Settings()
    if dist and dist < 99999 and not (t.hideDistanceWhenClose and dist < 100) then
        local r, g, b = DistanceColor(dist)
        f.distance:SetText(FormatDistance(dist, t.compactNumbers))
        if UI.IsAstral() then
            -- Temper orange and red on leather, retaining the distance cue.
            f.distance:SetTextColor(0.52 + r*0.42, 0.46 + g*0.42, 0.35 + b*0.42)
        else
            f.distance:SetTextColor(UI.Tone(r, g, b))
        end
    else
        f.distance:SetText("")
    end
    -- The same chip behind the distance as in the guide block, sized to the
    -- text every time it changes
    if f.distChip then
        if (f.distance:GetText() or "") ~= "" and f.distance:IsShown() then
            local h = math.max(10, Col(14))
            f.distChip:PlaceRight(f, 1, math.ceil((f.distance:GetStringWidth() or 30) + 12), h)
            local target = QM.currentWaypoint and f.questId and QM.currentWaypoint.questId == f.questId
            if target then
                f.distChip:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.18)
                f.distance:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
            else
                local ir, ig, ib = UI.Ink()
                f.distChip:SetColor(ir, ig, ib, 0.06)
            end
            f.distChip:SetShown(not UI.IsAstral())
        else
            f.distChip:Hide()
        end
    end
end

-- The usable quest item for a row: the quest log's own, else the database's
local function QuestItem(quest)
    local logIndex = quest.logIndex or quest.index
    local link, icon, _, showWhenComplete
    if logIndex then link, icon, _, showWhenComplete = GetQuestLogSpecialItemInfo(logIndex) end
    if not link then
        link, icon = QuestItemFromDatabase(quest.id)
        showWhenComplete = false
    end
    if not link or (quest.isComplete and not showWhenComplete) then return nil end
    local itemID, texture
    if GetItemInfoInstant then
        local ok, id, _, _, _, tex = pcall(GetItemInfoInstant, link)
        if ok then itemID, texture = id, tex end
    end
    itemID = itemID or tonumber(link:match("item:(%d+)"))
    return link, texture or icon, itemID
end
-- 3.12.0: the items' own bar asks the same (Modules\TrackerItemBar.lua)
QM.TrackerQuestItem = QuestItem

-- Fill one quest row. Left: collapse, marker, note; right, from the edge
-- inwards: distance, turn-in "?", item button; the title takes what is left.
-- The card's stripe (and its progress line): green when the quest can be
-- handed in, gold for the quest the arrow points to, else its difficulty.
-- Returns the colour.
local function PaintStrip(card, quest)
    local c
    if quest.isComplete then
        c = {r = DESIGN.success[1], g = DESIGN.success[2], b = DESIGN.success[3]}
    elseif card.tracked then
        c = {r = DESIGN.gold[1], g = DESIGN.gold[2], b = DESIGN.gold[3]}
    elseif Settings().colorByDifficulty == false then
        c = {r = 0.45, g = 0.46, b = 0.5}
    else
        c = QM:GetQuestDifficultyColor(tonumber(quest.level), quest.id)
    end
    -- Retargeting can skip layout, so update visibility here as well as tint.
    card.strip:SetShown(not card.variant and (not UI.IsAstral() or card.tracked))
    card.strip:SetColorTexture(c.r, c.g, c.b, 0.9)
    card.progress:SetStatusBarColor(c.r, c.g, c.b, 0.55)
    return c
end

-- The first objective not yet done, as a line of words and a count
local function FirstOpenObjective(quest)
    for i, obj in ipairs(quest.objectives or {}) do
        if not obj.finished then
            local txt = obj.text or ""
            if obj.current and obj.description and obj.description ~= "" then
                txt = obj.description
            else
                txt = txt:gsub("%s*:%s*%d+/%d+$", ""):gsub("%s*%d+/%d+$", "")
            end
            if QM.ObjectiveDisplayText then txt = QM:ObjectiveDisplayText(quest.id, i, txt) or txt end
            local counted
            if obj.current and obj.required and obj.required > 1 then
                counted = math.min(obj.current, obj.required) .. "/" .. obj.required
            end
            return txt, counted, obj
        end
    end
    return nil
end

-- What kind of thing a quest is about, for the design's own symbols
local function QuestCategory(quest)
    if quest.isComplete then return "cat_talk" end
    local _, _, obj = FirstOpenObjective(quest)
    local kind = obj and obj.type
    if kind == "monster" then return "cat_kill" end
    if kind == "item" then return "cat_collect" end
    if kind == "object" or kind == "event" then return "cat_use" end
    return "cat_explore"
end

-- The kinds of quest as the tracker marks them (2.38.0): a symbol on a disc
-- in a colour of its own, so that a kill quest and a collect quest tell
-- apart at a glance - the drawings (cat_*) were too alike at their size.
-- Escort and talk are kinds of their own now.
QM.QUEST_KINDS = {
    kill    = {glyph = "mark_axe",  color = {0.93, 0.33, 0.28}},
    collect = {glyph = "mark_bag",  color = {0.98, 0.74, 0.25}},
    use     = {glyph = "mark_gear", color = {0.40, 0.68, 1.00}},
    explore = {glyph = "go",        color = {0.30, 0.82, 0.70}},
    talk    = {glyph = "type_talk", color = {0.74, 0.60, 1.00}},
    escort  = {glyph = "party",     color = {1.00, 0.52, 0.78}},
    done    = {glyph = "done",      color = {0.35, 0.85, 0.45}},
}
-- An objective's type (the quest log's) to its kind
QM.OBJECTIVE_KINDS = {monster = "kill", player = "kill", item = "collect", object = "use", spell = "use",
    log = "use", progressbar = "use", event = "explore", reputation = "talk"}

-- An escort: Questie's corrected tag, or the game's own (tag 84)
local escortSeen = {}
local function IsEscort(quest)
    if quest.tag == "escort" then return true end
    local id = quest.id
    if not id then return false end
    if escortSeen[id] ~= nil then return escortSeen[id] end
    local tagId
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, id)
        if ok and type(info) == "table" then tagId = info.tagID end
    elseif GetQuestTagInfo then
        local ok, value = pcall(GetQuestTagInfo, id)
        if ok and type(value) == "number" then tagId = value end
    end
    escortSeen[id] = tagId == 84
    return escortSeen[id]
end

-- "kill", "collect", "use", "explore", "talk", "escort" or "done"
function QM:QuestKind(quest)
    if type(quest) ~= "table" then return "explore" end
    if quest.isComplete then return "done" end
    if IsEscort(quest) then return "escort" end
    if #(quest.objectives or {}) == 0 then return "talk" end
    local _, _, obj = FirstOpenObjective(quest)
    return QM.OBJECTIVE_KINDS[obj and obj.type or ""] or "explore"
end

-- How the kinds are shown: "badge", "art" (the drawings of before) or nil (off)
local function KindStyle()
    local t = Settings()
    if t.categoryIcons == false then return nil end
    return t.categoryStyle == "art" and "art" or "badge"
end
QM.TrackerKindStyle = KindStyle

-- A glyph a little lighter than its kind, so it stands out on the disc
local function GlyphTone(c)
    return c[1] * 0.35 + 0.65, c[2] * 0.35 + 0.65, c[3] * 0.35 + 0.65
end

local function KindIcon(kind, fallback)
    return UI.Icon("badge_" .. kind) or UI.Icon(fallback)
end

-- The badge on a row: the disc, its ring, the symbol. Returns the disc (the anchor).
local function ShowKindBadge(f, kind, size, alpha)
    local k = QM.QUEST_KINDS[kind] or QM.QUEST_KINDS.explore
    local c = k.color
    if UI.IsAstral() then
        -- A single glyph beside the level, without the medallion used on the map.
        f.kindDisc:Hide()
        f.rowRing:Hide()
        f.rowIcon:ClearAllPoints()
        f.rowIcon:SetTexture(UI.Icon("classic_" .. kind) or KindIcon(kind, k.glyph))
        f.rowIcon:SetSize(size, size)
        f.rowIcon:SetVertexColor(1, 1, 1, alpha)
        f.rowIcon:Show()
        f.kindName = kind
        return f.rowIcon
    end
    f.kindDisc:SetTexture(UI.Icon("disc"))
    f.kindDisc:SetVertexColor(c[1], c[2], c[3], 0.32 * alpha)
    f.kindDisc:SetSize(size, size)
    f.kindDisc:Show()
    f.rowRing:SetTexture(UI.Icon("ring"))
    f.rowRing:SetVertexColor(c[1], c[2], c[3], 0.95 * alpha)
    f.rowRing:ClearAllPoints()
    f.rowRing:SetSize(size, size)
    f.rowRing:SetPoint("CENTER", f.kindDisc, "CENTER")
    f.rowRing:Show()
    f.rowIcon:SetTexture(KindIcon(kind, k.glyph))
    local r, g, b = GlyphTone(c)
    f.rowIcon:SetVertexColor(r, g, b, alpha)
    f.rowIcon:ClearAllPoints()
    f.rowIcon:SetSize(math.floor(size * 0.62 + 0.5), math.floor(size * 0.62 + 0.5))
    f.rowIcon:SetPoint("CENTER", f.kindDisc, "CENTER")
    f.rowIcon:Show()
    f.kindName = kind
    return f.kindDisc
end

-- Height of the three kinds of line of the journal layout
local function JournalRowHeight(variant, base)
    local fs = GetFontSize()
    if variant == "hero" then return math.max(base + 20, fs * 4 + 10) end
    if variant == "next" then return math.max(base + 12, fs * 3 + 10) end
    return base
end

local function FillQuestRow(f, quest, collapsed, variant)
    local t = Settings()
    local fs = GetFontSize()
    local compact = t.displayMode == "compact"
    local width = WindowWidth()
    local narrow, veryNarrow = width < 220, width < 190
    local font = QM:GetFont()

    f.questData = quest
    f.questId = quest.id

    local classic = UI.IsAstral() and not variant
    local tracked = QM.currentWaypoint and QM.currentWaypoint.questId == quest.id
    f.selectedGlow:SetShown(tracked and true or false)
    f.selectedBar:SetShown(tracked and true or false)

    -- Left cluster
    f.collapseBtn:ClearAllPoints()
    f.collapseBtn:SetSize(Col(12), Col(12))
    f.collapseBtn:SetPoint("LEFT", f, "LEFT", 4, 0)
    SetChevron(f.collapseBtn.chevron, collapsed, 6)
    local showCollapse = not compact and not veryNarrow
    f.collapseBtn:SetShown(showCollapse)

    f.status:ClearAllPoints()
    if showCollapse then
        f.status:SetPoint("LEFT", f.collapseBtn, "RIGHT", 3, 0)
    else
        f.status:SetPoint("LEFT", f, "LEFT", 4, 0)
    end
    f.checkIcon:SetSize(Col(12), Col(12))
    if quest.isComplete then
        f.status:SetSize(Col(12), Col(12))
        f.status:SetColorTexture(0, 0, 0, 0)
        f.levelText:SetText("")
        f.checkIcon:Show()
    else
        f.checkIcon:Hide()
        local c = QM:GetQuestDifficultyColor(tonumber(quest.level), quest.id)
        if t.colorByDifficulty == false then c = {r = 0.7, g = 0.7, b = 0.72} end
        local showLevel = t.showQuestLevel and quest.level and not veryNarrow
        local badge = showLevel and classic and not narrow and not IsMinimal()
        if badge then f.status:SetTexture(UI.Icon("track_level"))
        else f.status:SetColorTexture(0, 0, 0, 0) end
        if showLevel then
            f.levelText:SetFont(font, math.max(8, fs - 1), "")
            f.levelText:SetText(UI.IsAstral() and not badge and ("[" .. quest.level .. "]") or tostring(quest.level))
            f.levelText:SetTextColor(UI.Tone(c.r, c.g, c.b))
            f.status:SetSize(math.max(Col(12), (f.levelText:GetStringWidth() or 10) + (badge and 10 or 2)),
                badge and math.min(Col(15), fs + 6) or Col(12))
        else
            f.levelText:SetText("")
            f.status:SetSize(1, Col(12))
        end
    end

    -- Match one- and two-digit levels and completed quests. Leave the
    -- narrow layout free to use every pixel for the quest title.
    if classic and t.showQuestLevel and not narrow then
        f.status:SetWidth(math.max(Col(24), (f.levelText:GetStringWidth() or 0) + (IsMinimal() and 2 or 10)))
    end
    local leftAnchor = f.status
    f.noteIcon:ClearAllPoints()
    if QM:HasQuestNote(quest.id) then
        f.noteIcon:SetSize(Col(10), Col(10))
        f.noteIcon:SetPoint("LEFT", f.status, "RIGHT", 3, 0)
        f.noteIcon:Show()
        leftAnchor = f.noteIcon
    else
        f.noteIcon:Hide()
    end

    -- Right cluster
    local rightAnchor, rightPoint, gap = f, "RIGHT", -4
    -- Room taken on the right, from the row's edge: the item button is
    -- anchored to the ROW with this offset. A secure button may only be
    -- anchored to frames - on WoW Forever anchoring it to the distance text
    -- failed ("Cannot anchor protected frames to regions") and stopped the
    -- whole update, arrow and guide included.
    local used = 4
    local showDistance = t.showDistance ~= false and t.distanceDisplay ~= "none" and not veryNarrow
    f.distance:ClearAllPoints()
    f.hasDistance = false
    if showDistance then
        f.distance:SetFont(font, math.max(8, fs - 1), "")
        f.distance:SetWidth(Col(50))
        f.distance:SetPoint("RIGHT", f, "RIGHT", -6, 0)
        f.distance:Show()
        SetDistanceText(f, QuestDistance(quest))
        -- The column is only kept when there is something in it: an empty
        -- one left the item button floating in the middle of the row
        if (f.distance:GetText() or "") ~= "" then
            f.hasDistance = true
            rightAnchor, rightPoint, gap = f.distance, "LEFT", -3
            used = used + Col(50) + 3
        end
    else
        f.distance:Hide()
        f.distChip:Hide()
    end

    -- The arrow before the distance: a design's own (journal layout)
    f.navGlyph:ClearAllPoints()
    f.navGlyph:Hide()
    local glyphStyle = variant and UI.Look("navGlyph", nil)
    if glyphStyle and f.hasDistance and (variant == "hero" or UI.Look("navGlyphRows", false)) then
        local size = variant == "hero" and Col(18) or Col(11)
        UI.SetArt(f.navGlyph, variant == "hero" and "navarrow" or "navigate")
        f.navGlyph:SetSize(size, size)
        UI.IconTint(f.navGlyph, DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        f.navGlyph:SetPoint("RIGHT", f.distChip.left, "LEFT", -3, 0)
        f.navGlyph:Show()
    end

    f.turnInIcon:ClearAllPoints()
    if quest.isComplete and not variant then
        f.turnInIcon:SetSize(Col(12), Col(12))
        UI.IconTint(f.turnInIcon, DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        f.turnInIcon:SetPoint("RIGHT", rightAnchor, rightPoint, gap, 0)
        f.turnInIcon:Show()
        rightAnchor, rightPoint, gap = f.turnInIcon, "LEFT", -3, 0
        used = used + Col(12) + 3
    else
        f.turnInIcon:Hide()
    end
    -- The glyph is room taken at the right, too
    if f.navGlyph:IsShown() then
        used = used + (variant == "hero" and Col(18) or Col(11)) + 3
    end

    -- Item button: protected, so only touched out of combat
    -- (3.12.0: with the items' own bar, never in the row)
    if QM.ItemBar and QM.ItemBar:Active() then
        if f.itemButton:IsShown() then f.itemButton:Hide() end
    elseif not InCombatLockdown() then
        local link, texture, itemID = nil, nil, nil
        if t.showItemButtons ~= false then link, texture, itemID = QuestItem(quest) end
        local b = f.itemButton
        if link then
            -- By the item's ID where there is one, as "/use item:ID" does: the
            -- quest log's link (|cnIQ1:|Hitem:...|h[Name]|h|r on Forever) is
            -- not a name or an ID the "item" action takes
            if itemID then
                b:SetAttribute("type", "macro")
                b:SetAttribute("macrotext", "/use item:" .. itemID)
                b:SetAttribute("item", nil)
            else
                b:SetAttribute("type", "item")
                b:SetAttribute("macrotext", nil)
                b:SetAttribute("item", link)
            end
            b:SetAttribute("useOnKeyDown", false)
            b.itemLink = link
            b:SetSize(Col(18), Col(18))
            b.icon:SetSize(Col(16), Col(16))
            b.icon:SetTexture(texture)
            local getCD = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or _G.GetItemCooldown
            if getCD and itemID then
                local ok, start, duration = pcall(getCD, itemID)
                if ok and start and duration and duration > 0 then
                    b.cooldown:SetCooldown(start, duration)
                elseif b.cooldown.Clear then
                    b.cooldown:Clear()
                end
            end
            b:ClearAllPoints()
            b:SetPoint("RIGHT", f, "RIGHT", -used, 0)
            b:Show()
            -- The first quest item: it can be used from here
            if QM.ShowTip then QM:ShowTip("item", b) end
        else
            b.itemLink = nil
            b:Hide()
        end
    end
    -- VoiceOver's play button (Questie's), before the item button; only outside a fight
    if not InCombatLockdown() then
        local extras = QM.TrackerExtras
        local voice = f.voiceBtn
        if extras and QM.VoiceOverShown and QM:VoiceOverShown(quest.id) then
            voice = voice or extras.VoiceButton(f)
            if voice then
                extras.PaintVoiceButton(voice, quest.id)
                voice:SetSize(Col(14), Col(14))
                voice:ClearAllPoints()
                local itemRoom = f.itemButton:IsShown() and (Col(18) + 4) or 0
                voice:SetPoint("RIGHT", f, "RIGHT", -(used + itemRoom), 0)
                voice:Show()
            end
        elseif voice then
            voice:Hide()
        end
    end
    if f.voiceBtn and f.voiceBtn:IsShown() then
        rightAnchor, rightPoint, gap = f.voiceBtn, "LEFT", -4
    elseif f.itemButton:IsShown() then
        rightAnchor, rightPoint, gap = f.itemButton, "LEFT", -4
    elseif f.navGlyph:IsShown() then
        -- The count (and the title) end before the arrow, not under it
        rightAnchor, rightPoint, gap = f.navGlyph, "LEFT", -4
    end

    -- The focus button, before the voice and the item. Like them only touched out of a
    -- fight: the row holds a secure button and is protected during one.
    if not InCombatLockdown() then
        local btn = f.focusBtn
        if t.focusButton ~= false and not narrow and not quest.isComplete then
            local on = QM.FocusedQuest and QM:FocusedQuest() == quest.id
            btn.icon:SetTexture(UI.Icon(on and "focus_on" or "focus_off"))
            btn.icon:SetVertexColor(on and DESIGN.gold[1] or 0.72, on and DESIGN.gold[2] or 0.72, on and DESIGN.gold[3] or 0.76)
            -- 3.21.0: the quest in focus shows it; the others only under the mouse (PaintCard)
            btn.on = on
            local over = f.IsMouseOver and f:IsMouseOver() or false
            btn.rest = on and 1 or (over and 0.55 or 0)
            btn.icon:SetAlpha(btn.rest)
            btn:SetSize(Col(12), Col(12))
            btn:ClearAllPoints()
            local room = used
            if f.itemButton:IsShown() then room = room + Col(18) + 4 end
            if f.voiceBtn and f.voiceBtn:IsShown() then room = room + Col(14) + 4 end
            btn:SetPoint("RIGHT", f, "RIGHT", -room, 0)
            btn:Show()
        else
            btn:Hide()
        end
    end
    if f.focusBtn:IsShown() then
        rightAnchor, rightPoint, gap = f.focusBtn, "LEFT", -3
    end

    -- Title between the two clusters
    f.title:ClearAllPoints()
    f.title:SetFont(font, veryNarrow and math.max(8, fs - 1) or fs, "")
    f.sub:Hide()
    f.count:Hide()
    f.count:SetJustifyH("RIGHT")
    f.rowRing:Hide()
    f.rowIcon:Hide()
    f.kindDisc:Hide()
    f.kindName = nil
    f.foldedByDefault = false
    if variant then
        -- ---- the journal layout: [symbol] title, a second line, count, chips
        local hero, nextRow = variant == "hero", variant == "next"
        f.foldedByDefault = variant == "other" and Settings().journalFold == true
        -- the old left cluster gives way to the symbol
        f.status:ClearAllPoints()
        f.status:SetSize(1, 1)
        f.levelText:SetText("")
        f.checkIcon:Hide()
        f.spark:Hide()
        f.collapseBtn:SetShown(variant == "other" and not narrow)
        f.collapseBtn:ClearAllPoints()
        f.collapseBtn:SetPoint("LEFT", f, "LEFT", 2, 0)

        local rowWidth = math.max(60, InnerWidth() - 6)
        local iconSize = hero and Col(28) or (nextRow and Col(20) or Col(14))
        local left = (variant == "other" and not narrow) and (Col(12) + 6) or 6
        local style = UI.Look("rowIcon", "ring")
        -- the drawing of what the quest is about, whatever the design's own
        -- symbol is (Settings > Tracker can switch it off)
        if style ~= "category" and Settings().categoryIcons ~= false then style = "category" end
        local top = hero or nextRow

        -- the symbol: a ring (empty, or ticked when done), a plain glyph, or
        -- the design's drawing of what the quest is about
        local badge = style == "category" and KindStyle() == "badge"
        local category = style == "category" and not badge and UI.Art(QuestCategory(quest)) or nil
        local ink = {DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3]}
        local accent = {DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]}
        local tone = (hero or f.questId and QM.currentWaypoint and QM.currentWaypoint.questId == quest.id) and accent or ink
        f.rowRing:ClearAllPoints()
        f.rowIcon:ClearAllPoints()
        if badge then
            local badge = ShowKindBadge(f, QM:QuestKind(quest), iconSize + 4, 1)
            badge:ClearAllPoints()
            badge:SetPoint("LEFT", f, "LEFT", left - 2, 0)
            category = true
        elseif category then
            f.rowIcon:SetTexture(category)
            f.rowIcon:SetVertexColor(1, 1, 1)
            f.rowIcon:SetSize(iconSize, iconSize)
            f.rowIcon:SetPoint("LEFT", f, "LEFT", left, top and 0 or 0)
            f.rowIcon:Show()
            UI.SetArt(f.rowRing, "ring")
            f.rowRing:SetVertexColor(tone[1], tone[2], tone[3], 0.9)
            f.rowRing:SetSize(iconSize + 6, iconSize + 6)
            f.rowRing:SetPoint("CENTER", f.rowIcon, "CENTER")
            f.rowRing:Show()
        elseif style == "glyph" then
            local name = hero and "go" or (quest.isComplete and "turnin" or "objective")
            UI.SetArt(f.rowIcon, name)
            UI.IconTint(f.rowIcon, tone[1], tone[2], tone[3])
            f.rowIcon:SetSize(iconSize, iconSize)
            f.rowIcon:SetPoint("LEFT", f, "LEFT", left, 0)
            f.rowIcon:Show()
        else
            UI.SetArt(f.rowRing, "ring")
            f.rowRing:SetVertexColor(tone[1], tone[2], tone[3], hero and 1 or 0.85)
            f.rowRing:SetSize(iconSize, iconSize)
            f.rowRing:SetPoint("LEFT", f, "LEFT", left, 0)
            f.rowRing:Show()
            if quest.isComplete then
                UI.SetArt(f.rowIcon, "done")
                UI.IconTint(f.rowIcon, DESIGN.success[1], DESIGN.success[2], DESIGN.success[3])
                f.rowIcon:SetSize(iconSize * 0.6, iconSize * 0.6)
                f.rowIcon:SetPoint("CENTER", f.rowRing, "CENTER")
                f.rowIcon:Show()
            end
        end
        local textLeft = left + iconSize + (category and 10 or 8)

        -- a note's mark, after the symbol
        f.noteIcon:ClearAllPoints()
        if QM:HasQuestNote(quest.id) then
            f.noteIcon:SetSize(Col(10), Col(10))
            f.noteIcon:SetPoint("LEFT", f, "LEFT", textLeft, top and 8 or 0)
            f.noteIcon:Show()
            textLeft = textLeft + Col(10) + 3
        end

        -- the count of the objective, in a column of its own (other quests)
        local countText
        local subText, subCount = FirstOpenObjective(quest)
        -- open, the objective lines under it say the count: the name gets the room (2.33.0)
        if variant == "other" and subCount and not quest.isComplete and collapsed then
            local r, g, b = GetProgressColor(tonumber(subCount:match("^(%d+)")), tonumber(subCount:match("/(%d+)$")))
            f.count:ClearAllPoints()
            f.count:SetFont(font, math.max(8, fs - 1), "")
            f.count:SetWidth(Col(34))
            f.count:SetText(subCount)
            f.count:SetTextColor(UI.Tone(0.7, 0.71, 0.75))
            f.count:SetPoint("RIGHT", rightAnchor, rightPoint, gap, 0)
            f.count:Show()
            countText = true
            used = used + Col(34) + 4
        end

        -- the title
        local titleWidth = math.max(30, rowWidth - textLeft - used - 6)
        f.title:SetFont(font, hero and (fs + 4) or (nextRow and (fs + 2) or fs), "")
        f.title:SetWidth(titleWidth)
        f.title:SetWordWrap(false)
        if top then
            f.title:SetPoint("TOPLEFT", f, "TOPLEFT", textLeft, -math.max(4, math.floor((JournalRowHeight(variant, GetQuestHeight(false)) - (fs + 4) * 2 - 4) / 2)))
        else
            f.title:SetPoint("LEFT", f, "LEFT", textLeft, 0)
        end
        -- the second line: what is to be done; where to hand in
        if top then
            local line, counted
            if quest.isComplete then
                local who = QM:GetTurnInText(quest.id)
                line = who and (L["TURN_IN_TO"] .. " " .. who) or L["TURN_IN_RETURN"]
            elseif hero and #(quest.objectives or {}) > 1 then
                -- 2.77.1 (shamus150): several objectives stand together in the lines
                -- under the card - one of them up here looked like a missing one. The
                -- card's second line says how many are done.
                local done = 0
                for _, obj in ipairs(quest.objectives) do
                    if obj.finished then done = done + 1 end
                end
                line = string.format(L["OBJECTIVES_DONE"], done, #quest.objectives)
            else
                line, counted = subText, subCount
            end
            if line then
                if counted then
                    line = line .. "  |cFF" .. string.format("%02X%02X%02X", math.floor(accent[1] * 255 + 0.5),
                        math.floor(accent[2] * 255 + 0.5), math.floor(accent[3] * 255 + 0.5)) .. counted .. "|r"
                end
                f.sub:ClearAllPoints()
                f.sub:SetFont(font, math.max(8, fs - 1), "")
                f.sub:SetWidth(titleWidth)
                f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
                f.sub:SetText(UI.ToneText(line))
                f.sub:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
                f.sub:Show()
            end
        end
    else
        -- The drawing of what the quest is about, before its name
        local kindStyle = KindStyle()
        if kindStyle == "badge" and not compact and not veryNarrow then
            local disc = ShowKindBadge(f, QM:QuestKind(quest), Col(16), tracked and 1 or 0.85)
            disc:ClearAllPoints()
            disc:SetPoint("LEFT", leftAnchor, "RIGHT", 3, 0)
            leftAnchor = disc
        elseif kindStyle == "art" and not compact and not veryNarrow then
            local art = UI.Art(QuestCategory(quest))
            if art then
                f.rowIcon:ClearAllPoints()
                f.rowIcon:SetTexture(art)
                f.rowIcon:SetVertexColor(1, 1, 1, tracked and 1 or 0.7)
                f.rowIcon:SetSize(Col(14), Col(14))
                f.rowIcon:SetPoint("LEFT", leftAnchor, "RIGHT", 4, 0)
                f.rowIcon:Show()
                leftAnchor = f.rowIcon
            end
        end
        -- Folded: the count of what is still open, where the lines would have said it
        if collapsed and not quest.isComplete and not compact and not veryNarrow then
            local _, subCount = FirstOpenObjective(quest)
            if subCount then
                f.count:ClearAllPoints()
                f.count:SetFont(font, math.max(8, fs - 1), "")
                f.count:SetWidth(Col(34))
                f.count:SetText(subCount)
                f.count:SetJustifyH(classic and "CENTER" or "RIGHT")
                if classic then f.count:SetTextColor(0.94, 0.83, 0.62)
                else f.count:SetTextColor(UI.Tone(0.78, 0.79, 0.83)) end
                f.count:SetPoint("RIGHT", rightAnchor, rightPoint, gap, 0)
                f.count:Show()
                rightAnchor, rightPoint, gap = f.count, "LEFT", -4
            end
        end
        f.title:SetPoint("LEFT", leftAnchor, "RIGHT", 4, 0)
        f.title:SetPoint("RIGHT", rightAnchor, rightPoint, gap, 0)
    end

    -- The quest log's title, or QuestMaster's own in the language chosen
    local txt = (QM.QuestDisplayTitle and QM:QuestDisplayTitle(quest.id, quest.title)) or quest.title or L["UNKNOWN"]
    if not veryNarrow then
        if quest.isRaid then
            txt = "|cFFFF4444[" .. L["RAID_TAG"] .. "]|r " .. txt
        elseif quest.isDungeon then
            txt = "|cFF44AAFF[" .. L["DUNGEON_TAG"] .. "]|r " .. txt
        elseif quest.isGroup then
            -- An elite quest from the corrected tags may have no group size
            local size = (type(quest.suggestedGroup) == "number" and quest.suggestedGroup > 1) and quest.suggestedGroup or ""
            txt = "|cFFFFAA44[" .. L["GROUP_TAG"] .. size .. "]|r " .. txt
        elseif quest.isPvP then
            txt = "|cFFE05A5A[PvP]|r " .. txt
        end
        -- Daily, weekly, repeatable
        local repeats = QM.QuestRepeatText and QM:QuestRepeatText(quest.id)
        if repeats and not narrow then txt = txt .. "  |cFF73BFFF" .. repeats .. "|r" end
        -- 2.87.0: a quest only WoW Forever has (Modules\ForeverMark.lua)
        local foreverMark = QM.ForeverMark and QM:ForeverMark(quest.id, math.max(9, fs - 1))
        if type(foreverMark) == "string" then txt = txt .. foreverMark end
        -- 2.69.0: the quest's zone, grey, after the name (Settings > Tracker); the row's order is
        -- not touched. Grouped by zone the headers say it. The name is cut first if the row is short.
        if not narrow and not compact and t.showQuestZone ~= false and not t.groupByZone
            and type(quest.zone) == "string" and quest.zone ~= "" then
            txt = txt .. "  |cFF8C8C96" .. quest.zone .. "|r"
        end
    end
    if not narrow and QM.db.profile.partySync and QM.db.profile.partySync.enabled
        and QM.db.profile.partySync.showPartyIndicator then
        -- those with QuestMaster (the sync), and as many as the game's quest log counts
        -- (2.75.0: members without QuestMaster too)
        local members = QM:IsQuestSharedWithParty(quest.id) and QM:GetPartyMembersWithQuest(quest.id) or nil
        local count = members and #members or 0
        if QM.PartyOnQuestCount then count = math.max(count, QM:PartyOnQuestCount(quest.id, quest.logIndex)) end
        if count > 0 then
            txt = "|cFF44FF44[" .. L["PARTY_SYNC_ICON"] .. count .. "]|r " .. txt
        end
    end
    f.title:SetText(UI.ToneText(txt))
    -- The colour lives in the stripe and the level number; the name too, in its
    -- difficulty's colour, as the older versions had it (2.31.0, Settings > Tracker
    -- "Quest names in the difficulty's colour"); light titles with it off
    local t = Settings()
    if quest.isComplete then
        local c = UI.Look("titleComplete", nil)
        if c then f.title:SetTextColor(c[1], c[2], c[3]) else f.title:SetTextColor(UI.Tone(0.55, 0.92, 0.6)) end
    elseif t.titleByDifficulty ~= false and t.colorByDifficulty ~= false then
        local c = QM:GetQuestDifficultyColor(tonumber(quest.level), quest.id)
        if classic then
            -- Keep the exact difficulty colour on the level. Mix the title
            -- with parchment ink to avoid neon text on dark backgrounds.
            f.title:SetTextColor(0.56 + 0.44*c.r, 0.50 + 0.44*c.g, 0.38 + 0.44*c.b)
        else
            f.title:SetTextColor(UI.Tone(c.r, c.g, c.b))
        end
    else
        local c = UI.Look("titleColor", nil)
        if c then f.title:SetTextColor(c[1], c[2], c[3]) else f.title:SetTextColor(UI.Tone(0.93, 0.93, 0.95)) end
    end
    -- The selection shows on the card now
    f.selectedGlow:Hide()
    f.selectedBar:Hide()
    Shadow(f.title, f.distance, f.levelText)
end

-- ----------------------------------------------------------------------------
-- Line row: an objective, or a line of text (timer, party member, turn-in)
-- ----------------------------------------------------------------------------

-- The objective the arrow points at (2.31.0): a wash behind its line and a mark
-- at its left, so the selected objective is seen like the selected quest
local function PaintLineSelection(f)
    local wp = QM.currentWaypoint
    local obj = f.objectiveData
    local on = obj and f.questId and wp and wp.questId == f.questId and wp.objectiveIndex ~= nil
        and wp.objectiveIndex ~= 0 and wp.objectiveIndex == obj.index and not obj.finished or false
    f.selected = on and true or false
    if f.selBg then
        f.selBg:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], UI.Look("lineSelectedWash", 0.14))
        f.selBg:SetShown(f.selected)
        f.selMark:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.95)
        f.selMark:SetShown(f.selected)
    end
    return f.selected
end

local function LineColour(f)
    if f.selected and f.objectiveData and not f.objectiveData.finished then
        -- the selected objective: as bright as the title
        f.text:SetTextColor(UI.Tone(0.97, 0.95, 0.88))
    elseif f.objectiveData and f.objectiveData.finished then
        f.text:SetTextColor(DESIGN.success[1] * 0.8, DESIGN.success[2] * 0.8, DESIGN.success[3] * 0.8)
    elseif f.objectiveData then
        if UI.IsAstral() then f.text:SetTextColor(0.87, 0.82, 0.72)
        else f.text:SetTextColor(unpack(DESIGN.textGray)) end
    else
        f.text:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])
    end
end

local function CreateLineRow()
    local f = CreateFrame("Button", nil, TrackerFrame.content)
    f.qmTrackerRow = true
    -- The selected objective's wash and mark (PaintLineSelection)
    f.selBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.selBg:SetPoint("TOPLEFT", f, "TOPLEFT", 12, 0)
    f.selBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 0)
    f.selBg:Hide()
    f.selMark = f:CreateTexture(nil, "ARTWORK")
    f.selMark:SetWidth(2)
    f.selMark:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -1)
    f.selMark:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 1)
    f.selMark:Hide()

    -- An empty anchor; the marker (square or check) sits on it
    f.bullet = f:CreateFontString(nil, "OVERLAY")
    f.bullet:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.bullet:SetPoint("LEFT", 20, 0)
    f.bullet:SetWidth(8)
    f.bullet:SetText("")
    f.dot = f:CreateTexture(nil, "ARTWORK")
    f.dot:SetSize(4, 4)
    f.dot:SetPoint("CENTER", f.bullet, "CENTER", 0, 0)
    f.dot:SetColorTexture(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3], 0.9)
    -- the objective's kind (2.38.0): its symbol in its colour, where the dot was
    f.kind = f:CreateTexture(nil, "ARTWORK")
    f.kind:SetPoint("CENTER", f.bullet, "CENTER", 0, 0)
    f.kind:Hide()
    f.check = f:CreateTexture(nil, "ARTWORK")
    f.check:SetPoint("CENTER", f.bullet, "CENTER", 0, 0)
    UI.SetArt(f.check, "done")
    UI.IconTint(f.check, DESIGN.success[1], DESIGN.success[2], DESIGN.success[3])
    f.check:Hide()

    f.flash = f:CreateTexture(nil, "BACKGROUND")
    f.flash:SetAllPoints()
    f.flash:Hide()

    f.progress = f:CreateFontString(nil, "OVERLAY")
    f.progress:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.progress:SetPoint("RIGHT", -4, 0)
    f.progress:SetJustifyH("RIGHT")

    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFont(QM:GetFont(), FONT_OBJECTIVE, "")
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(false)

    -- Progress bar with a visible track, both ends anchored
    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetHeight(2)
    f.bar:SetPoint("BOTTOMLEFT", 20, 1)
    f.bar:SetPoint("BOTTOMRIGHT", -6, 1)
    f.bar:SetStatusBarTexture(WHITE)
    f.bar:SetMinMaxValues(0, 1)
    f.bar.bg = f.bar:CreateTexture(nil, "BACKGROUND")
    f.bar.bg:SetAllPoints()
    f.bar.bg:SetColorTexture(1, 1, 1, 0.12)
    f.bar:Hide()

    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, button)
        -- The line that opens and closes the quest's text
        if self.textQuestId then
            QM:ToggleQuestText(self.textQuestId)
            return
        end
        -- A line of the quest's own (who takes it, what it gives, a timer): a click
        -- there is a click on the quest (2.31.0; it did nothing)
        if not self.objectiveData then
            local row = self.card and self.card.row
            if row and row.questData then QuestRow_OnClick(row, button) end
            return
        end
        if not self.questId then return end
        local quest = QM.activeQuests and QM.activeQuests[self.questId]
        if button == "RightButton" then
            if quest then QM:ShowQuestContextMenu({questData = quest}) end
        elseif IsShiftKeyDown() then
            QM:LinkQuestToChat(self.questId)
        else
            local opens = QM:ClickOpensQuestLog()
            if opens == "modifier" then
                QM:OpenQuestLog(self.questId)
            else
                QM:SetWaypointForObjective(self.questId, self.objectiveData.index, true)
                if opens == "plain" then QM:OpenQuestLog(self.questId) end
            end
        end
    end)
    f:SetScript("OnEnter", function(self)
        PaintCard(self.card, true)
        if self.textQuestId then
            GameTooltip:SetOwner(self, UI.TooltipAnchor(self))
            local open = QM:IsQuestTextShown(self.textQuestId)
            GameTooltip:AddLine(open and L["HIDE_QUEST_TEXT"] or L["SHOW_QUEST_TEXT"], 1, 0.82, 0.27)
            GameTooltip:AddLine(L["QUEST_TEXT_CLICK"], 0.85, 0.85, 0.88, true)
            GameTooltip:Show()
            return
        end
        if self.objectiveData and not self.objectiveData.finished then
            self.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        end
        if self.objectiveData and self.questId then
            local quest = QM.activeQuests and QM.activeQuests[self.questId]
            GameTooltip:SetOwner(self, UI.TooltipAnchor(self))
            GameTooltip:AddLine(quest and quest.title or L["UNKNOWN"], 1, 0.82, 0.27, true)
            QM:AddQuestTaskLines(self.questId, self.objectiveData.index)
            AddClickHints(true)
            GameTooltip:Show()
            if QM.HighlightQuestMarks and not (TrackerFrame and TrackerFrame.combatHidden) then
                QM:HighlightQuestMarks(self.questId, self.objectiveData.index)
            end
        elseif self.card and self.card.row and self.card.row.questData then
            -- a line of the quest's own: the quest's tooltip
            QuestRow_OnEnter(self.card.row)
        end
    end)
    f:SetScript("OnLeave", function(self)
        PaintCard(self.card, false)
        LineColour(self)
        GameTooltip:Hide()
        if QM.ClearQuestMarks then QM:ClearQuestMarks() end
    end)
    return f
end

-- A line of plain text under a quest. Everything an objective may have set
-- on this pooled row is put back first.
-- A paragraph of the quest's own text under its objectives: wrapped, with a
-- thin gold rule at the left. The text has a width of its own, so its height
-- is measured right away (a text between two anchors has none until the next
-- frame, and came out one line high).
local function CreateParagraphRow()
    local f = CreateFrame("Frame", nil, TrackerFrame.content)
    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetWidth(2)
    f.rule:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -2)
    f.rule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 2)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFont(QM:GetFont(), FONT_SMALL, "")
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.text:SetWordWrap(true)
    f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -3)
    return f
end

local function FillParagraph(f, text)
    local size = math.max(8, GetFontSize() - 1)
    f.text:SetFont(QM:GetFont(), size, "")
    f.text:SetWidth(math.max(40, InnerWidth() - 8 - 18 - 8))
    f.text:SetText(UI.ToneText(text))
    f.text:SetTextColor(UI.Tone(0.78, 0.79, 0.84))
    f.rule:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.55)
    Shadow(f.text)
    return math.ceil(f.text:GetStringHeight() or size) + 8
end

local function FillTextLine(f, text)
    f.objectiveData = nil
    f.textQuestId = nil
    f.questId = nil
    f.isReward = nil
    PaintLineSelection(f)
    f.timerQuestId = nil
    f.countdownQuestId = nil
    f.dot:Hide()
    f.kind:Hide()
    f.check:Hide()
    f.progress:Hide()
    f.bar:Hide()
    f.text:SetFont(QM:GetFont(), math.max(8, GetFontSize() - 2), "")
    f.text:ClearAllPoints()
    f.text:SetPoint("LEFT", f.bullet, "RIGHT", 4, 0)
    f.text:SetPoint("RIGHT", f, "RIGHT", -4, 0)
    f.text:SetText(UI.ToneText(text))
    LineColour(f)
    ShowFlash(f, nil)
    Shadow(f.text)
end

local function FillObjectiveLine(f, questId, obj, sharedBar)
    local t = Settings()
    local compact = t.displayMode == "compact"
    local fs = GetFontSize()
    local font = QM:GetFont()

    f.objectiveData = obj
    f.questId = questId
    f.timerQuestId = nil
    f.countdownQuestId = nil
    f.isReward = nil
    PaintLineSelection(f)

    local engraved = UI.IsAstral() and not IsMinimal()
    if f.engraved ~= engraved then
        f.engraved = engraved
        if engraved then
            f.dot:SetTexture(UI.Icon("classic_thumb"))
            f.dot:SetSize(7, 7)
        else
            f.dot:SetColorTexture(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3], 0.9)
            f.dot:SetSize(4, 4)
        end
    end
    f.check:SetSize(Col(10), Col(10))
    f.check:SetShown(obj.finished and true or false)
    f.dot:SetShown(not obj.finished)
    local kind = not obj.finished and KindStyle() == "badge" and QM.OBJECTIVE_KINDS[obj.type or ""]
    if kind then
        local c = QM.QUEST_KINDS[kind].color
        local glyph = engraved and UI.Icon("classic_" .. kind)
        f.kind:SetTexture(glyph or KindIcon(kind, QM.QUEST_KINDS[kind].glyph))
        local size = Col(glyph and 12 or 10)
        f.kind:SetSize(size, size)
        if glyph then f.kind:SetVertexColor(1, 1, 1, 1)
        else f.kind:SetVertexColor(c[1], c[2], c[3], 0.95) end
        f.kind:Show()
        f.dot:Hide()
    else
        f.kind:Hide()
    end

    -- Text without the count: the count has its own column, and the parsed
    -- description handles every client's format ("3/8 Boars", "Boars: 3/8")
    local txt = obj.text or ""
    if obj.current and obj.description and obj.description ~= "" then
        txt = obj.description
    else
        txt = txt:gsub("%s*:%s*%d+/%d+$", ""):gsub("%s*%d+/%d+$", "")
    end
    -- In the language chosen, where QuestMaster knows the objective
    if obj.index and QM.ObjectiveDisplayText then txt = QM:ObjectiveDisplayText(questId, obj.index, txt) or txt end
    if compact then txt = Utf8Truncate(txt, 25) end

    f.text:SetFont(font, math.max(8, fs - 1), "")
    f.progress:SetFont(font, math.max(8, fs - 1), "")
    f.text:SetText(txt)

    -- A count only when there is something to count: "0/1" says nothing a
    -- check mark does not.
    local counted = obj.current and obj.required and obj.required > 1 and t.showProgressText ~= false
    f.text:ClearAllPoints()
    f.text:SetPoint("LEFT", f.bullet, "RIGHT", 4, 0)
    if counted then
        local shown = math.min(obj.current, obj.required)
        f.progress:SetWidth(Col(44))
        f.progress:SetText(shown .. "/" .. obj.required)
        local r, g, b = GetProgressColor(obj.current, obj.required)
        if t.progressStyle == "plain" then r, g, b = 0.8, 0.8, 0.8 end
        if obj.finished or obj.current >= obj.required then r, g, b = 0.35, 0.85, 0.45 end
        f.progress:SetTextColor(UI.Tone(r, g, b))
        f.progress:Show()
        f.text:SetPoint("RIGHT", f.progress, "LEFT", -4, 0)
        if not sharedBar and t.showProgressBar ~= false and not obj.finished and not compact then
            -- Under the count only: a line across every row made a list of
            -- many quests look ruled like paper
            f.bar:ClearAllPoints()
            f.bar:SetPoint("TOPRIGHT", f.progress, "BOTTOMRIGHT", 0, -1)
            -- the count's whole column, not only as wide as "0/3" (2.43.0: too short to read)
            f.bar:SetWidth(Col(40))
            f.bar:SetHeight(3)
            f.bar:SetMinMaxValues(0, obj.required)
            f.bar:SetValue(shown)
            local br, bg, bb = GetProgressColor(shown, obj.required)
            f.bar:SetStatusBarColor(UI.Tone(br, bg, bb, 0.6))
            do
                local ir, ig, ib = UI.Ink()
                f.bar.bg:SetColorTexture(ir, ig, ib, 0.12)
            end
            f.bar:Show()
        else
            f.bar:Hide()
        end
    else
        f.progress:Hide()
        f.bar:Hide()
        f.text:SetPoint("RIGHT", f, "RIGHT", -4, 0)
    end
    LineColour(f)
    f.flash:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.18)
    if ShowFlash(f, questId .. ":" .. (obj.index or 0)) then
        -- The count that just went up pops; the tick when it is done
        UI.Pop(obj.finished and f.check or f.progress, 1.35)
    end
    Shadow(f.text, f.progress)
end

-- ----------------------------------------------------------------------------
-- The window itself
-- ----------------------------------------------------------------------------

-- How visible a header button is. The mouse over the window shows them all;
-- at rest a calm design keeps the settings and the minimise button (the
-- mockups' header) and lets the others wait for the mouse.
-- 3.7.0: the buttons are seen without the mouse over the window (0.35 before: hardly there)
local HEADER_REST_ALPHA = 0.8
local function HeaderAlpha(header, button, over)
    if over then return 1 end
    -- 3.12.2: the player's choice - the header's buttons only with the mouse over the window
    if Settings().headerHover == true then return 0 end
    if UI.Look("headerCalm", false) then
        if button == header.settingsBtn or button == header.minimize
            or button == header.diaryBtn or button == header.storiesBtn then return 0.8 end
        return 0
    end
    return HEADER_REST_ALPHA
end
QM.HEADER_REST_ALPHA = HEADER_REST_ALPHA

local TRACKER_MIN_WIDTH, TRACKER_MIN_HEIGHT = 180, 100

function QM:InitializeTracker()
    local t = Settings()
    local defaultWidth, defaultHeight = 260, 320

    -- 2.31.0: the quest's full text goes back to off once - the tracker shows the
    -- short version (the objectives); Settings > Tracker > "Quest text" brings it back,
    -- the quest's menu opens it for one quest
    local own = QM.db and QM.db.profile and QM.db.profile.tracker
    if own and not own.questTextReset then
        own.showQuestText = false
        own.questTextReset = true
        if QM.db.char then QM.db.char.questTextOpen = nil end
    end
    -- 2.33.0: the rested chip without "+100%" once - its tooltip says it is bonus XP;
    -- Settings > Statistics > "Show +100% Bonus" brings it back
    local rested = QM.db and QM.db.profile and QM.db.profile.restedXP
    if rested and not rested.bonusReset then
        rested.showBonus = false
        rested.bonusReset = true
    end

    TrackerFrame = CreateFrame("Frame", "QuestMasterTrackerFrame", UIParent, "BackdropTemplate")
    TrackerFrame:SetSize(t.width or defaultWidth, t.height or defaultHeight)
    TrackerFrame:SetPoint(t.point or "RIGHT", UIParent, t.point or "RIGHT", t.x or -30, t.y or 50)
    -- 2.79.4 (netguru2k): the profile's place is the only one that counts -
    -- written only when the player moves or sizes the window (AnchorTopLeft
    -- with save), put back after login (QM:RestoreTrackerPlace)
    -- The top edge is the anchor: minimising or a shorter list shrinks the
    -- window upwards, never towards the middle of the screen. After a drag WoW
    -- anchors to whichever point is nearest (often CENTER or RIGHT), so the
    -- position is turned into TOPLEFT here and after every move or resize.
    -- save: the player moved or sized the window - its place goes into the
    -- profile. Without it (the height fitted to the list, minimised) only the
    -- anchor changes: a place something else gave the window while the game
    -- loaded (its own layout file, another addon) was written into the
    -- profile, and after a reload the tracker stood there (2.79.4, netguru2k).
    -- A profile from before TOPLEFT is turned into it once, saved.
    local function AnchorTopLeft(save)
        local left, top, parentTop = TrackerFrame:GetLeft(), TrackerFrame:GetTop(), UIParent:GetTop()
        if not (left and top and parentTop) then return false end
        local scale = UIParent:GetEffectiveScale() / TrackerFrame:GetEffectiveScale()
        local x, y = left, top - parentTop * scale
        TrackerFrame:ClearAllPoints()
        TrackerFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
        local tt = Settings()
        if save or tt.point ~= "TOPLEFT" then tt.point, tt.x, tt.y = "TOPLEFT", x, y end
        return true
    end
    TrackerFrame.AnchorTopLeft = AnchorTopLeft
    -- At login the window often has no position yet (GetLeft is nil until the
    -- first layout pass): then try again a frame later. Without this an old
    -- saved CENTER/RIGHT anchor stayed until the player dragged the window.
    if not AnchorTopLeft() and C_Timer and C_Timer.After then
        C_Timer.After(0, AnchorTopLeft)
    end
    TrackerFrame:SetFrameStrata(QM:TrackerStrata())
    TrackerFrame:SetClampedToScreen(true)
    TrackerFrame:EnableMouse(true)
    TrackerFrame:SetMovable(true)
    if QM.NotUserPlaced then QM.NotUserPlaced(TrackerFrame) end
    TrackerFrame:RegisterForDrag("LeftButton")
    TrackerFrame:SetScript("OnDragStart", function(s)
        if QM.db.profile.lockFrames or not QM:TrackerMayMove() then return end
        s.moving = true
        s:StartMoving()
    end)
    TrackerFrame:SetScript("OnDragStop", function(s)
        s.moving = false
        -- In combat a protected window may neither stop nor be anchored again
        if InCombatLockdown and InCombatLockdown() and s:IsProtected() then return end
        s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end
        AnchorTopLeft(true)
    end)
    ApplyWindowBackdrop()

    -- ---------------------------------------------------------------- header
    -- No bar: title, a count pill, the buttons (dimmed until the mouse is
    -- over the tracker), a hairline - and on it a thin line as long as the
    -- quest log is full.
    local header = CreateFrame("Frame", nil, TrackerFrame)
    header:SetHeight(HeaderHeight())
    header:SetPoint("TOPLEFT", TrackerFrame, "TOPLEFT", Edge(), -Edge())
    header:SetPoint("TOPRIGHT", TrackerFrame, "TOPRIGHT", -Edge(), -Edge())
    TrackerFrame.header = header

    TrackerFrame.accent = header:CreateTexture(nil, "ARTWORK", nil, 1)
    TrackerFrame.accent:SetHeight(1)
    TrackerFrame.accent:SetPoint("BOTTOMLEFT", 0, 0)
    TrackerFrame.accent:SetPoint("BOTTOMRIGHT", 0, 0)
    TrackerFrame.accent:SetColorTexture(1, 1, 1, 0.07)
    TrackerFrame.accentTop = header:CreateTexture(nil, "ARTWORK", nil, 1)
    TrackerFrame.accentTop:SetSize(1, 1)
    TrackerFrame.accentTop:SetPoint("TOPLEFT", 0, 0)
    TrackerFrame.accentTop:SetColorTexture(0, 0, 0, 0)

    header.fill = header:CreateTexture(nil, "ARTWORK", nil, 2)
    header.fill:SetHeight(2)
    header.fill:SetPoint("BOTTOMLEFT", 0, 0)
    header.fill:SetWidth(1)

    TrackerFrame.iconGlow = header:CreateTexture(nil, "ARTWORK", nil, 1)
    TrackerFrame.iconGlow:SetSize(18, 18)
    TrackerFrame.iconGlow:SetPoint("LEFT", 4, 0)
    TrackerFrame.iconGlow:SetColorTexture(0, 0, 0, 0)

    header.icon = header:CreateTexture(nil, "ARTWORK", nil, 2)
    header.icon:SetSize(18, 18)
    header.icon:SetPoint("CENTER", TrackerFrame.iconGlow, "CENTER")
    header.icon:SetTexture(UI.Icon("logo"))

    -- Every FontString gets its font the moment it exists: SetText on one
    -- without a font is an error, and it stopped the whole window before.
    header.title = header:CreateFontString(nil, "OVERLAY")
    header.title:SetFont(QM:GetHeaderFont(), math.max(FONT_HEADER, GetFontSize() + 3), QM:TrackerTextFlags())
    header.title:SetPoint("LEFT", TrackerFrame.iconGlow, "RIGHT", 5, 0)
    header.title:SetWordWrap(false)

    header.count = header:CreateFontString(nil, "OVERLAY")
    header.count:SetFont(QM:GetFont(), math.max(FONT_SMALL, GetFontSize()), QM:TrackerTextFlags())
    header.count:SetPoint("LEFT", header.title, "RIGHT", 10, 0)
    header.count:SetText("0")
    header.countBg = UI.ThreeSlice(header, UI.ArtRef("pill"), "BACKGROUND")
    header.countBg.mid:SetPoint("TOPLEFT", header.count, "TOPLEFT", -1, 4)
    header.countBg.mid:SetPoint("BOTTOMRIGHT", header.count, "BOTTOMRIGHT", 1, -4)
    header.countBg:SetCapWidth(math.max(8, math.max(FONT_SMALL, GetFontSize()) / 2 + 4))
    header.countBg:SetColor(1, 1, 1, 0.08)
    -- What the count and the gold line under the title are (2.46.0: a line
    -- nobody explained). The window is dragged by its header: a drag that
    -- starts here moves it all the same.
    header.countHit = CreateFrame("Button", nil, header)
    header.countHit:SetPoint("TOPLEFT", header.count, "TOPLEFT", -6, 5)
    header.countHit:SetPoint("BOTTOMRIGHT", header.count, "BOTTOMRIGHT", 6, -5)
    header.countHit:RegisterForDrag("LeftButton")
    header.countHit:SetScript("OnDragStart", function()
        local drag = TrackerFrame:GetScript("OnDragStart")
        if drag then drag(TrackerFrame) end
    end)
    header.countHit:SetScript("OnDragStop", function()
        local drop = TrackerFrame:GetScript("OnDragStop")
        if drop then drop(TrackerFrame) end
    end)
    header.countHit:SetScript("OnEnter", function(self)
        local count = header.count
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["QUEST_LOG_TIP_TITLE"], DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        if count.max then
            GameTooltip:AddLine(string.format(L["QUEST_LOG_TIP_FULL"], count.total or 0, count.max), 0.85, 0.85, 0.88, true)
        else
            GameTooltip:AddLine(string.format(L["QUEST_LOG_TIP_COUNT"], count.total or 0), 0.85, 0.85, 0.88, true)
        end
        GameTooltip:Show()
    end)
    header.countHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    header.minimize = UI.HeaderButton(header, function(btn)
        btn.line = UI.Shape(btn, 10, 2)
        btn.line2 = UI.Shape(btn, 2, 10)
        btn.line2:Hide()
    end, L["MINIMIZE"], nil, function() QM:ToggleTrackerMinimized() end)
    header.minimize:SetPoint("RIGHT", -2, 0)

    header.settingsBtn = UI.HeaderButton(header, UI.ArtRef("settings"),
        L["SETTINGS"], nil, function() QM:ToggleSettings() end)
    header.settingsBtn:SetPoint("RIGHT", header.minimize, "LEFT", -1, 0)

    -- The window style, glass or minimal, from the header: a click switches
    -- between the two and the symbol shows which is on - a framed panel with
    -- lines of text (glass), or the lines alone (minimal)
    header.styleBtn = UI.HeaderButton(header, function(btn)
        btn.panel = {
            UI.Shape(btn, 13, 1, 0, 6), UI.Shape(btn, 13, 1, 0, -6),
            UI.Shape(btn, 1, 13, -6, 0), UI.Shape(btn, 1, 13, 6, 0),
        }
        UI.Shape(btn, 7, 1, -0.5, 2)
        UI.Shape(btn, 7, 1, -0.5, -1)
        UI.Shape(btn, 4, 1, -2, -4)
    end, L["WINDOW_STYLE"], function()
        local glass, minimal = L["WINDOW_STYLE_GLASS"], L["WINDOW_STYLE_MINIMAL"]
        if IsMinimal() then return minimal .. "  >  " .. glass end
        return glass .. "  >  " .. minimal
    end, function() QM:ToggleWindowStyle() end)
    header.styleBtn:SetPoint("RIGHT", header.settingsBtn, "LEFT", -1, 0)

    -- View and sort: the order, the list filters and the everyday switches
    header.sortBtn = UI.HeaderButton(header, UI.ArtRef("sort"), L["VIEW_MENU"], function()
        local current = Settings().sortBy or "distance"
        local names = setmetatable({}, {__index = function(_, key) return QM:SortName(key) end})
        return L["SORT_BY"] .. ": " .. (names[current] or current)
    end, function(s) QM:ShowViewMenu(s) end)
    header.sortBtn:SetPoint("RIGHT", header.styleBtn, "LEFT", -1, 0)

    -- The quest journal: my journey, this zone, search, session statistics -
    -- since 2.26.0 the all-in-one window with the statistics and the
    -- achievements (Modules/Hub.lua; Journal:Toggle opens it)
    header.journalBtn = UI.HeaderButton(header, UI.ArtRef("quests"), L["HUB_BUTTON"], L["HUB_BUTTON_DESC"],
        function() if QM.Journal then QM.Journal:Toggle() end end)
    header.journalBtn:SetPoint("RIGHT", header.sortBtn, "LEFT", -1, 0)

    header.turnInBtn = UI.HeaderButton(header, UI.ArtRef("turnin"),
        L["NAVIGATE_TO_TURNIN"], L["NEAREST_COMPLETED_QUEST"], function() QM:NavigateToNearestTurnIn() end)
    header.turnInBtn:SetPoint("RIGHT", header.journalBtn, "LEFT", -1, 0)

    -- 3.7.0: what came new in the header, where it is seen - the diary and the stories heard
    header.diaryBtn = UI.HeaderButton(header, UI.ArtRef("note"), L["DIARY_TITLE"], L["DIARY_BUTTON_DESC"],
        function() QM:OpenDiaryFromTracker() end)
    header.diaryBtn:SetPoint("RIGHT", header.turnInBtn, "LEFT", -1, 0)
    header.storiesBtn = UI.HeaderButton(header, UI.ArtRef("svc_book"), L["HUB_SECTION_STORIES"], L["STORIES_BUTTON_DESC"],
        function() QM:OpenStoriesFromTracker() end)
    header.storiesBtn:SetPoint("RIGHT", header.diaryBtn, "LEFT", -1, 0)

    -- 3.12.2: the side rails folded in and out from here, right of the title (the players: the handles
    -- beside the window were too much; "move them to the right of the QuestMaster text")
    local function RailIcon(side)
        return function(btn)
            btn.panel = {
                UI.Shape(btn, 13, 1, 0, 6), UI.Shape(btn, 13, 1, 0, -6),
                UI.Shape(btn, 1, 13, -6, 0), UI.Shape(btn, 1, 13, 6, 0),
            }
            -- the rail's side filled
            btn.fill = UI.Shape(btn, 4, 11, side == "left" and -4 or 4, 0)
        end
    end
    local function RailTip(side)
        return function()
            local open = QM.Rails and QM.Rails:IsOpen(side)
            return open and L["RAIL_FOLD"] or L["RAIL_UNFOLD"]
        end
    end
    header.railLeftBtn = UI.HeaderButton(header, RailIcon("left"), L["RAIL_LEFT_TOGGLE"], RailTip("left"),
        function() if QM.Rails then QM.Rails:SetOpen("left", not QM.Rails:IsOpen("left")) end end)
    header.railLeftBtn:SetPoint("LEFT", header.count, "RIGHT", 10, 0)
    header.railRightBtn = UI.HeaderButton(header, RailIcon("right"), L["RAIL_RIGHT_TOGGLE"], RailTip("right"),
        function() if QM.Rails then QM.Rails:SetOpen("right", not QM.Rails:IsOpen("right")) end end)
    header.railRightBtn:SetPoint("LEFT", header.railLeftBtn, "RIGHT", 1, 0)

    -- "Navigate" sits in the guide now, beside what it navigates to

    -- 3.21.0: the menus layout's "More" - three dots; the tools the header has no button for
    -- (the diary, the stories, the achievements, the routes, the style, the tour)
    header.moreBtn = UI.HeaderButton(header, function(btn)
        btn.dots = {UI.Shape(btn, 3, 3, -5, 0), UI.Shape(btn, 3, 3, 0, 0), UI.Shape(btn, 3, 3, 5, 0)}
    end, L["HEADER_MORE"], L["HEADER_MORE_DESC"], function(btn)
        if QM.Rails and QM.Rails.ShowMenu then QM.Rails:ShowMenu(btn) end
    end)
    header.moreBtn:SetPoint("RIGHT", header.sortBtn, "LEFT", -1, 0)
    header.moreBtn:Hide()

    header.buttons = {header.storiesBtn, header.diaryBtn, header.turnInBtn, header.journalBtn, header.moreBtn,
        header.sortBtn, header.styleBtn, header.settingsBtn, header.minimize, header.railLeftBtn, header.railRightBtn}

    -- Only there while the windows are locked (see QM:UpdateLockIcon)
    header.lockIcon = header:CreateTexture(nil, "ARTWORK")
    header.lockIcon:SetSize(10, 10)
    header.lockIcon:SetPoint("RIGHT", header.turnInBtn, "LEFT", -4, 0)
    header.lockIcon:SetTexture(UI.Icon("lock"))
    do
        local locked = QM.db.profile.lockFrames and true or false
        local g = DESIGN.gold
        header.lockIcon:SetVertexColor(g[1], g[2], g[3], locked and 0.8 or 0)
        header.lockIcon:SetShown(locked)
    end

    -- ------------------------------------------------------------------ body
    local body = CreateFrame("Frame", nil, TrackerFrame)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -1)
    body:SetPoint("BOTTOMRIGHT", TrackerFrame, "BOTTOMRIGHT", -Edge(), Edge())
    TrackerFrame.body = body

    local info = CreateFrame("Frame", nil, body, "BackdropTemplate")
    info:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    info:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    info:SetHeight(20)
    info:SetBackdrop({bgFile = WHITE})
    info:SetBackdropColor(0, 0, 0, 0)
    info.separator = info:CreateTexture(nil, "ARTWORK")
    info.separator:SetHeight(1)
    info.separator:SetPoint("BOTTOMLEFT", 0, 0)
    info.separator:SetPoint("BOTTOMRIGHT", 0, 0)
    info.separator:SetColorTexture(1, 1, 1, 0.05)
    -- On top: "Level 23  46%" and what the hand-ins would bring, over a slim
    -- bar - the XP so far, the finished quests' XP (green) and the rested
    -- pool (blue). UpdateInfoBar places them.
    info.levelText = info:CreateFontString(nil, "OVERLAY")
    info.levelText:SetWordWrap(false)
    info.readyText = info:CreateFontString(nil, "OVERLAY")
    info.readyText:SetWordWrap(false)
    info.readyText:SetJustifyH("RIGHT")
    info.barBg = info:CreateTexture(nil, "BACKGROUND", nil, 2)
    info.barRested = info:CreateTexture(nil, "BORDER")
    info.barReady = info:CreateTexture(nil, "ARTWORK")
    info.barFill = info:CreateTexture(nil, "ARTWORK", nil, 1)
    info.barHit = CreateFrame("Button", nil, info)
    info.barHit:SetScript("OnEnter", function(self) QM:ShowXPBarTooltip(self) end)
    info.barHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    info.barHit:SetScript("OnClick", function() QM:ToggleInfoDetails() end)
    -- The details toggle: a chevron at the right end of the top line
    info.toggle = CreateFrame("Button", nil, info)
    info.toggle:SetSize(16, 14)
    info.toggle.chevron = MakeChevron(info.toggle, info.toggle)
    info.toggle:SetScript("OnClick", function() QM:ToggleInfoDetails(true) end)
    -- The navigation arrow's line (Settings > Tracker): a small arrow that
    -- turns to the target, the distance, the time and what it is for
    info.nav = {}
    info.nav.arrow = info:CreateTexture(nil, "ARTWORK")
    info.nav.arrow:Hide()
    info.nav.text = info:CreateFontString(nil, "OVERLAY")
    info.nav.text:SetFont(QM:GetFont(), 10, QM:TrackerTextFlags())
    info.nav.text:SetJustifyH("LEFT")
    info.nav.text:SetWordWrap(false)
    info.nav.text:Hide()
    info.toggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["INFO_CLICK_DETAILS"], 1, 1, 1)
        GameTooltip:Show()
    end)
    info.toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- The details: label/value lines, and a link to the journal's session page
    info.lines = {}
    info.panelLine = info:CreateTexture(nil, "ARTWORK")
    info.panelLine:SetHeight(1)
    info.panelLine:SetColorTexture(1, 1, 1, 0.06)
    info.more = CreateFrame("Button", nil, info)
    info.more.text = info.more:CreateFontString(nil, "OVERLAY")
    info.more.text:SetPoint("LEFT", 0, 0)
    info.more:SetScript("OnClick", function() if QM.Journal then QM.Journal:Toggle("session") end end)
    info.more:SetScript("OnEnter", function(self) self.text:SetAlpha(1) end)
    info.more:SetScript("OnLeave", function(self) self.text:SetAlpha(0.75) end)
    -- The zone takes the width it needs on the right; the rest of the line
    -- gets everything left of it and may wrap to a second line.
    info.zoneText = info:CreateFontString(nil, "OVERLAY")
    info.zoneText:SetFont(QM:GetFont(), math.max(FONT_SMALL, GetFontSize()), QM:TrackerTextFlags())
    info.zoneText:SetPoint("RIGHT", -8, 0)
    info.zoneText:SetJustifyH("RIGHT")
    info.zoneText:SetWordWrap(false)
    info.xpText = info:CreateFontString(nil, "OVERLAY")
    info.xpText:SetFont(QM:GetFont(), math.max(FONT_SMALL, GetFontSize()), QM:TrackerTextFlags())
    info.xpText:SetPoint("LEFT", 8, 0)
    info.xpText:SetPoint("RIGHT", info.zoneText, "LEFT", -8, 0)
    info.xpText:SetJustifyH("LEFT")
    info.xpText:SetWordWrap(true)
    if info.xpText.SetMaxLines then info.xpText:SetMaxLines(2) end
    info:EnableMouse(true)
    info:SetScript("OnEnter", function(self) QM:ShowInfoBarTooltip(self) end)
    info:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- A click shows or hides the details (it used to reset XP per hour
    -- without asking; that is a button on the journal's session page now)
    info:SetScript("OnMouseUp", function() QM:ToggleInfoDetails() end)
    TrackerFrame.infoBar = info

    -- No Blizzard template: it draws differently on every client (a blue
    -- strip under the old tracker on WoW Forever). See Modules\UIKit.lua.
    local scroll = CreateFrame("ScrollFrame", nil, body)
    -- Top edge: below the info bar (UpdateInfoBar moves it to the top of the
    -- body when the bar is empty). Both corners from the start, so the list
    -- is never without a size.
    scroll:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 2, -2)
    scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -(GUTTER - 2), 3)
    TrackerFrame.scrollFrame = scroll
    TrackerFrame.content = CreateFrame("Frame", nil, scroll)
    TrackerFrame.content:SetSize(InnerWidth(), 1)
    scroll:SetScrollChild(TrackerFrame.content)
    TrackerFrame.scrollBar = UI.AttachScrollBar(scroll,
        {width = 3, gap = 3, color = {DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]}, fade = true})
    -- The list fades into the window where more lies above or below, instead
    -- of a quest cut off mid-line at the bottom edge. Not in the minimal
    -- style: there is no surface to fade into.
    if UI.AttachScrollFade then
        TrackerFrame.scrollFade = UI.AttachScrollFade(scroll, {height = 18, color = function()
            if IsMinimal() then return 0, 0, 0, 0 end
            -- Over a surface picture a flat fade would show as a band
            if UI.IsAstral() or UI.Art("window_bg") then return 0, 0, 0, 0 end
            local t = Settings()
            local look = UI.Look("surface", nil)
            if look then return look[1], look[2], look[3], math.min(1, (t.alpha or t.bgAlpha or 0.9) + 0.05) end
            return 0.03, 0.035, 0.045, math.min(1, (t.alpha or t.bgAlpha or 0.9) + 0.05)
        end})
    end

    -- --------------------------------------------------------------- resize
    -- Any size from a small minimum up: no upper limit (it was 40% of the
    -- screen's width, at most 700, and 85% of its height). The window stays
    -- on the screen (SetClampedToScreen), so the screen is the only limit.
    TrackerFrame:SetResizable(true)
    -- The upper limit said out loud - the screen (2.43.0): with only the lower one
    -- given, a client may keep the window from growing past the size it has
    local function ScreenSize()
        local w = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 0
        local h = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 0
        return math.max(TRACKER_MIN_WIDTH, math.floor(w or 0)), math.max(TRACKER_MIN_HEIGHT, math.floor(h or 0))
    end
    local maxW, maxH = ScreenSize()
    if TrackerFrame.SetResizeBounds then
        TrackerFrame:SetResizeBounds(TRACKER_MIN_WIDTH, TRACKER_MIN_HEIGHT, maxW, maxH)
    else
        if TrackerFrame.SetMinResize then TrackerFrame:SetMinResize(TRACKER_MIN_WIDTH, TRACKER_MIN_HEIGHT) end
        if TrackerFrame.SetMaxResize then TrackerFrame:SetMaxResize(maxW, maxH) end
    end
    TrackerFrame.resizeMax = {maxW, maxH}

    -- The corner was a 16-pixel symbol at a third of its strength, hard to
    -- find with the mouse, and gone when the window was minimised. Now: a
    -- larger, clearer corner, and the right and bottom edges take hold too -
    -- a few pixels wide along the whole side, lit up under the mouse. A
    -- minimised window is only as high as its content, so there only the
    -- width changes (the right edge and the corner).
    local function StartResize(point)
        if QM.db.profile.lockFrames or not QM:TrackerMayMove() then return end
        TrackerFrame.sizing = true
        TrackerFrame:StartSizing(point)
    end
    local function EndResize()
        if not TrackerFrame.sizing then return end
        if QM:TrackerMayMove() then TrackerFrame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(TrackerFrame) end end
        TrackerFrame.sizing = false
        TrackerFrame.AnchorTopLeft(true)
        local settings = Settings()
        settings.width = TrackerFrame:GetWidth()
        if not TrackerFrame.minimized then settings.height = TrackerFrame:GetHeight() end
        QM:UpdateTracker()
        QM:UpdateInfoBar()
    end

    local GRIP_IDLE, GRIP_LIT = 0.6, 1
    local function Handle(point, width, height)
        local handle = CreateFrame("Button", nil, TrackerFrame)
        handle:SetSize(width, height)
        handle:SetFrameLevel((TrackerFrame:GetFrameLevel() or 1) + 20)
        handle.point = point
        handle:SetScript("OnMouseDown", function(self, button)
            if button == "LeftButton" then StartResize(self.point) end
        end)
        handle:SetScript("OnMouseUp", EndResize)
        return handle
    end

    local grip = Handle("BOTTOMRIGHT", 22, 22)
    grip:SetPoint("BOTTOMRIGHT", 0, 0)
    grip.tex = grip:CreateTexture(nil, "ARTWORK")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture(QM.UI.Icon("grip"))
    grip.tex:SetAlpha(GRIP_IDLE)
    grip:SetScript("OnEnter", function(s) s.tex:SetAlpha(GRIP_LIT) end)
    grip:SetScript("OnLeave", function(s) s.tex:SetAlpha(GRIP_IDLE) end)
    TrackerFrame.resizeButton = grip

    -- The edges: a few pixels along the whole side, a line lighting up under the mouse
    local function Lit(edge, alpha)
        edge.line:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], alpha)
    end
    local function Edge(point)
        local edge = Handle(point, 6, 6)
        edge.line = edge:CreateTexture(nil, "OVERLAY")
        Lit(edge, 0)
        edge:SetScript("OnEnter", function(s) Lit(s, 0.55) end)
        edge:SetScript("OnLeave", function(s) if not TrackerFrame.sizing then Lit(s, 0) end end)
        return edge
    end
    local right = Edge("RIGHT")
    right:SetPoint("TOPRIGHT", TrackerFrame, "TOPRIGHT", 0, -24)
    right:SetPoint("BOTTOMRIGHT", TrackerFrame, "BOTTOMRIGHT", 0, 24)
    right:SetWidth(6)
    right.line:SetPoint("TOPRIGHT", right, "TOPRIGHT", -1, 0)
    right.line:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -1, 0)
    right.line:SetWidth(2)
    TrackerFrame.resizeRight = right
    local bottom = Edge("BOTTOM")
    bottom:SetPoint("BOTTOMLEFT", TrackerFrame, "BOTTOMLEFT", 24, 0)
    bottom:SetPoint("BOTTOMRIGHT", TrackerFrame, "BOTTOMRIGHT", -24, 0)
    bottom:SetHeight(6)
    bottom.line:SetPoint("BOTTOMLEFT", bottom, "BOTTOMLEFT", 0, 1)
    bottom.line:SetPoint("BOTTOMRIGHT", bottom, "BOTTOMRIGHT", 0, 1)
    bottom.line:SetHeight(2)
    TrackerFrame.resizeBottom = bottom

    -- While resizing everything follows live: the rows stretch by their
    -- anchors, and the guide and route blocks - which lay out their buttons
    -- for a width - are drawn again a few times a second during the drag.
    -- They used to keep their old width until the mouse was let go.
    TrackerFrame:SetScript("OnSizeChanged", function(_, width, height)
        QM:UpdateTrackerLayout(width, height)
        if TrackerFrame.sizing then
            local now = GetTime()
            if not TrackerFrame.lastLiveDraw or now - TrackerFrame.lastLiveDraw >= 0.08 then
                TrackerFrame.lastLiveDraw = now
                QM:UpdateTracker()
                QM:UpdateInfoBar()
            end
        end
    end)

    QM.TrackerFrame = TrackerFrame
    TrackerFrame.minimized = false

    -- Distances every second (only while the player moves), quest timers every
    -- second, info bar every 10 s
    TrackerFrame.lastDistanceUpdate, TrackerFrame.lastInfoUpdate, TrackerFrame.lastTimerUpdate = 0, 0, 0
    TrackerFrame:SetScript("OnUpdate", function(self, elapsed)
        if QM.UpdateInlineArrow then QM:UpdateInlineArrow(elapsed) end
        local over = self.IsMouseOver and self:IsMouseOver() or false
        if over ~= self.mouseOver then
            self.mouseOver = over
            for _, button in ipairs(self.header.buttons or {}) do button:SetAlpha(HeaderAlpha(self.header, button, over)) end
        end
        self.lastDistanceUpdate = self.lastDistanceUpdate + elapsed
        self.lastInfoUpdate = self.lastInfoUpdate + elapsed
        self.lastTimerUpdate = self.lastTimerUpdate + elapsed
        if self.lastDistanceUpdate >= 1 then
            self.lastDistanceUpdate = 0
            QM:UpdateQuestDistances()
        end
        if self.lastTimerUpdate >= 1 then
            self.lastTimerUpdate = 0
            QM:UpdateQuestTimerDisplays()
            if QM.Guide and QM.Guide.RefreshDistances then QM.Guide:RefreshDistances() end
            if QM.Stage and QM.Stage.RefreshDistances then QM.Stage:RefreshDistances() end
        end
        if self.lastInfoUpdate >= 10 then
            self.lastInfoUpdate = 0
            QM:UpdateInfoBar()
        end
    end)

    -- 3.9.0: the side rails (Modules\TrackerRails.lua) before the first drawing of the bar
    if QM.Rails and QM.Rails.Attach then pcall(QM.Rails.Attach, QM.Rails, TrackerFrame) end
    -- 3.12.0: the quest items' own bar (Modules\TrackerItemBar.lua)
    if QM.ItemBar and QM.ItemBar:Active() then pcall(QM.ItemBar.Attach, QM.ItemBar, TrackerFrame) end

    self:ApplyTrackerFonts()
    self:RefreshTrackerTheme()
    self:UpdateInfoBar()
    self:UpdateTrackerVisibility()
end

-- The quest item buttons are secure, which makes the whole window protected
-- in combat: moving or resizing it then is blocked by the game
-- (ADDON_ACTION_BLOCKED "StartSizing"). Said once per fight instead.
function QM:TrackerMayMove()
    if not (TrackerFrame and InCombatLockdown and InCombatLockdown()) then return true end
    if TrackerFrame.IsProtected and not TrackerFrame:IsProtected() then return true end
    if not self.trackerMoveToldThisFight then
        self.trackerMoveToldThisFight = true
        print(L["MSG_PREFIX"] .. " " .. L["TRACKER_NO_MOVE_IN_COMBAT"])
    end
    return false
end

-- After login (2.79.3, 2.79.4): wherever the window was put while the game
-- loaded - the game's per-character layout file, another addon - it goes back
-- to the profile's place, which only the player's own moves write
local TRACKER_PLACE_SLACK = 1     -- UI units
function QM:RestoreTrackerPlace()
    if not TrackerFrame or TrackerFrame.moving or TrackerFrame.sizing then return false end
    local t = Settings()
    if t.point ~= "TOPLEFT" or type(t.x) ~= "number" or type(t.y) ~= "number" then return false end
    if InCombatLockdown and InCombatLockdown() and TrackerFrame:IsProtected() then return false end
    if QM.NotUserPlaced then QM.NotUserPlaced(TrackerFrame) end
    local left, top, parentTop = TrackerFrame:GetLeft(), TrackerFrame:GetTop(), UIParent:GetTop()
    if left and top and parentTop then
        local scale = UIParent:GetEffectiveScale() / TrackerFrame:GetEffectiveScale()
        local x, y = left, top - parentTop * scale
        if math.abs(x - t.x) <= TRACKER_PLACE_SLACK and math.abs(y - t.y) <= TRACKER_PLACE_SLACK then return false end
    end
    TrackerFrame:ClearAllPoints()
    TrackerFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", t.x, t.y)
    return true
end

-- A fight is about to start (PLAYER_REGEN_DISABLED comes just before the
-- lockdown): a drag or resize under way is finished now, while it still may be
function QM:EndTrackerDrag()
    self.trackerMoveToldThisFight = false
    if not TrackerFrame or not (TrackerFrame.sizing or TrackerFrame.moving) then return end
    TrackerFrame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(TrackerFrame) end
    local wasSizing = TrackerFrame.sizing
    TrackerFrame.sizing, TrackerFrame.moving = false, false
    if TrackerFrame.AnchorTopLeft then TrackerFrame.AnchorTopLeft(true) end
    if wasSizing then
        local t = Settings()
        t.width = TrackerFrame:GetWidth()
        if not TrackerFrame.minimized then t.height = TrackerFrame:GetHeight() end
        QM:UpdateTracker()
    end
end

-- Header height and fonts follow the font size setting.
function QM:ApplyTrackerFonts()
    if not TrackerFrame then return end
    local fs = GetFontSize()
    local header = TrackerFrame.header
    header:SetHeight(HeaderHeight())
    header.title:SetFont(QM:GetHeaderFont(), math.max(FONT_HEADER, fs + 3) + UI.Look("titleExtra", 0), QM:TrackerTextFlags())
    header.count:SetFont(QM:GetFont(), math.max(FONT_SMALL, fs), QM:TrackerTextFlags())
    TrackerFrame.infoBar.xpText:SetFont(QM:GetFont(), math.max(FONT_SMALL, fs), QM:TrackerTextFlags())
    TrackerFrame.infoBar.zoneText:SetFont(QM:GetFont(), math.max(FONT_SMALL, fs), QM:TrackerTextFlags())
end

-- The lock symbol in the header: there when the windows are locked, gone when
-- they are not. SetVertexColor carries an alpha of its own that overrides
-- SetAlpha - the theme refresh set it to 0.8 whatever the lock said, so the
-- lock showed all the time. One place sets both now.
function QM:UpdateResizeHandles()
    if not (TrackerFrame and TrackerFrame.resizeButton) then return end
    local locked = self.db and self.db.profile.lockFrames and true or false
    -- A locked window cannot be sized, so it does not offer to: the grey
    -- corner gave the illusion that it still could
    -- Minimised, the window is as tall as its one quest: its height is not the player's to
    -- drag (the corner changed the height kept for the open window) - only its width
    TrackerFrame.resizeButton:SetShown(not locked and not TrackerFrame.minimized)
    TrackerFrame.resizeRight:SetShown(not locked)
    TrackerFrame.resizeBottom:SetShown(not locked and not TrackerFrame.minimized)
end

function QM:UpdateLockIcon()
    self:UpdateResizeHandles()
    local icon = TrackerFrame and TrackerFrame.header and TrackerFrame.header.lockIcon
    if not icon then return end
    local locked = self.db and self.db.profile.lockFrames and true or false
    local g = DESIGN.gold
    icon:SetVertexColor(g[1], g[2], g[3], locked and 0.8 or 0)
    icon:SetShown(locked)
end

-- Accent colours after a theme change (called from QM:ApplyTheme).
function QM:RefreshTrackerTheme()
    if not TrackerFrame then return end
    local g = DESIGN.gold
    TrackerFrame.header.fill:SetColorTexture(g[1], g[2], g[3], 0.85)
    self:UpdateLockIcon()
    TrackerFrame.infoBar.zoneText:SetTextColor(g[1], g[2], g[3], 0.85)
    for _, button in ipairs(TrackerFrame.header.buttons or {}) do
        button:SetAlpha(HeaderAlpha(TrackerFrame.header, button, TrackerFrame.mouseOver))
        if button.Rest then button.Rest() end
    end
    if QM.Rails and QM.Rails.Refresh then pcall(QM.Rails.Refresh, QM.Rails) end
    if self.db then self:UpdateTracker() end
end

-- Narrow trackers get a shorter title and fewer header buttons; the content
-- width always follows the window.
function QM:UpdateTrackerLayout(width, height)
    if not TrackerFrame then return end
    -- The content frame sits under the protected window: in a fight it keeps its width (the
    -- game blocks SetWidth on it); the refresh that waits for the end of the fight lays it out
    if InCombatLockdown and InCombatLockdown() and TrackerFrame.IsProtected and TrackerFrame:IsProtected() then
        self:UpdateTracker()
        return
    end
    width = width or WindowWidth()
    TrackerFrame.content:SetWidth(InnerWidth())

    local header = TrackerFrame.header
    local astral = UI.IsAstral()
    local veryNarrow, narrow = width < (astral and 230 or 190), width < (astral and 240 or 220)
    -- The stage layout keeps only the settings and the minimise button in the
    -- header; the rest is in the quest log tab's tool row
    local staged = QM.Stage and QM.Stage:Wanted() or false
    -- 3.9.0: with the side rails the tools are in the left rail; the header keeps the
    -- settings and the minimise button
    local railed = QM.Rails and QM.Rails.Active and QM.Rails:Active() or false
    -- 3.20.0: simple mode (Modules\SimpleMode.lua) - the header keeps the view menu, the hand-in,
    -- the journal, the settings and the minimise button; no window style, diary or stories
    local simple = QM.SimpleMode ~= nil and QM.SimpleMode:IsOn()
    -- 3.21.0: the menus layout (the default) - the style, the diary and the stories are in the
    -- "More" menu; the header: hand-in, journal, More, view, settings, minimise
    local menus = not staged and not railed and QM.Rails ~= nil and QM.Rails.Layout ~= nil
        and (QM.Rails:Layout() == "menus" or (astral and not simple))
    local calm = simple or menus
    if astral and not IsMinimal() then
        if not header.minimize.box then
            header.minimize.box = header.minimize:CreateTexture(nil, "BACKGROUND", nil, -1)
            header.minimize.box:SetAllPoints()
        end
        header.minimize.box:SetTexture(UI.Icon("classic_fold"))
        header.minimize.box:Show()
    elseif header.minimize.box then
        header.minimize.box:Hide()
    end
    local gap = astral and width >= 300 and 5 or 1
    header.settingsBtn:ClearAllPoints()
    header.settingsBtn:SetPoint("RIGHT", header.minimize, "LEFT", -gap, 0)
    header.sortBtn:SetShown(not veryNarrow and not staged and not railed)
    header.styleBtn:SetShown(not veryNarrow and not staged and not railed and not calm)
    -- the view menu takes the style button's place, no gap
    header.sortBtn:ClearAllPoints()
    header.sortBtn:SetPoint("RIGHT", calm and header.settingsBtn or header.styleBtn, "LEFT", -gap, 0)
    if header.moreBtn then
        header.moreBtn:ClearAllPoints()
        header.moreBtn:SetPoint("RIGHT", veryNarrow and header.settingsBtn or header.sortBtn, "LEFT", -gap, 0)
        header.moreBtn:SetShown(menus and (astral or not veryNarrow))
    end
    local beforeJournal = (header.moreBtn and header.moreBtn:IsShown()) and header.moreBtn or header.sortBtn
    header.journalBtn:ClearAllPoints()
    header.journalBtn:SetPoint("RIGHT", beforeJournal, "LEFT", -gap, 0)
    header.journalBtn:SetShown(not veryNarrow and not staged and not railed)
    header.turnInBtn:SetShown(not narrow and not staged and not railed and not (menus and astral))
    -- 3.7.0: the diary and the stories - in the stage layout too (it has nowhere else for them)
    local diaryWanted = QM.Diary ~= nil and not veryNarrow and not railed and not calm
    local storiesWanted = (QM.Compendium ~= nil and QM.Hub ~= nil) and not narrow and not railed and not calm
    -- 3.12.2: the rails' switches while there are rails
    if header.railLeftBtn then
        header.railLeftBtn:SetShown(railed)
        header.railRightBtn:SetShown(railed and not veryNarrow)
    end
    header.diaryBtn:SetShown(diaryWanted)
    header.storiesBtn:SetShown(storiesWanted)
    if staged then
        -- beside the settings: the turn-in button and the others are not there
        header.diaryBtn:ClearAllPoints()
        header.diaryBtn:SetPoint("RIGHT", header.settingsBtn, "LEFT", -1, 0)
    else
        header.diaryBtn:ClearAllPoints()
        header.diaryBtn:SetPoint("RIGHT", narrow and header.journalBtn or header.turnInBtn, "LEFT", -1, 0)
    end
    -- The title: the long one while it fits beside the buttons, else the short ones
    local buttons = 0
    for _, button in ipairs(header.buttons) do if button:IsShown() then buttons = buttons + 1 end end
    if astral then SetHeaderEmblem(TrackerFrame, header, IsMinimal(), width) end
    local room = width - buttons * (18 + gap) - (astral and (2 * Edge() + header.icon:GetWidth() + 24) or 40)
    local brand = "|cFF" .. UI.Look("brandHex", "FFD700")
    local title = veryNarrow and L["QM_SHORT"] or (narrow and L["QUESTS_SHORT"] or L["TRACKER_TITLE"])
    header.title:SetText(brand .. title .. "|r")
    local countWidth = (not veryNarrow and header.count.GetStringWidth) and ((header.count:GetStringWidth() or 0) + 22) or 0
    local function Fits() return ((header.title:GetStringWidth() or 0) + countWidth) <= room end
    if not Fits() and title == L["TRACKER_TITLE"] then
        title = L["QUESTS_SHORT"]
        header.title:SetText(brand .. title .. "|r")
    end
    if not Fits() and title ~= L["QM_SHORT"] then
        title = L["QM_SHORT"]
        header.title:SetText(brand .. title .. "|r")
    end
    -- still too tight: the stories go first, the diary stays (it is in the bar below as well)
    if not Fits() and storiesWanted then
        header.storiesBtn:Hide()
    end
    -- The lock symbol sits left of the last button that is there
    if header.lockIcon then
        local leftmost = (staged or railed) and header.settingsBtn or header.turnInBtn
        for _, button in ipairs(header.buttons) do
            if button:IsShown() and button ~= header.railLeftBtn and button ~= header.railRightBtn then
                leftmost = button
                break
            end
        end
        header.lockIcon:ClearAllPoints()
        header.lockIcon:SetPoint("RIGHT", leftmost, "LEFT", -4, 0)
    end
    local showCount = not veryNarrow and (not astral or Fits())
    header.count:SetShown(showCount)
    header.countBg:SetShown(showCount and not astral)
    header.countHit:SetShown(showCount)

    if TrackerFrame.scrollBar and TrackerFrame.scrollBar.Refresh then TrackerFrame.scrollBar:Refresh() end
end

-- ----------------------------------------------------------------------------
-- Minimise, visibility
-- ----------------------------------------------------------------------------

-- Minimised, the window keeps only what is needed right now: the guide's
-- (or route's) next step with its Skip / Navigate / Re-plan buttons, and the
-- quest the arrow points at. The info bar and every other quest fold away
-- and the window fits what is left; with nothing to show, only the header.
-- Its width never changes, so nothing measured from it can come back as 0.
local MINI_MAX_HEIGHT = 300

-- Height of the minimised window for `contentHeight` pixels of list
local function FitMinimized(contentHeight)
    local height = TrackerFrame.header:GetHeight() + 2 * Edge()
    if contentHeight and contentHeight > 0 then
        -- body below the header (1) + list inset (2) + list + bottom inset (3)
        height = height + 1 + 2 + math.min(contentHeight, MINI_MAX_HEIGHT) + 3
    end
    TrackerFrame:SetHeight(height)
end

function QM:SetTrackerMinimized(state)
    if not TrackerFrame then return end
    state = state and true or false
    if TrackerFrame.minimized == state then return end
    if InCombatLockdown() and TrackerFrame:IsProtected() then return end
    TrackerFrame.minimized = state
    -- The header stays where it is and the body folds up under it: the top
    -- edge has to be the anchor before the height changes
    TrackerFrame.AnchorTopLeft()

    local header = TrackerFrame.header
    if state then
        -- Width only: the height is the content's. The grip and the right
        -- edge size the width alone
        TrackerFrame.resizeButton.point = "RIGHT"
        self:UpdateResizeHandles()
        TrackerFrame.infoBar:Hide()
        QM.Tracker.PlaceInfo(TrackerFrame, false)
        UI.SetScroll(TrackerFrame.scrollFrame, 0)
        header.minimize.line2:Show()
        FitMinimized(0)
        self:UpdateTracker()
    else
        TrackerFrame.body:Show()
        UI.FadeIn(TrackerFrame.body, 0.18)
        TrackerFrame.resizeButton.point = "BOTTOMRIGHT"
        self:UpdateResizeHandles()
        TrackerFrame:SetHeight(Settings().height or 320)
        header.minimize.line2:Hide()
        self:UpdateInfoBar()
        self:UpdateTracker()
    end
end

function QM:ToggleTrackerMinimized()
    if not TrackerFrame then return end
    self:SetTrackerMinimized(not TrackerFrame.minimized)
end

-- In a fight the window cannot be hidden or folded (its item buttons are
-- secure, which protects the whole window): it is made invisible instead - an
-- alpha, which a fight does not forbid. "hide": the window is gone; "roll":
-- the list and the surface are, only the header is left. Back to nil after
-- the fight.
function QM:SetCombatLook(mode)
    if not TrackerFrame then return end
    if TrackerFrame.combatLook == mode then return end
    TrackerFrame.combatLook = mode
    TrackerFrame.combatHidden = (mode == "hide")
    TrackerFrame:SetAlpha(mode == "hide" and 0 or 1)
    if TrackerFrame.body then TrackerFrame.body:SetAlpha(mode == "roll" and 0 or 1) end
    if mode == "roll" then
        HideWindowArt()
    elseif mode == nil then
        ApplyWindowBackdrop()
    end
end

function QM:UpdateTrackerVisibility()
    if not TrackerFrame then return end
    if InCombatLockdown() and TrackerFrame:IsProtected() then
        local hide, minimize = QM:GetTrackerContextState()
        self:SetCombatLook(hide and "hide" or (minimize and "roll" or nil))
        return
    end
    -- Out of the fight (or never locked): what the fight left behind goes
    if TrackerFrame.combatLook then self:SetCombatLook(nil) end

    if not (Settings().enabled and QM.db.profile.enabled) then
        TrackerFrame:Hide()
        return
    end

    -- Combat / dungeon rules. The player's own minimise state is remembered
    -- so leaving combat restores what they had.
    local hide, minimize = QM:GetTrackerContextState()
    if hide then
        TrackerFrame:Hide()
        return
    end

    TrackerFrame:Show()
    if minimize then
        if TrackerFrame.userMinimized == nil then
            TrackerFrame.userMinimized = TrackerFrame.minimized or false
        end
        QM:SetTrackerMinimized(true)
    elseif TrackerFrame.userMinimized ~= nil then
        QM:SetTrackerMinimized(TrackerFrame.userMinimized)
        TrackerFrame.userMinimized = nil
    end
end

function QM:UpdateTrackerSettings()
    if not TrackerFrame then return end
    ApplyWindowBackdrop()
    self:ApplyTrackerFonts()
    self:UpdateTracker()
end

-- ----------------------------------------------------------------------------
-- Rendering
-- ----------------------------------------------------------------------------

-- Is a mouse button held down over the quest list? Not while resizing: the
-- window follows the grip live.
local function MouseHeldOverList()
    if TrackerFrame.sizing or not IsMouseButtonDown then return false end
    if not (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) then return false end
    local scroll = TrackerFrame.scrollFrame
    return scroll and scroll:IsShown() and scroll.IsMouseOver and scroll:IsMouseOver() and true or false
end

function QM:UpdateTracker()
    if not TrackerFrame or not TrackerFrame.content then return end
    local t = Settings()

    if not t.enabled then
        if not InCombatLockdown() then TrackerFrame:Hide() end
        return
    end

    -- Player report: clicking back and forth between a quest and its
    -- objectives, clicks were not taken. A refresh hides and re-shows every
    -- row; one that came between mouse down and mouse up (a quest log event,
    -- the distance timer) hid the row being clicked, and the game drops a
    -- click whose button went away. While a mouse button is held over the
    -- list the refresh waits for its release - once, however often it was
    -- asked for.
    if MouseHeldOverList() then
        if not TrackerFrame.refreshWaiting then
            TrackerFrame.refreshWaiting = true
            local waiter = TrackerFrame.releaseWaiter or CreateFrame("Frame")
            TrackerFrame.releaseWaiter = waiter
            waiter:SetScript("OnUpdate", function(w)
                if MouseHeldOverList() then return end
                w:SetScript("OnUpdate", nil)
                TrackerFrame.refreshWaiting = false
                QM:UpdateTracker()
            end)
        end
        return
    end

    -- Rows with secure item buttons make the window protected: in combat the
    -- refresh waits for combat to end.
    if InCombatLockdown() and TrackerFrame:IsProtected() then
        if not self.pendingTrackerUpdate then
            self.pendingTrackerUpdate = true
            local waiter = CreateFrame("Frame")
            waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
            waiter:SetScript("OnEvent", function(f)
                f:UnregisterAllEvents()
                f:SetScript("OnEvent", nil)
                self.pendingTrackerUpdate = false
                self:UpdateTracker()
            end)
        end
        return
    end

    -- Minimised: only the next step and the quest the arrow points at
    local mini = TrackerFrame.minimized and true or false

    ApplyWindowBackdrop()
    self:UpdateResizeHandles()
    self:ApplyTrackerFonts()
    ReleaseAll()
    -- Compare quest identities, never pooled frames. Skip the initial draw.
    local focus = self.currentWaypoint and self.currentWaypoint.questId or false
    local focusChanged = TrackerFrame.lastFocus ~= nil and TrackerFrame.lastFocus ~= focus
    TrackerFrame.lastFocus = focus
    -- The stage layout (tabs, footer): which tab is on, nil for the plain one
    local stageTab = QM.Stage and QM.Stage:Prepare() or nil
    -- 2.78.1: what this drawing shows of each quest ("row", "countdown"), for
    -- Settings > Statistics > "Check the quest timers"
    local drawnNow = {}
    self.trackerView = {drawn = drawnNow, stageTab = stageTab, minimized = mini}

    local compact = t.displayMode == "compact"
    -- nil is the default: dense (2.42.0); "normal" is the roomy layout of before
    local dense = not compact and t.displayMode ~= "normal"
    local questHeight = GetQuestHeight(compact, dense)
    local lineHeight = GetObjectiveHeight(compact, dense)
    local padding = compact and COMPACT_PADDING or PADDING
    local y = 0
    local displayed = 0

    -- Quest count, with the log limit where the client reports one
    local total = 0
    for _ in pairs(self.activeQuests or {}) do total = total + 1 end
    -- Forget what was seen of quests that left the log
    for id in pairs(lastSeen) do
        if not (self.activeQuests or {})[id] then lastSeen[id] = nil end
    end
    -- ... and the money they gave
    self:ForgetRewardMoney()
    -- Ask the client first: Forever keeps the old FrameXML constant (25) but
    -- allows 40, so the constant is only a fallback for clients without the API.
    local maxQuests
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local ok, value = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        maxQuests = ok and tonumber(value) or nil
    end
    if not maxQuests or maxQuests <= 0 then maxQuests = tonumber(_G.MAX_QUESTLOG_QUESTS) end
    -- More quests than the "limit" means the limit is wrong: show the count alone.
    if maxQuests and (maxQuests <= 0 or total > maxQuests) then maxQuests = nil end
    local count = TrackerFrame.header.count
    count:SetText(maxQuests and (total .. "/" .. maxQuests) or tostring(total))
    if count.total and total > count.total and not IsMinimal() then
        UI.TrackerSpark(TrackerFrame.header, TrackerFrame.header.icon)
    end
    count.total, count.max = total, maxQuests
    self:UpdateTrackerLayout()
    local fill = TrackerFrame.header.fill
    if maxQuests and maxQuests > 0 and total > 0 and UI.Look("headerFill", true) then
        local span = WindowWidth() - 2 * Edge()
        fill:ClearAllPoints()
        fill:SetPoint("BOTTOMLEFT", 0, 0)
        local full = span * math.min(1, total / maxQuests)
        fill:SetWidth(math.max(1, full))
        if total >= maxQuests then fill:SetColorTexture(1, 0.35, 0.35, 0.9)
        else fill:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.85) end
        -- A design with a plate round its title has no line under it
        fill:Show()
    else
        fill:Hide()
    end
    local badge = TrackerFrame.header.countBg
    if maxQuests and total >= maxQuests then
        count:SetTextColor(UI.Tone(1, 0.44, 0.4))
        badge:SetColor(1, 0.25, 0.20, 0.18)
    elseif maxQuests and maxQuests - total <= 2 then
        count:SetTextColor(UI.Tone(1, 0.78, 0.32))
        badge:SetColor(1, 0.65, 0.20, 0.16)
    else
        local r, g, b = UI.Ink()
        badge:SetColor(r, g, b, 0.08)
        if UI.IsAstral() then count:SetTextColor(0.97, 0.88, 0.68)
        else count:SetTextColor(unpack(DESIGN.textGray)) end
    end

    local incompleteQuests = self:GetIncompleteQuests()
    local completedQuests = self:GetCompletedQuests()
    local totalQuests = #incompleteQuests + #completedQuests

    local timerOn = QM.db.profile.questTimer.enabled and QM.db.profile.questTimer.showInTracker and not compact
    local partyOn = QM.db.profile.partySync and QM.db.profile.partySync.enabled
        and QM.db.profile.partySync.showInTracker
    local turnInOn = t.showTurnInNpc ~= false and not compact

    local function TimerText(questId)
        local duration = QM:GetQuestDuration(questId)
        if not duration or duration <= 0 then return nil end
        local text = QM:FormatQuestDuration(duration)
        local best = QM:GetQuestBestTime(questId)
        if best then
            text = text .. " |cFF888888(" .. L["BEST"] .. ": " .. QM:FormatQuestDuration(best.duration) .. ")|r"
        end
        return "|cFFAAAA88" .. text .. "|r"
    end
    self.TrackerTimerText = TimerText

    -- The game's own countdown of a timed quest: the line shows whatever the
    -- other settings say, and ticks every second (UpdateQuestTimerDisplays)
    local function CountdownText(questId, logIndex)
        local left = QL.GetQuestTimeLeft and QL.GetQuestTimeLeft(questId, logIndex)
        if not left then return nil end
        local text = string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60))
        if left < 31 then text = "|cFFFF5050" .. text .. "|r" else text = "|cFFFFD27F" .. text .. "|r" end
        return string.format(L["QUEST_TIME_LEFT"], text)
    end
    self.TrackerCountdownText = CountdownText

    local currentCard
    local function TextLine(text)
        local row = Acquire("line", CreateLineRow)
        Place(row, y, lineHeight, 6, 2)
        FillTextLine(row, text)
        row.card = currentCard
        y = y + lineHeight
        return row
    end

    local function Header(key, text, number, r, g, b)
        local f = Acquire("header", CreateSectionHeader)
        local fs = GetFontSize()
        local height = math.max(18, fs + 10) + UI.Look("sectionExtra", 0)
        Place(f, y, height, 0, 0)
        f.key = key
        f.zoneName = key
        -- Callers pass coloured text: the colour goes to the tick, the words
        -- are set in small capitals.
        local hex = text:match("|c%x%x(%x%x%x%x%x%x)")
        if hex and not r then
            r = tonumber(hex:sub(1, 2), 16) / 255
            g = tonumber(hex:sub(3, 4), 16) / 255
            b = tonumber(hex:sub(5, 6), 16) / 255
        end
        if hex == "FFD700" and UI.Look("accentHex", nil) then
            r, g, b = DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]
        end
        local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        f.name:SetFont(UI.IsAstral() and QM:GetHeaderFont() or QM:GetFont(), math.max(9, fs), "")
        f.count:SetFont(QM:GetFont(), math.max(8, fs - 1), "")
        f.name:SetWidth(0)
        f.name:SetText(UI.IsAstral() and plain or plain:upper())
        local room = InnerWidth() - 70
        if (f.name:GetStringWidth() or 0) > room then f.name:SetWidth(room) end
        f.count:SetText(number ~= nil and tostring(number) or "")
        if UI.IsAstral() then f.count:SetTextColor(0.94, 0.79, 0.53)
        else f.count:SetTextColor(unpack(DESIGN.textMuted)) end
        Shadow(f.name, f.count)
        -- A design's symbol before the name, in place of the tick
        do
            local symbol = UI.Look("sectionIcon", nil)
            local path = symbol and UI.Art(symbol) or nil
            f.name:ClearAllPoints()
            if path then
                f.icon:SetTexture(path)
                local c = UI.Look("sectionIconColor", nil)
                if c then f.icon:SetVertexColor(c[1], c[2], c[3]) else f.icon:SetVertexColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]) end
                f.icon:Show()
                f.accent:SetAlpha(0)
                f.name:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
            else
                f.icon:Hide()
                f.accent:SetAlpha(UI.Look("sectionTick", true) and 1 or 0)
                f.name:SetPoint("LEFT", f.accent, "RIGHT", 6, 0)
            end
        end
        local collapsed = collapsedZones[key] and true or false
        do
            local ir, ig, ib = UI.Ink()
            SetChevron(f.chevron, collapsed, 7, ir, ig, ib)
            -- The design's colours for the name and the line, and its band
            -- The design's colour for the name; without one the section's own,
            -- a little lighter (2.46.0: it was grey) - gold for the quests,
            -- green for the hand-ins, the current zone gold, the others grey
            local gd = DESIGN.gold
            local cr, cg, cb = r or gd[1], g or gd[2], b or gd[3]
            local n = UI.Look("sectionName", nil)
            if not n then
                local lr, lg, lb = UI.Tone(cr + (1 - cr) * 0.25, cg + (1 - cg) * 0.25, cb + (1 - cb) * 0.25)
                n = {lr, lg, lb}
            end
            f.nameColor = n
            f.name:SetTextColor(n[1], n[2], n[3])
            -- a design's ribbon has its own strip
            if UI.IsAstral() or UI.Look("sectionStyle", nil) == "band" then
                f.wash:Hide()
            else
                f.wash:SetVertexColor(cr, cg, cb, 0.16)
                f.wash:Show()
            end
            local ln = UI.Look("sectionLine", {1, 1, 1, 0.22})
            f.line:SetVertexColor(ln[1], ln[2], ln[3], ln[4])
            -- A hairline is one pixel high; a design's own line picture
            -- (with its ornament) needs room to be seen
            f.line:SetHeight(UI.Art("divider") ~= UI.Icon("divider") and 10 or 1)
            SectionBand(f)
        end
        local gd = DESIGN.gold
        f.accent:SetColorTexture(r or gd[1], g or gd[2], b or gd[3], 0.9)
        y = y + height + 2
        return collapsed
    end

    local cardPad = compact and 1 or UI.Look("cardPad", 3)
    -- dense: a little less inside a card and between cards, the designs' too
    if dense then cardPad = math.max(1, cardPad - 1) end
    local rowGap = compact and 2 or UI.Look("rowGap", 4)
    if dense then rowGap = math.max(2, rowGap - 2) end
    local function Quest(quest, variant)
        local collapsed = collapsedQuests[quest.id] and true or false
        -- The journal layout used to start every quest but the focus folded,
        -- which made a design with that layout look empty next to the
        -- standard one: open unless the player chose to fold (journalFold);
        -- the plain list folds the quests the arrow is not on (foldOthers)
        local foldDefault = FoldedByDefault(quest, variant, totalQuests)
        if collapsedQuests[quest.id] == nil and foldDefault then
            collapsed = true
        end
        if variant == "hero" or (variant == "next" and not foldDefault) then collapsed = false end
        foldedShown[quest.id] = collapsed
        local top = y
        local advanced = NoteProgress(quest)
        currentCard = Acquire("card", CreateCardFrame)
        y = y + cardPad

        drawnNow[quest.id] = drawnNow[quest.id] or "row"
        local f = Acquire("quest", CreateQuestRow)
        local rowHeight = variant and JournalRowHeight(variant, questHeight) or questHeight
        Place(f, y, rowHeight, 4, 2)
        FillQuestRow(f, quest, collapsed, variant)
        if foldDefault then f.foldedByDefault = true end
        f.card = currentCard
        f.collapsed = collapsed
        currentCard.row = f
        y = y + rowHeight
        -- 3.21.0: a little air between the quest's name and what it asks
        if not compact and not collapsed and not quest.isComplete and #(quest.objectives or {}) > 0 then
            y = y + TITLE_GAP
        end
        displayed = displayed + 1

        -- The game says it failed (a timed or an escort quest): say so, and
        -- what to do - it cannot be finished any more, it is taken again
        if quest.isFailed then
            TextLine("  |cFFFF5050" .. L["QUEST_FAILED_HINT"] .. "|r")
        end
        -- A timed quest shows its countdown, folded or not (the game's own
        -- tracker does): too important to hide behind a fold. Also when it is
        -- ready (2.77.2, Lokir): a delivery has nothing to do but the hand-in -
        -- the game calls it finished from the start, and the time still runs.
        if not quest.isFailed then
            local countdown = CountdownText(quest.id, quest.logIndex or quest.index)
            if countdown then
                local row = TextLine("  " .. countdown)
                row.countdownQuestId = quest.id
                row.countdownIndex = quest.logIndex or quest.index
                drawnNow[quest.id] = "countdown"
            end
        end
        if not collapsed then
            -- A daily quest: when the daily reset comes (GetQuestResetTime).
            -- frequency 2 is daily in the numbering the quest log wrapper
            -- keeps for every client.
            if quest.frequency == 2 and not compact and QL.GetDailyResetSeconds then
                local left = QL.GetDailyResetSeconds()
                if left then
                    local text
                    if left >= 3600 then
                        text = string.format(L["TIME_HOURS_MINS"], math.floor(left / 3600), math.floor((left % 3600) / 60))
                    else
                        text = string.format(L["TIME_MINS"], math.max(1, math.floor(left / 60)))
                    end
                    TextLine("  |cFF9AB0D0" .. string.format(L["DAILY_RESETS"], text) .. "|r")
                end
            end
            if timerOn and not quest.isComplete then
                local text = TimerText(quest.id)
                if text then TextLine("  " .. text).timerQuestId = quest.id end
            end
            if not quest.isComplete and variant ~= "next" then
                -- The goal's one objective is on its card's second line; several
                -- all stand here together (2.77.1, the card says how many are done)
                local onCard = variant == "hero" and #(quest.objectives or {}) <= 1
                -- Multiple counters share the card footer in Astral.
                local sharedBar = UI.IsAstral() and #(quest.objectives or {}) > 1
                for i, obj in ipairs(quest.objectives or {}) do
                    local skip = false
                    if onCard and not obj.finished then onCard = false; skip = true end
                    if not skip and not (t.collapseCompleted and obj.finished) then
                        obj.index = i
                        local row = Acquire("line", CreateLineRow)
                        Place(row, y, lineHeight, 6, 2)
                        FillObjectiveLine(row, quest.id, obj, sharedBar)
                        row.card = currentCard
                        y = y + lineHeight
                    end
                end
            elseif turnInOn and not variant then
                -- Who takes it; where the name is not known in this
                -- client's language, at least where to go
                local who = self:GetTurnInText(quest.id)
                if who then
                    TextLine("  " .. UI.AccentCode() .. L["TURN_IN_TO"] .. "|r " .. who)
                else
                    TextLine("  |cFF9AD9A0" .. L["TURN_IN_RETURN"] .. "|r")
                end
            end
            -- What the quest gives: its XP and its money (2.31.0, Settings > Tracker
            -- "XP and gold of each quest")
            -- 3.21.0: under the quest the arrow points at; the others say it in their tooltip
            local isGoal = self.currentWaypoint and self.currentWaypoint.questId == quest.id
            if t.showRewards ~= false and not quest.isFailed and isGoal then
                local reward = self:QuestRewardText(quest)
                if reward then TextLine("  " .. reward).isReward = true end
            end
            -- The quest's own text, opened and closed by a click on this line
            -- (for the quest in focus and one that is open: a line under every
            -- quest was too much; a click on a quest brings the line)
            local focused = self.currentWaypoint and self.currentWaypoint.questId == quest.id
            if not compact and not quest.isFailed and (focused or self:IsQuestTextShown(quest.id))
                and self:GetQuestFullText(quest.id) then
                local open = self:IsQuestTextShown(quest.id)
                local row = TextLine("  |cFF8FB4D8" .. (open and "v " or "> ")
                    .. (open and L["HIDE_QUEST_TEXT"] or L["SHOW_QUEST_TEXT"]) .. "|r")
                row.textQuestId = quest.id
            end
            -- The quest's full text: for the quest the arrow points at when the
            -- switch is on, and for any quest the player opened (closed, if the
            -- player closed it)
            if not compact and self:IsQuestTextShown(quest.id) then
                local text = self:GetQuestFullText(quest.id)
                if text then
                    local row = Acquire("para", CreateParagraphRow)
                    local h = FillParagraph(row, text)
                    Place(row, y, h, 6, 2)
                    row.card = currentCard
                    y = y + h
                end
            end
            if partyOn then
                local synced = {}
                for _, member in ipairs(QM:GetPartyQuestProgress(quest.id) or {}) do
                    local who = tostring(member.name or "")
                    synced[who], synced[who:match("^([^%-]+)") or who] = true, true
                    local status
                    if member.isComplete then
                        status = "|cFF44FF44" .. member.name .. ": " .. L["COMPLETE"] .. "|r"
                    else
                        local parts = {}
                        for _, o in ipairs(member.objectives or {}) do
                            if o.numNeeded and o.numNeeded > 0 then
                                parts[#parts + 1] = string.format("|cFF%s%d/%d|r",
                                    o.finished and "44FF44" or "AAAAAA", o.numGot or 0, o.numNeeded)
                            end
                        end
                        status = "|cFF88AAFF" .. member.name .. "|r |cFF666666"
                            .. (#parts > 0 and table.concat(parts, " ") or "...") .. "|r"
                    end
                    TextLine("  " .. status)
                end
                -- 2.79.5 (Lokir): members without QuestMaster, as the game names them - on the
                -- quest, how far it does not say
                if QM.PartyNamesOnQuest then
                    for _, name in ipairs(QM:PartyNamesOnQuest(quest.id, quest.logIndex or quest.index) or {}) do
                        local short = name:match("^([^%-]+)") or name
                        if not synced[name] and not synced[short] then
                            TextLine("  |cFF88AAFF" .. short .. "|r |cFF666666" .. L["PARTY_ON_QUEST"] .. "|r")
                        end
                    end
                end
            end
        end

        -- The card: everything from the title to the last line, with the
        -- stripe in the quest's colour - green when it can be handed in,
        -- gold for the quest the arrow points to, else its difficulty.
        y = y + cardPad
        local card = currentCard
        Place(card, top, y - top, 2, 0)
        card:SetFrameLevel(math.max(0, TrackerFrame.content:GetFrameLevel()))
        card.tracked = QM.currentWaypoint and QM.currentWaypoint.questId == quest.id or false
        card.ready, card.variant = quest.isComplete, variant
        local c = PaintStrip(card, quest)
        if card.astralLight and (card.astralQuest ~= quest.id or IsMinimal() or not UI.AnimationsOn() or not UI.IsAstral()) then
            UI.AstralFlare(card, nil)
        end
        card.astralQuest = quest.id
        card.rule:SetShown(UI.IsAstral() and not variant and not IsMinimal())
        PaintCard(card, false)
        -- The whole quest's progress along the card's foot: where its lines
        -- do not already show it (several objectives, or folded away)
        local objectives = quest.objectives or {}
        if t.showProgressBar ~= false and not quest.isComplete and not compact
            and (#objectives > 1 or collapsed) then
            local done = math.max(0, math.min(1, self:GetQuestProgress(quest) or 0))
            -- A folded row carries its meter under the count. Expanded
            -- objectives use the full line, also on the other skins.
            local short = UI.IsAstral() and collapsed and card.row and card.row.count:IsShown() or false
            if short or card.progress.short ~= short then
                card.progress:ClearAllPoints()
                if short then
                    card.progress:SetPoint("TOPLEFT", card.row.count, "BOTTOMLEFT", 0, -2)
                    card.progress:SetPoint("TOPRIGHT", card.row.count, "BOTTOMRIGHT", 0, -2)
                else
                    card.progress:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", CARD_CORNER, 1)
                    card.progress:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -CARD_CORNER, 1)
                end
                card.progress.short = short
            end
            card.progress:SetValue(done)
            if short then
                card.progress:SetStatusBarColor(0.95, 0.70, 0.28, 1)
                card.progress.track:SetColorTexture(0.79, 0.63, 0.41, 0.24)
            else
                card.progress:SetStatusBarColor(c.r, c.g, c.b, UI.IsAstral() and 0.85 or 0.55)
                card.progress.track:SetColorTexture(c.r, c.g, c.b, 0.12)
            end
            card.progress:SetShown(done > 0)
        else
            card.progress:Hide()
        end
        card.flash:SetColor(DESIGN.success[1], DESIGN.success[2], DESIGN.success[3], 0.16)
        local completed = ShowFlash(card, tostring(quest.id))
        if (advanced or completed or (focusChanged and card.tracked)) and not IsMinimal() then
            UI.AstralFlare(card, card.progress)
        end
        if completed and card.row then
            UI.Pop(card.row.checkIcon, 1.5)
            UI.Burst(card.row.spark)
            -- The first quest ready to hand in: what to do now
            if QM.ShowTip then QM:ShowTip("complete", card) end
        end
        currentCard = nil
        y = y + rowGap
    end

    -- "What next" first: the guide, or an imported route, at the top of the
    -- tracker. At the bottom they were below every quest, out of sight as
    -- soon as the list needed scrolling.
    -- Errors are reported, not swallowed: a guide that failed to draw was
    -- simply missing, with nothing in BugSack to say why.
    local function Block(fn, owner)
        local ok, used = pcall(fn, owner, TrackerFrame.content, y)
        if not ok then
            local handler = geterrorhandler and geterrorhandler()
            if handler then handler(used) end
            return 0
        elseif type(used) == "number" and used > 0 then
            y = y + used + 4
            return used
        end
        return 0
    end
    -- The route first; the guide stands down only if the route block
    -- actually drew something
    local routeUsed = 0
    if QM.Routes and QM.Routes.Tracker and stageTab ~= "questlog" then
        routeUsed = Block(QM.Routes.Tracker.Render, QM.Routes.Tracker)
    end
    if stageTab then
        -- The stage layout (Modules\TrackerStage.lua): the guide has a tab of
        -- its own, and the list of quests the other. Neither shows the
        -- guide's old block.
        if QM.Guide then
            QM.Guide.routeBlockShown = routeUsed > 0
            QM.Guide:HideTrackerBlock()
        end
        if stageTab == "guide" and routeUsed == 0 and QM.Guide then
            Block(QM.Stage.Render, QM.Stage)
        else
            QM.Stage:HideContent()
        end
        if stageTab == "guide" then
            -- 2.78.1 (Lokir): the guide's tab has no list of quests, so a timed
            -- quest had no countdown anywhere; each running one has a line here,
            -- named, ticking like the list's (UpdateQuestTimerDisplays)
            local timers = QL.GetTimedQuests and QL.GetTimedQuests(self.activeQuests)
            local ids = {}
            for questId in pairs(timers or {}) do
                local quest = self.activeQuests and self.activeQuests[questId]
                if quest and not quest.isFailed then ids[#ids + 1] = questId end
            end
            table.sort(ids)
            for _, questId in ipairs(ids) do
                local quest = self.activeQuests[questId]
                local countdown = CountdownText(questId, quest.logIndex or quest.index)
                if countdown then
                    local title = (self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title or "?"
                    local prefix = title .. ": "
                    local row = TextLine("  " .. prefix .. countdown)
                    row.countdownQuestId = questId
                    row.countdownIndex = quest.logIndex or quest.index
                    row.countdownPrefix = prefix
                    drawnNow[questId] = "countdown"
                end
            end
            if TrackerFrame.emptyText then TrackerFrame.emptyText:Hide() end
            TrackerFrame.content:SetHeight(math.max(y, 40))
            self:FitTrackerHeight(y)
            if TrackerFrame.scrollBar and TrackerFrame.scrollBar.Refresh then TrackerFrame.scrollBar:Refresh() end
            self:RefreshTrackerHover()
            return
        end
    elseif QM.Guide and QM.Guide.RenderInTracker then
        QM.Guide.routeBlockShown = routeUsed > 0
        QM.Guide.forceFolded = mini
        Block(QM.Guide.RenderInTracker, QM.Guide)
        QM.Guide.forceFolded = false
    end

    local journal = JournalLayout() and not compact

    if mini then
        -- The quest the arrow points at; else the first one in the list
        local wp = self.currentWaypoint
        local focus = wp and wp.questId and self.activeQuests and self.activeQuests[wp.questId]
        focus = focus or incompleteQuests[1] or completedQuests[1]
        if focus then Quest(focus, journal and "hero" or nil) end
        if TrackerFrame.emptyText then TrackerFrame.emptyText:Hide() end
        TrackerFrame.content:SetHeight(math.max(y, 1))
        UI.SetScroll(TrackerFrame.scrollFrame, 0)
        FitMinimized(y)
        if TrackerFrame.scrollBar and TrackerFrame.scrollBar.Refresh then TrackerFrame.scrollBar:Refresh() end
        return
    end

    -- The journal layout: the quest to do now as a card of its own, what
    -- follows it, and the rest as lines. Where the guide or a route shows
    -- the next steps already, they stand in for the card (no second copy).
    local goalShown = false
    if journal and routeUsed == 0 and not stageTab and not (QM.Guide and QM.Guide.blockShown) then
        local wanted = self.currentWaypoint and self.currentWaypoint.questId
        local pool = {}
        for _, quest in ipairs(incompleteQuests) do pool[#pool + 1] = quest end
        if t.showCompleted ~= false then
            for _, quest in ipairs(completedQuests) do pool[#pool + 1] = quest end
        end
        local goal
        for _, quest in ipairs(pool) do if quest.id == wanted then goal = quest break end end
        goal = goal or completedQuests[1] or incompleteQuests[1]
        if goal then
            local function Without(list, ...)
                local drop = {}
                for _, q in ipairs({...}) do drop[q.id] = true end
                local kept = {}
                for _, q in ipairs(list) do if not drop[q.id] then kept[#kept + 1] = q end end
                return kept
            end
            -- What comes after: the next ones in the order of the list
            local followers = {}
            local count = UI.Look("thenCount", nil)
            if count == nil then count = tonumber(t.focusNext) or 2 end
            count = math.max(0, math.min(5, count))
            for _, quest in ipairs(pool) do
                if quest.id ~= goal.id and #followers < count then followers[#followers + 1] = quest end
            end
            incompleteQuests = Without(incompleteQuests, goal, unpack(followers))
            completedQuests = Without(completedQuests, goal, unpack(followers))
            if not Header("__GOAL__", UI.AccentCode() .. L["DESIGN_SECTION_GOAL"] .. "|r", nil) then
                Quest(goal, "hero")
            end
            y = y + 2
            if #followers > 0 then
                if not Header("__THEN__", UI.AccentCode() .. L["DESIGN_SECTION_THEN"] .. "|r", nil) then
                    for _, quest in ipairs(followers) do Quest(quest, "next") end
                end
                y = y + 2
            end
            goalShown = true
        end
    end
    local rowVariant = journal and "other" or nil

    -- Dungeon and raid quests in their own sections, the rest together
    local normal, dungeons, dungeonNames = {}, {}, {}
    for _, quest in ipairs(incompleteQuests) do
        if quest.isDungeon or quest.isRaid then
            -- 3.3.0 (report: three Wailing Caverns quests, one under its name and two under
            -- "Dungeon quests"): the quest log's own heading, as the log groups them; the dungeon
            -- guessed from where the goals are only when chosen, or when the log gives none
            local logHeading = (t.dungeonGroups ~= "goals" and quest.zone and quest.zone ~= "") and quest.zone or nil
            local name = logHeading or QM:GetQuestDungeonName(quest.id)
                or (quest.isRaid and L["RAID_QUESTS"] or L["DUNGEON_QUESTS"])
            if not dungeons[name] then
                dungeons[name] = {}
                dungeonNames[#dungeonNames + 1] = name
            end
            table.insert(dungeons[name], quest)
        else
            normal[#normal + 1] = quest
        end
    end

    if #normal > 0 then
        if t.groupByZone then
            local here = (GetRealZoneText and GetRealZoneText()) or ""
            -- 2.69.0: sorted by distance, the groups come in the order of their quests - the one
            -- with the nearest quest on top, the player's own zone or not. Any other order
            -- (level, progress, zone) keeps the player's zone first, as ever.
            local byDistance = (t.sortBy or "distance") == "distance"
            local order, byZone = {}, {}
            for _, quest in ipairs(normal) do
                local zone = (quest.zone and quest.zone ~= "") and quest.zone or L["OTHER"]
                if not byZone[zone] then
                    byZone[zone] = {}
                    if zone == here and not byDistance then table.insert(order, 1, zone) else order[#order + 1] = zone end
                end
                table.insert(byZone[zone], quest)
            end
            -- 3.29.0: an order of the zones' own, whatever the quests are sorted by
            if QM.OrderZoneGroups then order = QM:OrderZoneGroups(order, byZone, here, t.zoneOrder) end
            for _, zone in ipairs(order) do
                local quests = byZone[zone]
                local label = (zone == here) and (UI.AccentCode() .. zone .. "|r") or ("|cFFCCCCCC" .. zone .. "|r")
                if not Header("__ZONE_" .. zone .. "__", label, #quests) then
                    for _, quest in ipairs(quests) do Quest(quest, rowVariant) end
                end
                y = y + 2
            end
        else
            local label = goalShown and L["DESIGN_SECTION_OTHERS"] or L["ACTIVE_QUESTS"]
            if not Header("__ACTIVE__", UI.AccentCode() .. label .. "|r", #normal) then
                for _, quest in ipairs(normal) do Quest(quest, rowVariant) end
            end
        end
        y = y + 4
    end

    table.sort(dungeonNames)
    for _, name in ipairs(dungeonNames) do
        local quests = dungeons[name]
        local raid = quests[1] and quests[1].isRaid
        local collapsed
        if raid then
            collapsed = Header("__DUNGEON_" .. name .. "__", "|cFFFF4444" .. name .. "|r", #quests, 0.95, 0.35, 0.35)
        else
            collapsed = Header("__DUNGEON_" .. name .. "__", "|cFF44AAFF" .. name .. "|r", #quests, 0.35, 0.65, 0.95)
        end
        if not collapsed then
            for _, quest in ipairs(quests) do Quest(quest, rowVariant) end
        end
        y = y + 4
    end

    if #completedQuests > 0 and t.showCompleted ~= false then
        if not Header("__COMPLETED__", "|cFF00FF00" .. L["READY_FOR_TURNIN"] .. "|r", #completedQuests) then
            for _, quest in ipairs(completedQuests) do Quest(quest, rowVariant) end
        end
        y = y + 4
    end

    -- Items in the bags that begin a quest (the game's own answer, see
    -- Modules\ItemQuests.lua)
    local itemQuests = QM.ItemQuests and QM.ItemQuests.list
    if itemQuests and #itemQuests > 0 and not compact then
        if not Header("__ITEMQUESTS__", UI.AccentCode() .. L["ITEM_STARTS_QUEST"] .. "|r", #itemQuests) then
            for _, entry in ipairs(itemQuests) do
                TextLine("  " .. (entry.link or "?") .. " |cFF888888>|r " .. (entry.title or ""))
            end
        end
        y = y + 4
    end

    -- Recipes the player follows (2.63.0): the game's list, with what is in the bags
    local recipes = t.showRecipes ~= false and not compact and QM.TrackerRecipes and QM.TrackerRecipes:List()
    if recipes and #recipes > 0 then
        if not Header("__RECIPES__", UI.AccentCode() .. L["TRACKER_RECIPES"] .. "|r", #recipes) then
            for _, recipe in ipairs(recipes) do
                TextLine("  " .. UI.AccentCode() .. recipe.name .. "|r")
                for _, reagent in ipairs(recipe.reagents) do
                    local colour = reagent.collected >= reagent.needed and "|cFF59D973" or "|cFFBBBBBB"
                    TextLine("    " .. colour .. reagent.name .. ": " .. reagent.collected .. "/" .. reagent.needed .. "|r")
                end
            end
        end
        y = y + 4
    end

    -- Nothing to show: say so, in a line of its own
    if displayed == 0 then
        if not TrackerFrame.emptyText then
            TrackerFrame.emptyText = TrackerFrame.content:CreateFontString(nil, "OVERLAY")
            TrackerFrame.emptyText:SetTextColor(UI.Tone(0.45, 0.45, 0.45))
        end
        TrackerFrame.emptyText:SetFont(QM:GetFont(), GetFontSize(), "")
        TrackerFrame.emptyText:ClearAllPoints()
        TrackerFrame.emptyText:SetPoint("TOP", TrackerFrame.content, "TOP", 0, -(y + 8))
        TrackerFrame.emptyText:SetText(L["NO_ACTIVE_QUESTS"])
        TrackerFrame.emptyText:Show()
        y = y + GetFontSize() + 16
    elseif TrackerFrame.emptyText then
        TrackerFrame.emptyText:Hide()
    end


    TrackerFrame.textSignature = self:QuestTextSignature()
    TrackerFrame.content:SetHeight(math.max(y, 40))
    self:FitTrackerHeight(y)
    if TrackerFrame.scrollBar and TrackerFrame.scrollBar.Refresh then TrackerFrame.scrollBar:Refresh() end
    self:RefreshTrackerHover()
end

-- After a redraw the rows under a still mouse may show another quest (rows are
-- reused): the card under it is lit again (every card was drawn unlit), and a
-- row's tooltip is drawn again for what the row shows now, or closed when the
-- row is gone - it used to stay with the quest that was there before.
function QM:RefreshTrackerHover()
    if not TrackerFrame then return end
    for _, card in ipairs(pools.card) do
        if card.inUse and card.IsMouseOver and card:IsShown() and card:IsMouseOver() then PaintCard(card, true) end
    end
    local owner = GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner()
    if type(owner) == "table" and owner.qmTrackerRow then
        if not (owner.inUse and owner:IsShown()) then
            GameTooltip:Hide()
        elseif owner.IsMouseOver and owner:IsMouseOver() then
            local onEnter = owner:GetScript("OnEnter")
            if onEnter then onEnter(owner) end
        end
    end
end

-- The window as tall as its list, up to the height setting (Options ->
-- Tracker -> "Fit the height to the list"). The glass was drawn over the whole
-- set height with one or two quests in it. The top edge stays where it is;
-- the setting is the most it grows to and is never overwritten by this.
function QM:FitTrackerHeight(listHeight)
    if not TrackerFrame or TrackerFrame.minimized or TrackerFrame.sizing then return end
    local t = Settings()
    if not t.fitHeight and not TrackerFrame.fitted then return end
    local maxHeight = math.max(TRACKER_MIN_HEIGHT, tonumber(t.height) or 320)
    local target = maxHeight
    if t.fitHeight and listHeight then
        -- What is around the list: the window less the list's own view
        local chrome
        local frameHeight = TrackerFrame:GetHeight()
        local view = TrackerFrame.scrollFrame and TrackerFrame.scrollFrame:GetHeight()
        if type(frameHeight) == "number" and type(view) == "number" and view > 0 and frameHeight >= view then
            chrome = frameHeight - view
        end
        chrome = chrome or (TrackerFrame.header:GetHeight() + 2 * Edge() + 30)
        target = math.min(maxHeight, math.max(TRACKER_MIN_HEIGHT, math.ceil(chrome + listHeight)))
    end
    TrackerFrame.fitted = t.fitHeight and true or false
    local current = TrackerFrame:GetHeight()
    if type(current) == "number" and math.abs(current - target) < 1 then return end
    if InCombatLockdown() and TrackerFrame:IsProtected() then return end
    if TrackerFrame.AnchorTopLeft then TrackerFrame.AnchorTopLeft() end
    TrackerFrame:SetHeight(target)
end

-- The quest's own text, for the quest log entry it has (cached: it does not
-- change while the quest is in the log). nil where the client has no such call.
local questTextCache = {}
-- Is the quest's full text shown under it? The player decides, with a click
-- on the small line under the quest (or its menu): one text is open at a time
-- (char.questTextOpen), and one the player closed stays closed
-- (char.questTextClosed) although the switch in the settings would show it for
-- the quest the arrow points at. Both belong to the quest in focus: when the
-- arrow goes to another quest they are let go - the old text stayed on screen
-- (the tracker only repainted the highlight, not the layout).
local function SyncTextFocus(self)
    local char = self.db and self.db.char
    if not char then return end
    local id = self.currentWaypoint and self.currentWaypoint.questId or 0
    if self.textFocusId ~= id then
        if self.textFocusId ~= nil then
            char.questTextOpen, char.questTextClosed = nil, nil
        end
        self.textFocusId = id
    end
end

function QM:IsQuestTextShown(questId)
    SyncTextFocus(self)
    local char = self.db and self.db.char
    if char and char.questTextOpen == questId then return true end
    if char and char.questTextClosed == questId then return false end
    local t = self.TrackerSettings and self:TrackerSettings() or (self.db and self.db.profile.tracker)
    return (t and t.showQuestText == true and self.currentWaypoint
        and self.currentWaypoint.questId == questId) and true or false
end

-- What decides which text is on screen: compared with the layout's, it says
-- whether the list has to be drawn again
function QM:QuestTextSignature()
    SyncTextFocus(self)
    local char = self.db and self.db.char or {}
    local t = self.TrackerSettings and self:TrackerSettings() or (self.db and self.db.profile.tracker)
    local focus = (t and t.showQuestText == true and self.currentWaypoint) and self.currentWaypoint.questId or 0
    return tostring(char.questTextOpen) .. "|" .. tostring(char.questTextClosed) .. "|" .. tostring(focus)
end

function QM:SetQuestTextShown(questId, shown)
    if not (self.db and self.db.char) then return end
    SyncTextFocus(self)
    local char = self.db.char
    if shown then
        char.questTextOpen, char.questTextClosed = questId, nil
        -- its text is under its objectives: a folded quest opens with it (2.33.0)
        collapsedQuests[questId] = false
    else
        if char.questTextOpen == questId then char.questTextOpen = nil end
        char.questTextClosed = questId
    end
    if self.UpdateTracker then pcall(self.UpdateTracker, self) end
end

function QM:ToggleQuestText(questId)
    self:SetQuestTextShown(questId, not self:IsQuestTextShown(questId))
end

local questTextMiss = {}   -- [questId] = when it had no text; looked again after a while
function QM:GetQuestFullText(questId)
    local cached = questTextCache[questId]
    if cached then return cached end
    if not (QL and QL.GetQuestText) then return nil end
    -- Every quest asks now (the line that opens the text): one that has none
    -- is not asked again at every layout
    local now = GetTime and GetTime() or 0
    if questTextMiss[questId] and now - questTextMiss[questId] < 4 then return nil end
    local index = self.FindQuestLogIndex and self:FindQuestLogIndex(questId)
    if not index then return nil end
    local description, objectives = QL.GetQuestText(index)
    local text = description
    if not text or text:gsub("%s", "") == "" then text = objectives end
    if not text or text:gsub("%s", "") == "" then
        questTextMiss[questId] = now
        return nil
    end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if #text > 1800 then text = text:sub(1, 1800) .. "..." end
    questTextCache[questId] = text
    return text
end

-- Distances every few seconds: the text only; the layout already reserves
-- the column.
-- The distance to a quest as it is now: the objectives still open, or the
-- hand-in. QuestDistance above gave back what the last full layout had
-- worked out (quest.objectiveDistance, the 3-second cache) - the numbers
-- only moved when something rebuilt the tracker, such as opening the map
-- (player report: "it only updates when I open and close the map").
-- GetDistanceToPoint is cheap (the position is cached for a moment).
function QM:FreshQuestDistance(quest)
    local best
    local function Consider(loc)
        local d = loc and QM:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
        if d and (not best or d < best) then best = d end
    end
    if quest.isComplete == 1 or quest.isComplete == true then
        Consider(QM:GetQuestTurnInLocation(quest.id))
    else
        local places = QM:GetQuestObjectiveLocationsFixed(quest.id)
        if type(places) == "table" then
            for index, objective in ipairs(quest.objectives or {}) do
                if not objective.finished then
                    for _, loc in ipairs(places[index] or {}) do Consider(loc) end
                end
            end
        end
    end
    if best then
        questDistCache[quest.id] = best
        if quest.isComplete then quest.turnInDistance = best else quest.objectiveDistance = best end
        return best
    end
    return QuestDistance(quest)
end

function QM:UpdateQuestDistances()
    if not TrackerFrame or not TrackerFrame:IsShown() then return end
    local t = Settings()
    if t.showDistance == false or t.distanceDisplay == "none" then return end
    -- Standing still the numbers cannot change: nothing to work out
    local x, y, mapId
    if QM.GetPlayerPosition then x, y, mapId = QM:GetPlayerPosition() end
    local last = self._distancesAt
    if x and last and last.x == x and last.y == y and last.mapId == mapId and not self._distancesDirty then return end
    if not last then last = {}; self._distancesAt = last end
    last.x, last.y, last.mapId, self._distancesDirty = x, y, mapId, false
    local relayout = false
    for _, f in ipairs(pools.quest) do
        if f.inUse and f.questData and f.distance:IsShown() then
            SetDistanceText(f, QM:FreshQuestDistance(f.questData))
            local has = (f.distance:GetText() or "") ~= ""
            if has ~= (f.hasDistance or false) then relayout = true end
        end
    end
    -- 2.69.0: the list was in distance order when it was drawn; walking changes the order.
    -- When another open quest has become clearly the nearest, the list is drawn again - at
    -- most every few seconds, and not while the mouse is over the window (nothing moves
    -- under the cursor).
    if not relayout and self:NearestQuestMoved(TrackerFrame, t) then relayout = true end
    if relayout then self:UpdateTracker() end
end

-- Is an open quest further down the list now clearly nearer than the first one shown?
-- Only for the order "nearest first" (not turned round). Distances are the fresh ones
-- UpdateQuestDistances has just worked out (quest.objectiveDistance).
function QM:NearestQuestMoved(frame, t)
    if (t.sortBy or "distance") ~= "distance" or t.sortReverse then return false end
    local now = GetTime and GetTime() or 0
    if now - (self._resortedAt or 0) < 4 then return false end
    if frame and frame.IsMouseOver and frame:IsMouseOver() then return false end
    local first, nearest, nearestDistance
    for _, row in ipairs(self:TrackerQuestRows()) do
        local quest = row.questData
        if quest and not quest.isComplete and not quest.isDungeon and not quest.isRaid then
            local distance = tonumber(quest.objectiveDistance)
            if distance and distance < 99999 then
                if not first then first = quest end
                if not nearestDistance or distance < nearestDistance then nearest, nearestDistance = quest, distance end
            end
        end
    end
    if not (first and nearest) or nearest == first then return false end
    if nearestDistance >= tonumber(first.objectiveDistance) * 0.9 then return false end
    self._resortedAt = now
    return true
end

-- The arrow got a new target: repaint what marks the quest it points at -
-- the card's outline and stripe, the row's glow, the distance chip - and
-- leave every row where it is. A full refresh used to lay the list out
-- again on every click on a quest or an objective.
function QM:RefreshTrackerHighlight()
    if not TrackerFrame or not TrackerFrame.content then return end
    -- Another quest in focus, another text: that is a new layout
    if TrackerFrame.textSignature and self:QuestTextSignature() ~= TrackerFrame.textSignature then
        return self:UpdateTracker()
    end
    -- Minimised, the window shows the arrow's quest: that one needs drawing
    if TrackerFrame.minimized then return self:UpdateTracker() end
    local wp = self.currentWaypoint
    local function Tracked(quest) return wp and quest and wp.questId == quest.id or false end
    -- Where quests are folded unless the arrow is on them, a new target means a new fold: drawn
    -- again, but only then (not for the many arrow targets that change nothing there)
    if Settings().foldOthers == true or Settings().accordion ~= false then
        local total = 0
        for _, f in ipairs(pools.quest) do if f.inUse and f.questData then total = total + 1 end end
        for _, f in ipairs(pools.quest) do
            local quest = f.inUse and f.questData
            if quest then
                local wanted = collapsedQuests[quest.id]
                if wanted == nil then wanted = FoldedByDefault(quest, f.card and f.card.variant, total) end
                if (wanted and true or false) ~= (foldedShown[quest.id] and true or false) then
                    return self:UpdateTracker()
                end
            end
        end
    end
    for _, card in ipairs(pools.card) do
        local row = card.inUse and card.row
        local quest = row and row.inUse and row.questData
        if quest then
            local wasTracked = card.tracked
            card.tracked = Tracked(quest)
            if card.tracked ~= wasTracked and not IsMinimal() then
                UI.AstralFlare(card, card.tracked and card.progress or nil)
            end
            PaintStrip(card, quest)
            PaintCard(card, card == hoveredCard)
        end
    end
    for _, f in ipairs(pools.quest) do
        if f.inUse and f.questData then
            -- the selection shows on the card (as a full redraw draws it): the row's
            -- own glow came back here and went again with the next redraw
            f.selectedGlow:Hide()
            f.selectedBar:Hide()
            if f.distance:IsShown() then SetDistanceText(f, QuestDistance(f.questData)) end
        end
    end
    for _, f in ipairs(pools.line) do
        if f.inUse and f.objectiveData then
            PaintLineSelection(f)
            LineColour(f)
        end
    end
end

-- ----------------------------------------------------------------------------
-- Stepping through the quests from a key or a controller button
-- ----------------------------------------------------------------------------
-- WoW's own gamepad mode reaches the window only through a virtual cursor;
-- with "next quest" / "previous quest" on two buttons the arrow walks down the
-- list as it is shown, and the list scrolls along - no row to aim at, no
-- scroll bar to hit.

-- The quest rows as the tracker shows them, top to bottom
function QM:TrackerQuestRows()
    local rows = {}
    for _, f in ipairs(pools.quest) do
        if f.inUse and f.questData and f:IsShown() then rows[#rows + 1] = f end
    end
    table.sort(rows, function(a, b) return (a.layoutY or 0) < (b.layoutY or 0) end)
    return rows
end

-- Scroll the list just far enough for the row to be seen
function QM:ScrollTrackerTo(row)
    local scroll = TrackerFrame and TrackerFrame.scrollFrame
    if not (scroll and row and row.layoutY) then return end
    local top, height = row.layoutY, row.layoutHeight or 20
    local view = scroll:GetHeight() or 0
    local current = scroll:GetVerticalScroll() or 0
    local range = scroll:GetVerticalScrollRange() or 0
    local target = current
    if top < current then
        target = top - 4
    elseif top + height > current + view then
        target = top + height - view + 4
    end
    target = math.max(0, math.min(range, target))
    if target ~= current then
        UI.SetScroll(scroll, target)
        if TrackerFrame.scrollBar and TrackerFrame.scrollBar.Refresh then TrackerFrame.scrollBar:Refresh() end
    end
end

-- The arrow to the next (step 1) or previous (-1) quest in the list; from
-- the quest it points at now, or from the first or last one. Returns the
-- quest ID it moved to.
function QM:CycleTrackedQuest(step)
    local rows = self:TrackerQuestRows()
    if #rows == 0 then return nil end
    local wp = self.currentWaypoint
    local from = wp and wp.questId
    -- A quest without coordinates takes no waypoint: the arrow stays where
    -- it was. The next press goes on from the quest tried last, not back to
    -- the one the arrow still shows - otherwise it would never get past.
    local last = self.cycleState
    if last and last.waypointQuest == from then from = last.questId end
    local current
    for i, row in ipairs(rows) do
        if row.questData.id == from then current = i end
    end
    local index
    if current then
        index = (current - 1 + step) % #rows + 1
    else
        index = step > 0 and 1 or #rows
    end
    local row = rows[index]
    local questId = row.questData.id
    self:SetWaypointForQuest(questId)
    wp = self.currentWaypoint
    self.cycleState = {questId = questId, waypointQuest = wp and wp.questId}
    self:ScrollTrackerTo(row)
    return questId
end

-- Quest timers every second: the text of the timer lines only
function QM:UpdateQuestTimerDisplays()
    if not TrackerFrame then return end
    local makeText = self.TrackerTimerText
    if not makeText then return end
    local countdown = self.TrackerCountdownText

    -- A timer the game started after the list was drawn (a quest just
    -- accepted: its timer is not listed yet while the list is built) has no
    -- line. The game's own list says which quests run a timer; one that has no
    -- line gets the list drawn again - once per timer, so a quest the tracker
    -- does not show does not redraw it every second.
    local timers = QL.GetQuestTimerList and QL.GetQuestTimerList()
    if timers then
        local seen = self.countdownTried or {}
        self.countdownTried = seen
        for questId in pairs(seen) do
            if not timers[questId] then seen[questId] = nil end
        end
        local drawn, missing = self.drawnTimers, false
        if drawn then wipe(drawn) else drawn = {}; self.drawnTimers = drawn end
        for _, row in ipairs(pools.line) do
            if row.inUse and row.countdownQuestId then drawn[row.countdownQuestId] = true end
        end
        for questId in pairs(timers) do
            local quest = self.activeQuests and self.activeQuests[questId]
            if quest and not quest.isFailed and not drawn[questId] and not seen[questId] then
                seen[questId] = true
                missing = true
            end
        end
        if missing then
            -- The guide plans timed quests first: it has to know of the timer
            if self.Guide and self.Guide.Rebuild then pcall(self.Guide.Rebuild, self.Guide) end
            if self.AutoSelectBestWaypoint then pcall(self.AutoSelectBestWaypoint, self) end
        end
        if missing and not TrackerFrame.minimized and self.UpdateTracker then
            self:UpdateTracker()
            return
        end
    end
    for _, row in ipairs(pools.line) do
        if row.inUse and row.timerQuestId then
            local text = makeText(row.timerQuestId)
            if text and row.text:GetText() ~= "  " .. text then row.text:SetText("  " .. text) end
        elseif row.inUse and row.countdownQuestId and countdown then
            local text = countdown(row.countdownQuestId, row.countdownIndex)
            -- (the guide's tab names the quest before it, 2.78.1)
            if text and row.countdownPrefix then text = row.countdownPrefix .. text end
            if text and row.text:GetText() ~= "  " .. text then row.text:SetText("  " .. text) end
            if self.WarnTimerLow then self:WarnTimerLow(row.countdownQuestId, row.countdownIndex) end
        end
    end
end


-- ============================================================================
-- Tracker Frame Creation
-- ============================================================================

-- ============================================================================
-- Distance Updates (continuous)
-- ============================================================================

-- ============================================================================
-- Frame Pools
-- ============================================================================

-- ============================================================================
-- Zone Helpers
-- ============================================================================

function QM:GetQuestZone(quest)
    if not quest then return L["UNKNOWN"], 0 end

    -- Where the quest giver stands. (This read `startedBy`, a field the
    -- database does not return, so it never ran: every quest was filed under
    -- the zone the PLAYER stood in when handing it in.)
    local mapId
    local dbQuest = QM.DB and QM.DB:GetQuest(quest.id)
    local giver = dbQuest and dbQuest.starters and dbQuest.starters.npcs and dbQuest.starters.npcs[1]
    if giver and QM.DB.GetNPCSpawnLocations then
        local spawns = QM.DB:GetNPCSpawnLocations(giver)
        mapId = spawns and spawns[1] and spawns[1].mapId
    end

    -- The quest log's own zone header is the client's answer, in its
    -- language - preferred for the name when there is one.
    if quest.zone and quest.zone ~= "" then
        return quest.zone, mapId or 0
    end

    if mapId then
        return MapName(mapId) or L["UNKNOWN"], mapId
    end

    mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if mapId then
        return MapName(mapId) or L["UNKNOWN"], mapId
    end

    return L["UNKNOWN"], 0
end

-- Reusable tables for quest sorting (avoid GC pressure)
local _incompleteQuests = {}
local _completedQuests = {}

-- Distance cache: only recalculate distances every DIST_RECALC_INTERVAL seconds
local DIST_RECALC_INTERVAL = 2.0
local lastDistRecalcTime = 0

-- Pre-defined sort comparators (avoid creating closures every call)
local function SortByLevel(a, b)
    local lvlA = tonumber(a.level) or 0
    local lvlB = tonumber(b.level) or 0
    if lvlA ~= lvlB then return lvlA < lvlB end
    return (a.title or "") < (b.title or "")
end

local function SortByObjDistance(a, b)
    local distA = tonumber(a.objectiveDistance) or 999999
    local distB = tonumber(b.objectiveDistance) or 999999
    if distA ~= distB then return distA < distB end
    return (a.title or "") < (b.title or "")
end

local function SortByTurnInDistance(a, b)
    local distA = tonumber(a.turnInDistance) or 999999
    local distB = tonumber(b.turnInDistance) or 999999
    if distA ~= distB then return distA < distB end
    return (a.title or "") < (b.title or "")
end

-- The orders the tracker sorts by (Questie's trackerSortObjectives): nearest
-- first, by level, by zone - the player's own first, then nearest - and by
-- how far along a quest is. Each can be turned round (tracker.sortReverse).
QM.TRACKER_SORTS = {
    {key = "distance", label = "SORT_DISTANCE"},
    {key = "level", label = "SORT_LEVEL"},
    {key = "zone", label = "SORT_ZONE"},
    {key = "progress", label = "SORT_PROGRESS"},
    -- 3.27.0 (Questie 12.15's "By Latest"): the quest taken last first; when each was taken is
    -- the journal's record (Modules\Journal.lua), a quest it has no date for counts as the oldest
    {key = "latest", label = "SORT_LATEST"},
}

-- 3.29.0 (Questie's next version sorts zones and quests apart): the order of the zone groups.
-- "auto": as their quests come (what it always was); "near": the zone with the nearest quest
-- first; "here": the player's own zone first, the others by name; "name": by name.
QM.ZONE_ORDERS = {"auto", "near", "here", "name"}
function QM:OrderZoneGroups(order, byZone, here, how)
    if how ~= "near" and how ~= "here" and how ~= "name" then return order end
    local sorted, nearest = {}, {}
    for i, zone in ipairs(order) do
        sorted[i] = zone
        local best = 999999
        for _, quest in ipairs(byZone[zone] or {}) do
            local d = tonumber(quest.objectiveDistance) or 999999
            if d < best then best = d end
        end
        nearest[zone] = best
    end
    table.sort(sorted, function(a, b)
        if a == b then return false end
        if how == "near" and nearest[a] ~= nearest[b] then return nearest[a] < nearest[b] end
        if how == "here" and (a == here) ~= (b == here) then return a == here end
        return a < b
    end)
    return sorted
end

function QM:SortName(key)
    for _, sort in ipairs(QM.TRACKER_SORTS) do
        if sort.key == key then return L[sort.label] end
    end
    return L["SORT_DISTANCE"]
end

-- How far along a quest is, 0 to 1: each objective's share done
function QM.QuestProgressShare(quest)
    local objectives = quest and quest.objectives
    if type(objectives) ~= "table" or #objectives == 0 then return quest and quest.isComplete and 1 or 0 end
    local sum = 0
    for _, objective in ipairs(objectives) do
        local required = tonumber(objective.required)
        if objective.finished then
            sum = sum + 1
        elseif required and required > 0 then
            sum = sum + math.min(1, (tonumber(objective.current) or 0) / required)
        end
    end
    return sum / #objectives
end

-- The comparison for one list; field is the distance it is nearest by
-- (objectiveDistance for the open quests, turnInDistance for the finished)
function QM:TrackerComparator(field)
    local t = self.db and self.db.profile and self.db.profile.tracker or {}
    local sortBy = t.sortBy or "distance"
    local function Nearer(a, b)
        local distA, distB = tonumber(a[field]) or 999999, tonumber(b[field]) or 999999
        if distA ~= distB then return distA < distB end
        return (a.title or "") < (b.title or "")
    end
    local compare
    if sortBy == "level" then
        compare = SortByLevel
    elseif sortBy == "zone" then
        local here = GetRealZoneText and GetRealZoneText() or ""
        compare = function(a, b)
            local zoneA, zoneB = a.zone or "", b.zone or ""
            if zoneA ~= zoneB then
                if zoneA == here then return true end
                if zoneB == here then return false end
                return zoneA < zoneB
            end
            return Nearer(a, b)
        end
    elseif sortBy == "progress" then
        local Share = QM.QuestProgressShare
        compare = function(a, b)
            local shareA, shareB = Share(a), Share(b)
            if shareA ~= shareB then return shareA > shareB end
            return Nearer(a, b)
        end
    elseif sortBy == "latest" then
        local journal = self.db and self.db.char and self.db.char.journal or {}
        local function Taken(quest)
            local entry = quest and quest.id and journal[quest.id]
            return type(entry) == "table" and tonumber(entry.accepted) or 0
        end
        compare = function(a, b)
            local takenA, takenB = Taken(a), Taken(b)
            if takenA ~= takenB then return takenA > takenB end
            return Nearer(a, b)
        end
    else
        compare = field == "turnInDistance" and SortByTurnInDistance or SortByObjDistance
    end
    if t.sortReverse then
        local forward = compare
        return function(a, b) return forward(b, a) end
    end
    return compare
end

-- Which quests the tracker shows at all. One rule for the active and the
-- ready-to-turn-in lists: the type filters used to apply to the active list
-- only, so a hidden dungeon quest reappeared the moment it was finished.
local function FilterContext()
    local profile = QM.db and QM.db.profile
    local ctx = {
        filter = profile and profile.filter,
        onlyWatched = profile and profile.tracker and profile.tracker.onlyShowWatched,
        zoneFilter = profile and profile.tracker and profile.tracker.zoneFilter,
    }
    if ctx.zoneFilter then
        ctx.zone = GetZoneText and GetZoneText() or ""
        ctx.subZone = GetSubZoneText and GetSubZoneText() or ""
        ctx.mapId = QM.GetPlayerPosition and select(3, QM:GetPlayerPosition()) or nil
    end
    return ctx
end

-- Is there something to do for this quest on this map: its hand-in once it
-- is ready, else an objective still open? The quest log files a quest under
-- the zone it came from, and a Tirisfal quest handed in inside Undercity
-- vanished from the zone filter right where it was to be handed in
-- (QuestMasterCompanion by SushiCode).
local function WorkOnMap(quest, mapId)
    if not mapId then return false end
    local ready = QM.IsQuestReady and QM:IsQuestReady(quest.id) or quest.isComplete == 1 or quest.isComplete == true
    if ready then
        for _, loc in ipairs(QM.GetQuestTurnInLocations and QM:GetQuestTurnInLocations(quest.id) or {}) do
            if loc.mapId == mapId then return true end
        end
        return false
    end
    local locs = QM.GetQuestObjectiveLocationsFixed and QM:GetQuestObjectiveLocationsFixed(quest.id)
    if type(locs) ~= "table" then return false end
    for i, objective in ipairs(quest.objectives or {}) do
        if not objective.finished then
            for _, loc in ipairs(locs[i] or {}) do
                if loc.mapId == mapId then return true end
            end
        end
    end
    return false
end
QM.TrackerWorkOnMap = WorkOnMap

local function PassesFilters(quest, ctx)
    local filter = ctx.filter
    if filter then
        if quest.isRaid and filter.showRaid == false then return false end
        if quest.isDungeon and filter.showDungeon == false then return false end
        if quest.isGroup and not quest.isDungeon and not quest.isRaid and filter.showGroup == false then return false end
        -- The switch existed with nothing behind it: PvP quests are known
        -- now, from the corrected quest tags
        if quest.isPvP and filter.showPvP == false then return false end
        -- Grey quests (Settings > Tracker > Quest filters); one that is ready
        -- to hand in stays
        if filter.showGray == false and quest.isComplete ~= 1 and quest.isComplete ~= true
            and type(quest.questLevel) == "number" and quest.questLevel > 0 then
            local playerLevel = UnitLevel and UnitLevel("player") or 0
            -- Through the compatibility layer, and green up to the range itself: the
            -- same line as the colours, the guide and auto-accept (this one hid a
            -- quest exactly that many levels below, which the game still calls green)
            local green = (QM.QL and QM.QL.GetQuestGreenRange and QM.QL.GetQuestGreenRange()) or 8
            if playerLevel > 0 and quest.questLevel < playerLevel - green then return false end
        end
    end
    if ctx.onlyWatched and quest.logIndex and IsQuestWatched and not IsQuestWatched(quest.logIndex) then
        return false
    end
    if ctx.zoneFilter and quest.zone and quest.zone ~= ""
        and quest.zone ~= ctx.zone and quest.zone ~= ctx.subZone
        and not WorkOnMap(quest, ctx.mapId) then
        return false
    end
    return true
end
QM.TrackerPassesFilters = PassesFilters
QM.TrackerFilterContext = FilterContext

function QM:GetIncompleteQuests()
    -- Reuse table, clear it
    local quests = _incompleteQuests
    wipe(quests)

    local ctx = FilterContext()

    -- Only recalculate distances every DIST_RECALC_INTERVAL seconds
    local now = GetTime()
    local needDistRecalc = (now - lastDistRecalcTime) >= DIST_RECALC_INTERVAL
    if needDistRecalc then
        lastDistRecalcTime = now
    end

    for _, quest in pairs(self.activeQuests or {}) do
        -- Exclude completed quests - they go in separate section
        if not quest.isComplete and PassesFilters(quest, ctx) then
            local dist

            if needDistRecalc then
                -- Full distance recalculation
                dist = 999999

                if QM.DB then
                    -- First try: Quest objective locations
                    local objLocs = self:GetQuestObjectiveLocationsFixed(quest.id)
                    if objLocs then
                        for _, objLocList in pairs(objLocs) do
                            if objLocList then
                                for _, loc in ipairs(objLocList) do
                                    local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                                    if d and d < dist then dist = d end
                                end
                            end
                        end
                    end

                    -- Fallback: Quest start NPC location
                    if dist == 999999 then
                        local dbQuest = QM.DB:GetQuest(quest.id)
                        if dbQuest and dbQuest.starters and dbQuest.starters.npcs and dbQuest.starters.npcs[1] then
                            local npcId = dbQuest.starters.npcs[1]
                            local spawns = QM.DB:GetNPCSpawnLocations(npcId)
                            if spawns and spawns[1] then
                                local d = self:GetDistanceToPoint(spawns[1].x, spawns[1].y, spawns[1].mapId)
                                if d then dist = d end
                            end
                        end
                    end

                    -- Last fallback: Turn-in NPC location
                    if dist == 999999 then
                        local loc = self:GetQuestTurnInLocation(quest.id)
                        if loc then
                            local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                            if d then dist = d end
                        end
                    end
                end

                questDistCache[quest.id] = dist
            else
                -- Use cached distance
                dist = questDistCache[quest.id] or quest.objectiveDistance or 999999
            end

            quest.objectiveDistance = dist
            quests[#quests + 1] = quest
        end
    end

    -- The order chosen (QM.TRACKER_SORTS), maybe turned round
    table.sort(quests, self:TrackerComparator("objectiveDistance"))

    return quests
end

-- Get completed quests sorted based on sort preference
function QM:GetCompletedQuests()
    -- Reuse table, clear it
    local completed = _completedQuests
    wipe(completed)

    local ctx = FilterContext()

    -- Use same distance recalc interval as incomplete quests
    local now = GetTime()
    local needDistRecalc = (now - lastDistRecalcTime) < 0.5  -- Recalc was recent, data is fresh

    for _, quest in pairs(self.activeQuests or {}) do
        if quest.isComplete then
            if PassesFilters(quest, ctx) then
                local turnInDist

                if needDistRecalc or not quest.turnInDistance then
                    -- Calculate turn-in distance
                    turnInDist = 999999
                    local loc = self:GetQuestTurnInLocation(quest.id)
                    if loc then
                        local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                        if d then turnInDist = d end
                    end
                else
                    turnInDist = quest.turnInDistance
                end

                quest.turnInDistance = turnInDist
                completed[#completed + 1] = quest
            end
        end
    end

    -- The order chosen (QM.TRACKER_SORTS), maybe turned round
    table.sort(completed, self:TrackerComparator("turnInDistance"))

    return completed
end

-- ============================================================================
-- Tracker Updates
-- ============================================================================

-- Fonts on the fixed chrome (header, info bar). These are created once, so
-- a font-size change has to be pushed to them explicitly.
-- Who takes a finished quest, and where, in the client's language. nil when
-- the database has no NPC for it or no name in this language.
function QM:GetTurnInText(questId)
    if not (QM.DB and QM.DB.GetQuest) then return nil end
    local dbQuest = QM.DB:GetQuest(questId)
    local npcId = dbQuest and dbQuest.enders and dbQuest.enders.npcs and dbQuest.enders.npcs[1]
    if type(npcId) ~= "number" then return nil end

    local name = QM.Targeting and QM.Targeting.NameFor and QM.Targeting:NameFor(npcId)
    if not name then
        local locale = GetLocale and GetLocale() or "enUS"
        if (locale == "enUS" or locale == "enGB") and QM.DB.GetNPC then
            local npc = QM.DB:GetNPC(npcId)
            name = npc and npc.name
        end
    end
    if not name then return nil end

    local spawns = QM.DB.GetNPCSpawnLocations and QM.DB:GetNPCSpawnLocations(npcId)
    local mapId = spawns and spawns[1] and spawns[1].mapId
    local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local zone = (mapId and mapId ~= here) and MapName(mapId) or nil
    return zone and string.format("%s (%s)", name, zone) or name
end

-- Shared click/hover handlers (defined once, avoid closure allocation per frame)
function QM:GetQuestColor(quest)
    if not quest then return 1, 1, 1 end

    -- Check if color by difficulty is enabled
    if QM.db and QM.db.profile and QM.db.profile.tracker and
       QM.db.profile.tracker.colorByDifficulty == false then
        return 1, 1, 1  -- White if disabled
    end

    -- The same bands as the map pins (QM:GetQuestDifficultyColor). The
    -- tracker had a copy of its own where grey started at a fixed 6 levels
    -- below; the game's grey range grows with level, so quests that still
    -- give full XP were painted as not worth doing.
    local color = self:GetQuestDifficultyColor(tonumber(quest.level), quest.id)
    return color.r, color.g, color.b
end

function QM:GetQuestProgress(quest)
    if not quest or not quest.objectives then return 0 end
    if quest.isComplete then return 1 end

    local total, done = 0, 0
    for _, obj in ipairs(quest.objectives) do
        if obj.required and obj.required > 0 then
            total = total + obj.required
            done = done + (obj.current or 0)
        elseif obj.finished then
            total = total + 1
            done = done + 1
        else
            total = total + 1
        end
    end

    return total > 0 and (done / total) or 0
end

function QM:GetNearestObjectiveDistance(questId)
    -- Fast path: return cached distance if available and recent
    local cached = questDistCache[questId]
    if cached and cached < 999999 then
        return cached
    end
    -- "No location" is an answer too. Without remembering it, every quest
    -- the database cannot place re-ran the whole location search on every
    -- tracker refresh and every tooltip.
    local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local miss = self._distMiss and self._distMiss[questId]
    if miss and miss.map == playerMap and (GetTime() - miss.at) < DIST_RECALC_INTERVAL * 5 then
        return nil
    end

    local minDist = math.huge

    -- Try objective locations first
    local locs = self:GetQuestObjectiveLocationsFixed(questId)
    if locs then
        for _, objLocs in pairs(locs) do
            if objLocs then
                for _, loc in ipairs(objLocs) do
                    local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                    if d and d < minDist then minDist = d end
                end
            end
        end
    end

    -- If no objective location found, try quest start NPC location as fallback
    if minDist == math.huge and QM.DB then
        local dbQuest = QM.DB:GetQuest(questId)
        if dbQuest and dbQuest.starters and dbQuest.starters.npcs and dbQuest.starters.npcs[1] then
            local npcId = dbQuest.starters.npcs[1]
            local spawns = QM.DB:GetNPCSpawnLocations(npcId)
            if spawns and spawns[1] then
                local d = self:GetDistanceToPoint(spawns[1].x, spawns[1].y, spawns[1].mapId)
                if d and d < minDist then minDist = d end
            end
        end
    end

    -- If still no location, try turn-in NPC location
    if minDist == math.huge then
        local loc = self:GetQuestTurnInLocation(questId)
        if loc then
            local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
            if d and d < minDist then minDist = d end
        end
    end

    if minDist == math.huge then
        self._distMiss = self._distMiss or {}
        self._distMiss[questId] = {at = GetTime(), map = playerMap}
        return nil
    end
    return minDist
end

-- ============================================================================
-- Visibility and Settings
-- ============================================================================

-- Set the minimized state explicitly. Auto-minimize needs to drive this to a
-- known state; toggling would flip it the wrong way half the time.
-- True while the player is in a dungeon or raid instance
local function InInstance()
    local inInstance, instanceType = IsInInstance()
    return inInstance and (instanceType == "party" or instanceType == "raid")
end

-- Combat / dungeon rules. Returns hide, minimize.
function QM:GetTrackerContextState()
    local t = QM.db.profile.tracker
    local hide, minimize = false, false

    -- PLAYER_REGEN_DISABLED comes just before the lockdown starts, when
    -- InCombatLockdown() still says no: the events keep the flag
    local inCombat = QM.inCombat
    if inCombat == nil then inCombat = InCombatLockdown() end
    if inCombat then
        if t.hideInCombat then hide = true end
        if t.minimizeInCombat then minimize = true end
    end

    if InInstance() then
        if t.hideInDungeons then hide = true end
        if t.minimizeInDungeons then minimize = true end
    end

    -- A pet battle (MoP): out of the way, as Questie's hideTrackerInPetBattles
    if QM.inPetBattle and t.hideInPetBattles ~= false then hide = true end

    return hide, minimize
end

-- ============================================================================
-- Blizzard Default Tracker Visibility
-- ============================================================================

-- Static popup for confirming ReloadUI when re-enabling the default tracker
StaticPopupDialogs["QUESTMASTER_RELOADUI_BLIZZARD_TRACKER"] = {
    text = L["HIDE_BLIZZARD_TRACKER_RELOAD"],
    button1 = L["YES"],
    button2 = L["NO"],
    OnAccept = function()
        ReloadUI()
    end,
    OnCancel = function()
        -- Revert the setting since user declined the reload
        QM.db.profile.tracker.hideBlizzardTracker = true
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Apply the Blizzard tracker visibility based on the current setting.
-- Must only be called out of combat (QuestWatchFrame contains protected usable
-- quest-item buttons, so hiding/showing it in combat would taint the frame).
function QM:ApplyBlizzardTrackerVisibility()
    if InCombatLockdown() then return end

    -- QuestWatchFrame on the classic line, WatchFrame on Wrath-era builds,
    -- ObjectiveTrackerFrame on the modern ones (which is what WoW Forever ships).
    -- 2.69.0: every one the client has, not the first only - a client with two of them
    -- (an old name kept beside the real tracker) left the real one on screen.
    if not QM.db.profile.tracker.hideBlizzardTracker then return end
    local hooked = QM.blizzardTrackerHooked
    if type(hooked) ~= "table" then
        hooked = {}
        QM.blizzardTrackerHooked = hooked
    end
    local function Hide(frame)
        if not (frame and frame.Hide) then return end
        frame:Hide()
        -- 2.70.0: and invisible too, should the game show it again before the hook below
        -- hides it (report: "still sitting behind the QuestMaster window")
        if frame.SetAlpha then frame:SetAlpha(0) end
        -- Prevent the default UI from re-showing it. A hook, not SetScript: the
        -- frame's own OnShow stays Blizzard's. WoW Forever's tracker shows itself
        -- during fights and is protected then, so it goes when the fight ends
        -- (PLAYER_REGEN_ENABLED calls this again), as Questie does it.
        if not hooked[frame] and frame.HookScript then
            hooked[frame] = true
            frame:HookScript("OnShow", function(self)
                if not QM.db.profile.tracker.hideBlizzardTracker then return end
                if InCombatLockdown() and self:IsProtected() then return end
                self:Hide()
            end)
        end
    end
    local function Each(fn)
        fn(QuestWatchFrame)
        if WatchFrame ~= QuestWatchFrame then fn(WatchFrame) end
        if ObjectiveTrackerFrame ~= QuestWatchFrame and ObjectiveTrackerFrame ~= WatchFrame then fn(ObjectiveTrackerFrame) end
    end
    Each(Hide)
    -- 2.70.0: and watched. The frame can come later than this call (the game loads its tracker
    -- on its own time) or be shown by something that is not its OnShow; every few seconds
    -- whatever is on screen goes again. Cheap: a look at up to three frames.
    if not QM.blizzardTrackerWatch and C_Timer and C_Timer.NewTicker then
        QM.blizzardTrackerWatch = C_Timer.NewTicker(3, function()
            if not QM.db.profile.tracker.hideBlizzardTracker then return end
            Each(function(frame)
                if not (frame and frame.IsShown and frame:IsShown()) then return end
                -- a protected tracker is left alone in a fight (PLAYER_REGEN_ENABLED calls this again)
                if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then return end
                Hide(frame)
            end)
        end)
    end
    -- Re-enabling is handled via ReloadUI, so no else branch needed
end

-- Called from the settings toggle. Wraps the value change with a combat check
-- and, when the user is re-enabling the default tracker, prompts for ReloadUI.
function QM:SetHideBlizzardTracker(newValue)
    if InCombatLockdown() then
        print(L["MSG_PREFIX"] .. " " .. L["HIDE_BLIZZARD_TRACKER_COMBAT"])
        return
    end

    if newValue then
        -- Hiding the Blizzard tracker – can be done live
        QM.db.profile.tracker.hideBlizzardTracker = true
        self:ApplyBlizzardTrackerVisibility()
    else
        -- Re-enabling – the OnShow hook and lost event registrations mean we
        -- need a full UI reload to restore the default tracker properly.
        QM.db.profile.tracker.hideBlizzardTracker = false
        StaticPopup_Show("QUESTMASTER_RELOADUI_BLIZZARD_TRACKER")
    end
end

-- ============================================================================
-- Waypoint Functions
-- ============================================================================

-- `announce`: the player chose this (a click in the tracker, its menu), so
-- the chat says where the arrow goes. The arrow moving on by itself (at
-- login, after an objective, the guide) says nothing - A player: a row of
-- "Waypoint:" lines after every login.
function QM:SetWaypointForQuest(questId, announce)
    local quest = self.activeQuests[questId]
    if not quest then return end

    for i, obj in ipairs(quest.objectives) do
        if not obj.finished then
            self:SetWaypointForObjective(questId, i, announce)
            return
        end
    end

    -- No objective left to go to, but not ready either (the client has not
    -- sent the objectives yet, or the quest failed): not the hand-in
    if self.IsQuestReady and not self:IsQuestReady(questId) then
        if announce and not quest.noLocationWarned then
            print(L["MSG_PREFIX"] .. " " .. L["NO_LOCATION_DATA"] .. " " .. ((self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title))
            quest.noLocationWarned = true
        end
        return
    end

    local loc = self:GetQuestTurnInLocation(questId)
    if loc then
        -- isManual = true to prevent auto-select from overriding user choice
        self:SetWaypoint(questId, 0, loc.x, loc.y, loc.mapId,
            ((self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title) .. L["TURN_IN_SUFFIX"], true)
    end
end

function QM:SetWaypointForObjective(questId, objIndex, announce)
    local quest = self.activeQuests[questId]
    if not quest then return end

    local obj = quest.objectives[objIndex]
    if not obj then return end

    local locs = self:GetQuestObjectiveLocationsFixed(questId)
    if locs and locs[objIndex] and #locs[objIndex] > 0 then
        local closest, minDist = nil, math.huge
        for _, loc in ipairs(locs[objIndex]) do
            local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
            if d and d < minDist then
                minDist = d
                closest = loc
            end
        end

        if closest then
            -- isManual = true to prevent auto-select from overriding user choice
            -- The arrow's label and the chat line in the language QuestMaster shows
            local label = (self.ShownObjective and self:ShownObjective(questId, objIndex)) or obj.text
            self:SetWaypoint(questId, objIndex, closest.x, closest.y, closest.mapId, label, true)
            -- 3.15.2: unless the lines in the own chat are switched off (announce.ownChat)
            local said = self.db and self.db.profile and self.db.profile.announce
            if announce and not (said and said.ownChat == false) then
                print(L["MSG_PREFIX"] .. " " .. L["WAYPOINT"] .. ": " .. (label or L["OBJECTIVE"]))
            end
        end
    else
        -- Said when the player asked for this quest, once
        if announce and not quest.noLocationWarned then
            print(L["MSG_PREFIX"] .. " " .. L["NO_LOCATION_DATA"] .. " " .. ((self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title))
            quest.noLocationWarned = true
        end
    end
end

-- Where the quest's arrow would go - the nearest place of its first open
-- objective, else the hand-in - without setting it (TomTom gets it)
function QM:QuestTargetPlace(questId)
    local quest = self.activeQuests and self.activeQuests[questId]
    if not quest then return nil end
    local title = (self.ShownTitle and self:ShownTitle(questId, quest.title)) or quest.title
    for i, obj in ipairs(quest.objectives or {}) do
        if not obj.finished then
            local locs = self:GetQuestObjectiveLocationsFixed(questId)
            local best, bestDistance
            for _, loc in ipairs(locs and locs[i] or {}) do
                local d = self:GetDistanceToPoint(loc.x, loc.y, loc.mapId)
                if d and (not bestDistance or d < bestDistance) then best, bestDistance = loc, d end
            end
            if best then return {x = best.x, y = best.y, mapId = best.mapId, title = title, kind = "objective"} end
            return nil
        end
    end
    local loc = self:GetQuestTurnInLocation(questId)
    if loc then return {x = loc.x, y = loc.y, mapId = loc.mapId, title = title .. L["TURN_IN_SUFFIX"], kind = "turnin"} end
    return nil
end

-- The menu items for a quest in the log: the tracker's, and the guide's for
-- a step whose quest is in the log.
function QM:QuestMenuItems(q)
    local hasNote = QM:HasQuestNote(q.id)
    local items = QM:QuestMenuItemList(q, hasNote)
    -- VoiceOver reads the quest (Questie's play button), only when VoiceOver is there
    if QM.VoiceOverAvailable and QM:VoiceOverAvailable(q.id) then
        table.insert(items, 3, {text = QM.VoiceOverLabel and QM:VoiceOverLabel() or L["VOICEOVER_PLAY"], icon = "note",
            func = function() QM:VoiceOverToggle(q.id) end})
    end
    -- Questie's Wowhead link, after "Link in chat" (Settings > Tracker)
    if QM.WowheadLinkShown and QM:WowheadLinkShown() and QM.ShowWowheadLink then
        local at = #items + 1
        for i, item in ipairs(items) do if item.isLink then at = i + 1 break end end
        table.insert(items, at, {text = L["WOWHEAD_LINK"], icon = "chain", func = function()
            QM:ShowWowheadLink(q.id, q.title)
        end})
    end
    -- Shortest Path Forever (2.73.0): a journey there - flights, boats, portals - with
    -- about how long it takes; only when that addon is there
    if QM.ShortestPathAPI and QM:ShortestPathAPI() then
        local place = QM:QuestTargetPlace(q.id)
        local minutes = place and QM:ShortestPathMinutes(place.mapId, place.x, place.y)
        local text = minutes and string.format(L["SPF_PLAN_JOURNEY_TIME"], minutes) or L["SPF_PLAN_JOURNEY"]
        table.insert(items, 3, {text = text, icon = "navigate", func = function()
            local target = QM:QuestTargetPlace(q.id)
            if target then QM:PlanShortestPath(target.title, target.mapId, target.x, target.y, target.kind)
            else print(L["MSG_PREFIX"] .. " " .. L["NO_LOCATION_DATA"] .. " " .. (q.title or "")) end
        end})
    end
    -- TomTom (Questie's "Set TomTom target"), only when TomTom is there - not
    -- Shortest Path's stand-in for it, which has its own entry above
    if QM.TomTomAvailable and QM:TomTomAvailable()
        and not (QM.ShortestPathAPI and QM:ShortestPathAPI() and QM:TomTomIsShortestPath()) then
        table.insert(items, 3, {text = L["TOMTOM_WAYPOINT"], icon = "navigate", func = function()
            local place = QM:QuestTargetPlace(q.id)
            if place then QM:SetTomTomTarget(place.title, place.mapId, place.x, place.y)
            else print(L["MSG_PREFIX"] .. " " .. L["NO_LOCATION_DATA"] .. " " .. (q.title or "")) end
        end})
    end
    return items
end

function QM:QuestMenuItemList(q, hasNote)
    return {
        {text = q.title, isTitle = true},
        {text = (QM.FocusedQuest and QM:FocusedQuest() == q.id) and L["UNFOCUS_QUEST"] or L["FOCUS_QUEST"], icon = "focus_on",
            func = function() QM:ToggleFocusQuest(q.id) end},
        {text = L["SET_WAYPOINT"], icon = "navigate", isWaypoint = true, func = function() QM:SetWaypointForQuest(q.id, true) end},
        {text = L["OPEN_IN_LOG"], icon = "quests", func = function() QM:OpenQuestLog(q.id) end},
        {text = L["SHOW_ON_MAP"], icon = "zone", func = function() QM:ShowQuestOnMap(q.id) end},
        {text = L["LINK_IN_CHAT"], icon = "chain", isLink = true, func = function() QM:LinkQuestToChat(q.id) end},
        {text = (foldedShown[q.id] or (foldedShown[q.id] == nil and collapsedQuests[q.id]))
                and L["EXPAND_QUEST"] or L["COLLAPSE_QUEST"], icon = "quests", func = function()
            local folded = foldedShown[q.id]
            if folded == nil then folded = collapsedQuests[q.id] and true or false end
            collapsedQuests[q.id] = not folded
            pcall(QM.UpdateTracker, QM)
        end},
        {text = QM:IsQuestTextShown(q.id) and L["HIDE_QUEST_TEXT"] or L["SHOW_QUEST_TEXT"], icon = "note", func = function()
            QM:SetQuestTextShown(q.id, not QM:IsQuestTextShown(q.id))
        end},
        {text = hasNote and L["EDIT_NOTE"] or L["ADD_NOTE"], icon = "note", isNote = true, func = function()
            QM:ShowQuestNoteDialog(q.id, q.title)
        end},
        {text = L["SHARE_QUEST"], icon = "share", func = function() QM:ShareQuest(q.id) end},
        {text = L["ABANDON_QUEST"], icon = "abandon", isDanger = true, func = function() QM:AbandonQuest(q.id) end},
    }
end

function QM:ShowQuestContextMenu(qf)
    if not qf or not qf.questData then return end
    self:ShowContextMenu(self:QuestMenuItems(qf.questData))
end

-- A small menu at the cursor, or under `anchor`.
-- items: {text, func, icon, isTitle, isDanger, isNote, checked, keepOpen}, or
-- a function returning them - then a keepOpen item (a switch) leaves the
-- menu open and draws it again with the new state.
function QM:ShowContextMenu(items, anchor)
    local build
    if type(items) == "function" then
        build = items
        items = build()
    end
    if not items or #items == 0 then return end

    if not QM.contextMenu then
        QM.contextMenu = CreateFrame("Frame", "QMContextMenu", UIParent, "BackdropTemplate")
        QM.contextMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        QM.contextMenu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets = {left = 1, right = 1, top = 1, bottom = 1}
        })
        UI.WindowTrim(QM.contextMenu, 9)
        QM.contextMenu:EnableMouse(true)
        QM.contextMenu:Hide()
        QM.contextMenu.pool = {}

        QM.contextMenu:SetScript("OnLeave", function(self)
            C_Timer.After(0.1, function()
                if QM.contextMenu and not QM.contextMenu:IsMouseOver() then
                    QM.contextMenu:Hide()
                end
            end)
        end)
        -- A click beside it closes it (2.33.1): opened and never entered, it stayed until a
        -- line was chosen. Not a click on the button that opened it - that one toggles it.
        QM.contextMenu:SetScript("OnUpdate", function(self)
            if not IsMouseButtonDown then return end
            if not (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) then return end
            if self:IsMouseOver() then return end
            if self.anchor and self.anchor.IsMouseOver and self.anchor:IsMouseOver() then return end
            self:Hide()
        end)
        -- Escape closes it too
        if UISpecialFrames then table.insert(UISpecialFrames, "QMContextMenu") end
    end

    local menu = QM.contextMenu
    -- Colours every time: the theme may have changed since
    menu:SetBackdropColor(DESIGN.bgDarkest[1], DESIGN.bgDarkest[2], DESIGN.bgDarkest[3], 0.98)
    menu:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.9)

    local function TextColour(btn)
        local item = btn.item
        local r, g, b
        if item.isTitle then
            r, g, b = DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3]
        elseif item.isDanger then
            r, g, b = UI.Tone(1, 0.33, 0.33)
        elseif item.isNote then
            r, g, b = UI.Tone(0.53, 0.8, 1)
        else
            r, g, b = DESIGN.textWhite[1], DESIGN.textWhite[2], DESIGN.textWhite[3]
        end
        btn.text:SetTextColor(r, g, b)
        -- The icon a little quieter than its words
        btn.icon:SetVertexColor(r * 0.8, g * 0.8, b * 0.8)
    end

    -- The same buttons every time: this used to create a new set on every
    -- right-click and leave the old ones behind
    for _, btn in ipairs(menu.pool) do btn:Hide() end

    -- another menu in it: no longer the view menu (drawn again in place, it still is)
    if menu.build ~= build then menu.viewMenu = nil end
    menu.build = build
    -- Wide enough for its longest line
    local width = 190
    if not menu.measure then
        menu.measure = menu:CreateFontString(nil, "OVERLAY")
        menu.measure:Hide()
    end
    menu.measure:SetFont(QM:GetFont(), FONT_QUEST, "")
    for _, item in ipairs(items) do
        menu.measure:SetText(item.text or "")
        width = math.max(width, math.ceil((menu.measure:GetStringWidth() or 0) + 52))
    end
    width = math.min(width, 320)
    -- Taller rows with the controller-friendly sizes: the gamepad mode's
    -- cursor has to land on one of them
    local step = (QM.Gamepad and QM.Gamepad.Friendly()) and 30 or 22
    menu:SetSize(width, #items * step + 16)

    for n, item in ipairs(items) do
        local btn = menu.pool[n]
        if not btn then
            btn = CreateFrame("Button", nil, menu, "BackdropTemplate")
            btn:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
            btn.icon = btn:CreateTexture(nil, "ARTWORK")
            btn.icon:SetSize(12, 12)
            btn.icon:SetPoint("LEFT", 8, 0)
            btn.text = btn:CreateFontString(nil, "OVERLAY")
            btn.text:SetFont(QM:GetFont(), FONT_QUEST, "")
            btn.text:SetJustifyH("LEFT")
            btn.text:SetWordWrap(false)
            btn.sep = btn:CreateTexture(nil, "ARTWORK")
            btn.sep:SetHeight(1)
            btn.sep:SetPoint("BOTTOMLEFT", 4, -2)
            btn.sep:SetPoint("BOTTOMRIGHT", -4, -2)
            btn:SetScript("OnClick", function(self)
                local item = self.item
                local again = item and item.keepOpen and menu.build
                if not again then menu:Hide() end
                if item and item.func then
                    -- Said to the controller module, so that a call the game
                    -- blocks can be named with the menu line that made it
                    if QM.Gamepad then QM.Gamepad.lastAction = item.text end
                    -- A failing action stays in this click: it must not
                    -- come up as an error of the menu
                    local ok, err = pcall(item.func)
                    if not ok and QM.db and QM.db.profile and QM.db.profile.debug then
                        print(L["MSG_PREFIX"] .. " " .. tostring(err))
                    end
                end
                if again then
                    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                    QM:ShowContextMenu(menu.build, menu.anchor or false)
                end
            end)
            btn:SetScript("OnEnter", function(self)
                if self.item.isTitle then return end
                self:SetBackdropColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.15)
                if not self.item.isDanger and not self.item.isNote then
                    self.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
                    self.icon:SetVertexColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
                end
            end)
            btn:SetScript("OnLeave", function(self)
                self:SetBackdropColor(0, 0, 0, 0)
                TextColour(self)
            end)
            menu.pool[n] = btn
        end
        btn.item = item
        btn:SetSize(width - 12, step - 2)
        btn:ClearAllPoints()
        btn:SetPoint("TOP", 0, -6 - (n - 1) * step)
        btn:SetBackdropColor(0, 0, 0, 0)
        btn.text:SetText(item.text or "")
        local iconPath = item.iconPath or (item.icon and UI.Icon(item.icon))
        -- A switch: a tick when on, an empty ring when off
        if item.checked ~= nil then iconPath = UI.Icon(item.checked and "done" or "ring") end
        btn.icon:SetTexture(iconPath)
        btn.icon:SetShown(iconPath and true or false)
        btn.text:ClearAllPoints()
        btn.text:SetPoint("LEFT", (iconPath or item.checked ~= nil) and 26 or 8, 0)
        btn.text:SetPoint("RIGHT", -6, 0)
        TextColour(btn)
        if item.checked then
            btn.icon:SetVertexColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        elseif item.checked == false then
            btn.icon:SetVertexColor(UI.Tone(0.45, 0.46, 0.5))
        elseif item.iconPath then
            btn.icon:SetVertexColor(1, 1, 1)   -- the game's own coloured symbols
        end
        btn.sep:SetColorTexture(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.5)
        btn.sep:SetShown(item.isTitle and true or false)
        if item.isTitle then btn:Disable() else btn:Enable() end
        btn:Show()
    end

    -- Under the anchor, or at the cursor. Drawn again in place (a switch
    -- flipped): no fade, it stays where it is.
    local redraw = menu:IsShown() and anchor ~= nil
    -- 3.12.3: it opens where there is room - upwards near the bottom of the screen, to the left
    -- near its right edge (a player: "drawn downward below the visible screen")
    local menuW, menuH = menu:GetWidth() or 0, menu:GetHeight() or 0
    if menu.SetClampedToScreen then menu:SetClampedToScreen(true) end
    if anchor then
        menu.anchor = anchor
        menu:ClearAllPoints()
        local bottom = anchor.GetBottom and anchor:GetBottom()
        local aScale = (anchor.GetEffectiveScale and anchor:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
        if bottom and bottom * aScale - menuH - 2 < 0 then
            menu:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 2)
        else
            menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
        end
    elseif anchor == nil then
        menu.anchor = nil
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        x, y = x / scale, y / scale
        local up = y - menuH < 0
        local left = x + menuW > (UIParent:GetWidth() or x + menuW)
        local point = (up and "BOTTOM" or "TOP") .. (left and "RIGHT" or "LEFT")
        menu:ClearAllPoints()
        menu:SetPoint(point, UIParent, "BOTTOMLEFT", x, y)
    end
    menu:Show()
    if not redraw then UI.FadeIn(menu, 0.12, 0) end
end

-- The header's view menu: the order, what the list holds, and the switches
-- a player reaches for while playing - without opening the settings. Every
-- line is the same setting as in the settings window.
function QM:ViewMenuItems()
    local p = QM.db.profile
    local t = Settings()
    local function Refresh() QM:UpdateTracker() end
    local function Switch(text, on, set)
        return {text = text, checked = on and true or false, keepOpen = true, func = function() set(not on) end}
    end
    local items = {
        {text = L["SORT_BY"], isTitle = true},
        {text = L["VIEW_SECTION_LIST"], isTitle = true},
        Switch(L["ZONE_FILTER"], t.zoneFilter, function(v) t.zoneFilter = v; Refresh() end),
        Switch(L["GROUP_BY_ZONE"], t.groupByZone, function(v) t.groupByZone = v; Refresh() end),
        Switch(L["COLLAPSE_COMPLETED"], t.collapseCompleted, function(v) t.collapseCompleted = v; Refresh() end),
        Switch(L["SHOW_COMPLETED"], t.showCompleted ~= false, function(v) t.showCompleted = v; Refresh() end),
        -- 2.33.0's accordion, where the other list switches are (2.34.1)
        Switch(L["TRACKER_ACCORDION"], t.accordion ~= false, function(v) t.accordion = v; Refresh() end),
        Switch(L["DISPLAY_MODE_COMPACT"], t.displayMode == "compact",
            function(v)
                -- off: back to the layout before it (dense or roomy), not always the roomy one
                if v then
                    if t.displayMode ~= "compact" then t.displayModeBefore = t.displayMode or "dense" end
                    t.displayMode = "compact"
                else
                    t.displayMode = t.displayModeBefore or "dense"
                    t.displayModeBefore = nil
                end
                Refresh()
            end),
        {text = L["VIEW_SECTION_SHOW"], isTitle = true},
    }
    -- Every order (QM.TRACKER_SORTS) under "Sort by", then turning it round
    local at = 2
    for _, sort in ipairs(QM.TRACKER_SORTS) do
        local key = sort.key
        table.insert(items, at, Switch(L[sort.label], (t.sortBy or "distance") == key,
            function() t.sortBy = key; Refresh() end))
        at = at + 1
    end
    table.insert(items, at, Switch(L["SORT_REVERSE"], t.sortReverse == true,
        function(v) t.sortReverse = v; Refresh() end))
    if QM.Guide then
        items[#items + 1] = Switch(L["TAB_GUIDE"], QM.Guide:IsShown(), function(v)
            if v then
                p.guide.attachToTracker = true
                QM.Guide:Show()
            else
                QM.Guide:Hide()
            end
        end)
    end
    if p.arrow then
        items[#items + 1] = Switch(L["NAVIGATION_ARROW"], p.arrow.enabled, function(v)
            p.arrow.enabled = v
            if QM.UpdateArrowVisibility then QM:UpdateArrowVisibility() end
        end)
    end
    if p.arrow and QM.WorldMarker and QM.WorldMarker.Supported and QM.WorldMarker.Supported() then
        items[#items + 1] = Switch(L["WORLD_MARKER"], p.arrow.worldMarker ~= false,
            function(v) p.arrow.worldMarker = v end)
    end
    -- Yards or meters
    if p.arrow and QM.SetDistanceUnit then
        items[#items + 1] = Switch(L["VIEW_METERS"], QM:DistanceInMeters(),
            function(v) QM:SetDistanceUnit(v and "meters" or "yards") end)
    end
    -- The goal as a card, the next ones under it, the rest as lines
    if p.tracker then
        items[#items + 1] = Switch(L["VIEW_FOCUS"], QM:FocusLayoutOn(), function(v)
            QM:SetFocusLayout(v)
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    end
    if p.map then
        items[#items + 1] = Switch(L["VIEW_MAP_PINS"], p.map.enableWorldMap, function(v)
            p.map.enableWorldMap = v
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    end
    if QM.Journal then
        items[#items + 1] = {text = L["JOURNAL"], icon = "quests", func = function() QM.Journal:Toggle() end}
    end
    -- The designs are new looks for the whole tracker: one click to the choice
    if QM.Design and QM.ToggleSettings then
        items[#items + 1] = {text = L["VIEW_DESIGNS"], icon = "settings", func = function()
            if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) then QM:ToggleSettings() end
            -- straight to the look (2.41.0: its own tab)
            if QM.SelectTab then QM:SelectTab("appearance") end
        end}
    end
    if QM.Townsfolk then
        items[#items + 1] = Switch(L["TOWNSFOLK"], QM.Townsfolk:IsEnabled(),
            function(v) QM.Townsfolk:SetEnabled(v) end)
    end
    if QM.LevelAnnounce then
        items[#items + 1] = Switch(L["ANNOUNCE_LEVEL_UP"], QM.LevelAnnounce:IsEnabled(),
            function(v) QM.LevelAnnounce:SetEnabled(v) end)
    end
    items[#items + 1] = Switch(L["LOCK_FRAMES"], p.lockFrames, function(v)
        p.lockFrames = v
        QM:UpdateLockIcon()
    end)
    -- One click: the arrow to the closest flight master, inn, mailbox...
    if QM.Townsfolk then
        items[#items + 1] = {text = L["TOWN_NEAREST_TITLE"], isTitle = true}
        -- (AlteredIgor asked for the profession trainer and the auction house)
        for _, key in ipairs({"flightmaster", "innkeeper", "mailbox", "repair", "classtrainer",
                "profession", "auctioneer"}) do
            local c = QM.Townsfolk.BY_KEY[key]
            items[#items + 1] = {text = L[c.label], iconPath = c.icon,
                func = function() QM.Townsfolk:GoToNearest(key) end}
        end
    end
    -- 3.20.0: simple mode (Modules\SimpleMode.lua) on top - the menu closes, a reload is offered
    if QM.SimpleMode then
        table.insert(items, 1, {text = L["SIMPLE_MODE_ON"], checked = QM.SimpleMode:IsOn(),
            func = function() QM.SimpleMode:Toggle() end})
    end
    return items
end

function QM:ShowViewMenu(anchor)
    -- A second click on the button closes it (2.33.1)
    local menu = QM.contextMenu
    if menu and menu:IsShown() and menu.viewMenu and anchor and menu.anchor == anchor then
        menu:Hide()
        return
    end
    self:ShowContextMenu(function() return QM:ViewMenuItems() end, anchor)
    if QM.contextMenu then QM.contextMenu.viewMenu = true end
end

-- ----------------------------------------------------------------------------
-- Window style
-- ----------------------------------------------------------------------------

-- Glass <-> minimal, from the header. The same setting as Options -> Tracker
-- -> Window style; the window is redrawn at once.
function QM:ToggleWindowStyle()
    local t = Settings()
    t.windowStyle = (t.windowStyle == "minimal") and "glass" or "minimal"
    if self.UpdateTracker then self:UpdateTracker() end
    return t.windowStyle
end

-- Sort Dropdown Menu (premium styled)
function QM:ShowSortDropdown(anchor)
    if not QM.sortDropdown then
        local dropdown = CreateFrame("Frame", "QMSortDropdown", UIParent, "BackdropTemplate")
        dropdown:SetSize(110, 28 + #QM.TRACKER_SORTS * 22)
        dropdown:SetFrameStrata("FULLSCREEN_DIALOG")
        dropdown:SetFrameLevel(100)
        dropdown:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets = {left = 1, right = 1, top = 1, bottom = 1}
        })
        dropdown:SetBackdropColor(DESIGN.bgDarkest[1], DESIGN.bgDarkest[2], DESIGN.bgDarkest[3], 0.98)
        dropdown:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.9)
        dropdown:Hide()

        -- Close on click outside (not on mouseleave to avoid info bar conflict)
        dropdown:SetScript("OnShow", function(self)
            self:SetScript("OnUpdate", function(s)
                if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then
                    if not s:IsMouseOver() then
                        s:Hide()
                    end
                end
            end)
        end)

        local sortOptions = {}
        for _, sort in ipairs(QM.TRACKER_SORTS) do
            sortOptions[#sortOptions + 1] = {key = sort.key, label = L[sort.label]}
        end

        local title = dropdown:CreateFontString(nil, "OVERLAY")
        title:SetFont(QM:GetFont(), 9, "")
        title:SetPoint("TOP", 0, -8)
        title:SetText(UI.AccentCode() .. L["SORT_BY"] .. "|r")

        -- Separator under title
        local sep = dropdown:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", 6, -20)
        sep:SetPoint("TOPRIGHT", -6, -20)
        sep:SetColorTexture(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.5)

        dropdown.buttons = {}
        for i, opt in ipairs(sortOptions) do
            local btn = CreateFrame("Button", nil, dropdown, "BackdropTemplate")
            btn:SetSize(100, 20)
            btn:SetPoint("TOP", 0, -22 - (i-1) * 22)
            btn:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
            btn:SetBackdropColor(0, 0, 0, 0)

            -- Check indicator (dot style)
            btn.check = btn:CreateTexture(nil, "ARTWORK")
            btn.check:SetSize(6, 6)
            btn.check:SetPoint("LEFT", 8, 0)
            btn.check:SetTexture(QM.UI.Icon("disc"))
            btn.check:SetVertexColor(0.35, 0.85, 0.45)
            btn.check:Hide()

            btn.text = btn:CreateFontString(nil, "OVERLAY")
            btn.text:SetFont(QM:GetFont(), 9, "")
            btn.text:SetPoint("LEFT", 18, 0)
            btn.text:SetText(opt.label)
            btn.text:SetTextColor(DESIGN.textWhite[1], DESIGN.textWhite[2], DESIGN.textWhite[3])

            btn.sortKey = opt.key
            btn:SetScript("OnClick", function(self)
                QM.db.profile.tracker.sortBy = self.sortKey
                QM:UpdateTracker()
                dropdown:Hide()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)
            btn:SetScript("OnEnter", function(self)
                self:SetBackdropColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.15)
                self.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
            end)
            btn:SetScript("OnLeave", function(self)
                self:SetBackdropColor(0, 0, 0, 0)
                local isSelected = QM.db.profile.tracker.sortBy == self.sortKey
                if isSelected then
                    self.text:SetTextColor(DESIGN.success[1], DESIGN.success[2], DESIGN.success[3])
                else
                    self.text:SetTextColor(DESIGN.textWhite[1], DESIGN.textWhite[2], DESIGN.textWhite[3])
                end
            end)

            dropdown.buttons[opt.key] = btn
        end

        QM.sortDropdown = dropdown
    end

    -- Update checkmarks
    local currentSort = QM.db.profile.tracker.sortBy or "distance"
    for key, btn in pairs(QM.sortDropdown.buttons) do
        if key == currentSort then
            btn.check:Show()
            btn.text:SetTextColor(DESIGN.success[1], DESIGN.success[2], DESIGN.success[3])
        else
            btn.check:Hide()
            btn.text:SetTextColor(DESIGN.textWhite[1], DESIGN.textWhite[2], DESIGN.textWhite[3])
        end
    end

    -- Position below anchor
    QM.sortDropdown:ClearAllPoints()
    QM.sortDropdown:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
    QM.sortDropdown:Show()
end

-- Find quest log index by quest ID (indices change when quests are added/removed)
-- Expands collapsed headers temporarily to find quests hidden under them
function QM:FindQuestLogIndex(questId)
    -- The client's direct answer first (C_QuestLog.GetLogIndexForQuestID where
    -- it exists), the walk through the log only after
    if QL.LogIndexForQuestID then
        local index = QL.LogIndexForQuestID(questId)
        if index then return index end
    end
    local numEntries = GetNumQuestLogEntries() or 0
    for i = 1, numEntries do
        local _, _, _, isHeader, _, _, _, qId = GetQuestLogTitle(i)
        -- Fallback: use GetQuestID if GetQuestLogTitle doesn't return questId
        if not isHeader and not qId then qId = QL.QuestIDAtIndex(i) end
        if not isHeader and qId == questId then
            return i
        end
    end

    -- Quest not found - it may be under a collapsed header. Not while the
    -- player has the quest log open: opening and closing its headers redraws
    -- it and scrolls the quest text back to the top.
    if ExpandQuestHeader and not (QM.QuestLogOnScreen and QM:QuestLogOnScreen()) then
        local collapsedHeaders = {}
        for i = 1, numEntries do
            local title, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
            if isHeader and isCollapsed then
                collapsedHeaders[title] = true
            end
        end
        if next(collapsedHeaders) then
            ExpandQuestHeader(0)
            numEntries = GetNumQuestLogEntries()
            local foundIndex = nil
            for i = 1, numEntries do
                local _, _, _, isHeader, _, _, _, qId = GetQuestLogTitle(i)
                if not isHeader and not qId then qId = QL.QuestIDAtIndex(i) end
                if not isHeader and qId == questId then
                    foundIndex = i
                    break
                end
            end
            -- Restore collapsed headers
            if CollapseQuestHeader then
                numEntries = GetNumQuestLogEntries()
                for i = numEntries, 1, -1 do
                    local title, _, _, isHeader = GetQuestLogTitle(i)
                    if isHeader and collapsedHeaders[title] then
                        CollapseQuestHeader(i)
                    end
                end
            end
            return foundIndex
        end
    end

    return nil
end

function QM:AbandonQuest(questId)
    local q = self.activeQuests[questId]
    if not q then return end

    local logIndex = self:FindQuestLogIndex(questId)
    if logIndex then
        SelectQuestLogEntry(logIndex)
        SetAbandonQuest()
        AbandonQuest()
        print(L["MSG_PREFIX"] .. " " .. L["MSG_ABANDONED"] .. " " .. ((self.ShownTitle and self:ShownTitle(questId, q.title)) or q.title or L["QUEST_LABEL"]))
    else
        print(L["MSG_PREFIX"] .. " " .. L["MSG_QUEST_NOT_FOUND"])
    end
end

function QM:ShareQuest(questId)
    local q = self.activeQuests[questId]
    if not q then return end

    local logIndex = self:FindQuestLogIndex(questId)
    if logIndex then
        -- 3.12.2: where only the game's quest log may share, said so
        if QL.PushRefused and QL.PushRefused() then
            print(L["MSG_PREFIX"] .. " " .. L["SHARE_FROM_LOG"])
            return
        end
        SelectQuestLogEntry(logIndex)
        if GetQuestLogPushable() then
            QuestLogPushQuest()
            print(L["MSG_PREFIX"] .. " " .. L["MSG_SHARED"] .. " " .. ((self.ShownTitle and self:ShownTitle(questId, q.title)) or q.title or L["QUEST_LABEL"]))
        else
            print(L["MSG_PREFIX"] .. " " .. L["MSG_CANNOT_SHARE"])
        end
    else
        print(L["MSG_PREFIX"] .. " " .. L["MSG_QUEST_NOT_FOUND"])
    end
end
-- Shift+click on a quest title: its link into the chat box.
-- (Moved here from Tracker\Actions.lua, the one function of that file the
-- tracker still used.) The client's own link comes first where it has one;
-- the hand-built link is the old Classic format.
function QM:LinkQuestToChat(questId)
    local link
    local getLink = _G.GetQuestLink or (C_QuestLog and C_QuestLog.GetQuestLink)
    if getLink then
        local ok, value = pcall(getLink, questId)
        if ok and type(value) == "string" and value ~= "" then link = value end
    end

    if not link then
        local logIndex = self:FindQuestLogIndex(questId)
        local title, level
        if logIndex and GetQuestLogTitle then title, level = GetQuestLogTitle(logIndex) end
        -- Not in the log (a guide "accept" step): the client's title where
        -- it knows the quest, else the database's
        if not title and C_QuestLog and C_QuestLog.GetTitleForQuestID then
            local ok, value = pcall(C_QuestLog.GetTitleForQuestID, questId)
            if ok and type(value) == "string" and value ~= "" then title = value end
        end
        local dbQuest = QM.DB and QM.DB.GetQuest and QM.DB:GetQuest(questId)
        if not title and dbQuest then title = dbQuest.title end
        level = level or (dbQuest and dbQuest.questLevel)
        if not title then
            print(L["MSG_PREFIX"] .. " " .. L["MSG_QUEST_NOT_FOUND"])
            return
        end
        link = string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", questId, tonumber(level) or 1, title)
    end

    -- Insert into an open chat box, else open one with the link in it. The
    -- helpers moved between client generations; take whichever exists.
    local insert = _G.ChatEdit_InsertLink or (_G.ChatFrameUtil and _G.ChatFrameUtil.InsertLink)
    if insert then
        local ok, inserted = pcall(insert, link)
        if ok and inserted then return end
    end
    -- In the game's gamepad mode the chat box is opened by the game's own
    -- button (the on-screen keyboard); opening it from our code was refused
    -- ("action blocked", AlteredIgor). The link stands in the chat window
    -- instead, where it can be clicked - nothing of the game's is called.
    if QM.Gamepad and QM.Gamepad.IsOn() then
        print(L["MSG_PREFIX"] .. " " .. link)
        return
    end
    local open = _G.ChatFrame_OpenChat or (_G.ChatFrameUtil and _G.ChatFrameUtil.OpenChat)
    if open then pcall(open, link) end
end

function QM:GetSortedQuests()
    local sorted = {}
    for _, q in pairs(self.activeQuests or {}) do
        table.insert(sorted, q)
    end
    table.sort(sorted, function(a, b)
        if a.isComplete ~= b.isComplete then return not a.isComplete end
        return (a.level or 0) < (b.level or 0)
    end)
    return sorted
end

-- ============================================================================
-- Info Bar Updates
-- ============================================================================

-- The info bar's tooltip: session, rested, level time, zone, bags, repair,
-- reputation. (Was written inline in the old window's construction.)
function QM:ShowInfoBarTooltip(anchor, hint)
    -- Don't show tooltip if sort dropdown is open
    if QM.sortDropdown and QM.sortDropdown:IsShown() then return end

    GameTooltip:SetOwner(anchor, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("|cFFFFD700" .. L["SESSION_STATISTICS"] .. "|r")
    GameTooltip:AddLine(" ")

    -- XP info
    local xpPerHour = QM:GetXPPerHour()
    local ttl = QM:FormatTimeToLevel()
    local currentXP = UnitXP("player")
    local maxXP = UnitXPMax("player")
    local xpRemaining = maxXP - currentXP
    GameTooltip:AddDoubleLine(L["CURRENT_XP"], string.format("|cFF00FF00%s / %s|r", QM:FormatNumber(currentXP), QM:FormatNumber(maxXP)), 1, 1, 1)
    GameTooltip:AddDoubleLine(L["XP_REMAINING"], string.format("|cFFFFFFFF%s|r", QM:FormatNumber(xpRemaining)), 1, 1, 1)
    GameTooltip:AddDoubleLine(L["XP_PER_HOUR_LABEL"], string.format("|cFF00FF00%s|r", QM:FormatNumber(xpPerHour)), 1, 1, 1)
    GameTooltip:AddDoubleLine(L["TIME_TO_LEVEL"], "|cFFFFD700" .. ttl .. "|r", 1, 1, 1)

    -- Session time
    local sessionTime = GetTime() - (QM.sessionStartTime or GetTime())
    GameTooltip:AddDoubleLine(L["SESSION_TIME"], "|cFF88CCFF" .. QM:FormatPlayTime(sessionTime) .. "|r", 1, 1, 1)

    -- Rested XP info
    if QM.db.profile.restedXP and QM.db.profile.restedXP.enabled then
        local restedInfo = QM:GetRestedXPInfo()
        if restedInfo and restedInfo.isRested then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cFF4169E1" .. L["RESTED_XP"] .. "|r")
            GameTooltip:AddDoubleLine(L["RESTED_AMOUNT"], string.format("|cFF4169E1%s|r", QM:FormatNumber(restedInfo.amount)), 1, 1, 1)
            GameTooltip:AddDoubleLine(L["RESTED_BUBBLES"], string.format("|cFF4169E1%.1f|r", restedInfo.bubbles), 1, 1, 1)
            GameTooltip:AddDoubleLine(L["BONUS_XP"], "|cFF00FF00" .. L["BONUS_UNTIL_DEPLETED"] .. "|r", 1, 1, 1)
        end
    end

    -- Level time info
    if QM.db.profile.levelTime and QM.db.profile.levelTime.enabled then
        local currentTime = QM:GetCurrentLevelTime()
        local avgTime = QM:GetAverageLevelTime()
        if currentTime then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cFF00FF00" .. L["LEVEL_TIME"] .. "|r")
            GameTooltip:AddDoubleLine(L["CURRENT_LEVEL_LABEL"], "|cFFFFFFFF" .. QM:FormatLevelTime(currentTime) .. "|r", 1, 1, 1)
            if avgTime then
                GameTooltip:AddDoubleLine(L["AVERAGE_PER_LEVEL"], "|cFF888888" .. QM:FormatLevelTime(avgTime) .. "|r", 1, 1, 1)
            end
        end
    end

    -- Zone progress
    local zoneName = GetRealZoneText() or L["UNKNOWN"]
    local completed, total = QM:GetZoneProgress(zoneName)
    if total > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(zoneName .. " " .. L["PROGRESS"], string.format("|cFFFFD700%d/%d|r", completed, total), 1, 1, 1)
    end

    -- Reminders status
    if QM.db.profile.reminders and QM.db.profile.reminders.enabled then
        local freeSlots, totalSlots = QM:GetBagSpaceInfo()
        local minDura, avgDura = QM:GetDurabilityInfo()
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cFFFF8800" .. L["STATUS"] .. "|r")
        local bagColor = freeSlots <= 4 and "|cFFFF4444" or "|cFF00FF00"
        GameTooltip:AddDoubleLine(L["BAG_SPACE"], string.format("%s%d/%d " .. L["FREE"] .. "|r", bagColor, freeSlots, totalSlots), 1, 1, 1)
        local duraColor = minDura <= 25 and "|cFFFF4444" or "|cFF00FF00"
        GameTooltip:AddDoubleLine(L["DURABILITY"], string.format("%s%d%%|r (" .. L["LOWEST"] .. ")", duraColor, minDura), 1, 1, 1)
    end

    -- Reputation tracking
    if QM.db.profile.reputation and QM.db.profile.reputation.enabled then
        local reps = QM:GetTrackedReputations()
        if #reps > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cFFFFFFFF" .. L["TRACKED_REPUTATIONS"] .. "|r")
            for _, rep in ipairs(reps) do
                local standingColor = QM:GetStandingColor(rep.standingId)
                GameTooltip:AddDoubleLine(rep.name, string.format("%s%s|r (%d/%d)", standingColor, rep.standing, rep.current, rep.max), 1, 1, 1)
            end
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cFF888888" .. (hint or L["INFO_CLICK_DETAILS"]) .. "|r")
    GameTooltip:Show()
end

-- ----------------------------------------------------------------------------
-- The info bar as a dashboard: level line and XP bar, chips that do something
-- when clicked, and details to fold out
-- ----------------------------------------------------------------------------

local GREEN = "|cFF5FD07A"
local function MutedText()
    return UI.IsAstral() and "|cFFD1BD98" or "|cFF7A7A82"
end
-- From this inner width on the level line shows the XP too; a detail column
-- needs about this much
local INFO_WIDE, INFO_COLUMN = 300, 150

local function Short(n)
    n = math.floor(n or 0)
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    if n >= 1000 then return string.format("%d,%03d", math.floor(n / 1000), n % 1000) end
    return tostring(n)
end

-- 2.79.5 (Martinfort): the XP the game itself says - for a quest in the log
-- (GetQuestLogRewardXP), else for an offer whose window was open at this level
-- (QUEST_DETAIL). The quest table (Classic's, from QuestieDB) only where the
-- game says nothing: on WoW Forever the rates are its own, three times
-- Classic's for some quests. Kept per level; a quest that gave 0 is asked
-- again after a while (its rewards may not have been loaded yet).
local gameXP, gameXPLevel = {}, nil
local GAME_XP_RETRY = 30
QM.offerXP = QM.offerXP or {}

function QM:GameQuestXP(questId)
    local level = UnitLevel and UnitLevel("player")
    if level ~= gameXPLevel then gameXP, gameXPLevel = {}, level end
    local now = GetTime and GetTime() or 0
    local known = gameXP[questId]
    if known and (known.xp > 0 or now - known.at < GAME_XP_RETRY) then return known.xp end
    local quest = self.activeQuests and self.activeQuests[questId]
    local index = quest and (quest.logIndex or quest.index)
    local xp = index and QL and QL.GetQuestRewardXP and QL.GetQuestRewardXP(index)
    if type(xp) == "number" then
        gameXP[questId] = {xp = xp, at = now}
        return xp
    end
    local offer = self.offerXP[questId]
    if offer and offer.level == level then return offer.xp end
    return nil
end

-- QUEST_DETAIL: what the offer in the window gives
function QM:NoteOfferXP()
    -- (the window's quest: in this file GetQuestID is the quest log's selected entry)
    local windowQuestId = _G.GetQuestID
    local questId = type(windowQuestId) == "function" and windowQuestId()
    if type(questId) ~= "number" or questId <= 0 or (issecretvalue and issecretvalue(questId)) then return end
    if type(GetRewardXP) ~= "function" then return end
    local ok, xp = pcall(GetRewardXP)
    if not ok or (issecretvalue and issecretvalue(xp)) or type(xp) ~= "number" or xp < 0 then return end
    self.offerXP[questId] = {xp = xp, level = UnitLevel and UnitLevel("player")}
end

-- The XP and whether it is only the table's estimate
local function QuestXP(questId)
    local game = QM:GameQuestXP(questId)
    if game then return game, false end
    local DB = QM.DB
    return DB and DB.GetQuestXP and DB:GetQuestXP(questId) or 0, true
end
QM.QuestXPOf = QuestXP

local function IsReady(quest) return quest.isComplete == 1 or quest.isComplete == true end

-- Finished quests waiting for the hand-in: how many, their XP, and the list
-- (largest first) for the tooltip
function QM:ReadyTurnIns()
    local count, xp, list = 0, 0, {}
    for questId, quest in pairs(self.activeQuests or {}) do
        if IsReady(quest) then
            local gain = QuestXP(questId)
            count, xp = count + 1, xp + gain
            list[#list + 1] = {id = questId, title = quest.title or ("#" .. questId), xp = gain}
        end
    end
    table.sort(list, function(a, b) if a.xp ~= b.xp then return a.xp > b.xp end return a.id < b.id end)
    return count, xp, list
end

-- What a quest gives (2.31.0): its XP (the quest XP table, at the character's
-- level; nothing at the level cap) and its money, read once from the quest log
-- and kept while the quest is there. nil when it gives neither.
local rewardMoney = {}   -- [questId] = copper, or false (read: none)

function QM:QuestRewardMoney(quest)
    if type(quest) ~= "table" or not quest.id then return nil end
    local known = rewardMoney[quest.id]
    if known ~= nil then return known or nil end
    local index = quest.logIndex or quest.index
    local money = index and QL and QL.GetQuestRewardMoney and QL.GetQuestRewardMoney(index)
    if money == nil then return nil end      -- not readable now: tried again next time
    rewardMoney[quest.id] = money > 0 and money or false
    return money > 0 and money or nil
end

-- The quests no longer in the log are forgotten
function QM:ForgetRewardMoney()
    for id in pairs(rewardMoney) do
        if not (self.activeQuests and self.activeQuests[id]) then rewardMoney[id] = nil end
    end
end

local function MoneyText(copper)
    if GetCoinTextureString then
        local ok, text = pcall(GetCoinTextureString, copper)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cFFFFD700" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cFFC7C7CF" .. s .. "s|r" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = "|cFFEDA55F" .. c .. "c|r" end
    return table.concat(parts, " ")
end
QM.FormatRewardMoney = MoneyText

function QM:QuestRewardText(quest)
    if type(quest) ~= "table" or not quest.id then return nil end
    local parts = {}
    local xp, estimate = QuestXP(quest.id)
    -- (on WoW Forever the table is Classic's: "~" says it is a guess)
    local about = (estimate and QM.isForever) and "~" or ""
    if xp and xp > 0 then parts[#parts + 1] = "|cFFB89BFF+" .. about .. Short(xp) .. " " .. L["REWARD_XP_UNIT"] .. "|r" end
    local money = self:QuestRewardMoney(quest)
    if money then parts[#parts + 1] = MoneyText(money) end
    if #parts == 0 then return nil end
    return table.concat(parts, "   ")
end

-- What every quest in the log would bring together (failed ones left out)
function QM:LogQuestXP()
    local xp = 0
    for questId, quest in pairs(self.activeQuests or {}) do
        if quest.isComplete ~= -1 and not quest.isFailed then xp = xp + QuestXP(questId) end
    end
    return xp
end

-- The level line's numbers; nil when it is off or at the level cap
function QM:InfoBarXP()
    local p = QM.db.profile
    local t = p.xpTracker
    if not (t and t.enabled and t.showInTracker and t.showBar ~= false) then return nil end
    local maxXP = UnitXPMax and UnitXPMax("player") or 0
    if maxXP <= 0 then return nil end
    local xp = UnitXP and UnitXP("player") or 0
    local count, ready = self:ReadyTurnIns()
    local rested = 0
    if p.restedXP and p.restedXP.enabled then
        local r = self:GetRestedXPInfo()
        if r and r.isRested then rested = r.amount or 0 end
    end
    return {level = UnitLevel("player") or 0, xp = xp, max = maxXP, ready = ready, readyCount = count,
        rested = rested, levelUp = ready > 0 and xp + ready >= maxXP}
end

-- Astral opens its own drawer. A profile that used the old top panel
-- keeps that preference for the other layouts, including the stage tabs.
function QM:ToggleInfoDetails(fromChevron)
    -- Without the statistics in the tracker, a click on the bar opens them in the journal
    local info = TrackerFrame and TrackerFrame.infoBar
    if not StatsInTracker() and not (fromChevron and info and info.docked) then
        if self.Journal and self.Journal.Toggle then self.Journal:Toggle("session") end
        return
    end
    local s = Settings()
    local key = info and info.docked and "astralDetails" or "infoExpanded"
    s[key] = not s[key]
    self:UpdateInfoBar()
    if info and info.overflow and self.Journal and self.Journal.Toggle then
        self.Journal:Toggle("session")
    end
end

-- Bags full: the nearest vendor of any kind that buys
local VENDOR_KINDS = {"repair", "food", "tradegoods", "reagents", "bags"}
function QM:GoToNearestVendor()
    local Town = self.Townsfolk
    if not Town then return false end
    local bestKey, bestDist
    for _, key in ipairs(VENDOR_KINDS) do
        if Town.BY_KEY and Town.BY_KEY[key] then
            local point, dist = Town:Nearest(key)
            if point and dist and (not bestDist or dist < bestDist) then bestKey, bestDist = key, dist end
        end
    end
    return Town:GoToNearest(bestKey or "repair")
end

function QM:ShowXPBarTooltip(anchor)
    local x = self:InfoBarXP()
    if not x then return end
    GameTooltip:SetOwner(anchor, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("|cFFFFD700" .. string.format(L["INFO_LEVEL"], x.level) .. "|r")
    GameTooltip:AddDoubleLine(L["CURRENT_XP"], string.format("%s / %s  (%d%%)", Short(x.xp), Short(x.max),
        math.floor(x.xp / x.max * 100)), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["XP_REMAINING"], Short(x.max - x.xp), 1, 1, 1, 1, 1, 1)
    if x.rested > 0 then
        GameTooltip:AddDoubleLine(L["RESTED_XP"], Short(x.rested), 1, 1, 1, 0.53, 0.66, 1)
    end
    local count, _, list = self:ReadyTurnIns()
    if count > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L["INFO_READY_QUESTS"], GREEN .. "+" .. Short(x.ready) .. "|r", 1, 0.82, 0)
        for i = 1, math.min(8, #list) do
            local q = list[i]
            GameTooltip:AddDoubleLine("  " .. q.title, q.xp > 0 and ("+" .. Short(q.xp)) or "?", 0.85, 0.85, 0.88, 0.37, 0.82, 0.48)
        end
        if x.levelUp then GameTooltip:AddLine(GREEN .. string.format(L["INFO_READY_LEVELUP"], x.level + 1) .. "|r") end
    end
    local logXP = self:LogQuestXP()
    if logXP > 0 then
        GameTooltip:AddDoubleLine(L["INFO_LOG_XP"], string.format("+%s  (%d%%)", Short(logXP), math.floor(logXP / x.max * 100)),
            1, 1, 1, 0.8, 0.8, 0.82)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["INFO_XP_ESTIMATE"], 0.55, 0.55, 0.58, true)
    GameTooltip:AddLine("|cFF888888" .. L["INFO_CLICK_DETAILS"] .. "|r")
    GameTooltip:Show()
end

-- The folded-out details: {label, value, icon = symbol, legend = shown by the level's
-- bar and its key instead of a tile (2.43.0)}
-- Only the Astral tracker passes its visible chips. The stage and other
-- skins still need the complete list, including the XP legend.
function QM:InfoPanelRows(chips, shortened, hasXPBar)
    local rateShown, levelShown, averageShown
    for _, chip in ipairs(chips or {}) do
        if chip.stat == "rate" then rateShown = true end
        if chip.stat == "level" then
            levelShown = true
            averageShown = not shortened and chip.text ~= chip.short
        end
    end
    local rows = {}
    local function Add(label, value, icon, legend) rows[#rows + 1] = {label, value or "-", icon = icon, legend = legend} end
    local summary = self:GetStatsSummary() or {}
    local perHour = self:GetXPPerHour() or 0
    local maxXP = UnitXPMax and UnitXPMax("player") or 0
    if maxXP > 0 and not hasXPBar then
        Add(L["XP_REMAINING"], Short(maxXP - (UnitXP("player") or 0)), "xp", true)
    end
    if not chips or perHour > 0 then
        if maxXP > 0 and (not rateShown or shortened) then
            Add(L["TIME_TO_LEVEL"], perHour > 0 and self:FormatTimeToLevel() or "-", "time")
        end
        if not rateShown then Add(L["XP_PER_HOUR_LABEL"], perHour > 0 and Short(perHour) or "-", "xp") end
    end
    Add(L["SESSION_XP"], Short(summary.sessionXP), "xp")
    Add(L["SESSION_TIME"], self:FormatPlayTime(GetTime() - (self.sessionStartTime or GetTime())), "time")
    Add(L["SESSION_QUESTS"], string.format("%d  %s(%.1f/h)|r", summary.sessionCompleted or 0, MutedText(), summary.questsPerHour or 0), "quests")
    if maxXP > 0 and not hasXPBar then
        local count, ready = self:ReadyTurnIns()
        if count > 0 then Add(L["INFO_READY_QUESTS"], string.format("%d  %s+%s|r", count, GREEN, Short(ready)), "turnin", true) end
        local logXP = self:LogQuestXP()
        if logXP > 0 then
            Add(L["INFO_LOG_XP"], string.format("+%s  %s(%d%%)|r", Short(logXP), MutedText(), math.floor(logXP / maxXP * 100)), "quests", true)
        end
    end
    local onLevel = self:GetCurrentLevelTime()
    if not levelShown and onLevel and onLevel > 0 then Add(L["CURRENT_LEVEL_LABEL"], self:FormatLevelTime(onLevel), "time") end
    local average = self:GetAverageLevelTime()
    if average and not averageShown then Add(L["AVERAGE_PER_LEVEL"], self:FormatLevelTime(average), "time") end
    return rows
end

-- The info bar as a row of chips: a soft pill per value with its symbol, laid
-- out left to right and wrapping only between chips. It was one line of text
-- joined with dots, which wrapped wherever the width ran out - "3" at the end
-- of one line and "slots" alone on the next.
local CHIP_GAP = 4

local function InfoChip(info, n)
    info.chips = info.chips or {}
    local chip = info.chips[n]
    if chip then return chip end
    chip = {}
    chip.bg = UI.ThreeSlice(info, UI.ArtRef("pill"), "BACKGROUND", 1)
    chip.icon = info:CreateTexture(nil, "ARTWORK")
    chip.text = info:CreateFontString(nil, "OVERLAY")
    chip.text:SetFont(QM:GetFont(), math.max(FONT_SMALL, GetFontSize()), "")
    chip.text:SetWordWrap(false)
    chip.hit = CreateFrame("Button", nil, info)
    chip.hit:SetScript("OnEnter", function(s) QM:ShowInfoBarTooltip(s, s.hint) end)
    chip.hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chip.hit:SetScript("OnClick", function(s)
        if s.action then s.action() else QM:ToggleInfoDetails() end
    end)
    info.chips[n] = chip
    return chip
end

-- 3.7.0: the diary in the tracker
function QM:OpenDiaryFromTracker()
    local Diary = self.Diary
    if not Diary then return false end
    -- 3.18.0: the diary is in the journal window - a second click closes it there
    local Hub = self.Hub
    if Hub and Hub.DIARY_PAGES and Hub.IsShown and Hub:IsShown() and Hub.DIARY_PAGES[Hub.page or ""] then
        Hub.frame:Hide()
        return true
    end
    if Diary.book and Diary.book:IsShown() then Diary.book:Hide() return true end
    if Hub and Hub.ShowDiary then return Diary:Open("story") end
    local today = Diary.DateOf and Diary.DateOf() or nil
    return Diary:Open("days", today)
end

-- 3.7.0: the stories heard (the hub's pages of the compendium)
function QM:OpenStoriesFromTracker()
    if self.Hub and self.Hub.Show then
        local shown = self.Hub.frame and self.Hub.frame:IsShown()
        if shown and self.Hub.page and self.Hub.page:find("^story") then self.Hub.frame:Hide() return true end
        self.Hub:Show("storyPlaces")
        return true
    end
    return false
end

-- 3.7.0: the diary's chip: "Diary 12" - the entries of today
function QM:DiaryChip()
    local Diary = self.Diary
    if not (Diary and Diary.Enabled and Diary:Enabled()) or Settings().showDiaryChip == false then return nil end
    local count = 0
    local ok, store = pcall(Diary.Store, Diary)
    local today = ok and store and store.days and Diary.DateOf and store.days[Diary.DateOf()]
    if today and today.events then count = #today.events end
    local text = L["DIARY_TITLE"]
    if count > 0 then text = text .. " |cFF9A9AA2" .. count .. "|r" end
    local g = DESIGN.gold
    return {icon = "note", r = g[1], g = g[2], b = g[3], text = text, keep = true,
        hint = L["DIARY_CHIP_HINT"], action = function() QM:OpenDiaryFromTracker() end}
end

-- What the bar shows: {icon, r, g, b, text, warn}
function QM:InfoBarChips()
    local chips = {}
    local VALUE, MUTED = "|cFFF0F0F3", MutedText()
    local p = QM.db.profile

    local rate = self:GetXPPerHour() or 0
    local stats = StatsInTracker()
    if stats and p.xpTracker.enabled and p.xpTracker.showInTracker and rate > 0 then
        local value = VALUE .. (rate >= 1000 and string.format("%.1fk", rate / 1000)
            or string.format("%d", rate)) .. "|r"
        -- With a rate, how long the level still takes
        local eta = ""
        if (UnitXPMax and UnitXPMax("player") or 0) > 0 then
            eta = " " .. MUTED .. "~" .. (self:FormatTimeToLevel() or "") .. "|r"
        end
        chips[#chips + 1] = {stat = "rate", icon = "xp", r = DESIGN.gold[1], g = DESIGN.gold[2], b = DESIGN.gold[3],
            text = value .. " " .. MUTED .. L["XP_PER_HOUR_UNIT"] .. "|r" .. eta,
            short = value .. " " .. MUTED .. L["XP_PER_HOUR_UNIT"] .. "|r"}
    end

    -- Finished quests: a click points the arrow at the nearest hand-in
    if Settings().showReadyChip ~= false then
        local count = self:ReadyTurnIns()
        if count > 0 then
            chips[#chips + 1] = {icon = "turnin", r = 0.37, g = 0.82, b = 0.48, ready = true,
                text = GREEN .. string.format(L["INFO_READY_CHIP"], count) .. "|r",
                hint = L["INFO_CLICK_TURNIN"], action = function() QM:NavigateToNearestTurnIn() end}
        end
    end

    -- 3.7.0: the diary - what happened today, a click opens it there
    local diaryChip = self:DiaryChip()
    if diaryChip then chips[#chips + 1] = diaryChip end

    if stats and p.restedXP and p.restedXP.enabled and p.restedXP.showInTracker then
        local restedStr = self:FormatRestedXP()
        if restedStr then
            -- Derived from the multiplier: rested is double XP, so +100%
            local bonus = self:FormatRestedBonus()
            local bonusText = (p.restedXP.showBonus and bonus) and (" |cFF5FD07A" .. bonus .. "|r") or ""
            chips[#chips + 1] = {icon = "rested", r = 0.53, g = 0.66, b = 1,
                text = "|cFF86A8FF" .. restedStr .. "|r" .. bonusText, short = "|cFF86A8FF" .. restedStr .. "|r"}
        end
    end

    if stats and p.levelTime and p.levelTime.enabled and p.levelTime.showInTracker then
        local text = VALUE .. self:FormatLevelTime(self:GetCurrentLevelTime()) .. "|r"
        local short = text
        if p.levelTime.showAverage then
            local avgTime = self:GetAverageLevelTime()
            if avgTime then
                text = text .. " " .. MUTED .. string.format(L["AVG_FORMAT"], self:FormatLevelTime(avgTime)) .. "|r"
            end
        end
        chips[#chips + 1] = {stat = "level", icon = "time", r = 0.62, g = 0.63, b = 0.68, text = text, short = short}
    end

    -- Bags and repair: only when they need attention, in the warning colour
    if p.reminders and p.reminders.enabled then
        for _, warn in ipairs(self:CheckReminders()) do
            local spec = {icon = "info", r = 1, g = 0.45, b = 0.15, text = warn.text, warn = true}
            if warn.mentor and self.Mentor then
                -- the mentor's tips: gold, a click does the obvious thing (2.36.0)
                spec.r, spec.g, spec.b = 1, 0.82, 0.2
                spec.hint = L["MENTOR_CLICK_" .. string.upper(warn.type)]
                local kind = warn.type
                spec.action = function() QM.Mentor:Act(kind) end
            elseif self.Townsfolk and warn.type == "bags" then
                spec.hint, spec.action = L["INFO_CLICK_VENDOR"], function() QM:GoToNearestVendor() end
            elseif self.Townsfolk and warn.type == "repair" then
                spec.hint, spec.action = L["INFO_CLICK_REPAIR"], function() QM.Townsfolk:GoToNearest("repair") end
            end
            chips[#chips + 1] = spec
        end
    end

    if stats and p.reputation and p.reputation.enabled and p.reputation.showInTracker then
        for _, rep in ipairs(self:GetTrackedReputations()) do
            local shortName = rep.name:sub(1, 12)
            if #rep.name > 12 then shortName = shortName .. "..." end
            chips[#chips + 1] = {icon = "flag", r = 0.75, g = 0.76, b = 0.8,
                text = string.format("|cFFDDDDDD%s|r %s", shortName, self:FormatReputation(rep))}
        end
    end

    if stats and p.zoneProgress.enabled and p.zoneProgress.showInTracker then
        local zoneName = GetRealZoneText() or L["UNKNOWN"]
        local completed, total = self:GetZoneProgress(zoneName)
        local text = zoneName
        if total > 0 then
            if p.zoneProgress.showPercentage then
                text = string.format("%s %d%%", zoneName, math.floor((completed / total) * 100))
            else
                text = string.format("%s %d/%d", zoneName, completed, total)
            end
        end
        local g = DESIGN.gold
        -- The zone's name alone, with the list grouped by zone under that very name, says it twice
        if not (total == 0 and Settings().groupByZone) then
            chips[#chips + 1] = {icon = "zone", r = g[1], g = g[2], b = g[3], text = text, zone = true,
                textR = g[1], textG = g[2], textB = g[3], hint = QM.Journal and L["INFO_CLICK_ZONE"],
                action = QM.Journal and function() QM.Journal:Toggle("zone") end}
        end
    end
    return chips
end

-- The navigation arrow's line in the info bar. The arrow turns every frame;
-- the words are looked at a few times a second. A waypoint that came or went
-- (or the setting) asks the bar to be laid out again.
function QM:UpdateInlineArrow(elapsed)
    local info = TrackerFrame and TrackerFrame.infoBar
    local nav = info and info.nav
    if not nav then return end
    elapsed = elapsed or 0
    local wanted = Settings().inlineArrow == true and self.currentWaypoint ~= nil
        and not TrackerFrame.minimized
    if wanted ~= (nav.active and true or false) then
        nav.layoutT = (nav.layoutT or 0) + elapsed
        if nav.layoutT >= 0.25 then
            nav.layoutT = 0
            self:UpdateInfoBar()
        end
        return
    end
    if not (nav.active and info:IsShown()) then return end

    -- turning, smoothly and by the short way round
    if nav.target then
        local cur = UI.BearingStep(nav.cur, nav.target, elapsed, 10)
        if cur ~= nav.cur then
            nav.cur = cur
            nav.arrow:SetRotation(cur)
        end
    end

    nav.t = (nav.t or 0) + elapsed
    if nav.t < 0.15 then return end
    nav.t = 0
    local orientation, dist, arrived = nil, nil, false
    if self.NavigationBearing then orientation, dist, arrived = self:NavigationBearing() end
    local text
    if not orientation then
        -- not to be told (another zone, no position): the arrow rests
        nav.target = 0
        nav.arrow:SetVertexColor(0.5, 0.5, 0.5)
        text = "|cFF888888--|r"
    else
        nav.target = orientation
        local r, g, b = 0.37, 0.82, 0.48
        if not arrived and self.ArrowAlignmentColor then
            local cr, cg, cb = self:ArrowAlignmentColor(orientation)
            if cr then r, g, b = cr, cg, cb end
        end
        nav.arrow:SetVertexColor(r, g, b)
        if arrived then
            text = "|cFF5FD17A" .. L["ARRIVED"] .. "|r"
        else
            text = "|cFFFFFFFF" .. FormatDistance(dist) .. "|r"
            local eta = self.ArrowEtaText and self:ArrowEtaText() or ""
            if eta ~= "" then text = text .. "  " .. eta end
        end
        local wp = self.currentWaypoint
        local quest = wp and wp.questId and self.activeQuests and self.activeQuests[wp.questId]
        local title = quest and ((QM.QuestDisplayTitle and QM:QuestDisplayTitle(quest.id, quest.title)) or quest.title)
        if title and title ~= "" then text = text .. "  |cFFB4B4BC" .. title .. "|r" end
    end
    if nav.shown ~= text then
        nav.shown = text
        nav.text:SetText(UI.ToneText(text))
    end
end

-- The action bar can appear independently of the XP and session data.
-- Keep it outermost, then the drawer, then the scrolling list.
function QM.Tracker.PlaceInfo(f, docked, bar)
    local info, body, scroll = f.infoBar, f.body, f.scrollFrame
    local anchor = bar and bar:IsShown() and bar or body
    local edge = anchor == body and "BOTTOM" or "TOP"
    info.docked = docked
    info:ClearAllPoints()
    info.separator:ClearAllPoints()
    if docked then
        info:SetPoint("BOTTOMLEFT", anchor, edge .. "LEFT", 0, 0)
        info:SetPoint("BOTTOMRIGHT", anchor, edge .. "RIGHT", 0, 0)
        info.separator:SetPoint("TOPLEFT")
        info.separator:SetPoint("TOPRIGHT")
        if info:IsShown() then anchor, edge = info, "TOP" end
    else
        info:SetPoint("TOPLEFT", body, "TOPLEFT")
        info:SetPoint("TOPRIGHT", body, "TOPRIGHT")
        info.separator:SetPoint("BOTTOMLEFT")
        info.separator:SetPoint("BOTTOMRIGHT")
    end
    local above = not docked and info:IsShown()
    scroll:SetPoint("TOPLEFT", above and info or body, above and "BOTTOMLEFT" or "TOPLEFT", 2, -2)
    scroll:SetPoint("BOTTOMRIGHT", anchor, edge .. "RIGHT", -(GUTTER - 2), 3)
end

function QM:UpdateInfoBar()
    if not TrackerFrame or not TrackerFrame.infoBar then return end

    -- InfoBar Show/Hide affects the protected TrackerFrame layout, skip in combat
    if InCombatLockdown() and TrackerFrame:IsProtected() then return end

    local info = TrackerFrame.infoBar
    -- The single-line text of the old bar is not used any more
    if info.xpText then info.xpText:Hide() end
    if info.zoneText then info.zoneText:Hide() end

    -- Minimised: the bar folds away with the rest
    if TrackerFrame.minimized then
        if info.nav then info.nav.active = false end
        info:Hide()
        QM.Tracker.PlaceInfo(TrackerFrame, false)
        return
    end

    local astral = UI.IsAstral()
    local list = self:InfoBarChips()
    local xpInfo = self:InfoBarXP()
    -- The stage layout (Modules\TrackerStage.lua): a level line and a slim
    -- bar; only a warning keeps its chip, the rest is in the statistics
    local stage = QM.Stage and QM.Stage:Active() and true or false
    local docked = astral and not stage
    local details = Settings()[docked and "astralDetails" or "infoExpanded"]
    local expanded = not stage and StatsInTracker() and details and true or false
    local drawer = docked and (StatsInTracker() or #list > 0)
    -- 3.9.0: with the side rails every chip stands in the right rail, none in the bar
    if QM.Rails and QM.Rails:Active() then
        QM.Rails:SetInfo(list)
        drawer = docked and StatsInTracker()
        list = {}
    elseif stage then
        list = QM.Stage:FilterChips(list)
    elseif docked then
        if not details then
            local warnings = {}
            for _, spec in ipairs(list) do
                if spec.warn then warnings[#warnings + 1] = spec end
            end
            list = warnings
        end
    elseif QM.Rails and QM.Rails.Layout and QM.Rails:Layout() == "menus" and not details then
        -- 3.21.0: the menus layout - one line (the level, its bar, what is ready to hand in) and a
        -- warning; the other chips when the bar is opened (its chevron, a click on it)
        local kept = {}
        for _, spec in ipairs(list) do
            if spec.warn or spec.ready then kept[#kept + 1] = spec end
        end
        list = kept
    end
    local fs = math.max(FONT_SMALL, GetFontSize())
    local chipHeight = math.max(16, fs + 7)
    local iconSize = math.max(10, fs)
    local avail = math.max(60, WindowWidth() - 2 * Edge() - 12)

    -- The navigation arrow's line above everything else in the bar
    local nav = info.nav
    local navHeight = 0
    if nav and Settings().inlineArrow == true and self.currentWaypoint then
        navHeight = math.max(20, fs + 11)
        local size = math.max(16, fs + 7)
        nav.arrow:ClearAllPoints()
        nav.arrow:SetPoint("LEFT", info, "TOPLEFT", 9, -(4 + navHeight / 2))
        nav.arrow:SetSize(size, size)
        nav.arrow:SetTexture(UI.Art("navarrow"))
        nav.arrow:Show()
        nav.text:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
        nav.text:ClearAllPoints()
        nav.text:SetPoint("LEFT", nav.arrow, "RIGHT", 6, 0)
        nav.text:SetWidth(math.max(40, avail - size - 16))
        nav.text:Show()
        nav.shown = nil
        nav.t = 1     -- the words at once
    elseif nav then
        nav.arrow:Hide()
        nav.text:Hide()
    end
    if nav then nav.active = navHeight > 0 end
    local top = 4 + navHeight + (navHeight > 0 and 2 or 0)

    -- The level line and the bar
    local barParts = {info.levelText, info.readyText, info.barBg, info.barRested, info.barReady, info.barFill, info.barHit}
    if xpInfo then
        local g = DESIGN.gold
        local pct = math.floor(xpInfo.xp / xpInfo.max * 100)
        -- The level as a medal on the left, the line and a thicker bar beside it
        -- (2.43.0: "Level 9 34%" over a 4-pixel line was too plain). A design's own
        -- groove (xp_trough) and the stage layout keep their look.
        local classicBar = astral and not IsMinimal()
        local grooved = classicBar and UI.Icon("track_groove") or (UI.Look("xpArt", false) and UI.Art("xp_trough") or nil)
        local badge = not stage and not astral and not grooved
        local badgeSize = badge and math.max(22, fs + 15) or 0
        local lx = 8 + (badge and (badgeSize + 6) or 0)
        local inner = avail - (lx - 8)
        local lineTop = top
        -- Left: the level and percent; on a wide bar the XP as well
        local levelLine = string.format(L["INFO_LEVEL"], xpInfo.level) .. "  " .. MutedText() .. pct .. "%|r"
        -- The XP so far and of the level only beside the hand-ins: with none, the right
        -- side says what is still to go, and both said the XP twice (2.32.0)
        local toGo = not xpInfo.levelUp and (xpInfo.ready or 0) <= 0
        if avail >= INFO_WIDE and not toGo then
            levelLine = levelLine .. MutedText() .. "  " .. Short(xpInfo.xp) .. " / " .. Short(xpInfo.max) .. "|r"
        end
        -- A design may set the level apart from the numbers: "Level 8" on the
        -- left, "1,929 / 5,400 (35%)" on the right of the same line
        local split = UI.Look("xpSplit", false)
        if split then levelLine = string.format(L["INFO_LEVEL"], xpInfo.level) end
        if stage then levelLine = QM.Stage:LevelLine(xpInfo) end
        info.levelText:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
        info.levelText:SetWidth(0)
        info.levelText:SetText(UI.ToneText(levelLine))
        info.levelText:SetTextColor(g[1], g[2], g[3])
        info.levelText:ClearAllPoints()
        info.levelText:SetPoint("TOPLEFT", info, "TOPLEFT", lx, -top)
        -- Right: what the hand-ins bring - in words where there is room,
        -- as a bare number where there is less, not at all on a very
        -- narrow bar (the bar's green still shows it)
        local full, short
        if xpInfo.levelUp then
            full = GREEN .. string.format(L["INFO_READY_LEVELUP"], xpInfo.level + 1) .. "|r"
            short = GREEN .. string.format(L["INFO_LEVEL"], xpInfo.level + 1) .. "!|r"
        elseif xpInfo.ready > 0 then
            full = GREEN .. string.format(L["INFO_READY"], Short(xpInfo.ready)) .. "|r"
            short = GREEN .. "+" .. Short(xpInfo.ready) .. "|r"
        else
            full = MutedText() .. string.format(L["INFO_TO_GO"], Short(xpInfo.max - xpInfo.xp)) .. "|r"
            short = MutedText() .. Short(xpInfo.max - xpInfo.xp) .. "|r"
        end
        if split then
            full = MutedText() .. Grouped(xpInfo.xp) .. " / " .. Grouped(xpInfo.max) .. " (" .. pct .. "%)|r"
            short = MutedText() .. pct .. "%|r"
        end
        info.readyText:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
        info.readyText:SetWidth(0)
        local room = inner - 18 - 10 - (info.levelText:GetStringWidth() or 0)
        info.readyText:SetText(UI.ToneText(full))
        if (info.readyText:GetStringWidth() or 0) > room then info.readyText:SetText(UI.ToneText(short)) end
        local fits = (info.readyText:GetStringWidth() or 0) <= room
        if stage then fits = false end
        info.readyText:SetShown(fits)
        info.readyText:SetTextColor(UI.Tone(1, 1, 1))
        info.readyText:ClearAllPoints()
        info.readyText:SetPoint("TOPRIGHT", info, "TOPLEFT", 6 + avail - 18, -top)
        -- Even the left part may not fit a very narrow bar: cut it, no spill
        info.levelText:SetWidth(math.max(20, fits and (inner - 28 - (info.readyText:GetStringWidth() or 0)) or (inner - 22)))
        info.toggle:ClearAllPoints()
        info.toggle:SetPoint("TOPRIGHT", info, "TOPLEFT", 6 + avail, -top + 1)
        SetChevron(info.toggle.chevron, not details, 7)
        info.toggle:SetShown(drawer or (not stage and StatsInTracker()))

        local barTop = top + fs + 4
        local width = math.max(10, inner - 4)
        local room = math.max(0, xpInfo.max - xpInfo.xp)
        -- A design with a groove and a fill of its own (xp_trough, xp_fill)
        local troughPath = grooved
        local fillPath = troughPath and UI.Art("xp_fill") or nil
        local barH = classicBar and 10 or troughPath and (stage and 12 or 14) or (badge and 7 or 4)
        local inset = classicBar and 2 or troughPath and 3 or 0
        local innerW = width - 2 * inset
        local function Segment(tex, from, amount, r, gg, b, a, painted)
            local w = innerW * math.min(amount, xpInfo.max) / xpInfo.max
            if w < 0.5 then tex:Hide() return end
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", info, "TOPLEFT", lx + inset + innerW * from / xpInfo.max, -(barTop + inset))
            local h = barH - 2 * inset
            tex:SetSize(w, h)
            if painted and fillPath then
                -- the fill's picture, tiled along the bar (two heights wide each)
                if not pcall(tex.SetTexture, tex, fillPath, "REPEAT", "REPEAT") then tex:SetTexture(fillPath) end
                tex:SetTexCoord(0, w / (2 * h), 0, 1)
                if astral then tex:SetVertexColor(r, gg, b, a) else tex:SetVertexColor(1, 1, 1, a) end
            else
                tex:SetVertexColor(1, 1, 1, 1)
                tex:SetColorTexture(r, gg, b, a)
                tex:SetTexCoord(0, 1, 0, 1)
            end
            tex:Show()
        end
        if troughPath then
            if not info.xpTrough then
                info.xpTrough = UI.ThreeSlice(info, troughPath, "BACKGROUND", 1, 0.09375)
            end
            info.xpTrough:SetTexture(troughPath)
            info.xpTrough:SetColor(1, 1, 1, 1)
            -- the caps keep the picture's proportion: 24 of 32 pixels
            local cap = math.floor(barH * 0.75)
            info.xpTrough:SetCapWidth(cap)
            info.xpTrough.mid:ClearAllPoints()
            info.xpTrough.mid:SetPoint("TOPLEFT", info, "TOPLEFT", lx + cap, -barTop)
            info.xpTrough.mid:SetSize(math.max(1, width - 2 * cap), barH)
            info.xpTrough:Show()
            info.barBg:Hide()
        else
            if info.xpTrough then info.xpTrough:Hide() end
            info.barBg:ClearAllPoints()
            info.barBg:SetPoint("TOPLEFT", info, "TOPLEFT", lx, -barTop)
            info.barBg:SetSize(width, barH)
            do
                local ir, ig, ib = UI.Ink()
                info.barBg:SetColorTexture(ir, ig, ib, 0.08)
            end
            info.barBg:Show()
        end
        -- Classic XP is violet normally and blue while rested.
        local er, eg, eb = g[1], g[2], g[3]
        if astral then
            if (xpInfo.rested or 0) > 0 then er, eg, eb = 0.18, 0.50, 1
            else er, eg, eb = 0.61, 0.28, 0.91 end
        end
        Segment(info.barFill, 0, xpInfo.xp, er, eg, eb, 0.95, true)
        if stage then
            -- one fill in the groove; what the hand-ins and the rest would add
            -- is in the tooltip and the statistics
            info.barReady:Hide()
            info.barRested:Hide()
        else
            Segment(info.barReady, xpInfo.xp, math.min(xpInfo.ready, room), 0.37, 0.82, 0.48, 0.9)
            Segment(info.barRested, xpInfo.xp, math.min(xpInfo.rested, room), 0.53, 0.66, 1, 0.35)
        end
        -- what the quests in the log will bring besides the ready ones: a faint gold
        if not info.barLog then info.barLog = info:CreateTexture(nil, "ARTWORK", nil, 1) end
        if badge or docked then
            local readyPart = math.min(xpInfo.ready or 0, room)
            local inLog = math.min(math.max(0, (self:LogQuestXP() or 0) - (xpInfo.ready or 0)), room - readyPart)
            Segment(info.barLog, xpInfo.xp + readyPart, inLog, g[1], g[2], g[3], 0.3)
        else
            info.barLog:Hide()
        end
        -- a tick every tenth of the level
        info.barTicks = info.barTicks or {}
        for i = 1, 9 do
            local tick = info.barTicks[i]
            if not tick then
                tick = info:CreateTexture(nil, "ARTWORK", nil, 3)
                info.barTicks[i] = tick
            end
            if badge or (classicBar and innerW >= 160) then
                tick:ClearAllPoints()
                tick:SetPoint("TOPLEFT", info, "TOPLEFT", lx + inset + math.floor(innerW * i / 10), -barTop - inset)
                tick:SetSize(1, barH - 2*inset)
                local ir, ig, ib = UI.Ink()
                tick:SetColorTexture(ir * 0.1, ig * 0.1, ib * 0.1, 0.45)
                tick:Show()
            else
                tick:Hide()
            end
        end
        -- the medal: a dark disc with a gold ring, the level in it
        if badge then
            if not info.badge then
                info.badge = info:CreateTexture(nil, "ARTWORK")
                info.badgeRing = info:CreateTexture(nil, "ARTWORK", nil, 1)
                info.badgeText = info:CreateFontString(nil, "OVERLAY")
            end
            local centreY = lineTop + (barTop + barH - lineTop) / 2
            info.badge:SetTexture(UI.Icon("disc"))
            info.badge:SetVertexColor(g[1] * 0.3, g[2] * 0.3, g[3] * 0.3, 0.95)
            info.badge:SetSize(badgeSize, badgeSize)
            info.badge:ClearAllPoints()
            info.badge:SetPoint("CENTER", info, "TOPLEFT", 8 + badgeSize / 2, -centreY)
            info.badgeRing:SetTexture(UI.Icon("ring"))
            info.badgeRing:SetVertexColor(g[1], g[2], g[3], 0.95)
            info.badgeRing:SetSize(badgeSize, badgeSize)
            info.badgeRing:ClearAllPoints()
            info.badgeRing:SetPoint("CENTER", info.badge, "CENTER", 0, 0)
            info.badgeText:SetFont(QM:GetHeaderFont(), math.max(10, fs + 3), "OUTLINE")
            info.badgeText:SetText(tostring(xpInfo.level))
            info.badgeText:SetTextColor(g[1], g[2], g[3])
            info.badgeText:ClearAllPoints()
            info.badgeText:SetPoint("CENTER", info.badge, "CENTER", 0, 0)
            info.badge:Show()
            info.badgeRing:Show()
            info.badgeText:Show()
        elseif info.badge then
            info.badge:Hide()
            info.badgeRing:Hide()
            info.badgeText:Hide()
        end
        info.barHit:ClearAllPoints()
        info.barHit:SetPoint("TOPLEFT", info, "TOPLEFT", 6, -top + 2)
        info.barHit:SetSize(math.max(10, avail - 20), barTop + barH - top + 2)
        if astral and not IsMinimal() and info.lastXP and (xpInfo.level > info.lastLevel or
            (xpInfo.level == info.lastLevel and xpInfo.xp > info.lastXP)) then
            -- Follow the filled edge. Keep even the widest part of the glint inside the bar.
            local limit = math.max(0, innerW * 0.5 - 68)
            local offset = innerW * (xpInfo.xp / xpInfo.max - 0.5)
            UI.AstralFlare(info, classicBar and info.xpTrough.mid or info.barBg,
                math.max(-limit, math.min(limit, offset)))
        elseif not astral or not UI.AnimationsOn() then
            UI.AstralFlare(info, nil)
        end
        info.lastXP, info.lastLevel = xpInfo.xp, xpInfo.level
        info.barHit:Show()
        info.levelText:Show()
        top = math.max(barTop + barH, lineTop + badgeSize) + 6
    else
        info.lastXP = nil
        UI.AstralFlare(info, nil)
        if info.xpTrough then info.xpTrough:Hide() end
        for _, part in ipairs(barParts) do part:Hide() end
        -- The drawer stays accessible at level cap and with XP hidden.
        if drawer then
            info.levelText:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
            info.levelText:SetText(StatsInTracker() and L["TAB_STATISTICS"] or L["HEADER_MORE"])
            info.levelText:SetTextColor(unpack(DESIGN.textGray))
            info.levelText:ClearAllPoints()
            info.levelText:SetPoint("TOPLEFT", info, "TOPLEFT", 8, -top)
            info.levelText:SetWidth(math.max(20, avail - 24))
            info.levelText:Show()
            info.toggle:ClearAllPoints()
            info.toggle:SetPoint("TOPRIGHT", info, "TOPLEFT", 6 + avail, -top + 1)
            SetChevron(info.toggle.chevron, not details, 7)
            info.toggle:Show()
            top = top + fs + 6
        else
            info.toggle:Hide()
        end
        if info.badge then info.badge:Hide(); info.badgeRing:Hide(); info.badgeText:Hide() end
        if info.barLog then info.barLog:Hide() end
        for _, tick in ipairs(info.barTicks or {}) do tick:Hide() end
    end

    local x, row = 0, 0
    local rowEnds = {}

    -- How many lines the chips take with the long or the short texts: the
    -- short ones only when they save a line
    local function Lines(useShort)
        local lx, lines = 0, 1
        for n, spec in ipairs(list) do
            local chip = InfoChip(info, n)
            chip.text:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
            chip.text:SetText(UI.ToneText((useShort and spec.short) or spec.text or ""))
            local width = math.min(avail, math.ceil(8 + iconSize + 4 + (chip.text:GetStringWidth() or 30) + 9))
            if lx > 0 and lx + width > avail then lx, lines = 0, lines + 1 end
            lx = lx + width + CHIP_GAP
        end
        return lines
    end
    local useShort = #list > 0 and Lines(true) < Lines(false)
    info.compactChips = useShort

    for n, spec in ipairs(list) do
        local chip = InfoChip(info, n)
        chip.text:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
        chip.text:SetText(UI.ToneText((useShort and spec.short) or spec.text or ""))
        chip.text:SetTextColor(UI.Tone(spec.textR or 1, spec.textG or 1, spec.textB or 1))
        Shadow(chip.text)
        chip.icon:SetTexture(UI.Art(spec.icon))
        chip.icon:SetVertexColor(UI.Tone(spec.r or 1, spec.g or 1, spec.b or 1))
        chip.icon:SetSize(iconSize, iconSize)
        local width = math.ceil(8 + iconSize + 4 + (chip.text:GetStringWidth() or 30) + 9)
        width = math.min(width, avail)
        -- To the next line only as a whole chip
        if x > 0 and x + width > avail then
            rowEnds[row] = x - CHIP_GAP
            x, row = 0, row + 1
        end
        chip.x, chip.row, chip.width, chip.zone = x, row, width, spec.zone
        x = x + width + CHIP_GAP
        local classicChip = astral and not IsMinimal()
        local path = classicChip and UI.Icon("classic_tool") or UI.Art("pill")
        if chip.bg.path ~= path then chip.bg:SetTexture(path) end
        if classicChip then
            chip.bg:SetColor(1, 1, 1, spec.warn and 1 or 0.78)
        elseif spec.warn then
            chip.bg:SetColor(1, 0.45, 0.15, 0.16)
        elseif spec.zone then
            chip.bg:SetColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.1)
        else
            local ir, ig, ib = UI.Ink()
            chip.bg:SetColor(ir, ig, ib, IsMinimal() and 0 or 0.055)
        end
        chip.bg:SetCapWidth(chipHeight / 2)
        chip.bg:Show()
        chip.icon:Show()
        chip.text:Show()
    end
    rowEnds[row] = x - CHIP_GAP

    -- No chip alone on the last line while the line above holds more (2.46.0:
    -- the zone alone under a full line): the one before it comes down too
    if row > 0 then
        local last, before = {}, {}
        for n = 1, #list do
            local chip = info.chips[n]
            if chip.row == row then last[#last + 1] = chip
            elseif chip.row == row - 1 then before[#before + 1] = chip end
        end
        local lone, move = last[1], before[#before]
        if #last == 1 and #before >= 2 and move.width + CHIP_GAP + lone.width <= avail then
            move.row, move.x = row, 0
            lone.x = move.width + CHIP_GAP
        end
    end

    -- Place them; the zone sits at the right end of its line
    for n, spec in ipairs(list) do
        local chip = info.chips[n]
        local left = 6 + chip.x
        if chip.zone then left = 6 + math.max(chip.x, avail - chip.width) end
        local chipTop = -(top + chip.row * (chipHeight + CHIP_GAP))
        local cap = chipHeight / 2
        chip.bg.mid:ClearAllPoints()
        chip.bg.mid:SetPoint("TOPLEFT", info, "TOPLEFT", left + cap, chipTop)
        chip.bg.mid:SetSize(math.max(0, chip.width - chipHeight), chipHeight)
        chip.icon:ClearAllPoints()
        chip.icon:SetPoint("LEFT", info, "TOPLEFT", left + 8, chipTop - chipHeight / 2)
        chip.text:ClearAllPoints()
        chip.text:SetPoint("LEFT", chip.icon, "RIGHT", 4, 0)
        chip.text:SetWidth(math.max(10, chip.width - iconSize - 21))
        chip.hit:ClearAllPoints()
        chip.hit:SetPoint("TOPLEFT", info, "TOPLEFT", left, chipTop)
        chip.hit:SetSize(chip.width, chipHeight)
        chip.hit.action, chip.hit.hint = spec.action, spec.hint
        chip.hit:Show()
    end
    for n = #list + 1, #(info.chips or {}) do
        local chip = info.chips[n]
        chip.bg:Hide()
        chip.icon:Hide()
        chip.text:Hide()
        chip.hit:Hide()
    end
    local bottom = top - 4
    if #list > 0 then
        bottom = top + (row + 1) * chipHeight + row * CHIP_GAP
    end

    -- The details (2.43.0: a picture, not a list of words): the level as one bar -
    -- earned, ready to hand in, still in the log's quests, still to go - with its
    -- key, then a tile per value: its symbol, the value large, its name under it
    local rows = expanded and self:InfoPanelRows(astral and list or nil, useShort, astral and xpInfo ~= nil) or {}
    local used = 0
    local parts = info.breakdown
    if not parts then
        parts = {track = info:CreateTexture(nil, "ARTWORK"), earned = info:CreateTexture(nil, "ARTWORK", nil, 1),
            ready = info:CreateTexture(nil, "ARTWORK", nil, 2), log = info:CreateTexture(nil, "ARTWORK", nil, 1), keys = {}}
        info.breakdown = parts
    end
    local function HideBreakdown()
        parts.track:Hide(); parts.earned:Hide(); parts.ready:Hide(); parts.log:Hide()
        for _, key in ipairs(parts.keys) do key.dot:Hide(); key.text:Hide() end
    end
    if #rows > 0 then
        local y = bottom + 5
        info.panelLine:ClearAllPoints()
        info.panelLine:SetPoint("TOPLEFT", info, "TOPLEFT", 8, -y)
        info.panelLine:SetWidth(math.max(10, avail - 4))
        info.panelLine:Show()
        y = y + 6
        local g = DESIGN.gold
        local ir, ig, ib = UI.Ink()
        local maxXP = xpInfo and xpInfo.max or 0
        local withBar = maxXP > 0 and not astral
        if withBar then
            local width = math.max(10, avail - 4)
            local H = math.max(8, math.floor(fs * 0.9))
            local xp = xpInfo.xp
            local room = math.max(0, maxXP - xp)
            local ready = math.min(xpInfo.ready or 0, room)
            local inLog = math.min(math.max(0, (self:LogQuestXP() or 0) - (xpInfo.ready or 0)), room - ready)
            parts.track:ClearAllPoints()
            parts.track:SetPoint("TOPLEFT", info, "TOPLEFT", 8, -y)
            parts.track:SetSize(width, H)
            parts.track:SetColorTexture(ir, ig, ib, 0.08)
            parts.track:Show()
            local function Seg(tex, from, amount, r, gg, b, a)
                local w = width * math.min(amount, maxXP) / maxXP
                if w < 0.5 then tex:Hide() return end
                tex:ClearAllPoints()
                tex:SetPoint("TOPLEFT", info, "TOPLEFT", 8 + width * from / maxXP, -y)
                tex:SetSize(w, H)
                tex:SetColorTexture(r, gg, b, a)
                tex:Show()
            end
            Seg(parts.earned, 0, xp, g[1], g[2], g[3], 0.95)
            Seg(parts.ready, xp, ready, 0.37, 0.82, 0.48, 0.9)
            Seg(parts.log, xp + ready, inLog, g[1], g[2], g[3], 0.35)
            y = y + H + 5
            -- the key: a dot in the part's colour and what it is
            local keys = {{g[1], g[2], g[3], 0.95, string.format("%s %d%%", L["INFO_KEY_EARNED"], math.floor(xp / maxXP * 100))}}
            if ready > 0 then keys[#keys + 1] = {0.37, 0.82, 0.48, 0.9, L["INFO_KEY_READY"] .. " +" .. Short(ready)} end
            if inLog > 0 then keys[#keys + 1] = {g[1], g[2], g[3], 0.35, L["INFO_KEY_LOG"] .. " +" .. Short(inLog)} end
            keys[#keys + 1] = {ir, ig, ib, 0.3, L["INFO_KEY_TO_GO"] .. " " .. Short(room)}
            local kx, keyH = 0, fs + 4
            for i, spec in ipairs(keys) do
                local key = parts.keys[i]
                if not key then
                    key = {dot = info:CreateTexture(nil, "ARTWORK"), text = info:CreateFontString(nil, "OVERLAY")}
                    key.text:SetWordWrap(false)
                    parts.keys[i] = key
                end
                key.text:SetFont(QM:GetFont(), math.max(8, fs - 1), QM:TrackerTextFlags())
                key.text:SetWidth(0)
                key.text:SetText(UI.ToneText(spec[5]))
                key.text:SetTextColor(UI.Tone(0.75, 0.76, 0.8))
                local w = 10 + math.ceil(key.text:GetStringWidth() or 40) + 10
                if kx > 0 and kx + w > avail - 4 then kx, y = 0, y + keyH end
                key.dot:ClearAllPoints()
                key.dot:SetPoint("LEFT", info, "TOPLEFT", 8 + kx, -(y + keyH / 2))
                key.dot:SetSize(7, 7)
                key.dot:SetTexture(UI.Icon("disc"))
                key.dot:SetVertexColor(spec[1], spec[2], spec[3], math.max(0.5, spec[4]))
                key.text:ClearAllPoints()
                key.text:SetPoint("LEFT", key.dot, "RIGHT", 3, 0)
                key.dot:Show()
                key.text:Show()
                kx = kx + w
            end
            for i = #keys + 1, #parts.keys do parts.keys[i].dot:Hide(); parts.keys[i].text:Hide() end
            y = y + keyH + 6
        else
            HideBreakdown()
        end
        -- the tiles: as many columns as fit (one on a narrow bar, up to three)
        local tiles = {}
        for _, r in ipairs(rows) do
            if not (withBar and r.legend) then tiles[#tiles + 1] = r end
        end
        local gap = 6
        local cols = math.max(1, math.min(3, math.floor((avail - 4 + gap) / (INFO_COLUMN + gap))))
        local tileW = (avail - 4 - (cols - 1) * gap) / cols
        local iconSize = math.max(12, fs + 5)
        local tileH = (fs + 2) + fs + 13
        for i, r in ipairs(tiles) do
            local line = info.lines[i]
            if not line then
                line = {label = info:CreateFontString(nil, "OVERLAY"), value = info:CreateFontString(nil, "OVERLAY")}
                line.label:SetWordWrap(false)
                line.value:SetWordWrap(false)
                info.lines[i] = line
            end
            if not line.bg then
                line.bg = info:CreateTexture(nil, "BACKGROUND", nil, 1)
                line.icon = info:CreateTexture(nil, "ARTWORK")
            end
            local col, tileRow = (i - 1) % cols, math.floor((i - 1) / cols)
            local left = 8 + col * (tileW + gap)
            local tileTop = y + tileRow * (tileH + gap)
            line.bg:ClearAllPoints()
            line.bg:SetPoint("TOPLEFT", info, "TOPLEFT", left, -tileTop)
            line.bg:SetSize(tileW, tileH)
            if astral and not IsMinimal() then
                line.bg:SetTexture(UI.Icon("track_chapter"))
                line.bg:SetVertexColor(1, 1, 1, 0.94)
            else
                line.bg:SetVertexColor(1, 1, 1, 1)
                line.bg:SetColorTexture(ir, ig, ib, IsMinimal() and 0.03 or 0.055)
            end
            line.bg:Show()
            line.icon:SetTexture(UI.Art(r.icon or "info") or UI.Icon("info"))
            line.icon:SetVertexColor(UI.Tone(g[1], g[2], g[3]))
            line.icon:SetSize(iconSize, iconSize)
            line.icon:ClearAllPoints()
            line.icon:SetPoint("LEFT", info, "TOPLEFT", left + 7, -(tileTop + tileH / 2))
            line.icon:Show()
            local textLeft = left + 7 + iconSize + 7
            local textW = math.max(10, tileW - (textLeft - left) - 5)
            line.value:SetFont(QM:GetFont(), fs + 2, QM:TrackerTextFlags())
            line.value:SetTextColor(UI.Tone(0.95, 0.95, 0.97))
            line.value:SetJustifyH("LEFT")
            line.value:SetText(UI.ToneText(r[2]))
            line.value:ClearAllPoints()
            line.value:SetPoint("TOPLEFT", info, "TOPLEFT", textLeft, -(tileTop + 5))
            line.value:SetWidth(textW)
            line.label:SetFont(QM:GetFont(), math.max(8, fs - 1), QM:TrackerTextFlags())
            if astral then
                local c = DESIGN.textGray
                line.label:SetTextColor(c[1], c[2], c[3])
            else
                line.label:SetTextColor(UI.Tone(0.6, 0.61, 0.66))
            end
            line.label:SetJustifyH("LEFT")
            line.label:SetText(UI.ToneText(r[1]))
            line.label:ClearAllPoints()
            line.label:SetPoint("TOPLEFT", info, "TOPLEFT", textLeft, -(tileTop + 5 + fs + 4))
            line.label:SetWidth(textW)
            line.label:Show()
            line.value:Show()
            if astral and not info.detailsVisible then
                local delay = math.min(i - 1, 5) * 0.035
                UI.FadeIn(line.icon, 0.18, 0, delay)
                UI.FadeIn(line.label, 0.18, 0, delay)
                UI.FadeIn(line.value, 0.18, 0, delay)
            end
        end
        used = #tiles
        y = y + math.ceil(#tiles / cols) * (tileH + gap) + 2
        local lineHeight = fs + 5
        if QM.Journal then
            local g = DESIGN.gold
            info.more.text:SetFont(QM:GetFont(), fs, QM:TrackerTextFlags())
            info.more.text:SetText(L["INFO_MORE"] .. " >")
            info.more.text:SetTextColor(g[1], g[2], g[3])
            info.more.text:SetAlpha(0.75)
            info.more:ClearAllPoints()
            info.more:SetPoint("TOPLEFT", info, "TOPLEFT", 8, -y)
            info.more:SetSize(math.max(40, (info.more.text:GetStringWidth() or 80) + 4), lineHeight)
            info.more:Show()
            y = y + lineHeight
        else
            info.more:Hide()
        end
        bottom = y - 4
    else
        info.panelLine:Hide()
        info.more:Hide()
        HideBreakdown()
    end
    info.detailsVisible = expanded
    for i = used + 1, #info.lines do
        info.lines[i].label:Hide()
        info.lines[i].value:Hide()
        if info.lines[i].bg then info.lines[i].bg:Hide(); info.lines[i].icon:Hide() end
    end

    -- The navigation arrow's line is reason enough for the bar to show
    local bar = QM.Stage and QM.Stage.bar
    local height = bottom + 8
    local space = TrackerFrame.body:GetHeight() - (bar and bar:IsShown() and bar:GetHeight() or 0)
    -- Never let a tall drawer push the list out of a short window.
    if drawer and details and space > 0 and height > space - 50 then
        Settings().astralDetails = false
        self:UpdateInfoBar()
        info.overflow = true
        return
    end
    info.overflow = nil
    -- Very short trackers can have more warnings than visible rows.
    local fits = not docked or space <= 0 or height <= space - 16
    if fits and (drawer or #list > 0 or xpInfo or navHeight > 0) then
        info:SetHeight(height)
        info:Show()
    else
        info:Hide()
    end
    QM.Tracker.PlaceInfo(TrackerFrame, docked, bar)
    -- The tabs go under the bar, the list under the tabs
    if stage then QM.Stage:Refresh() end
end

-- ============================================================================
-- Quest Timer Display Updates
-- ============================================================================

-- ============================================================================
-- Tracker Layout Update (for resize)
-- ============================================================================

