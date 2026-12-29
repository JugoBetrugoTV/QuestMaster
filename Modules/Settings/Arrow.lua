--[[
    QuestMaster Settings - Navigation tab
    -------------------------------------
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

function QM:CreateArrowTab(content)
    local y = -8
    local card, cy

    card, y = CreateCard(content, y, L["NAVIGATION_ARROW"], "Interface\\Icons\\Ability_Hunter_Pathfinding")
    cy = -4
    cy = CreateToggle(card.content, cy, L["ENABLE_ARROW"], L["ENABLE_ARROW_DESC"],
        function() return QM.db.profile.arrow.enabled end,
        function(v) QM.db.profile.arrow.enabled = v; if QM.UpdateArrowVisibility then QM:UpdateArrowVisibility() end end)
    -- The arrow as a line of the tracker's info bar: here, where a player
    -- looking for "the arrow" goes (DrShadowFaux could not find it in the
    -- tracker's tab; since 2.17.0 it is only here)
    cy = CreateToggle(card.content, cy, L["INLINE_ARROW"], L["INLINE_ARROW_DESC"],
        function()
            local s = QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker
            return s.inlineArrow == true
        end,
        function(v)
            local s = QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker
            s.inlineArrow = v and true or false
            if QM.UpdateInfoBar then QM:UpdateInfoBar() end
        end)
    cy = CreateDropdown(card.content, cy, L["ARROW_STYLE"],
        {{value = "modern", text = QM.UI.IsAstral() and L["ARROW_STYLE_FORGED"] or L["ARROW_STYLE_MODERN"]}, {value = "classic", text = L["ARROW_STYLE_CLASSIC"]}},
        function() return QM.db.profile.arrow.style == "classic" and "classic" or "modern" end,
        function(v) QM.db.profile.arrow.style = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end)
    -- The arrow's layer, as the tracker has one (Thews: "a Window Layer
    -- control for the Navigation arrow")
    cy = CreateDropdown(card.content, cy, L["ARROW_LAYER"],
        {{value = "background", text = L["LAYER_BACKGROUND"]}, {value = "low", text = L["LAYER_LOW"]},
         {value = "medium", text = L["LAYER_MEDIUM"]}, {value = "high", text = L["LAYER_HIGH"]}},
        function() return QM.db.profile.arrow.strata or "high" end,
        function(v) QM.db.profile.arrow.strata = v; if QM.ApplyArrowStrata then QM:ApplyArrowStrata() end end)
    cy = CreateSlider(card.content, cy, L["ARROW_SIZE"], 0.5, 2.5, 0.1,
        function() return QM.db.profile.arrow.scale or 1.0 end,
        function(v) QM.db.profile.arrow.scale = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end,
        function(v) return string.format("%.0f%%", v * 100) end)
    cy = CreateSlider(card.content, cy, L["ARROW_OPACITY"], 0.3, 1.0, 0.05,
        function() return QM.db.profile.arrow.alpha or 1.0 end,
        function(v) QM.db.profile.arrow.alpha = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end,
        function(v) return string.format("%.0f%%", v * 100) end)
    cy = CreateSlider(card.content, cy, L["ARRIVAL_DISTANCE"], 5, 30, 1,
        function() return QM.db.profile.arrow.arrivalDist or 10 end,
        function(v) QM.db.profile.arrow.arrivalDist = v end,
        function(v) return QM.FormatDistance and QM:FormatDistance(v) or string.format("%d %s", v, L["YARDS"]) end)

    card, y = CreateCard(content, y, L["DISPLAY"], "Interface\\Icons\\Spell_Holy_MindVision")
    cy = -4
    cy = CreateToggle(card.content, cy, L["SHOW_DISTANCE"], L["SHOW_DISTANCE_DESC"],
        function() return QM.db.profile.arrow.showDistance ~= false end,
        function(v) QM.db.profile.arrow.showDistance = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end)
    -- Yards (what the game counts in) or meters: the arrow, the tracker, the guide, the markers
    cy = CreateDropdown(card.content, cy, L["DISTANCE_UNIT"],
        {
            {value = "yards", text = L["UNIT_YARDS"]},
            {value = "meters", text = L["UNIT_METERS"]},
        },
        function() return QM.db.profile.arrow.distanceUnit == "meters" and "meters" or "yards" end,
        function(v)
            QM.db.profile.arrow.distanceUnit = v
            if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)
    cy = CreateToggle(card.content, cy, L["SHOW_OBJECTIVE"], L["SHOW_OBJECTIVE_DESC"],
        function() return QM.db.profile.arrow.showObjective ~= false end,
        function(v) QM.db.profile.arrow.showObjective = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end)
    -- The zone the target is in: run or fly (AlteredIgor)
    cy = CreateToggle(card.content, cy, L["SHOW_ZONE"], L["SHOW_ZONE_DESC"],
        function() return QM.db.profile.arrow.showZone == true end,
        function(v) QM.db.profile.arrow.showZone = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end)
    cy = CreateToggle(card.content, cy, L["SHOW_ETA"], L["SHOW_ETA_DESC"],
        function() return QM.db.profile.arrow.showETA end,
        function(v) QM.db.profile.arrow.showETA = v; if QM.UpdateArrowSettings then QM:UpdateArrowSettings() end end)

    -- 2.78.0: a dotted line from the player to the target (Modules/TargetLine.lua)
    card, y = CreateCard(content, y, L["TARGET_LINE"], "Interface\\Icons\\INV_Misc_Map02")
    cy = -4
    cy = CreateToggle(card.content, cy, L["TARGET_LINE_MINIMAP"], L["TARGET_LINE_MINIMAP_DESC"],
        function() return QM.db.profile.arrow.targetLineMinimap ~= false end,
        function(v)
            QM.db.profile.arrow.targetLineMinimap = v
            if QM.TargetLine then QM.TargetLine:Refresh() end
        end)
    cy = CreateToggle(card.content, cy, L["TARGET_LINE_MAP"], L["TARGET_LINE_MAP_DESC"],
        function() return QM.db.profile.arrow.targetLineMap ~= false end,
        function(v)
            QM.db.profile.arrow.targetLineMap = v
            if QM.TargetLine then QM.TargetLine:Refresh() end
        end)

    -- Flight times (Modules/FlightTimes.lua): measured on the player's own
    -- flights, so there is nothing to show until the first one has landed
    -- The measured flights are listed in the card itself: nothing here is
    -- reachable only by a chat command
    local legs = QM.FlightTimes and QM.FlightTimes:List() or {}
    local legRows = math.min(#legs, 8)
    local legLines = math.max(2, legRows) + (#legs > legRows and 1 or 0)
    card, y = CreateCard(content, y, L["FLIGHT_TIMES"], "Interface\\Icons\\Ability_Mount_Gryphon_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["FLIGHT_TIMES_ENABLE"], L["FLIGHT_TIMES_ENABLE_DESC"],
        function() return QM.db.profile.flightTimes.enabled ~= false end,
        function(v) QM.db.profile.flightTimes.enabled = v end)
    cy = CreateToggle(card.content, cy, L["FLIGHT_TIMES_SHOW"], L["FLIGHT_TIMES_SHOW_DESC"],
        function() return QM.db.profile.flightTimes.show ~= false end,
        function(v) QM.db.profile.flightTimes.show = v end)

    local function LegLine(text, r, g, b, y2)
        local line = card.content:CreateFontString(nil, "OVERLAY")
        line:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        line:SetPoint("TOPLEFT", 4, y2)
        line:SetWidth((card.contentWidth or 440) - 8)
        line:SetJustifyH("LEFT")
        line:SetText(text)
        line:SetTextColor(r, g, b)
        return line
    end
    cy = cy - 8
    LegLine(L["FLIGHT_LIST_HEAD"], COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3], cy)
    cy = cy - 16
    if #legs == 0 then
        LegLine(L["FLIGHT_LIST_EMPTY"], COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3], cy)
    else
        for i = 1, legRows do
            local leg = legs[i]
            LegLine(string.format("%s -> %s   %s", leg.from ~= "" and leg.from or "?", leg.to,
                QM.FlightTimes.Format(leg.seconds)),
                COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3], cy)
            cy = cy - 14
        end
        if #legs > legRows then
            LegLine(string.format("+ %d", #legs - legRows),
                COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3], cy)
        end
    end

    -- World marker and Blizzard sync (Modules/WorldMarker.lua)
    local supported = QM.WorldMarker and QM.WorldMarker.Supported and QM.WorldMarker.Supported()
    card, y = CreateCard(content, y, L["WORLD_MARKER"], "Interface\\Icons\\INV_Misc_Map_01")
    cy = -4
    cy = CreateToggle(card.content, cy, L["WORLD_MARKER_SHOW"],
        supported and L["WORLD_MARKER_SHOW_DESC"] or L["WORLD_MARKER_UNSUPPORTED"],
        function() return QM.db.profile.arrow.worldMarker ~= false end,
        function(v) QM.db.profile.arrow.worldMarker = v end)
    -- The game's waypoint pin on the map (RealTomJones: it could not be
    -- switched off) is under Map > World map since 2.17.0
    -- The time of arrival under the distance (Crutchie's tweak)
    local function MarkerOn() return QM.db.profile.arrow.worldMarker ~= false end
    cy = CreateToggle(card.content, cy, L["MARKER_ETA"], L["MARKER_ETA_DESC"],
        function() return QM.db.profile.arrow.markerEta == true end,
        function(v) QM.db.profile.arrow.markerEta = v and true or false end,
        MarkerOn)
    -- 2.79.0: see-through over the player's own character
    cy = CreateToggle(card.content, cy, L["MARKER_FADE_PLAYER"], L["MARKER_FADE_PLAYER_DESC"],
        function() return QM.db.profile.arrow.markerFadeOverPlayer ~= false end,
        function(v) QM.db.profile.arrow.markerFadeOverPlayer = v and true or false end,
        MarkerOn)
    cy = CreateToggle(card.content, cy, L["WORLD_MARKER_REPLACE"], L["WORLD_MARKER_REPLACE_DESC"],
        function() return QM.db.profile.arrow.hideBlizzardMarker ~= false end,
        function(v) QM.db.profile.arrow.hideBlizzardMarker = v end)
    cy = CreateToggle(card.content, cy, L["WORLD_MARKER_SYNC"], L["WORLD_MARKER_SYNC_DESC"],
        function() return QM.db.profile.arrow.syncBlizzard ~= false end,
        function(v) QM.db.profile.arrow.syncBlizzard = v end)
    cy = CreateToggle(card.content, cy, L["WORLD_MARKER_BLIZZNAV"], L["WORLD_MARKER_BLIZZNAV_DESC"],
        function() return QM.db.profile.arrow.blizzardQuestNav == true end,
        function(v)
            QM.db.profile.arrow.blizzardQuestNav = v
            -- Take effect now: place the current waypoint again
            if QM.WorldMarker then QM.WorldMarker.lastKey = nil; QM.WorldMarker:OnWaypointSet() end
        end)
    -- How visible the marker is far away and on arrival
    cy = CreateSlider(card.content, cy, L["MARKER_FAR_OPACITY"], 0, 1, 0.05,
        function() return QM.db.profile.arrow.markerFarOpacity or 1 end,
        function(v) QM.db.profile.arrow.markerFarOpacity = v end,
        function(v) return string.format("%.0f%%", v * 100) end,
        MarkerOn)
    cy = CreateSlider(card.content, cy, L["MARKER_ARRIVAL_OPACITY"], 0, 1, 0.05,
        function() return QM.db.profile.arrow.markerArrivalOpacity or 0.15 end,
        function(v) QM.db.profile.arrow.markerArrivalOpacity = v end,
        function(v) return string.format("%.0f%%", v * 100) end,
        MarkerOn)
    -- Gone within a distance: 0 = never
    cy = CreateSlider(card.content, cy, L["MARKER_HIDE_WITHIN"], 0, 200, 5,
        function() return QM.db.profile.arrow.markerHideWithin or 0 end,
        function(v) QM.db.profile.arrow.markerHideWithin = v end,
        function(v)
            if v <= 0 then return L["DISABLED"] end
            return QM.FormatDistance and QM:FormatDistance(v) or string.format("%d %s", v, L["YARDS"])
        end,
        MarkerOn)

    -- What the arrow and the marker are pointed at, and why (was only /qm nav)
    cy = CreateButton(card.content, cy, L["NAV_CHECK"], function()
        QM.ShowReport("NAV_CHECK", function()
            if QM.WorldMarker and QM.WorldMarker.PrintDiagnostics then
                QM.WorldMarker:PrintDiagnostics()
            else
                print(L["MSG_PREFIX"] .. " " .. L["WORLD_MARKER_UNSUPPORTED"])
            end
        end)
    end)

    card, y = CreateCard(content, y, L["WAYPOINT_AUTO"], "Interface\\Icons\\Ability_Hunter_Pathfinding")
    cy = -4
    cy = CreateToggle(card.content, cy, L["AUTO_SET_WAYPOINT"], L["AUTO_SET_WAYPOINT_DESC"],
        function() return QM.db.profile.auto.waypoint ~= false end,
        function(v) QM.db.profile.auto.waypoint = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_ADVANCE"], L["AUTO_ADVANCE_DESC"],
        function() return QM.db.profile.auto.advanceWaypoint ~= false end,
        function(v) QM.db.profile.auto.advanceWaypoint = v end)
    cy = CreateToggle(card.content, cy, L["PRIORITIZE_TURNINS"], L["PRIORITIZE_TURNINS_DESC"],
        function() return QM.db.profile.auto.prioritizeTurnIn end,
        function(v) QM.db.profile.auto.prioritizeTurnIn = v end)
    cy = CreateToggle(card.content, cy, L["AUTO_CORPSE_WAYPOINT"], L["AUTO_CORPSE_WAYPOINT_DESC"],
        function() return QM.db.profile.auto.corpseWaypoint ~= false end,
        function(v) QM.db.profile.auto.corpseWaypoint = v end)
    -- 2.73.0 (after Shortest Path Forever's arrival sound): off unless chosen
    cy = CreateToggle(card.content, cy, L["ARRIVAL_SOUND"], L["ARRIVAL_SOUND_DESC"],
        function() return QM.db.profile.arrow.arrivalSound == true end,
        function(v) QM.db.profile.arrow.arrivalSound = v end)

    -- NPC errands. Five toggles at 42 each, plus the 4 the other cards leave.
    -- Quest Search with clickable results
    local searchCard
    -- A height of its own: its fields sit beside each other, which RelayoutCards cannot measure
    searchCard, y = CreateCard(content, y, L["QUEST_SEARCH"], "Interface\\Icons\\INV_Misc_Spyglass_02", 200)
    cy = -4

    -- Search input
    local searchLabel = searchCard.content:CreateFontString(nil, "OVERLAY")
    searchLabel:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    searchLabel:SetPoint("TOPLEFT", 0, cy)
    searchLabel:SetText(L["SEARCH"] .. ":")
    searchLabel:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local searchInput = QM.UI.InputBox(searchCard.content, "book_field")
    searchInput:SetSize(200, 20)
    searchInput:SetPoint("LEFT", searchLabel, "RIGHT", 8, 0)
    searchInput:SetAutoFocus(false)
    searchInput:SetMaxLetters(50)

    local searchBtn = QM.UI.PlainButton(searchCard.content)
    searchBtn:SetSize(50, 22)
    QM.UI.ClassicAction(searchBtn)
    searchBtn:SetPoint("LEFT", searchInput, "RIGHT", 6, 0)
    searchBtn:SetText(L["GO"])

    cy = cy - 28

    -- Info text
    local infoText = searchCard.content:CreateFontString(nil, "OVERLAY")
    infoText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    infoText:SetPoint("TOPLEFT", 0, cy)
    infoText:SetText("|cFF888888" .. L["CLICK_RESULT_HINT"] .. "|r")
    cy = cy - 14

    -- Results container (clickable buttons)
    local resultButtons = {}
    for i = 1, 5 do
        local btn = CreateFrame("Button", nil, searchCard.content)
        btn:SetSize(searchCard.contentWidth or 400, 18)
        btn:SetPoint("TOPLEFT", 0, cy - (i-1) * 20)

        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints()
        btn.bg:SetColorTexture(0.2, 0.2, 0.2, 0)

        btn.text = btn:CreateFontString(nil, "OVERLAY")
        btn.text:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        if QM.UI.IsAstral() then
            btn.pin = btn:CreateTexture(nil, "ARTWORK")
            btn.pin:SetTexture(QM.UI.Icon("folio_guide"))
            btn.pin:SetPoint("LEFT", 3, 0)
            btn.pin:SetSize(16, 16)
        end
        btn.text:SetPoint("LEFT", btn.pin and 24 or 4, 0)
        btn.text:SetWordWrap(false)
        btn.text:SetPoint("RIGHT", -4, 0)
        btn.text:SetJustifyH("LEFT")
        btn.text:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

        btn:SetScript("OnEnter", function(self)
            if self.pin then QM.UI.Pop(self.pin, 1.18) end
            self.bg:SetColorTexture(0.3, 0.3, 0.2, 0.5)
            self.text:SetTextColor(1, 0.85, 0.3)
        end)
        btn:SetScript("OnLeave", function(self)
            self.bg:SetColorTexture(0.2, 0.2, 0.2, 0)
            self.text:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        end)

        btn:Hide()
        resultButtons[i] = btn
    end

    -- No results text
    local noResultText = searchCard.content:CreateFontString(nil, "OVERLAY")
    noResultText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    noResultText:SetPoint("TOPLEFT", 0, cy)
    noResultText:SetText("|cFF888888" .. L["SEARCH_PLACEHOLDER"] .. "|r")
    noResultText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local function DoSearch()
        local term = searchInput:GetText()
        if not term or term == "" then
            noResultText:SetText("|cFF888888" .. L["SEARCH_PLACEHOLDER"] .. "|r")
            noResultText:Show()
            for _, btn in ipairs(resultButtons) do btn:Hide() end
            return
        end

        local results = QM:SearchQuests(term, {maxResults = 5})

        -- Hide all buttons first
        for _, btn in ipairs(resultButtons) do btn:Hide() end

        if #results == 0 then
            noResultText:SetText("|cFFFF8888" .. L["NO_QUESTS_FOUND"] .. " |r" .. term)
            noResultText:Show()
        else
            noResultText:Hide()

            for i, quest in ipairs(results) do
                local btn = resultButtons[i]
                if btn then
                    local status = ""
                    if quest.isCompleted then status = "|cFF00FF00✓|r "
                    elseif quest.isActive then status = "|cFFFFFF00►|r "
                    else status = "|cFF888888○|r "
                    end
                    local lvl = quest.level and string.format("|cFF666666[%d]|r ", quest.level) or ""
                    local name = quest.name or L["UNKNOWN"]
                    if #name > 40 then name = name:sub(1, 38) .. "..." end

                    btn.text:SetText(status .. lvl .. "|cFFFFFFFF" .. name .. "|r")
                    btn.questData = quest

                    btn:SetScript("OnClick", function(self)
                        local q = self.questData
                        if not q then return end

                        -- Get quest start location from database
                        local startLocs = QM.DB and QM.DB:GetQuestStartLocations(q.id)
                        if startLocs and startLocs[1] then
                            local loc = startLocs[1]
                            QM.currentWaypoint = {
                                questId = q.id,
                                objectiveIndex = 0,
                                x = loc.x,
                                y = loc.y,
                                mapId = loc.mapId,
                                description = q.name .. " (" .. L["QUEST_SEARCH_START"] .. ")",
                                isManual = true,
                            }
                            QM.manualWaypoint = true
                            QM:UpdateArrow()
                            if QM.WaypointSetDirectly then QM:WaypointSetDirectly() end
                            print(L["MSG_PREFIX"] .. " " .. string.format(L["QUEST_SEARCH_WAYPOINT_SET"], q.name or L["UNKNOWN"]))
                        else
                            print(L["MSG_PREFIX"] .. " " .. string.format(L["QUEST_SEARCH_NO_LOCATION"], q.name or L["UNKNOWN"]))
                        end

                        -- Show quest info in chat
                        print("|cFFFFD700" .. L["QUEST"] .. ":|r " .. (q.name or L["UNKNOWN"]) .. " |cFF888888[" .. (q.level or "?") .. "]|r")
                        if q.objectives then
                            print("|cFFFFD700" .. L["QUEST_SEARCH_OBJECTIVES"] .. ":|r")
                            for _, obj in ipairs(q.objectives) do
                                print("  - " .. (obj or ""))
                            end
                        end
                    end)

                    btn:Show()
                end
            end
        end
    end

    searchInput:SetScript("OnEnterPressed", function(self)
        DoSearch()
        self:ClearFocus()
    end)
    searchBtn:SetScript("OnClick", DoSearch)

    -- Manual Waypoint
    local waypointCard
    -- A height of its own: its fields sit beside each other, which RelayoutCards cannot measure
    waypointCard, y = CreateCard(content, y, L["MANUAL_WAYPOINT"], "Interface\\Icons\\Ability_Hunter_Pathfinding", 120)
    cy = -4

    -- Current waypoint display
    local waypointText = waypointCard.content:CreateFontString(nil, "OVERLAY")
    waypointText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    waypointText:SetPoint("TOPLEFT", 0, cy)
    waypointText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local function UpdateWaypointDisplay()
        if QM.currentWaypoint then
            local wp = QM.currentWaypoint
            local desc = wp.description or L["WAYPOINT"]
            if #desc > 30 then desc = desc:sub(1, 28) .. "..." end
            local coords = string.format("%.1f, %.1f", (wp.x or 0) * 100, (wp.y or 0) * 100)
            local manualTag = QM.manualWaypoint and " |cFF00FF00" .. L["MANUAL"] .. "|r" or ""
            waypointText:SetText(AccentCode() .. L["CURRENT_WAYPOINT"] .. "|r " .. desc .. " (" .. coords .. ")" .. manualTag)
        else
            waypointText:SetText("|cFF888888" .. L["NO_WAYPOINT_SET"] .. "|r")
        end
    end

    UpdateWaypointDisplay()
    cy = cy - 22

    -- Coordinate inputs (larger fields)
    local xLabel = waypointCard.content:CreateFontString(nil, "OVERLAY")
    xLabel:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    xLabel:SetPoint("TOPLEFT", 0, cy)
    xLabel:SetText(L["X_COORD"])
    xLabel:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local xInput = QM.UI.InputBox(waypointCard.content, "book_field")
    xInput:SetSize(70, 22)
    xInput:SetPoint("LEFT", xLabel, "RIGHT", 6, 0)
    xInput:SetAutoFocus(false)
    xInput:SetMaxLetters(10)

    local yLabel = waypointCard.content:CreateFontString(nil, "OVERLAY")
    yLabel:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    yLabel:SetPoint("LEFT", xInput, "RIGHT", 16, 0)
    yLabel:SetText(L["Y_COORD"])
    yLabel:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local yInput = QM.UI.InputBox(waypointCard.content, "book_field")
    yInput:SetSize(70, 22)
    yInput:SetPoint("LEFT", yLabel, "RIGHT", 6, 0)
    yInput:SetAutoFocus(false)
    yInput:SetMaxLetters(10)

    local setBtn = QM.UI.PlainButton(waypointCard.content)
    setBtn:SetSize(50, 22)
    QM.UI.ClassicAction(setBtn)
    setBtn:SetPoint("LEFT", yInput, "RIGHT", 12, 0)
    setBtn:SetText(L["SET"])
    setBtn:SetScript("OnClick", function()
        local x = tonumber(xInput:GetText())
        local yCoord = tonumber(yInput:GetText())
        if x and yCoord and x >= 0 and x <= 100 and yCoord >= 0 and yCoord <= 100 then
            QM:HandleWayCommand(string.format("%.1f %.1f", x, yCoord))
            UpdateWaypointDisplay()
        else
            print("|cFFFF0000QuestMaster:|r " .. L["INVALID_COORDINATES"])
        end
    end)

    cy = cy - 32

    -- Help text
    local helpText = waypointCard.content:CreateFontString(nil, "OVERLAY")
    helpText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    helpText:SetPoint("TOPLEFT", 0, cy)
    helpText:SetText("|cFF666666" .. L["COORD_HINT"] .. "|r")
    cy = cy - 16

    local clearBtn = QM.UI.PlainButton(waypointCard.content)
    clearBtn:SetSize(100, 22)
    QM.UI.ClassicAction(clearBtn)
    clearBtn:SetPoint("TOPLEFT", 0, cy)
    clearBtn:SetText(L["CLEAR_WAYPOINT"])
    clearBtn:SetScript("OnClick", function()
        QM:ClearMarker(true)
        QM.manualWaypoint = false
        UpdateWaypointDisplay()
    end)

    content:SetHeight(math.abs(y) + 20)
end
