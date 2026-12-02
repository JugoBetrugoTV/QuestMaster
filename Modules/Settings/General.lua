--[[
    QuestMaster Settings - General tab
    ----------------------------------
    One tab of the settings window. The window, the search, the per-tab reset
    and the widgets are in Modules\Options.lua, which hands the widgets out as
    QM.OptionsUI; this file only builds the tab's cards (in its own file since
    2.18.0 - it was part of Options.lua). Nothing here keeps state.
]]

local addonName, QM = ...
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input
local LanguageOptions, RegisterThemedElement = Kit.LanguageOptions, Kit.RegisterThemedElement

function QM:CreateGeneralTab(content)
    local y = -8
    local card, cy

    -- 3.20.0: simple mode (Modules\SimpleMode.lua) - one switch, only the quests
    if QM.SimpleMode then
        card, y = CreateCard(content, y, L["SIMPLE_MODE"], "Interface\\Icons\\INV_Misc_Note_01")
        cy = -4
        cy = CreateToggle(card.content, cy, L["SIMPLE_MODE_ON"], L["SIMPLE_MODE_DESC"],
            function() return QM.SimpleMode:IsOn() end,
            function(v) QM.SimpleMode:Set(v) end)
    end

    -- The language and the windows ("Enable QuestMaster" is gone: the addon
    -- list switches an addon off). The cards measure themselves (RelayoutCards).
    card, y = CreateCard(content, y, L["MAIN_SETTINGS"], "Interface\\Icons\\INV_Misc_Gear_01")
    cy = -4

    -- Interface language. Frames already built keep their old text, so a
    -- change only takes full effect after a reload.
    local languageOptions = LanguageOptions()
    cy = CreateDropdown(card.content, cy, L["LANGUAGE"],
        languageOptions,
        function() return QM.db.profile.language or "auto" end,
        function(v)
            QM:SetLanguage(v)
        end)
    cy = CreateToggle(card.content, cy, L["LOCK_FRAMES"], L["LOCK_FRAMES_DESC"],
        function() return QM.db.profile.lockFrames end,
        function(v)
            QM.db.profile.lockFrames = v
            -- Update lock indicator on tracker
            if QM.UpdateLockIcon then QM:UpdateLockIcon() end
        end)
    -- A player: "let me turn off the login message"
    cy = CreateToggle(card.content, cy, L["LOGIN_MESSAGE"], L["LOGIN_MESSAGE_DESC"],
        function() return QM.db.profile.loginMessage ~= false end,
        function(v) QM.db.profile.loginMessage = v end)
    cy = CreateToggle(card.content, cy, L["SHOW_MINIMAP_BUTTON"], L["SHOW_MINIMAP_BUTTON_DESC"],
        function() return not QM.db.profile.minimapButton.hide end,
        function(v) QM.db.profile.minimapButton.hide = not v; if QM.UpdateMinimapButton then QM:UpdateMinimapButton() end end)


    -- The introduction, what is new, the tips, ideas for QuestMaster
    card, y = CreateCard(content, y, L["INTRO_NEWS"], "Interface\\Icons\\INV_Misc_Note_06")
    cy = -4
    cy = CreateToggle(card.content, cy, L["TIPS"], L["TIPS_DESC"],
        function() return not (QM.Tips and not QM.Tips:Enabled()) end,
        function(v) if QM.Tips then QM.Tips:SetEnabled(v) end end)
    -- The tips seen so far, to be shown again (was only /qm tips reset)
    cy = CreateButton(card.content, cy, L["TIPS_RESET_BUTTON"], function()
        if QM.Tips then
            QM.Tips:SetEnabled(true)
            QM.Tips:Reset()
            print(L["MSG_PREFIX"] .. " " .. L["TIPS_RESET"])
            -- 2.55.0: the tip for the voices at once (the others wait for their moment)
            QM.Tips:Show("voices", Kit.Frame(), true)
        end
    end)
    cy = CreateButton(card.content, cy, L["TOUR_SHOW_AGAIN"], function()
        if QM.ShowOnboarding then
            if Kit.Frame() then Kit.Frame():Hide() end
            QM:ShowOnboarding(1)
        end
    end)
    cy = CreateButton(card.content, cy, L["T3_NEWS_SHOW"], function()
        if QM.ShowNews then
            if Kit.Frame() then Kit.Frame():Hide() end
            QM:ShowNews()
        end
    end)
    -- The tour on every new character (account-wide)
    cy = CreateToggle(card.content, cy, L["T3_NEW_CHARS"], L["T3_NEW_CHARS_DESC"],
        function() return not (QM.Onboarding and not QM.Onboarding:ShowsOnNewCharacters()) end,
        function(v) if QM.Onboarding then QM.Onboarding:SetShowOnNewCharacters(v) end end)
    -- What's new, once after each update (account-wide; /qm news shows it any time)
    cy = CreateToggle(card.content, cy, L["T3_NEWS_AT_LOGIN"], L["T3_NEWS_AT_LOGIN_DESC"],
        function() return not (QM.Onboarding and not QM.Onboarding:ShowsNewsAtLogin()) end,
        function(v) if QM.Onboarding then QM.Onboarding:SetShowNewsAtLogin(v) end end)
    -- The box that asks for ideas, at the start of the game (account-wide)
    cy = CreateToggle(card.content, cy, L["COMMUNITY_AT_START"], L["COMMUNITY_AT_START_DESC"],
        function() return not (QM.Community and not QM.Community:Enabled()) end,
        function(v) if QM.Community then QM.Community:SetEnabled(v) end end)
    -- 2.53.0: the ad for the voices in that box
    cy = CreateToggle(card.content, cy, L["VOICE_PROMO_AT_START"], L["VOICE_PROMO_AT_START_DESC"],
        function() return not (QM.Community and not QM.Community:PromoEnabled()) end,
        function(v) if QM.Community then QM.Community:SetPromoEnabled(v) end end)
    cy = CreateButton(card.content, cy, L["COMMUNITY_SHOW"], function()
        if QM.ShowCommunity then
            if Kit.Frame() then Kit.Frame():Hide() end
            QM:ShowCommunity()
        end
    end)


    -- Three toggles: progress, an objective done, the quest ready
    card, y = CreateCard(content, y, L["SOUNDS"], "Interface\\Icons\\Spell_Holy_PowerInfusion")
    cy = -4
    cy = CreateToggle(card.content, cy, L["QUEST_PROGRESS_SOUND"], L["QUEST_PROGRESS_SOUND_DESC"],
        function() return QM.db.profile.sounds.progress ~= false end,
        function(v) QM.db.profile.sounds.progress = v end)
    cy = CreateToggle(card.content, cy, L["OBJECTIVE_SOUND"], L["OBJECTIVE_SOUND_DESC"],
        function() return QM.db.profile.sounds.objectiveComplete ~= false end,
        function(v) QM.db.profile.sounds.objectiveComplete = v end)
    cy = CreateToggle(card.content, cy, L["QUEST_COMPLETE_SOUND"], L["QUEST_COMPLETE_SOUND_DESC"],
        function() return QM.db.profile.sounds.complete ~= false end,
        function(v) QM.db.profile.sounds.complete = v end)
    cy = CreateToggle(card.content, cy, L["ITEM_START_SOUND"], L["ITEM_START_SOUND_DESC"],
        function() return QM.db.profile.sounds.itemStart == true end,
        function(v) QM.db.profile.sounds.itemStart = v end)
    -- Which sound, and on which channel (Questie's sound choices; chosen, it plays once)
    local soundChoices = {}
    for _, entry in ipairs(QM.SOUND_CHOICES or {{"default"}}) do
        soundChoices[#soundChoices + 1] = {value = entry[1],
            text = QM.SoundChoiceLabel and QM:SoundChoiceLabel(entry) or (entry[1] == "default" and L["SOUND_DEFAULT"] or entry[1])}
    end
    for _, spec in ipairs({{"progressSound", "progress", "SOUND_PROGRESS_CHOICE"},
            {"objectiveSound", "objectiveComplete", "SOUND_OBJECTIVE_CHOICE"}, {"completeSound", "complete", "SOUND_COMPLETE_CHOICE"},
            {"itemStartSound", "itemStart", "SOUND_ITEM_START_CHOICE"}}) do
        local key, kind = spec[1], spec[2]
        cy = CreateDropdown(card.content, cy, L[spec[3]], soundChoices,
            function() return QM.db.profile.sounds[key] or "default" end,
            function(v)
                QM.db.profile.sounds[key] = v
                if QM.PlayEventSound then pcall(QM.PlayEventSound, QM, kind, v) end
            end)
    end
    local channels = {}
    for _, channel in ipairs(QM.SOUND_CHANNELS or {"Master"}) do
        channels[#channels + 1] = {value = channel, text = L["SOUND_CHANNEL_" .. channel:upper()]}
    end
    cy = CreateDropdown(card.content, cy, L["SOUND_CHANNEL"], channels,
        function() return QM.db.profile.sounds.channel or "Master" end,
        function(v) QM.db.profile.sounds.channel = v end)

    -- 2.89.0: the quest voices have a tab of their own (Modules\Settings\Voice.lua)

    -- Quest info in mob, NPC and item tooltips (Modules\QuestTooltips.lua)
    card, y = CreateCard(content, y, L["TOOLTIPS"], "Interface\\Icons\\INV_Letter_15")
    cy = -4
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_ENABLE"], L["TOOLTIPS_ENABLE_DESC"],
        function() return QM.db.profile.tooltips.enabled ~= false end,
        function(v) QM.db.profile.tooltips.enabled = v; if QM.InitializeQuestTooltips then QM:InitializeQuestTooltips() end end)
    local function TooltipsOn() return QM.db.profile.tooltips.enabled ~= false end
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_OBJECTIVES"], L["TOOLTIPS_OBJECTIVES_DESC"],
        function() return QM.db.profile.tooltips.showObjectives ~= false end,
        function(v) QM.db.profile.tooltips.showObjectives = v end,
        TooltipsOn)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_GIVERS"], L["TOOLTIPS_GIVERS_DESC"],
        function() return QM.db.profile.tooltips.showGivers ~= false end,
        function(v) QM.db.profile.tooltips.showGivers = v end,
        TooltipsOn)
    -- 2.87.0: WoW Forever's own quests marked (Modules\ForeverMark.lua) - the tracker and the map's tooltips
    cy = CreateToggle(card.content, cy, L["FOREVER_MARK_SETTING"], L["FOREVER_MARK_SETTING_DESC"],
        function() return QM.db.profile.tooltips.foreverMark ~= false end,
        function(v) QM.db.profile.tooltips.foreverMark = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    -- Group members without QuestMaster too (Questie 12.6), from the game's own rows
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_PARTY"], L["TOOLTIPS_PARTY_DESC"],
        function() return QM.db.profile.tooltips.partyProgress ~= false end,
        function(v) QM.db.profile.tooltips.partyProgress = v end,
        TooltipsOn)
    -- MoP Classic and WoW Forever write quest rows of their own (QuestTooltips.lua);
    -- left out only where ours are there, with their objectives
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_REPLACE_GAME"], L["TOOLTIPS_REPLACE_GAME_DESC"],
        function() return QM.db.profile.tooltips.replaceGameRows ~= false end,
        function(v) QM.db.profile.tooltips.replaceGameRows = v end,
        function() return TooltipsOn() and QM.db.profile.tooltips.showObjectives ~= false end)
    -- The experience on a quest giver's mark (Questie's map icon tooltip, showQuestXpAtMaxLevel)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_GIVER_XP"], L["TOOLTIPS_GIVER_XP_DESC"],
        function() return QM.db.profile.tooltips.giverXp ~= false end,
        function(v) QM.db.profile.tooltips.giverXp = v end)
    -- read only where the experience is shown (MapPins.lua)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_XP_MAX_LEVEL"], L["TOOLTIPS_XP_MAX_LEVEL_DESC"],
        function() return QM.db.profile.tooltips.xpAtMaxLevel == true end,
        function(v) QM.db.profile.tooltips.xpAtMaxLevel = v end,
        function() return QM.db.profile.tooltips.giverXp ~= false end)
    -- Joyous Journeys, the Darkmoon Faire, Hallow's End (Questie's _GetBuffMultiplier)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_BUFF_BONUS"], L["TOOLTIPS_BUFF_BONUS_DESC"],
        function() return QM.db.profile.tooltips.buffBonus ~= false end,
        function(v) QM.db.profile.tooltips.buffBonus = v end)
    -- Questie's: breadcrumbs with Shift, quest links in the chat, the symbols in an NPC's window
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_BREADCRUMBS"], L["TOOLTIPS_BREADCRUMBS_DESC"],
        function() return QM.db.profile.tooltips.giverBreadcrumbs ~= false end,
        function(v) QM.db.profile.tooltips.giverBreadcrumbs = v end)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_QUEST_LINKS"], L["TOOLTIPS_QUEST_LINKS_DESC"],
        function() return QM.db.profile.tooltips.questLinks ~= false end,
        function(v) QM.db.profile.tooltips.questLinks = v end)
    cy = CreateToggle(card.content, cy, L["TOOLTIPS_FRAME_ICONS"], L["TOOLTIPS_FRAME_ICONS_DESC"],
        function() return QM.db.profile.tooltips.questFrameIcons == true end,
        function(v) QM.db.profile.tooltips.questFrameIcons = v end)

    -- Nameplates: three toggles, two sliders
    card, y = CreateCard(content, y, L["NAMEPLATES"], "Interface\\Icons\\Ability_Hunter_SniperShot")
    cy = -4
    cy = CreateToggle(card.content, cy, L["NAMEPLATE_ICONS"], L["NAMEPLATE_ICONS_DESC"],
        function() return QM.db.profile.nameplates and QM.db.profile.nameplates.enabled end,
        function(v)
            QM.db.profile.nameplates.enabled = v
            if QM.UpdateNameplateVisibility then QM:UpdateNameplateVisibility() end
        end)
    -- The tracker's drawing of what the quest asks, before the count
    cy = CreateToggle(card.content, cy, L["NAMEPLATE_CATEGORY"], L["NAMEPLATE_CATEGORY_DESC"],
        function() return QM.db.profile.nameplates.categoryIcons ~= false end,
        function(v)
            QM.db.profile.nameplates.categoryIcons = v
            if QM.ClearAllNameplateIcons then QM:ClearAllNameplateIcons() end
            if QM.UpdateTargetQuestIcon then QM:UpdateTargetQuestIcon() end
        end)
    cy = CreateToggle(card.content, cy, L["NAMEPLATE_ON_TARGET"], L["NAMEPLATE_ON_TARGET_DESC"],
        function() return QM.db.profile.nameplates.showOnTarget end,
        function(v) QM.db.profile.nameplates.showOnTarget = v; if QM.UpdateTargetQuestIcon then QM:UpdateTargetQuestIcon() end end)
    local function PlatesOn() return QM.db.profile.nameplates and QM.db.profile.nameplates.enabled == true end
    cy = CreateSlider(card.content, cy, L["NAMEPLATE_OFFSET_X"], -40, 40, 1,
        function() return QM.db.profile.nameplates.offsetX or 0 end,
        function(v) QM.db.profile.nameplates.offsetX = v; if QM.ClearAllNameplateIcons then QM:ClearAllNameplateIcons() end end,
        function(v) return string.format("%d", v) end,
        PlatesOn)
    cy = CreateSlider(card.content, cy, L["NAMEPLATE_OFFSET_Y"], -20, 60, 1,
        function() return QM.db.profile.nameplates.offsetY or 4 end,
        function(v) QM.db.profile.nameplates.offsetY = v; if QM.ClearAllNameplateIcons then QM:ClearAllNameplateIcons() end end,
        function(v) return string.format("%d", v) end,
        PlatesOn)
    cy = CreateSlider(card.content, cy, L["NAMEPLATE_SCALE"], 0.5, 2.0, 0.05,
        function() return QM.db.profile.nameplates.scale or 1.0 end,
        function(v) QM.db.profile.nameplates.scale = v; if QM.ClearAllNameplateIcons then QM:ClearAllNameplateIcons() end end,
        function(v) return string.format("%.2f", v) end)

    -- Controller (Modules\Gamepad.lua): sizes for the gamepad mode's cursor,
    -- and where the buttons go
    card, y = CreateCard(content, y, L["PAD_CARD"], "Interface\\Icons\\INV_Misc_Gear_01")
    cy = -4
    -- Automatic, or the player's word: a controller that is only in Steam's hands is not "in use"
    cy = CreateDropdown(card.content, cy, L["PAD_MODE"],
        {{value = "auto", text = L["PAD_MODE_AUTO"]}, {value = "on", text = L["PAD_MODE_ON"]},
         {value = "off", text = L["PAD_MODE_OFF"]}},
        function()
            local g = QM.db.profile.gamepad
            local m = g and g.mode
            return (m == "on" or m == "off") and m or "auto"
        end,
        function(v)
            QM.db.profile.gamepad = QM.db.profile.gamepad or {}
            QM.db.profile.gamepad.mode = v
            if QM.Gamepad then QM.Gamepad.Refresh() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    cy = CreateToggle(card.content, cy, L["PAD_FRIENDLY"], L["PAD_FRIENDLY_DESC"],
        function() return QM.Gamepad and QM.Gamepad.Friendly() or false end,
        function(v)
            QM.db.profile.gamepad = QM.db.profile.gamepad or {}
            QM.db.profile.gamepad.friendly = v and true or false
            if QM.Gamepad then QM.Gamepad.Refresh() end
        end)
    cy = CreateToggle(card.content, cy, L["MAP_GAMEPAD_SAFE"], L["MAP_GAMEPAD_SAFE_DESC"],
        function() return QM.UseCanvasPins and QM:UseCanvasPins() or false end,
        function(v)
            QM.db.profile.map.gamepadSafe = v and true or false
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- The map and the quest log from the menus: off in the gamepad mode while
    -- the game refuses it (QM.Gamepad.CanOpenWindows)
    cy = CreateToggle(card.content, cy, L["PAD_OPEN_WINDOWS"], L["PAD_OPEN_WINDOWS_DESC"],
        function() return QM.Gamepad and QM.Gamepad.CanOpenWindows() or false end,
        function(v)
            QM.db.profile.gamepad = QM.db.profile.gamepad or {}
            QM.db.profile.gamepad.openWindows = v and true or false
        end)
    cy = CreateButton(card.content, cy, L["PAD_CHECK"], function()
        if QM.Gamepad and QM.Gamepad.Report then QM.ShowReport("PAD_CHECK", QM.Gamepad.Report) end
    end)
    -- 2.76.1 (RiskyVector): the game's controller focus ("View Objectives") reaches only the
    -- game's own tracker - no addon window can join it without tainting the game's windows. The
    -- way back to it, here where a controller player looks: the same switch as Settings > Tracker
    -- (asks to reload, as that one does)
    cy = CreateButton(card.content, cy, L["PAD_SHOW_GAME_TRACKER"], function()
        if QM.db.profile.tracker.hideBlizzardTracker then
            QM:SetHideBlizzardTracker(false)
        else
            print(L["MSG_PREFIX"] .. " " .. L["PAD_GAME_TRACKER_SHOWN"])
        end
    end, L["PAD_SHOW_GAME_TRACKER_DESC"])
    local padNote = card.content:CreateFontString(nil, "OVERLAY")
    padNote:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    padNote:SetPoint("TOPLEFT", 0, cy - 4)
    padNote:SetWidth((card.contentWidth or 360) - 8)
    padNote:SetJustifyH("LEFT")
    padNote:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    local padOn = QM.Gamepad and QM.Gamepad.IsOn()
    padNote:SetText((padOn and L["PAD_STATUS_ON"] or L["PAD_STATUS_OFF"]) .. "\n" .. L["PAD_BINDINGS_HINT"]
        .. "\n" .. L["PAD_FOCUS_HINT"])

    card, y = CreateCard(content, y, L["QUICK_ACTIONS"], "Interface\\Icons\\Ability_Rogue_Sprint")
    cy = -4
    cy = CreateButton(card.content, cy, L["RESET_POSITIONS"], function()
        if QM.ResetFramePositions then QM:ResetFramePositions() end
        print(L["MSG_PREFIX"] .. " " .. L["POSITIONS_RESET_DONE"])
    end)
    cy = CreateButton(card.content, cy, L["REFRESH_DATA"], function()
        if QM.UpdateAllQuests then QM:UpdateAllQuests() end
        print("|cFF00FF00QuestMaster:|r " .. L["REFRESHED"])
    end)
    -- 2.76.0: every setting back to what QuestMaster recommends (asks first, then reloads)
    cy = CreateButton(card.content, cy, L["RESET_ALL_SETTINGS"], function()
        StaticPopup_Show("QUESTMASTER_RESET_CONFIRM")
    end, L["RESET_ALL_SETTINGS_DESC"])

    content:SetHeight(math.abs(y) + 20)
end
