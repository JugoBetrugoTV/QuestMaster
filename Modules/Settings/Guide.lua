--[[
    QuestMaster Settings - Guide tab
    --------------------------------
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

function QM:CreateGuideTab(content)
    local y = -8
    local card, cy

    card, y = CreateCard(content, y, L["GUIDE_TITLE"], "Interface\\Icons\\INV_Misc_Map_01")
    cy = -4

    -- What the guide is and is not, so nobody expects a hand-written route
    local intro = card.content:CreateFontString(nil, "OVERLAY")
    intro:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    intro:SetPoint("TOPLEFT", 4, cy)
    intro:SetWidth(card.contentWidth - 16)
    intro:SetJustifyH("LEFT")
    intro:SetSpacing(2)
    intro:SetText(L["GUIDE_EXPLAIN"])
    intro:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    cy = cy - 46

    cy = CreateToggle(card.content, cy, L["GUIDE_ENABLE"], L["GUIDE_ENABLE_DESC"],
        function() return QM.db.profile.guide.enabled end,
        function(v)
            if QM.Guide then
                if v then QM.Guide:Show() else QM.Guide:Hide() end
            end
        end)
    -- Shows "on" only when the guide really is in the tracker. It showed the
    -- placement setting alone - on by default - while the guide itself was
    -- off, so it read "on" and nothing appeared.
    -- 3.13.0: a quest you can take close by (Modules\WhileHere.lua)
    if QM.WhileHere then
        cy = CreateToggle(card.content, cy, L["WHILE_HERE_ON"], L["WHILE_HERE_ON_DESC"],
            function() return QM.WhileHere:Enabled() end,
            function(v) QM.WhileHere:Settings().enabled = v; if not v then QM.WhileHere:Hide() end end)
        -- 3.17.1 (carolina__dog): how long it keeps quiet after one was put away with a right click
        cy = CreateSlider(card.content, cy, L["WHILE_HERE_QUIET"], 0, 600, 10,
            function() return tonumber(QM.WhileHere:Settings().quiet) or 60 end,
            function(v) QM.WhileHere:Settings().quiet = v end,
            function(v) return string.format(L["WHILE_HERE_QUIET_VALUE"], v) end,
            function() return QM.WhileHere:Enabled() end)
    end
    cy = CreateToggle(card.content, cy, L["GUIDE_ATTACH"], L["GUIDE_ATTACH_DESC"],
        function() return QM.db.profile.guide.enabled and QM.db.profile.guide.attachToTracker ~= false end,
        function(v)
            QM.db.profile.guide.attachToTracker = v
            -- "Show in the tracker" on its own used to do nothing: the guide
            -- itself is off by default. Asking for it in the tracker means
            -- asking for it.
            if QM.Guide then
                if v then
                    QM.Guide:Show()
                elseif QM.db.profile.guide.enabled then
                    QM.Guide:Show()
                end
            end
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    cy = CreateToggle(card.content, cy, L["GUIDE_AUTO_WAYPOINT"], L["GUIDE_AUTO_WAYPOINT_DESC"],
        function() return QM.db.profile.guide.autoWaypoint end,
        function(v)
            QM.db.profile.guide.autoWaypoint = v
            if v and QM.Guide then QM.Guide:SetWaypointToCurrent(true) end
        end)
    cy = CreateToggle(card.content, cy, L["GUIDE_HIDE_TRIVIAL"], L["GUIDE_HIDE_TRIVIAL_DESC"],
        function() return QM.db.profile.guide.hideTrivial end,
        function(v)
            QM.db.profile.guide.hideTrivial = v
            if QM.Guide then QM.Guide:Rebuild(true) end
        end)
    cy = CreateSlider(card.content, cy, L["GUIDE_STEPS_SHOWN"], 1, 6, 1,
        function() return (QM.GuideSettings and QM:GuideSettings() or QM.db.profile.guide).stepsShown or 4 end,
        function(v)
            (QM.GuideSettings and QM:GuideSettings() or QM.db.profile.guide).stepsShown = v
            if QM.Guide then QM.Guide:Refresh() end
        end,
        function(v) return string.format("%d", v) end)
    -- The guide's next ten steps, and the plan made again (were /qm guide list, rebuild)
    cy = CreateButton(card.content, cy, L["GUIDE_LIST_SHOW"], function()
        QM.ShowReport("GUIDE_LIST_SHOW", function() if QM.Guide then QM.Guide:PrintRoute(10) end end)
    end)
    cy = CreateButton(card.content, cy, L["GUIDE_REBUILD"], function()
        if QM.Guide and QM.Guide.RebuildNow then QM.Guide:RebuildNow() end
    end, L["GUIDE_REBUILD_DESC"])

    -- What the guide lists: the same three switches as in the tracker's guide
    -- block, for whoever looks for them here
    card, y = CreateCard(content, y, L["GUIDE_FILTER_TITLE"], "Interface\\Icons\\INV_Misc_Note_01")
    cy = -4
    for _, filter in ipairs((QM.Guide and QM.Guide.FILTERS) or {}) do
        cy = CreateToggle(card.content, cy, L[filter.label], L[filter.desc],
            function() return QM.db.profile.guide[filter.setting] ~= false end,
            function(v) if QM.Guide then QM.Guide:SetKindShown(filter.key, v) end end)
    end
    -- Hand-ins of quests that are not finished: planned, but not listed
    -- unless asked for (they looked like something to do now)
    cy = CreateToggle(card.content, cy, L["GUIDE_SHOW_WAITING"], L["GUIDE_SHOW_WAITING_DESC"],
        function() return QM.db.profile.guide.showWaiting == true end,
        function(v)
            QM.db.profile.guide.showWaiting = v
            if QM.Guide and QM.Guide.Refresh then QM.Guide:Refresh() end
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    -- Navigate, Skip and Back: in the guide (the default since 2.43.0), at the foot of
    -- the tracker, or small in the guide's header (TrackerStage.lua, Stage.ActionPlace)
    cy = CreateDropdown(card.content, cy, L["GUIDE_ACTION_PLACE"],
        {{value = "guide", text = L["GUIDE_ACTIONS_IN_GUIDE"]}, {value = "foot", text = L["GUIDE_ACTIONS_AT_FOOT"]},
         {value = "header", text = L["GUIDE_ACTIONS_IN_HEADER"]}},
        function()
            if QM.Stage and QM.Stage.ActionPlace then return QM.Stage.ActionPlace() end
            local v = QM.db.profile.guide.actionBar
            if v == false or v == "header" then return "header" end
            if v == true or v == "foot" then return "foot" end
            return "guide"
        end,
        function(v)
            QM.db.profile.guide.actionBar = v
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    -- "Not here" in that row (on WoW Forever unless switched off; Guide.ShowsNotHere)
    cy = CreateToggle(card.content, cy, L["GUIDE_NOT_HERE_BUTTON"], L["GUIDE_NOT_HERE_BUTTON_DESC"],
        function() return QM.Guide and QM.Guide.ShowsNotHere and QM.Guide.ShowsNotHere() or false end,
        function(v)
            QM.db.profile.guide.notHereButton = v
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)

    -- Self-taught quest data. Sits in the guide tab because that is where its
    -- absence is felt: a quest with no known location can never become a step.
    card, y = CreateCard(content, y, L["DISCOVERY_TITLE"], "Interface\\Icons\\INV_Misc_Spyglass_02")
    cy = -4

    local discoveryInfo = card.content:CreateFontString(nil, "OVERLAY")
    discoveryInfo:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    discoveryInfo:SetPoint("TOPLEFT", 4, cy)
    discoveryInfo:SetWidth(card.contentWidth - 16)
    discoveryInfo:SetJustifyH("LEFT")
    discoveryInfo:SetSpacing(2)
    discoveryInfo:SetText(L["DISCOVERY_EXPLAIN"])
    discoveryInfo:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    cy = cy - 46

    cy = CreateToggle(card.content, cy, L["DISCOVERY_ENABLE"], L["DISCOVERY_ENABLE_DESC"],
        function() return QM.db.profile.discovery.enabled end,
        function(v)
            QM.db.profile.discovery.enabled = v
            if v and QM.Discovery then QM.Discovery:OnZoneChanged() end
        end)

    -- Quests an NPC does not give here although the database says so
    cy = CreateToggle(card.content, cy, L["OFFER_LEARN"], L["OFFER_LEARN_DESC"],
        function() return QM.db.profile.discovery.learnNotOffered ~= false end,
        function(v)
            QM.db.profile.discovery.learnNotOffered = v
            -- Off: what was learned is forgotten
            if not v and QM.OfferLearning then QM.OfferLearning:Forget() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- Dailies an NPC does not offer today (Questie's unavailableDailyQuestsByNpc)
    cy = CreateToggle(card.content, cy, L["OFFER_DAILIES"], L["OFFER_DAILIES_DESC"],
        function() return QM.db.profile.discovery.learnDailies ~= false end,
        function(v)
            QM.db.profile.discovery.learnDailies = v
            if not v and QM.OfferLearning and QM.OfferLearning.ForgetDailies then QM.OfferLearning:ForgetDailies() end
            if QM.UpdateMapPins then QM:UpdateMapPins() end
        end)
    -- Mists: groups of dailies with so many a day (Questie's DailyQuests, Database\MoP\DailyHubs.lua)
    if QMData and QMData.dailyHubs then
        cy = CreateToggle(card.content, cy, L["OFFER_DAILY_HUBS"], L["OFFER_DAILY_HUBS_DESC"],
            function() return QM.db.profile.discovery.dailyHubs ~= false end,
            function(v)
                QM.db.profile.discovery.dailyHubs = v
                if QM.InvalidateAvailableQuestCache then QM:InvalidateAvailableQuestCache() end
                if QM.UpdateMapPins then QM:UpdateMapPins() end
                if QM.Guide and QM.Guide.Rebuild then QM.Guide:Rebuild(true) end
            end)
    end

    local learnedText = card.content:CreateFontString(nil, "OVERLAY")
    learnedText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    learnedText:SetPoint("TOPLEFT", 4, cy)
    learnedText:SetWidth(card.contentWidth - 16)
    learnedText:SetJustifyH("LEFT")
    learnedText:SetText(string.format(L["DISCOVERY_LEARNED"],
        QM.Discovery and QM.Discovery:Count() or 0))
    learnedText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    cy = cy - 24

    -- What was learned, quest by quest (was only /qm learned)
    cy = CreateButton(card.content, cy, L["DISCOVERY_SHOW"], function()
        QM.ShowReport("DISCOVERY_SHOW", function() if QM.Discovery then QM.Discovery:PrintSummary() end end)
    end)
    CreateButton(card.content, cy, L["DISCOVERY_CLEAR"], function()
        if QM.Discovery then
            QM.Discovery:Clear()
            learnedText:SetText(string.format(L["DISCOVERY_LEARNED"], 0))
        end
    end)

    -- Skipped quests, each one restorable on its own. A skip is a decision, and
    -- a decision that cannot be taken back is a trap: the only way out used to
    -- be discarding every skip at once.
    local skipped = QM.Guide and QM.Guide:GetSkipped() or {}
    local listed = math.min(#skipped, 8)
    local notHere = QM.Guide and QM.Guide.CountNotHere and QM.Guide:CountNotHere() or 0

    card, y = CreateCard(content, y, L["GUIDE_SKIPPED"], "Interface\\Icons\\INV_Misc_Note_02")
    cy = -4

    local skippedText = card.content:CreateFontString(nil, "OVERLAY")
    skippedText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    skippedText:SetPoint("TOPLEFT", 4, cy)
    skippedText:SetWidth(card.contentWidth - 16)
    skippedText:SetJustifyH("LEFT")
    skippedText:SetText(#skipped > 0
        and string.format(L["GUIDE_SKIPPED_COUNT"], #skipped)
        or L["GUIDE_SKIPPED_NONE"])
    skippedText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    cy = cy - 22

    for i = 1, listed do
        local entry = skipped[i]
        local row = CreateFrame("Frame", nil, card.content)
        row:SetPoint("TOPLEFT", 4, cy)
        row:SetPoint("TOPRIGHT", -4, cy)
        row:SetHeight(20)

        local label = row:CreateFontString(nil, "OVERLAY")
        label:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        label:SetPoint("LEFT", 4, 0)
        label:SetPoint("RIGHT", -90, 0)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label:SetText((entry.title or ("[" .. entry.questId .. "]"))
            .. (entry.notHere and ("  |cFF888888(" .. L["GUIDE_BTN_NOT_HERE"] .. ")|r") or ""))
        label:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

        local restore = CreateFrame("Button", nil, row, "BackdropTemplate")
        restore:SetSize(80, 18)
        restore:SetPoint("RIGHT", 0, 0)
        restore:SetBackdrop(QM:GetBackdrop("card"))
        restore:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 1)
        restore:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        restore.text = restore:CreateFontString(nil, "OVERLAY")
        restore.text:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        restore.text:SetPoint("CENTER")
        restore.text:SetText(L["GUIDE_RESTORE"])
        restore.text:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        restore:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
        end)
        restore:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end)
        QM.UI.ClassicAction(restore, restore.text)
        restore:SetScript("OnClick", function()
            if QM.Guide then
                QM.Guide:Restore(entry.questId)
                QM:SelectTab("guide")   -- redraw the list without the entry
            end
        end)

        cy = cy - 22
    end

    if #skipped > listed then
        local more = card.content:CreateFontString(nil, "OVERLAY")
        more:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        more:SetPoint("TOPLEFT", 8, cy)
        more:SetText(string.format("+%d", #skipped - listed))
        more:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
        cy = cy - 16
    end

    -- The places marked "Not here", as text to copy and paste for us (Guide:NotHereReport)
    if notHere > 0 then
        local said = card.content:CreateFontString(nil, "OVERLAY")
        said:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        said:SetPoint("TOPLEFT", 4, cy)
        said:SetWidth(card.contentWidth - 16)
        said:SetJustifyH("LEFT")
        said:SetText(string.format(L["GUIDE_NOT_HERE_COUNT"], notHere))
        said:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        cy = cy - 22
        cy = CreateButton(card.content, cy, L["GUIDE_NOT_HERE_REPORT"], function()
            if QM.ShowNotHereReport then QM.ShowNotHereReport() end
        end, L["GUIDE_NOT_HERE_REPORT_DESC"])
    end

    CreateButton(card.content, cy, L["GUIDE_SKIPPED_CLEAR"], function()
        if QM.Guide then
            QM.Guide:ClearSkipped()
            QM:SelectTab("guide")
        end
    end)

    -- Size the scroll area to this tab, as the other tabs do; otherwise it
    -- keeps the previous tab's height and a long skipped list is cut off.
    content:SetHeight(math.abs(y) + 20)

    return y
end
