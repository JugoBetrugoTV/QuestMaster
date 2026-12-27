--[[
    QuestMaster Settings - Statistics tab (with the dashboard's cards)
    ------------------------------------------------------------------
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

function QM:CreateStatsTab(content)
    local y = -8
    local card, cy

    -- What is counted. The numbers are the journal's (Statistics > Overview, Session,
    -- Zones, Quest history, Level splits; the Journal tab opens them) since 2.30.0 -
    -- they were on top of this tab from 2.17.0 (QM:DashboardCards, below, unused now)

    card, y = CreateCard(content, y, L["QUEST_TIMER"], "Interface\\Icons\\INV_Misc_PocketWatch_02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_TIMER"], L["ENABLE_TIMER_DESC"],
        function() return QM.db.profile.questTimer.enabled end,
        function(v) QM.db.profile.questTimer.enabled = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_IN_TRACKER"], L["SHOW_IN_TRACKER_DESC"],
        function() return QM.db.profile.questTimer.showInTracker end,
        function(v) QM.db.profile.questTimer.showInTracker = v; if QM.UpdateTracker then QM:UpdateTracker() end end)
    -- A line and a sound when a timed quest has 30 seconds left (the game's
    -- own countdown)
    cy = CreateToggle(card.content, cy, L["QUEST_TIMER_WARN"], L["QUEST_TIMER_WARN_DESC"],
        function() return QM.db.profile.questTimer.warn ~= false end,
        function(v) QM.db.profile.questTimer.warn = v end)
    -- The arrow and the guide go to a quest with a running timer first
    cy = CreateToggle(card.content, cy, L["QUEST_TIMER_FIRST"], L["QUEST_TIMER_FIRST_DESC"],
        function() return QM.db.profile.questTimer.priority ~= false end,
        function(v)
            QM.db.profile.questTimer.priority = v
            if QM.Guide and QM.Guide.Rebuild then pcall(QM.Guide.Rebuild, QM.Guide, true) end
            if QM.AutoSelectBestWaypoint then pcall(QM.AutoSelectBestWaypoint, QM) end
        end)
    cy = CreateToggle(card.content, cy, L["TIMER_IN_TOOLTIP"], L["TIMER_IN_TOOLTIP_DESC"],
        function() return QM.db.profile.questTimer.showInTooltip ~= false end,
        function(v) QM.db.profile.questTimer.showInTooltip = v end)
    -- Which quests of the log run a timer, and what the game says about each
    -- (/qm timers): for a countdown that is missing from the tracker
    cy = CreateButton(card.content, cy, L["TIMER_CHECK"], function()
        QM.ShowReport("TIMER_CHECK", function() QM:PrintQuestTimerReport() end)
    end)

    -- What the info bar shows is chosen in Tracker > Info bar; here only
    -- whether a value is kept at all
    card, y = CreateCard(content, y, L["XP_PER_HOUR"], "Interface\\Icons\\Spell_Holy_ChampionsBond")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_XP_TRACKER"], L["ENABLE_XP_TRACKER_DESC"],
        function() return QM.db.profile.xpTracker.enabled end,
        function(v) QM.db.profile.xpTracker.enabled = v; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateButton(card.content, cy, L["RESET_XP"], function()
        if QM.ResetXPTracker then QM:ResetXPTracker() end
    end)

    card, y = CreateCard(content, y, L["RESTED_XP"], "Interface\\Icons\\Spell_Nature_Sleep")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_RESTED_DISPLAY"], L["ENABLE_RESTED_DISPLAY_DESC"],
        function() return QM.db.profile.restedXP and QM.db.profile.restedXP.enabled end,
        function(v) if QM.db.profile.restedXP then QM.db.profile.restedXP.enabled = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_BONUS_INDICATOR"], L["SHOW_BONUS_INDICATOR_DESC"],
        function() return QM.db.profile.restedXP and QM.db.profile.restedXP.showBonus end,
        function(v)
            local r = QM.db.profile.restedXP
            if r then
                r.showBonus = v
                -- "+100%" is written on the rested chip: on, the chip shows (2.34.0)
                if v then
                    r.enabled, r.showInTracker = true, true
                    QM.db.profile.tracker.sessionStats = true
                end
            end
            if QM.UpdateInfoBar then QM:UpdateInfoBar() end
        end)

    card, y = CreateCard(content, y, L["LEVEL_TIME"], "Interface\\Icons\\Spell_Holy_BorrowedTime")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_LEVEL_TIMER"], L["ENABLE_LEVEL_TIMER_DESC"],
        function() return QM.db.profile.levelTime and QM.db.profile.levelTime.enabled end,
        function(v) if QM.db.profile.levelTime then QM.db.profile.levelTime.enabled = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_AVERAGE"], L["SHOW_AVERAGE_DESC"],
        function() return QM.db.profile.levelTime and QM.db.profile.levelTime.showAverage end,
        function(v) if QM.db.profile.levelTime then QM.db.profile.levelTime.showAverage = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)

    -- Level splits: three toggles (42 each), the compare dropdown (54) and a
    -- button (36), plus the 4 every card leaves.
    card, y = CreateCard(content, y, L["SPLITS_TITLE"], "Interface\\Icons\\INV_Misc_PocketWatch_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["SPLITS_ENABLE"], L["SPLITS_ENABLE_DESC"],
        function() return QM.db.profile.levelSplits.enabled ~= false end,
        function(v) QM.db.profile.levelSplits.enabled = v end)
    cy = CreateToggle(card.content, cy, L["SPLITS_SHOW"], L["SPLITS_SHOW_DESC"],
        function() return QM.db.profile.levelSplits.showWindow end,
        function(v) if QM.Splits then QM.Splits:SetShown(v) end end)
    cy = CreateToggle(card.content, cy, L["SPLITS_SILENCE"], L["SPLITS_SILENCE_DESC"],
        function() return QM.db.profile.levelSplits.silencePlayed ~= false end,
        function(v) QM.db.profile.levelSplits.silencePlayed = v end)
    -- What the time went on (Modules/RunReport.lua, 2.35.0)
    cy = CreateToggle(card.content, cy, L["RUN_ENABLE"], L["RUN_ENABLE_DESC"],
        function() return QM.db.profile.runReport.enabled ~= false end,
        function(v) QM.db.profile.runReport.enabled = v end)

    -- The runs on this account. Filled in place when the panel is built, so
    -- characters levelled since then appear after a /reload.
    local compareOptions = {{value = "", text = L["SPLITS_COMPARE_NONE"]}}
    if QM.Splits then
        for _, entry in ipairs(QM.Splits:OtherRuns()) do
            compareOptions[#compareOptions + 1] = {
                value = entry.key,
                text = string.format("%s (%d)%s", entry.run.name or entry.key, entry.top,
                    entry.run.previous and (" - " .. L["SPLITS_PREVIOUS"]) or ""),
            }
        end
    end
    cy = CreateDropdown(card.content, cy, L["SPLITS_COMPARE"], compareOptions,
        function() return QM.db.profile.levelSplits.compareTo or "" end,
        function(v)
            QM.db.profile.levelSplits.compareTo = (v ~= "" and v) or nil
            if QM.Splits then QM.Splits:Refresh() end
        end)
    cy = CreateButton(card.content, cy, L["SPLITS_REQUEST"], function()
        if QM.Splits then
            QM.Splits.lastRequest = nil
            QM.Splits:Request()
        end
    end)

    -- 2.89.0: the reminders, the mentor, the talent plan and the gear help are on the
    -- Helpers tab (Modules\Settings\Helpers.lua)

    card, y = CreateCard(content, y, L["REPUTATION"], "Interface\\Icons\\INV_Misc_Note_02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_REP_TRACKER"], L["ENABLE_REP_TRACKER_DESC"],
        function() return QM.db.profile.reputation and QM.db.profile.reputation.enabled end,
        function(v) if QM.db.profile.reputation then QM.db.profile.reputation.enabled = v end; if QM.UpdateInfoBar then QM:UpdateInfoBar() end end)

    -- The numbers themselves are on the journal's session page (with the
    -- resets); this card showed the same again as plain text
    card, y = CreateCard(content, y, L["QUEST_STATISTICS"], "Interface\\Icons\\INV_Misc_Note_02")
    cy = -4
    cy = CreateButton(card.content, cy, L["STATS_OPEN_SESSION"], function()
        if QM.Journal then QM.Journal:Toggle("session") end
    end)
    -- The big dashboard window, and the numbers as text (was only /qm stats)
    cy = CreateButton(card.content, cy, L["OPEN_DASHBOARD"], function() QM:ToggleDashboard() end)
    cy = CreateButton(card.content, cy, L["STATS_SUMMARY_SHOW"], function()
        QM.ShowReport("STATS_SUMMARY_SHOW", function() QM:PrintStatsSummary() end)
    end)
    cy = CreateSlider(card.content, cy, L["HISTORY_MAX"], 10, 500, 10,
        function() return QM.db.profile.questHistory.maxEntries or 50 end,
        function(v) QM.db.profile.questHistory.maxEntries = v end,
        function(v) return string.format("%d", v) end)

    -- 2.89.0: the instances and the characters are on the Helpers tab too

    content:SetHeight(math.abs(y) + 20)
end

-- The Journal tab (2.30.0): the all-in-one window, the achievements, and a
-- button for each page of the statistics (what the Statistics tab showed on top)
function QM:OpenStatisticsPage(page)
    if self.Hub and self.Hub.IsEnabled and self.Hub:IsEnabled() then return self.Hub:Show(page) end
    -- the all-in-one window switched off: the windows of before
    if page == "session" then
        if self.Journal then self.Journal:Toggle("session") end
    elseif page == "splits" then
        if self.Splits then self.Splits:SetShown(true) end
    elseif page == "achievements" then
        if self.Journal then self.Journal:Toggle("achievements") end
    elseif page == "runreport" or page == "mentor" or page == "gear" then
        -- only the hub has this page
        if self.Hub then self.Hub:Show(page) end
    else
        self:ToggleDashboard()
    end
end

function QM:CreateJournalTab(content)
    local y = -8
    local card, cy

    card, y = CreateCard(content, y, L["JOURNAL_STATS_CARD"], "Interface\\Icons\\INV_Misc_PocketWatch_02")
    cy = -4
    for _, spec in ipairs({
        {"stats", "HUB_OVERVIEW"}, {"session", "JOURNAL_SESSION"}, {"zones", "DASH_ZONES"},
        {"history", "DASH_HISTORY"}, {"splits", "SPLITS_TITLE"}, {"runreport", "RUN_TITLE"},
        {"mentor", "MENTOR_TITLE"}, {"gear", "GEAR_TITLE"}, {"achievements", "HUB_ACH_TITLE"},
    }) do
        local page = spec[1]
        cy = CreateButton(card.content, cy, L[spec[2]], function() QM:OpenStatisticsPage(page) end)
    end

    -- The all-in-one window (Modules\Hub.lua): on, and a button to it
    if QM.Hub then
        card, y = CreateCard(content, y, L["HUB_CARD"], "Interface\\Icons\\INV_Misc_Book_09")
        cy = -4
        cy = CreateToggle(card.content, cy, L["HUB_ENABLED"], L["HUB_ENABLED_DESC"],
            function() return QM.db.profile.hub.enabled ~= false end,
            function(v) QM.db.profile.hub.enabled = v end)
        cy = CreateButton(card.content, cy, L["HUB_OPEN"], function() QM.Hub:Show() end)
    end

    -- 3.4.0: the diary (Modules\Diary.lua)
    if QM.Diary then
        card, y = CreateCard(content, y, L["DIARY_CARD"], "Interface\\Icons\\INV_Misc_Book_08")
        cy = -4
        local function Dy() QM.db.profile.diary = QM.db.profile.diary or {} return QM.db.profile.diary end
        local function On() return Dy().enabled ~= false end
        cy = CreateToggle(card.content, cy, L["DIARY_ON"], L["DIARY_ON_DESC"],
            function() return Dy().enabled ~= false end,
            function(v) Dy().enabled = v end)
        cy = CreateToggle(card.content, cy, L["DIARY_WHISPERS"], L["DIARY_WHISPERS_DESC"],
            function() return Dy().whispers ~= false end,
            function(v) Dy().whispers = v end, On)
        cy = CreateToggle(card.content, cy, L["DIARY_LOOT_ON"], L["DIARY_LOOT_DESC"],
            function() return Dy().loot ~= false end,
            function(v) Dy().loot = v end, On)
        -- 3.10.0: the players seen nearby (Modules\DiaryRecords.lua)
        cy = CreateToggle(card.content, cy, L["DIARY_SEEN_ON"], L["DIARY_SEEN_ON_DESC"],
            function() return Dy().seen ~= false end,
            function(v) Dy().seen = v end, On)
        -- 3.14.0: the days told as a story
        cy = CreateToggle(card.content, cy, L["DIARY_STORY_ON"], L["DIARY_STORY_ON_DESC"],
            function() return Dy().story ~= false end,
            function(v) Dy().story = v end, On)
        -- 3.16.0: and told in detail - every talk, fight and find, in sentences (Modules\DiaryMoments.lua)
        cy = CreateToggle(card.content, cy, L["DIARY_MOMENTS_ON"], L["DIARY_MOMENTS_ON_DESC"],
            function() return Dy().moments ~= false end,
            function(v) Dy().moments = v end, function() return On() and Dy().story ~= false end)
        -- 3.11.0: someone known near again
        cy = CreateToggle(card.content, cy, L["DIARY_REUNIONS"], L["DIARY_REUNIONS_DESC"],
            function() return Dy().reunions ~= false end,
            function(v) Dy().reunions = v end, On)
        cy = CreateButton(card.content, cy, L["DIARY_OPEN"], function() QM.Diary:Open() end)
        cy = CreateButton(card.content, cy, L["DIARY_FORGET"], function() QM.Diary:ConfirmForget() end, L["DIARY_FORGET_DESC"])
    end

    -- QuestMaster's achievements (Modules\Achievements.lua): how many, the
    -- closest ones, the switches, the journal's page
    local Ach = QM.Achievements
    if Ach then
        card, y = CreateCard(content, y, L["ACH_CARD"], "Interface\\Icons\\Achievement_Quests_Completed_08")
        cy = -4
        local lines = card.content:CreateFontString(nil, "OVERLAY")
        lines:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        lines:SetPoint("TOPLEFT", 0, cy)
        lines:SetPoint("TOPRIGHT", 0, cy)
        lines:SetJustifyH("LEFT")
        lines:SetSpacing(2)
        lines:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        local function Fill()
            if not Ach.defs then lines:SetText(L["ACH_COUNTING"]) return end
            local s = Ach:Summary()
            local text = {string.format(L["ACH_SUMMARY"], s.count, s.total, s.points)}
            local near = Ach:Nearest(3)
            if #near > 0 then text[#text + 1] = L["ACH_NEXT"] end
            for _, def in ipairs(near) do text[#text + 1] = "  " .. def.name .. "  " .. Ach.Progress(def) end
            lines:SetText(table.concat(text, "|n"))
        end
        Fill()
        card.content:HookScript("OnShow", Fill)
        cy = cy - 76
        cy = CreateToggle(card.content, cy, L["ACH_ENABLED"], L["ACH_ENABLED_DESC"],
            function() return QM.db.profile.achievements.enabled ~= false end,
            function(v) QM.db.profile.achievements.enabled = v; if v then Ach:ScanSoon(1) end end)
        cy = CreateToggle(card.content, cy, L["ACH_ANNOUNCE"], L["ACH_ANNOUNCE_DESC"],
            function() return QM.db.profile.achievements.announce ~= false end,
            function(v) QM.db.profile.achievements.announce = v end)
        cy = CreateButton(card.content, cy, L["ACH_OPEN"], function()
            if QM.Journal then QM.Journal:Toggle("achievements") end
        end)
    end

    content:SetHeight(math.abs(y) + 20)
end

-- Helper: create a small progress bar inside a card
local function CreateProgressBarWidget(parent, width, height)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(width, height)
    bar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    bar:SetBackdropColor(select(1, QM:SkinColor("bgLight")), select(2, QM:SkinColor("bgLight")), select(3, QM:SkinColor("bgLight")), 1)
    bar:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.5)

    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", 1, -1)
    bar.fill:SetHeight(height - 2)
    bar.fill:SetTexture("Interface\\Buttons\\WHITE8x8")
    if QM.UI.IsAstral() then
        local trough = bar:CreateTexture(nil, "BORDER", nil, 1)
        trough:SetTexture(QM.UI.Icon("xp_trough"))
        trough:SetAllPoints()
        bar.fill:SetTexture(QM.UI.Icon("xp_fill"))
    end
    bar.fill:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.85)

    bar.text = bar:CreateFontString(nil, "OVERLAY")
    bar.text:SetFont(QM:GetFont(), 8, "")
    bar.text:SetPoint("CENTER")
    bar.text:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    function bar:SetProgress(current, total, label)
        local pct = total > 0 and (current / total) or 0
        pct = math.min(pct, 1)
        self.fill:SetShown(pct > 0)
        self.fill:SetWidth(math.max((self:GetWidth() - 2) * pct, 1))
        self.text:SetText(label or string.format("%d/%d (%.0f%%)", current, total, pct * 100))
    end

    function bar:SetBarColor(r, g, b)
        self.fill:SetVertexColor(r, g, b, 0.85)
    end

    return bar
end

-- The statistics at the top of the Statistics tab (the Dashboard tab's
-- cards until 2.17.0). Returns where the next card goes.
function QM:DashboardCards(content, y)
    local card, cy

    -- ===== OVERVIEW CARD =====
    local summary = self:GetStatsSummary()

    card, y = CreateCard(content, y, L["DASH_OVERVIEW"], "Interface\\Icons\\INV_Misc_PocketWatch_02")
    cy = -4

    -- 3 stat boxes side by side
    local boxWidth = math.floor((card.contentWidth - 12) / 3)

    local function CreateMiniStatBox(parent, xOff, yOff, value, label, color)
        local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
        box:SetSize(boxWidth, 50)
        box:SetPoint("TOPLEFT", xOff, yOff)
        box:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
        box:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 1)

        if QM.UI.IsAstral() then
            box.panel = QM.UI.NineSlice(box, QM.UI.Icon("classic_field"), 9, nil, nil, "BORDER", 1)
        end
        local valText = box:CreateFontString(nil, "OVERLAY")
        valText:SetFont(QM:GetFont(), FONT_SIZES.huge, "")
        valText:SetPoint("TOP", 0, -6)
        valText:SetTextColor(color[1], color[2], color[3])
        valText:SetText(value)

        local lblText = box:CreateFontString(nil, "OVERLAY")
        lblText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        lblText:SetPoint("TOP", 0, -30)
        lblText:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
        lblText:SetText(label)
    end

    CreateMiniStatBox(card.content, 0, cy, tostring(summary.totalCompleted or 0),
        L["QUESTS_COMPLETED"], COLORS.enabled)
    CreateMiniStatBox(card.content, boxWidth + 6, cy,
        QM:FormatNumber(summary.totalXP or 0), L["TOTAL_XP_GAINED"], COLORS.blue)
    CreateMiniStatBox(card.content, (boxWidth + 6) * 2, cy,
        string.format("%.1f", summary.questsPerHour or 0), L["QUESTS_PER_HOUR"], {1, 0.75, 0.3})

    cy = cy - 58

    -- Detail lines
    local function AddDetailLine(parent, yPos, label, value)
        local lbl = parent:CreateFontString(nil, "OVERLAY")
        lbl:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        lbl:SetPoint("TOPLEFT", 4, yPos)
        lbl:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        lbl:SetText(label)

        local val = parent:CreateFontString(nil, "OVERLAY")
        val:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        val:SetPoint("TOPRIGHT", -4, yPos)
        val:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        val:SetText(value)

        return yPos - 16
    end

    cy = AddDetailLine(card.content, cy, L["AVG_QUEST_TIME"],
        QM:FormatPlayTime(summary.averageTime or 0))
    cy = AddDetailLine(card.content, cy, L["SESSION_QUESTS"],
        tostring(summary.sessionCompleted or 0))
    cy = AddDetailLine(card.content, cy, L["SESSION_XP"],
        QM:FormatNumber(summary.sessionXP or 0))

    if summary.fastestQuest then
        cy = AddDetailLine(card.content, cy, L["DASH_FASTEST_QUEST"],
            string.format("%s (%s)", summary.fastestQuest.title or "?",
                QM:FormatPlayTime(summary.fastestQuest.duration or 0)))
    end
    if summary.slowestQuest then
        cy = AddDetailLine(card.content, cy, L["DASH_SLOWEST_QUEST"],
            string.format("%s (%s)", summary.slowestQuest.title or "?",
                QM:FormatPlayTime(summary.slowestQuest.duration or 0)))
    end

    -- ===== TOP ZONES CARD =====
    local topZones = summary.topZones or {}
    if #topZones > 0 then
        local zoneCardHeight = 4 + (#topZones * 18)
        card, y = CreateCard(content, y, L["DASH_TOP_ZONES"],
            "Interface\\Icons\\Achievement_Zone_Stranglethorn_01")
        cy = -4

        for i, zone in ipairs(topZones) do
            local rank = card.content:CreateFontString(nil, "OVERLAY")
            rank:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            rank:SetPoint("TOPLEFT", 0, cy)
            rank:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
            rank:SetText(string.format("#%d", i))

            local zName = card.content:CreateFontString(nil, "OVERLAY")
            zName:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            zName:SetPoint("TOPLEFT", 22, cy)
            zName:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
            zName:SetText(zone.name)

            local zCount = card.content:CreateFontString(nil, "OVERLAY")
            zCount:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            zCount:SetPoint("TOPRIGHT", -4, cy)
            zCount:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            zCount:SetText(tostring(zone.count))

            cy = cy - 18
        end
    end

    -- ===== ZONE PROGRESS CARD =====
    -- 2.75.0: every zone with a quest done, by the game's completed flags (ZoneProgressList)
    local zoneData = {}
    for _, z in ipairs(self.ZoneProgressList and self:ZoneProgressList() or {}) do
        local pct = z.total > 0 and (z.done / z.total * 100) or 0
        table.insert(zoneData, {name = z.name, completed = z.done, total = z.total, percent = pct})
    end
    table.sort(zoneData, function(a, b) return a.percent > b.percent end)

    if #zoneData > 0 then
        -- Show max 10 zones to keep card manageable
        local maxZones = math.min(#zoneData, 10)
        local zoneCardHeight = 28 + (maxZones * 30)

        card, y = CreateCard(content, y, L["DASH_ZONES"],
            "Interface\\Icons\\INV_Misc_Map_01")
        cy = -4

        -- Overall progress bar
        local totalCompleted, totalQuests = 0, 0
        for _, z in ipairs(zoneData) do
            totalCompleted = totalCompleted + z.completed
            totalQuests = totalQuests + z.total
        end

        local overallBar = CreateProgressBarWidget(card.content, card.contentWidth, 14)
        overallBar:SetPoint("TOPLEFT", 0, cy)
        overallBar:SetProgress(totalCompleted, totalQuests,
            string.format(L["DASH_OVERALL_PROGRESS"] .. ": %d/%d (%.0f%%)",
                totalCompleted, totalQuests,
                totalQuests > 0 and (totalCompleted / totalQuests * 100) or 0))
        cy = cy - 22

        for i = 1, maxZones do
            local zone = zoneData[i]

            local zName = card.content:CreateFontString(nil, "OVERLAY")
            zName:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            zName:SetPoint("TOPLEFT", 0, cy)
            zName:SetWidth(200)
            zName:SetJustifyH("LEFT")
            zName:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
            zName:SetText(zone.name)

            local pctText = card.content:CreateFontString(nil, "OVERLAY")
            pctText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            pctText:SetPoint("TOPRIGHT", -4, cy)
            if zone.percent >= 100 then
                pctText:SetTextColor(COLORS.enabled[1], COLORS.enabled[2], COLORS.enabled[3])
            elseif zone.percent >= 50 then
                pctText:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            else
                pctText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
            end
            pctText:SetText(string.format("%.0f%%", zone.percent))

            local bar = CreateProgressBarWidget(card.content, card.contentWidth, 8)
            bar:SetPoint("TOPLEFT", 0, cy - 14)
            bar:SetProgress(zone.completed, zone.total,
                string.format("%d/%d", zone.completed, zone.total))
            bar.text:SetFont(QM:GetFont(), 7, "")

            if zone.percent >= 100 then
                bar:SetBarColor(COLORS.enabled[1], COLORS.enabled[2], COLORS.enabled[3])
            elseif zone.percent >= 75 then
                bar:SetBarColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            elseif zone.percent >= 50 then
                bar:SetBarColor(COLORS.blue[1], COLORS.blue[2], COLORS.blue[3])
            end

            cy = cy - 30
        end
    end

    -- ===== QUEST HISTORY CARD =====
    local history = self:GetQuestHistory() or {}

    if #history > 0 then
        local maxDisplay = math.min(#history, 15)
        local histCardHeight = 24 + (maxDisplay * 18) + 8

        card, y = CreateCard(content, y, L["DASH_HISTORY"],
            "Interface\\Icons\\INV_Misc_Note_01")
        cy = -2

        -- Column headers
        local hQuest = card.content:CreateFontString(nil, "OVERLAY")
        hQuest:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        hQuest:SetPoint("TOPLEFT", 0, cy)
        hQuest:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        hQuest:SetText(L["DASH_COL_QUEST"])

        local hLvl = card.content:CreateFontString(nil, "OVERLAY")
        hLvl:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        hLvl:SetPoint("TOPLEFT", 230, cy)
        hLvl:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        hLvl:SetText(L["DASH_COL_LEVEL"])

        local hXP = card.content:CreateFontString(nil, "OVERLAY")
        hXP:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        hXP:SetPoint("TOPLEFT", 268, cy)
        hXP:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        hXP:SetText(L["DASH_COL_XP"])

        local hDur = card.content:CreateFontString(nil, "OVERLAY")
        hDur:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        hDur:SetPoint("TOPLEFT", 330, cy)
        hDur:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        hDur:SetText(L["DASH_COL_TIME"])

        local hDate = card.content:CreateFontString(nil, "OVERLAY")
        hDate:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        hDate:SetPoint("TOPLEFT", 396, cy)
        hDate:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        hDate:SetText(L["DASH_COL_DATE"])

        cy = cy - 14

        -- Separator
        local sep = card.content:CreateTexture(nil, "ARTWORK")
        sep:SetSize(card.contentWidth, 1)
        sep:SetPoint("TOPLEFT", 0, cy)
        sep:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.4)
        cy = cy - 6

        for i = 1, maxDisplay do
            local entry = history[i]

            -- Alternating row bg
            if i % 2 == 0 then
                local rowBg = card.content:CreateTexture(nil, "BACKGROUND")
                rowBg:SetSize(card.contentWidth, 16)
                rowBg:SetPoint("TOPLEFT", 0, cy + 2)
                rowBg:SetColorTexture(1, 1, 1, 0.02)
            end

            local rTitle = card.content:CreateFontString(nil, "OVERLAY")
            rTitle:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            rTitle:SetPoint("TOPLEFT", 0, cy)
            rTitle:SetWidth(225)
            rTitle:SetJustifyH("LEFT")
            rTitle:SetWordWrap(false)
            rTitle:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
            rTitle:SetText(entry.title or "?")

            local rLvl = card.content:CreateFontString(nil, "OVERLAY")
            rLvl:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            rLvl:SetPoint("TOPLEFT", 230, cy)
            rLvl:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
            rLvl:SetText(tostring(entry.level or "?"))

            local rXP = card.content:CreateFontString(nil, "OVERLAY")
            rXP:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            rXP:SetPoint("TOPLEFT", 268, cy)
            rXP:SetTextColor(COLORS.blue[1], COLORS.blue[2], COLORS.blue[3])
            rXP:SetText(QM:FormatNumber(entry.xp or 0))

            local rDur = card.content:CreateFontString(nil, "OVERLAY")
            rDur:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            rDur:SetPoint("TOPLEFT", 330, cy)
            rDur:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
            rDur:SetText(QM:FormatPlayTime(entry.duration or 0))

            local rDate = card.content:CreateFontString(nil, "OVERLAY")
            rDate:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            rDate:SetPoint("TOPLEFT", 396, cy)
            rDate:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
            rDate:SetText(entry.timestamp and date("%m/%d %H:%M", entry.timestamp) or "-")

            cy = cy - 18
        end

        if #history > maxDisplay then
            local moreText = card.content:CreateFontString(nil, "OVERLAY")
            moreText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            moreText:SetPoint("TOPLEFT", 4, cy)
            moreText:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
            moreText:SetText(string.format(L["DASH_MORE_ENTRIES"], #history - maxDisplay))
        end
    else
        card, y = CreateCard(content, y, L["DASH_HISTORY"],
            "Interface\\Icons\\INV_Misc_Note_01")
        cy = -4

        local noHist = card.content:CreateFontString(nil, "OVERLAY")
        noHist:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        noHist:SetPoint("TOPLEFT", 4, cy)
        noHist:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
        noHist:SetText(L["DASH_NO_HISTORY"])
    end

    -- The dashboard window opens from Quest statistics, further down
    return y
end
