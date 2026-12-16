--[[
    QuestMaster Settings - Appearance tab
    -------------------------------------
    One tab of the settings window (see Modules\Settings\Tracker.lua for how
    the tabs are built). Everything about how QuestMaster looks, in one place
    (2.41.0): it was spread over General (the designs, skin, colour theme and
    font), Tracker (the window's look and its writing) and Map (the marks'
    look). The cards moved as they were - the same controls, saving the same
    values; QM.TAB_RESET["appearance"] in Options.lua says which. And the
    settings window's own layout: compact rows, or the descriptions under
    each setting.
]]

local addonName, QM = ...
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input

function QM:CreateAppearanceTab(content)
    local y = -8
    local card, cy
    local function Refresh() if QM.UpdateTracker then QM:UpdateTracker() end end
    -- Always the CURRENT profile's tracker settings, through the design's own
    -- copy of the layout values while one is on (as on the Tracker tab)
    local T = setmetatable({}, {
        __index = function(_, k)
            return (QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker)[k]
        end,
        __newindex = function(_, k, v)
            (QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker)[k] = v
        end,
    })

    -- ========================================================================
    -- Design (was General)
    -- ========================================================================

    -- The designs: the look as it was, and three complete ones
    -- (Modules\Design.lua, Modules\DesignPicker.lua)
    if QM.DesignPicker and QM.DesignPicker.Build then
        card, y = CreateCard(content, y, L["DESIGN_TITLE"], "Interface\\Icons\\INV_Misc_Book_09")
        QM.DesignPicker.Build(card.content, card.contentWidth)
    end

    -- The style, the colour theme and the font; one button to reload for them
    card, y = CreateCard(content, y, L["THEME"], "Interface\\Icons\\INV_Misc_Gem_Variety_02")
    cy = -4
    cy = CreateDropdown(card.content, cy, L["SKIN"],
        QM:SkinChoices(),
        function() return QM.db.profile.skin or QM.DEFAULT_SKIN end,
        function(v)
            QM.Design:SelectSkin(v)
            print(L["MSG_PREFIX"] .. " " .. L["SKIN_RELOAD"])
        end)
    cy = CreateDropdown(card.content, cy, L["COLOR_THEME"],
        {
            {value = "gold", text = L["THEME_GOLD"]},
            {value = "blue", text = L["THEME_BLUE"]},
            {value = "green", text = L["THEME_GREEN"]},
            {value = "red", text = L["THEME_RED"]},
            {value = "purple", text = L["THEME_PURPLE"]},
            {value = "orange", text = L["THEME_ORANGE"]},
            {value = "teal", text = L["THEME_TEAL"]},
            {value = "pink", text = L["THEME_PINK"]},
            {value = "silver", text = L["THEME_SILVER"]},
            {value = "bronze", text = L["THEME_BRONZE"]},
        },
        function() return QM.db.profile.theme or "gold" end,
        function(v) QM.db.profile.theme = v; if QM.ApplyTheme then QM:ApplyTheme(v) end; if QM.UpdateTracker then QM:UpdateTracker() end end)
    -- The font: automatic (recommended - Cyrillic, Chinese and Korean need
    -- their own) or one the game brings, each shown in itself
    cy = CreateDropdown(card.content, cy, L["FONT"],
        (QM.FontChoices and QM:FontChoices()) or {{value = "auto", text = L["FONT_AUTO"]}},
        function() return QM.db.profile.font or "auto" end,
        function(v)
            if QM.SetFontChoice then QM:SetFontChoice(v) end
            print(L["MSG_PREFIX"] .. " " .. L["FONT_RELOAD"])
        end)
    -- How much of the windows' background shows: settings, journal, hub (2.79.6, Venatoris;
    -- the tracker's is on its own card below). At once, no reload.
    cy = CreateSlider(card.content, cy, L["WINDOW_OPACITY"], (QM.UI and QM.UI.WINDOW_ALPHA_MIN) or 0.2, 1, 0.05,
        -- (none chosen: the glass the windows have, about 55% - 2.79.8)
        function() return tonumber(QM.db.profile.windowAlpha) or (QM.UI.IsAstral() and 0.97 or QM.UI.WINDOW_GLASS) end,
        function(v)
            QM.db.profile.windowAlpha = v
            if QM.UI and QM.UI.ApplyWindowAlpha then QM.UI.ApplyWindowAlpha() end
        end,
        function(v) return string.format("%.0f%%", v * 100) end)
    cy = CreateButton(card.content, cy, L["RELOAD_FOR_STYLE"], function() ReloadUI() end, L["SKIN_RELOAD"])

    -- ========================================================================
    -- The tracker's window and writing (was Tracker)
    -- ========================================================================

    card, y = CreateCard(content, y, L["TRACKER_APPEARANCE"], "Interface\\Icons\\INV_Misc_Gem_Variety_02")
    cy = -4
    -- Dense (the default since 2.42.0), roomy (the layout before) or minimal (leaves things out)
    cy = CreateDropdown(card.content, cy, L["DISPLAY_MODE"],
        {{value = "dense", text = L["DISPLAY_MODE_DENSE"]}, {value = "normal", text = L["DISPLAY_MODE_NORMAL"]},
         {value = "compact", text = L["DISPLAY_MODE_COMPACT"]}},
        function()
            local mode = T.displayMode
            return (mode == "compact" or mode == "normal") and mode or "dense"
        end,
        function(v) T.displayMode = v; T.displayModeBefore = nil; Refresh() end)
    cy = CreateDropdown(card.content, cy, L["WINDOW_STYLE"],
        {{value = "glass", text = L["WINDOW_STYLE_GLASS"]}, {value = "minimal", text = L["WINDOW_STYLE_MINIMAL"]}},
        function() return T.windowStyle == "minimal" and "minimal" or "glass" end,
        function(v) T.windowStyle = v; Refresh() end)
    -- The Halloween design's tabs and footer (Guide | Quest log, the current
    -- step as one card, counters and buttons): off, the tracker is laid out
    -- as in the other designs
    cy = CreateToggle(card.content, cy, L["STAGE_LAYOUT"], L["STAGE_LAYOUT_DESC"],
        function() return T.stageLayout ~= false end,
        function(v)
            T.stageLayout = v
            -- the window's header and size follow the layout
            Refresh()
            if QM.Design and QM.Design.Refresh then QM.Design:Refresh() end
        end)
    -- What some designs put over the window's frame (the Halloween design: a
    -- pumpkin, a skull, a lantern, two hands)
    cy = CreateToggle(card.content, cy, L["DESIGN_ORNAMENTS"], L["DESIGN_ORNAMENTS_DESC"],
        function() return T.ornaments ~= false end,
        function(v) T.ornaments = v; Refresh() end)
    -- The window only as tall as its list (the height above is then the most)
    cy = CreateToggle(card.content, cy, L["FIT_HEIGHT"], L["FIT_HEIGHT_DESC"],
        function() return T.fitHeight == true end,
        function(v) T.fitHeight = v; Refresh() end)
    cy = CreateSlider(card.content, cy, L["BACKGROUND_OPACITY"], 0, 1, 0.05,
        function() return T.alpha or 0.9 end,
        function(v) T.alpha = v; Refresh() end,
        function(v) return string.format("%.0f%%", v * 100) end)
    cy = CreateToggle(card.content, cy, L["SHOW_BORDER"], L["SHOW_BORDER_DESC"],
        function() return T.showBorder ~= false end,
        function(v) T.showBorder = v; Refresh() end)
    cy = CreateToggle(card.content, cy, L["ANIMATIONS"], L["ANIMATIONS_DESC"],
        function() return QM.db.profile.animations ~= false end,
        function(v)
            QM.db.profile.animations = v
            if QM.RefreshMapMotion then QM:RefreshMapMotion() end
            Refresh()
        end)
    -- Which layer the window is on: behind the game's own windows rather than over them
    cy = CreateDropdown(card.content, cy, L["TRACKER_LAYER"],
        {{value = "background", text = L["LAYER_BACKGROUND"]}, {value = "low", text = L["LAYER_LOW"]},
         {value = "medium", text = L["LAYER_MEDIUM"]}, {value = "high", text = L["LAYER_HIGH"]}},
        function() return T.strata or "medium" end,
        function(v) T.strata = v; if QM.ApplyTrackerStrata then QM:ApplyTrackerStrata() end end)

    -- The writing
    card, y = CreateCard(content, y, L["TRACKER_TEXT_CARD"], "Interface\\Icons\\INV_Inscription_Tradeskill01")
    cy = -4
    -- Up to 30: a player on a 1440p screen asked for 25.
    cy = CreateSlider(card.content, cy, L["FONT_SIZE"], 8, 30, 1,
        function() return T.fontSize or 9 end,
        function(v) T.fontSize = v; Refresh() end,
        function(v) return string.format("%d", v) end)
    -- The writing's shadow without lowering the background (DrShadowFaux:
    -- "I want to see the wording clearly")
    cy = CreateToggle(card.content, cy, L["TEXT_SHADOW"], L["TEXT_SHADOW_DESC"],
        function() return T.textShadow == true end,
        function(v) T.textShadow = v; Refresh() end)
    -- An outline around the writing (Tugaman_: "an option to add an outline
    -- to the tracker text")
    cy = CreateDropdown(card.content, cy, L["TEXT_OUTLINE"],
        {{value = "none", text = L["TEXT_OUTLINE_NONE"]},
         {value = "thin", text = L["TEXT_OUTLINE_THIN"]},
         {value = "thick", text = L["TEXT_OUTLINE_THICK"]}},
        function() return T.textOutline or "none" end,
        function(v)
            T.textOutline = (v ~= "none") and v or nil
            -- The fonts of the rows are set again with the new flags
            if QM.ApplyTrackerFonts then QM:ApplyTrackerFonts() end
            Refresh()
        end)

    -- ========================================================================
    -- The map's marks (was Map)
    -- ========================================================================

    card, y = CreateCard(content, y, L["MAP_LOOK_CARD"], "Interface\\Icons\\INV_Misc_Gem_Variety_01")
    cy = -4
    cy = CreateSlider(card.content, cy, L["PIN_SIZE"], 0.5, 2.0, 0.1,
        function() return QM.db.profile.map.pinScale or 1.0 end,
        function(v) QM.db.profile.map.pinScale = v; if QM.UpdateMapPinSettings then QM:UpdateMapPinSettings() end end,
        function(v) return string.format("%.0f%%", v * 100) end)
    cy = CreateSlider(card.content, cy, L["PIN_OPACITY"], 0.4, 1.0, 0.05,
        function() return QM.db.profile.map.pinAlpha or 1.0 end,
        function(v) QM.db.profile.map.pinAlpha = v; if QM.UpdateMapPinSettings then QM:UpdateMapPinSettings() end end,
        function(v) return string.format("%.0f%%", v * 100) end)
    -- QuestMaster's drawn "!", "?" and service symbols, or the game's textures
    cy = CreateDropdown(card.content, cy, L["MAP_SYMBOL_STYLE"],
        {
            {value = "medal", text = L["MAP_STYLE_MEDAL"]},
            {value = "wow", text = L["MAP_STYLE_WOW"]},
            {value = "drawn", text = L["MAP_STYLE_DRAWN"]},
        },
        function()
            local style = QM.db.profile.map.symbolStyle
            return (style == "wow" or style == "drawn") and style or "medal"
        end,
        function(v)
            QM.db.profile.map.symbolStyle = v
            if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
            if QM.Townsfolk and QM.Townsfolk.Refresh then QM.Townsfolk:Refresh() end
        end)
    -- 2.94.0: the objective marks as the symbols are, or pfQuest's discs (Modules\MapPins.lua)
    cy = CreateDropdown(card.content, cy, L["MAP_MARK_STYLE"],
        {
            {value = "auto", text = L["MAP_MARK_STYLE_AUTO"]},
            {value = "disc", text = L["MAP_MARK_STYLE_DISC"]},
        },
        function() return QM.db.profile.map.markStyle == "disc" and "disc" or "auto" end,
        function(v)
            QM.db.profile.map.markStyle = v
            if QM.UpdateMapPins then QM:UpdateMapPins() end
            if QM.UpdateMinimapPins then QM:UpdateMinimapPins() end
        end)
    -- Each quest's marks in a colour of their own (an axe, a bag, a gear by kind)
    cy = CreateToggle(card.content, cy, L["MAP_QUEST_COLORS"], L["MAP_QUEST_COLORS_DESC"],
        function() return QM.db.profile.map.questColors ~= false end,
        function(v) QM.db.profile.map.questColors = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    -- Questie's alwaysGlowMap / alwaysGlowMinimap: a glow in the quest's colour behind objective marks
    cy = CreateToggle(card.content, cy, L["MAP_MARK_GLOW"], L["MAP_MARK_GLOW_DESC"],
        function() return QM.db.profile.map.markGlow == true end,
        function(v) QM.db.profile.map.markGlow = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)
    cy = CreateToggle(card.content, cy, L["MAP_MARK_GLOW_MINIMAP"], L["MAP_MARK_GLOW_DESC"],
        function() return QM.db.profile.map.markGlowMinimap == true end,
        function(v) QM.db.profile.map.markGlowMinimap = v; if QM.UpdateMapPins then QM:UpdateMapPins() end end)

    -- ========================================================================
    -- 2.96.0: QuestMaster's own dialogue window (Modules\Dialogue.lua)
    -- ========================================================================
    local Dialogue = QM.Dialogue
    if Dialogue then
        local function Set() QM.db.profile.dialogue = QM.db.profile.dialogue or {} return QM.db.profile.dialogue end
        local function Again() if Dialogue.page and Dialogue.frame and Dialogue.frame:IsShown() then Dialogue:Render(Dialogue.page, true) end end
        card, y = CreateCard(content, y, L["DIALOGUE_CARD"], "Interface\\Icons\\INV_Letter_15")
        cy = -4
        cy = CreateToggle(card.content, cy, L["DIALOGUE_ON"], L["DIALOGUE_ON_DESC"],
            function() return Set().enabled == true end,
            function(v) Set().enabled = v; Dialogue:Apply() end)
        -- 3.9.0: its own look again - the scroll by default; the parchment design makes it the scroll
        cy = CreateDropdown(card.content, cy, L["DIALOGUE_STYLE"],
            {
                {value = "scroll", text = L["DIALOGUE_STYLE_SCROLL"]},
                {value = "dark", text = L["DIALOGUE_STYLE_DARK"]},
            },
            function() return Set().style == "dark" and "dark" or "scroll" end,
            function(v)
                Set().style = v
                -- (the window's layout key holds its look: drawn anew in it; the diary too)
                Again()
                if QM.Diary and QM.Diary.book and QM.Diary.book:IsShown() then pcall(QM.Diary.Paint, QM.Diary) end
                if QM.Places and QM.Places.panel and QM.Places.panel.IsShown and QM.Places.panel:IsShown()
                    and QM.Places.Style then pcall(QM.Places.Style, QM.Places, QM.Places.panel) end
            end)
        cy = CreateDropdown(card.content, cy, L["DIALOGUE_SIDE"],
            {
                {value = "right", text = L["DIALOGUE_SIDE_RIGHT"]},
                {value = "center", text = L["DIALOGUE_SIDE_CENTER"]},
                {value = "left", text = L["DIALOGUE_SIDE_LEFT"]},
            },
            function() return Set().side or "right" end,
            function(v) Set().side = v; Set().point = nil; Again() end)
        cy = CreateSlider(card.content, cy, L["DIALOGUE_SIZE"], 0.7, 1.4, 0.05,
            function() return Set().scale or 1 end,
            function(v) Set().scale = v; Again() end,
            function(v) return string.format("%.0f%%", v * 100) end)
        cy = CreateSlider(card.content, cy, L["DIALOGUE_FONT_SIZE"], 11, 18, 1,
            function() return Set().fontSize or 13 end,
            function(v) Set().fontSize = v; Again() end,
            function(v) return tostring(v) end)
        cy = CreateToggle(card.content, cy, L["DIALOGUE_TYPEWRITER"], L["DIALOGUE_TYPEWRITER_DESC"],
            function() return Set().typewriter ~= false end,
            function(v) Set().typewriter = v end)
        cy = CreateToggle(card.content, cy, L["DIALOGUE_KEYS"], L["DIALOGUE_KEYS_DESC"],
            function() return Set().keys ~= false end,
            function(v) Set().keys = v; Again() end)
        -- 3.2.0: a controller
        cy = CreateToggle(card.content, cy, L["DIALOGUE_PAD"], L["DIALOGUE_PAD_DESC"],
            function() return Set().pad ~= false end,
            function(v) Set().pad = v; Again() end)
        cy = CreateToggle(card.content, cy, L["DIALOGUE_BOOKS"], L["DIALOGUE_BOOKS_DESC"],
            function() return Set().books ~= false end,
            function(v) Set().books = v end)
        -- 2.97.0: the scene
        cy = CreateToggle(card.content, cy, L["DIALOGUE_HIDE_UI"], L["DIALOGUE_HIDE_UI_DESC"],
            function() return Set().hideUI == true end,
            function(v) Set().hideUI = v; Dialogue:Apply() end)
        cy = CreateToggle(card.content, cy, L["DIALOGUE_CAMERA"], L["DIALOGUE_CAMERA_DESC"],
            function() return Set().camera == true end,
            function(v) Set().camera = v; Dialogue:Apply() end)
        -- 3.3.0: the cinematic shot (both seen) or only closer
        cy = CreateDropdown(card.content, cy, L["DIALOGUE_CAMERA_STYLE"],
            {
                {value = "cinematic", text = L["DIALOGUE_CAMERA_CINEMATIC"]},
                {value = "close", text = L["DIALOGUE_CAMERA_CLOSE"]},
                -- 3.14.2: left as it is
                {value = "none", text = L["DIALOGUE_CAMERA_NONE"]},
            },
            function() return Dialogue.CameraStyle and Dialogue:CameraStyle() or "cinematic" end,
            function(v) Set().cameraStyle = v; if v == "none" and Dialogue.CameraOut then pcall(Dialogue.CameraOut, Dialogue) end end)
        cy = CreateButton(card.content, cy, L["DIALOGUE_PREVIEW"], function() Dialogue:Preview() end, L["DIALOGUE_PREVIEW_DESC"])
        -- 3.12.5: the camera's shot for a few seconds, and what the game made of it in the chat
        if Dialogue.CameraTest then
            cy = CreateButton(card.content, cy, L["DIALOGUE_CAMERA_TEST"], function() Dialogue:CameraTest() end, L["DIALOGUE_CAMERA_TEST_DESC"])
        end
    end

    -- ========================================================================
    -- The settings window itself (new in 2.41.0)
    -- ========================================================================

    card, y = CreateCard(content, y, L["SETTINGS_WINDOW_CARD"], "Interface\\Icons\\INV_Misc_Gear_01")
    cy = -4
    -- Compact rows (the description under the mouse), or each setting with
    -- its description under it as before; account-wide, like the window's size
    cy = CreateToggle(card.content, cy, L["SETTINGS_DETAILED"], L["SETTINGS_DETAILED_DESC"],
        function() return QM.db.global.settingsDetailed == true end,
        function(v)
            QM.db.global.settingsDetailed = v and true or nil
            -- the page drawn again in the new layout
            local frame = Kit.Frame and Kit.Frame()
            if QM.SelectTab and frame then QM:SelectTab(frame.currentTab or "appearance") end
        end)
    -- 2.89.0: two columns of cards in a wide window (Modules\Options.lua, ColumnsFor)
    cy = CreateToggle(card.content, cy, L["SETTINGS_TWO_COLUMNS"], L["SETTINGS_TWO_COLUMNS_DESC"],
        function() return QM.db.global.settingsTwoColumns ~= false end,
        function(v)
            QM.db.global.settingsTwoColumns = (not v) and false or nil
            local frame = Kit.Frame and Kit.Frame()
            if QM.SelectTab and frame then QM:SelectTab(frame.currentTab or "appearance") end
        end)

    content:SetHeight(math.abs(y) + 20)
end
