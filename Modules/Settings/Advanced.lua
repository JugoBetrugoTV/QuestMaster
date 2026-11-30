--[[
    QuestMaster Settings - Advanced tab
    -----------------------------------
    One tab of the settings window. The window, the search, the per-tab reset
    and the widgets are in Modules\Options.lua, which hands the widgets out as
    QM.OptionsUI; this file only builds the tab's cards (in its own file since
    2.18.0 - it was part of Options.lua). Nothing here keeps state.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L
local Kit = QM.OptionsUI
local COLORS, FONT_SIZES = Kit.COLORS, Kit.FONT_SIZES
local CreateCard, CreateToggle, CreateSlider = Kit.Card, Kit.Toggle, Kit.Slider
local CreateDropdown, CreateButton, CreateInput = Kit.Dropdown, Kit.Button, Kit.Input
local LanguageOptions, RegisterThemedElement = Kit.LanguageOptions, Kit.RegisterThemedElement

function QM:CreateAdvancedTab(content)
    local y = -8

    -- Telling us what went wrong, and what was learned (Modules/Support.lua, 2.67.0)
    local supportCard
    supportCard, y = CreateCard(content, y, L["SUPPORT_TITLE"], "Interface\\Icons\\INV_Misc_Note_02")
    local supportY = -4
    supportY = CreateButton(supportCard.content, supportY, L["REPORT_PROBLEM"], function()
        if QM.Support then QM.Support:ShowProblemReport() end
    end, L["REPORT_PROBLEM_DESC"])
    supportY = CreateButton(supportCard.content, supportY, L["EXPORT_DATA"], function()
        if QM.Support then QM.Support:ShowExport() end
    end, L["EXPORT_DATA_DESC"])
    local card, cy

    -- 2.95.0: the way this character went, recorded in the background, to share as a route
    -- (Modules\Routes\Journey.lua): for the other characters, a friend, the community
    local Journey = QM.Routes and QM.Routes.Journey
    if Journey then
        card, y = CreateCard(content, y, L["JOURNEY_TITLE"], "Interface\\Icons\\INV_Misc_Map_02")
        cy = -4
        cy = CreateToggle(card.content, cy, L["JOURNEY_ON"], L["JOURNEY_ON_DESC"],
            function() return Journey:Enabled() end,
            function(v) QM.db.profile.routes.journey = v end)
        local journeyText = card.content:CreateFontString(nil, "OVERLAY")
        journeyText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        journeyText:SetPoint("TOPLEFT", 4, cy)
        journeyText:SetWidth((card.contentWidth or 360) - 8)
        journeyText:SetJustifyH("LEFT")
        journeyText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        journeyText:SetText(Journey:StatusText())
        cy = cy - math.max(14, journeyText:GetStringHeight() or 14) - 8
        cy = CreateButton(card.content, cy, L["JOURNEY_SHARE"], function()
            Journey:Share()
            journeyText:SetText(Journey:StatusText())
        end, L["JOURNEY_SHARE_DESC"])
        cy = CreateButton(card.content, cy, L["JOURNEY_IMPORT"], function()
            if QM.Routes.OpenImportWindow then QM.Routes.OpenImportWindow() end
        end, L["JOURNEY_IMPORT_DESC"])
        cy = CreateButton(card.content, cy, L["JOURNEY_RESET"], function()
            Journey:ConfirmReset(function() journeyText:SetText(Journey:StatusText()) end)
        end, L["JOURNEY_RESET_DESC"])
    end

    -- A slider and a toggle. "Update interval" is gone: nothing ever read it.
    -- The figures of /qm perf are in the card itself (what each part of the
    -- addon has cost since login), with a button to read them again
    local perfLines = QM.PerformanceLines and QM:PerformanceLines() or {}
    card, y = CreateCard(content, y, L["PERFORMANCE"], "Interface\\Icons\\Spell_Nature_Thunderclap")
    cy = -4
    cy = CreateSlider(card.content, cy, L["UPDATE_THROTTLE"], 0.25, 1, 0.05,
        function() return math.max(0.25, QM.db.profile.performance.updateThrottle or 0.25) end,
        function(v) QM.db.profile.performance.updateThrottle = v end,
        function(v) return string.format("%.2fs", v) end)
    cy = CreateToggle(card.content, cy, L["REDUCE_MAP_UPDATES"], L["REDUCE_MAP_UPDATES_DESC"],
        function() return QM.db.profile.performance.lazyMapUpdates end,
        function(v) QM.db.profile.performance.lazyMapUpdates = v end)
    for i, text in ipairs(perfLines) do
        local line = card.content:CreateFontString(nil, "OVERLAY")
        line:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        line:SetPoint("TOPLEFT", 4, cy - 4)
        line:SetWidth((card.contentWidth or 360) - 8)
        line:SetJustifyH("LEFT")
        local c = i == 1 and COLORS.textWhite or COLORS.textGray
        line:SetTextColor(c[1], c[2], c[3])
        line:SetText(text)
        cy = cy - 14
    end
    cy = cy - 8
    cy = CreateButton(card.content, cy, L["PERF_REFRESH"], function()
        if QM.SelectTab then QM:SelectTab("advanced") end
    end)

    -- Is a newer QuestMaster out? (Modules\VersionCheck.lua)
    card, y = CreateCard(content, y, L["VERSION_CHECK"], "Interface\\Icons\\INV_Misc_Note_06")
    cy = -4
    cy = CreateToggle(card.content, cy, L["VERSION_CHECK"], L["VERSION_CHECK_DESC"],
        function() return QM.db.profile.versionCheck ~= false end,
        function(v) QM.db.profile.versionCheck = v end)
    local versionText = card.content:CreateFontString(nil, "OVERLAY")
    versionText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    versionText:SetPoint("TOPLEFT", 4, cy)
    versionText:SetWidth((card.contentWidth or 360) - 8)
    versionText:SetJustifyH("LEFT")
    versionText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    versionText:SetText(QM.VersionCheck and QM.VersionCheck:StatusText() or "")

    -- 3.21.0: the credits and the changes - a tab of their own before, a button here now
    card, y = CreateCard(content, y, L["TAB_CREDITS"], "Interface\\Icons\\INV_Misc_Note_06")
    CreateButton(card.content, -4, L["CREDITS_OPEN"], function()
        if QM.SelectTab then QM:SelectTab("credits") end
    end, L["CREDITS_OPEN_DESC"])

    -- IDs in tooltips (Questie: enableTooltipsQuestID, ...NPCID, ...ObjectID, ...ItemID) - for reports
    card, y = CreateCard(content, y, L["TT_IDS"], "Interface\\Icons\\INV_Misc_Note_02")
    cy = -4
    for _, entry in ipairs({
        {"showQuestIds", "TT_IDS_QUEST"}, {"showNpcIds", "TT_IDS_NPC"},
        {"showObjectIds", "TT_IDS_OBJECT"}, {"showItemIds", "TT_IDS_ITEM"}, {"showSpellIds", "TT_IDS_SPELL"},
    }) do
        local key = entry[1]
        cy = CreateToggle(card.content, cy, L[entry[2]], L["TT_IDS_DESC"],
            function() return QM.db.profile.tooltips[key] == true end,
            function(v)
                QM.db.profile.tooltips[key] = v
                if key == "showQuestIds" and QM.UpdateTracker then QM:UpdateTracker() end
            end)
    end

    card, y = CreateCard(content, y, L["DEBUG_TOOLS"], "Interface\\Icons\\Trade_Engineering")
    cy = -4
    cy = CreateToggle(card.content, cy, L["DEBUG_MODE"], L["DEBUG_MODE_DESC"],
        function() return QM.db.profile.debug end,
        function(v) QM.db.profile.debug = v end)
    cy = CreateButton(card.content, cy, L["RESET_ALL_SETTINGS"], function() StaticPopup_Show("QUESTMASTER_RESET_CONFIRM") end,
        L["RESET_ALL_SETTINGS_DESC"])
    cy = CreateButton(card.content, cy, L["RELOAD_UI"], function() ReloadUI() end)

    -- The checks that were chat commands only (/qm db, savecheck, api, pin):
    -- each in a window, to read and to copy into a report
    -- A height of its own: its fields sit beside each other, which RelayoutCards cannot measure
    card, y = CreateCard(content, y, L["CHECKS"], "Interface\\Icons\\INV_Misc_Spyglass_02", 4 + 3 * 36 + 28 + 36)
    cy = -4
    cy = CreateButton(card.content, cy, L["DB_CHECK"], function()
        QM.ShowReport("DB_CHECK", function() QM:PrintDatabaseDiagnostics() end)
    end, L["DB_CHECK_DESC"])
    cy = CreateButton(card.content, cy, L["SAVE_CHECK"], function()
        QM.ShowReport("SAVE_CHECK", function() QM:PrintSaveCheck() end)
    end, L["SAVE_CHECK_DESC"])
    cy = CreateButton(card.content, cy, L["API_CHECK"], function()
        QM.ShowReport("API_CHECK", function() QM:PrintApiDiagnostics() end)
    end, L["API_CHECK_DESC"])
    local pinQuest = ""
    local pinInput
    pinInput, cy = CreateInput(card.content, cy, L["PIN_CHECK_ID"], 80, nil, nil,
        function(text) pinQuest = text end)
    cy = CreateButton(card.content, cy, L["PIN_CHECK"], function()
        local text = pinInput and pinInput:GetText() or pinQuest
        QM.ShowReport("PIN_CHECK", function() QM:PrintPinDiagnostics(text or "") end)
    end, L["PIN_CHECK_DESC"])

    -- The same actions as words for macros and controller wheel menus
    -- (Modules\KeyBindings.lua), for whoever writes macros (General until 2.17.0)
    do
        local commands = QM.MACRO_COMMANDS or {}
        card, y = CreateCard(content, y, L["MACRO_COMMANDS"], "Interface\\Icons\\INV_Misc_Note_01")
        cy = -4
        local intro = card.content:CreateFontString(nil, "OVERLAY")
        intro:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        intro:SetPoint("TOPLEFT", 0, cy)
        intro:SetWidth((card.contentWidth or 360) - 8)
        intro:SetJustifyH("LEFT")
        intro:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
        intro:SetText(L["MACRO_COMMANDS_DESC"])
        cy = cy - 36
        for _, entry in ipairs(commands) do
            local line = card.content:CreateFontString(nil, "OVERLAY")
            line:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            line:SetPoint("TOPLEFT", 4, cy)
            line:SetWidth((card.contentWidth or 360) - 8)
            line:SetJustifyH("LEFT")
            line:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
            line:SetText(AccentCode() .. "/qm " .. entry[1] .. "|r  " .. (L[entry[3]] or ""))
            cy = cy - 15
        end
    end


    -- Profiles (Modules\Profiles.lua): one for every character, or one each
    local Profiles = QM.Profiles
    if Profiles and QM.db and QM.db.GetCurrentProfile then
        card, y = CreateCard(content, y, L["PROFILES"], "Interface\\Icons\\INV_Misc_GroupNeedMore")
        cy = -4
        local status = card.content:CreateFontString(nil, "OVERLAY")
        status:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        status:SetPoint("TOPLEFT", 0, cy)
        status:SetPoint("TOPRIGHT", 0, cy)
        status:SetJustifyH("LEFT")
        status:SetWordWrap(true)
        status:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        status:SetText(string.format(L["PROFILE_CURRENT"], Profiles:Label(Profiles:Current() or "")) .. "|n" .. L["PROFILE_HINT"])
        cy = cy - 48
        local choices = {}
        for _, name in ipairs(Profiles:List()) do choices[#choices + 1] = {value = name, text = Profiles:Label(name)} end
        cy = CreateDropdown(card.content, cy, L["PROFILE_USE"], choices,
            function() return Profiles:Current() end,
            function(v) Profiles:Ask("use", v) end)
        cy = CreateButton(card.content, cy, L["PROFILE_OWN"], function() Profiles:Ask("own") end, L["PROFILE_OWN_DESC"])
        cy = CreateButton(card.content, cy, L["PROFILE_BACK_SHARED"], function() Profiles:Ask("shared") end)
        local others, deletable = {{value = "", text = L["PROFILE_PICK"]}}, {{value = "", text = L["PROFILE_PICK"]}}
        for _, name in ipairs(Profiles:Others()) do
            others[#others + 1] = {value = name, text = Profiles:Label(name)}
            if name ~= Profiles.SHARED then deletable[#deletable + 1] = {value = name, text = Profiles:Label(name)} end
        end
        cy = CreateDropdown(card.content, cy, L["PROFILE_COPY"], others,
            function() return "" end,
            function(v) Profiles:Ask("copy", v) end)
        cy = CreateDropdown(card.content, cy, L["PROFILE_DELETE"], deletable,
            function() return "" end,
            function(v) Profiles:Ask("delete", v) end)
    end

    -- Settings as text: a backup, another account, a friend
    card, y = CreateCard(content, y, L["SETTINGS_TRANSFER"], "Interface\\Icons\\INV_Scroll_03")
    cy = -4
    cy = CreateButton(card.content, cy, L["SETTINGS_EXPORT"], function() QM.ShowSettingsExport() end)
    cy = CreateButton(card.content, cy, L["SETTINGS_IMPORT"], function() QM.ShowSettingsImport() end)

    content:SetHeight(math.abs(y) + 20)
end
