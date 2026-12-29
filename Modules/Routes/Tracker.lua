--[[
    QuestMaster Routes - Tracker block
    ----------------------------------
    An active route is drawn inside the quest tracker, as the block below the
    quests, in the same place and the same way the generated guide already is.
    It is not a second window: it inherits the tracker's width, skin, font and
    font size, it scrolls with the quests it refers to, and it disappears with
    the tracker.

    Only one of the two is ever drawn. A generated guide and an imported route
    both answer "what now", and answering it twice, differently, is worse than
    not answering it at all - so while a route plays, the guide block stands
    down (Guide:RenderInTracker checks for it).

    Status shows in the colour and in one leading glyph, because a route that
    does not distinguish "done" from "we could not tell" is a route that
    quietly lies:

      >  the current step        gold
      .  ahead of us             muted
      ?  unknown                 blue - the client could not answer
      !  blocked                 red  - a requirement is provably unmet
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
-- Chat lines a report window can take instead (QM.Say, QM:CaptureReport in QuestMaster.lua);
-- without one they go to the chat as before
local function Say(...) return (QM.Say or print)(...) end

-- The outline the tracker's writing has (QuestTracker.lua); none where the
-- tracker is not loaded
local function TextFlags()
    return QM.TrackerTextFlags and QM:TrackerTextFlags() or ""
end
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Engine = Routes.Engine

local Tracker = {}
Routes.Tracker = Tracker

-- The same palette the guide block registers, so a skin change repaints both.
local DESIGN = QM.UI.Palette(true)

local STATUS = Schema.STATUS

local BLOCK_ROW_HEIGHT = 15
local BLOCK_HEADER_HEIGHT = 17
local BLOCK_BUTTON_HEIGHT = 18
local MAX_ROWS = 6

-- The glyph sits in its own column at a fixed offset, the way the tracker's
-- own objective bullets do. Putting it in the same string as the text meant
-- aligning a proportional font with spaces, so every row started somewhere
-- slightly different and "   " was never as wide as "> ".
local GLYPH_X = 6
local TEXT_X = 16

-- A two-pixel progress line, same build as the objective bars in the tracker
-- above it: WHITE8x8 on a dark background.
local BAR_HEIGHT = 2

local Block = nil

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.routes) or {}
end

-- ============================================================================
-- Row text and colour
-- ============================================================================

-- Returns the glyph and its colour separately, so it can be drawn in its own
-- column rather than concatenated into the row text.
local function StatusGlyph(status, isCurrent)
    if isCurrent then return ">", DESIGN.gold end
    if status == STATUS.UNKNOWN then return "?", DESIGN.blue end
    if status == STATUS.BLOCKED then return "!", DESIGN.error end
    return "\194\183", DESIGN.textMuted   -- a middle dot
end

local function StatusColor(status, isCurrent)
    if status == STATUS.BLOCKED then return DESIGN.error[1], DESIGN.error[2], DESIGN.error[3] end
    if status == STATUS.UNKNOWN then return DESIGN.blue[1], DESIGN.blue[2], DESIGN.blue[3] end
    if isCurrent then return DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3] end
    return DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3]
end

local function RowText(entry)
    local step = entry.step
    local text = Engine:StepLabel(step)

    -- Live objective progress, where the quest log has it. The route says what
    -- to do; the game says how far along it is.
    if step.questId and QM.activeQuests then
        local quest = QM.activeQuests[step.questId]
        local objective = quest and quest.objectives and step.objective
            and quest.objectives[step.objective]
        if objective and objective.current and objective.required and objective.required > 0 then
            text = string.format("%s  " .. AccentCode() .. "%d/%d|r", text, objective.current, objective.required)
        end
    end

    -- How long the flight takes, where this account has flown it before
    if step.kind == "FLIGHT" and step.destination and QM.FlightTimes then
        local seconds = QM.FlightTimes:Estimate(step.destination, QM.FlightTimes.lastNode)
        if seconds then
            text = string.format("%s  |cFF888888~%s|r", text, QM.FlightTimes.Format(seconds))
        end
    end

    if step.optional then
        text = text .. " |cFF888888(" .. L["ROUTE_OPTIONAL"] .. ")|r"
    end

    return text
end

-- ============================================================================
-- Quests the route is done with, and steps it passed over
-- ============================================================================

local function QuestLink(entry)
    return string.format("|cFFFFFF00|Hquest:%d:%d|h[%s]|h|r", entry.questId,
        tonumber(entry.level) or 0, tostring(entry.title or ("#" .. entry.questId)))
end

local function CleanupReason(entry)
    return entry.reason == "failed" and L["ROUTE_CLEANUP_FAILED"] or L["ROUTE_CLEANUP_BEHIND"]
end

local function PassedReason(reason)
    return reason == "prerequisite" and L["ROUTE_PASSED_PREREQ"] or L["ROUTE_PASSED_OVERLEVEL"]
end

-- The same two lists as plain lines, for the settings window (Routes tab)
function Tracker:CleanupLines()
    local out = {}
    if not Engine:IsActive() then return out end
    for _, entry in ipairs(Engine:OrphanedQuests()) do
        out[#out + 1] = string.format("%s - %s",
            tostring(entry.title or ("#" .. entry.questId)), CleanupReason(entry))
    end
    return out
end

function Tracker:PassedLines()
    local out = {}
    if not Engine:IsActive() then return out end
    local active = Engine.active
    for _, item in ipairs(Engine:PassedSteps()) do
        out[#out + 1] = string.format("%d. %s - %s", item.index,
            Engine:StepLabel(active.stepById[item.stepId]), PassedReason(item.reason))
    end
    return out
end

-- Chat list: the quests to abandon. The addon never abandons one itself - the
-- player does, from the tracker's quest menu or the quest log.
function Tracker:PrintCleanup()
    local P = L["MSG_PREFIX"] .. " "
    if not Engine:IsActive() then
        Say(P .. L["ROUTE_NONE_ACTIVE"])
        return
    end
    local list = Engine:OrphanedQuests()
    if #list == 0 then
        Say(P .. L["ROUTE_CLEANUP_NONE"])
        return
    end
    Say("|cFFFFD700--- " .. L["ROUTE_CLEANUP_HEAD"] .. " ---|r")
    for _, entry in ipairs(list) do
        Say(string.format("  %s |cFF888888%s|r", QuestLink(entry), CleanupReason(entry)))
    end
    Say(P .. L["ROUTE_CLEANUP_HINT"])
end

function Tracker:CleanupTooltip(tip)
    local list = Engine:OrphanedQuests()
    tip:AddLine(L["ROUTE_CLEANUP_HEAD"], 1, 0.82, 0.27)
    for i, entry in ipairs(list) do
        if i > 8 then
            tip:AddLine(string.format("+ %d", #list - 8), 0.7, 0.71, 0.75)
            break
        end
        tip:AddDoubleLine(tostring(entry.title or ("#" .. entry.questId)), CleanupReason(entry),
            1, 1, 1, 0.7, 0.71, 0.75)
    end
    tip:AddLine(L["ROUTE_CLEANUP_HINT"], 0.5, 0.75, 1, true)
end

-- Chat list: the steps the switches passed over in this session
function Tracker:PrintSkipped()
    local P = L["MSG_PREFIX"] .. " "
    if not Engine:IsActive() then
        Say(P .. L["ROUTE_NONE_ACTIVE"])
        return
    end
    local list = Engine:PassedSteps()
    if #list == 0 then
        Say(P .. L["ROUTE_PASSED_NONE"])
        return
    end
    local active = Engine.active
    Say("|cFFFFD700--- " .. L["ROUTE_PASSED_HEAD"] .. " ---|r")
    for _, item in ipairs(list) do
        Say(string.format("  |cFF888888%d.|r %s |cFF888888%s|r", item.index,
            Engine:StepLabel(active.stepById[item.stepId]), PassedReason(item.reason)))
    end
end

function Tracker:PassedTooltip(tip)
    tip:AddLine(L["ROUTE_PASSED_HEAD"], 1, 0.82, 0.27)
    local counts = {}
    for _, item in ipairs(Engine:PassedSteps()) do
        counts[item.reason] = (counts[item.reason] or 0) + 1
    end
    for _, reason in ipairs({"overlevel", "prerequisite"}) do
        if counts[reason] then
            tip:AddDoubleLine(PassedReason(reason), tostring(counts[reason]), 1, 1, 1, 0.7, 0.71, 0.75)
        end
    end
    tip:AddLine(L["ROUTE_PASSED_HINT"], 0.5, 0.75, 1, true)
end

-- ============================================================================
-- Building
-- ============================================================================

local function TextButton(parent, labelKey, onClick, tooltip)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(BLOCK_BUTTON_HEIGHT)
    button.text = button:CreateFontString(nil, "OVERLAY")
    button.text:SetPoint("CENTER")
    button.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
    button:SetScript("OnEnter", function(self)
        self.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
        if tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tooltip(), 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function(self)
        self.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", onClick)
    button.labelKey = labelKey
    return button
end

local function BuildBlock(parent)
    if Block then
        Block:SetParent(parent)
        return Block
    end

    local block = CreateFrame("Frame", "QuestMasterRouteBlock", parent)
    block:SetHeight(BLOCK_HEADER_HEIGHT)
    QM.UI.GuildBand(block, BLOCK_HEADER_HEIGHT, 0)

    block.divider = block:CreateTexture(nil, "ARTWORK")
    block.divider:SetHeight(1)
    block.divider:SetPoint("TOPLEFT", 2, 0)
    block.divider:SetPoint("TOPRIGHT", -2, 0)
    block.divider:SetColorTexture(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.6)

    block.title = block:CreateFontString(nil, "OVERLAY")
    block.title:SetPoint("TOPLEFT", 6, -3)
    block.title:SetJustifyH("LEFT")
    block.title:SetWordWrap(false)
    block.title:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])

    block.counter = block:CreateFontString(nil, "OVERLAY")
    block.counter:SetPoint("TOPRIGHT", -6, -3)
    block.counter:SetJustifyH("RIGHT")
    block.counter:SetWordWrap(false)
    block.counter:SetTextColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3])

    -- How far through the route this character is. The counter says "12/340",
    -- which is a number you have to read; the bar is the same fact at a
    -- glance, and it is the same two-pixel WHITE8x8 bar the objective rows
    -- above it use, so the block does not introduce a second look.
    block.bar = CreateFrame("StatusBar", nil, block)
    block.bar:SetHeight(BAR_HEIGHT)
    block.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    block.bar:SetStatusBarColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.7)
    block.bar:SetMinMaxValues(0, 1)
    block.bar.bg = block.bar:CreateTexture(nil, "BACKGROUND")
    block.bar.bg:SetAllPoints()
    block.bar.bg:SetColorTexture(0, 0, 0, 0.45)

    block.rows = {}
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Button", nil, block)
        row:SetHeight(BLOCK_ROW_HEIGHT)

        -- The status marker gets its own column, so every row's text starts
        -- at the same x whatever the marker and whatever the font.
        row.current = row:CreateTexture(nil, "BACKGROUND")
        row.current:SetAllPoints()
        QM.UI.SetArt(row.current, "folio_tab")
        row.current:SetAlpha(0.55)
        row.glyph = row:CreateFontString(nil, "OVERLAY")
        row.glyph:SetPoint("LEFT", GLYPH_X, 0)
        row.glyph:SetWidth(TEXT_X - GLYPH_X)
        row.glyph:SetJustifyH("LEFT")

        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetPoint("LEFT", TEXT_X, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)

        row:SetScript("OnClick", function(self)
            if not self.stepIndex then return end
            Engine:GoTo(self.stepIndex)
            Engine:SetWaypointToCurrent()
        end)
        row:SetScript("OnEnter", function(self)
            if not self.entry then return end
            if QM.TrackerFrame and QM.TrackerFrame.combatHidden then return end
            local step = self.entry.step

            GameTooltip:SetOwner(self, QM.UI.TooltipAnchor(self))
            GameTooltip:AddLine(Engine:StepLabel(step), 1, 0.82, 0.27)

            local kindDef = Schema.STEP_KINDS[step.kind]
            if kindDef then
                GameTooltip:AddLine(L[kindDef.labelKey], 0.7, 0.71, 0.75)
            end

            -- Say plainly what the status means. "Unknown" on its own reads
            -- like a bug; the sentence is what makes it a statement.
            if self.entry.status == STATUS.UNKNOWN then
                GameTooltip:AddLine(L["ROUTE_STATUS_UNKNOWN_DESC"], 0.35, 0.65, 0.95, true)
            elseif self.entry.status == STATUS.BLOCKED then
                GameTooltip:AddLine(L["ROUTE_STATUS_BLOCKED_DESC"], 0.95, 0.35, 0.35, true)
            end

            if not Schema.StepAutoDetects(step) then
                GameTooltip:AddLine(L["ROUTE_MANUAL_HINT"], 0.7, 0.71, 0.75, true)
            end

            GameTooltip:AddLine(L["ROUTE_CLICK_WAYPOINT"], 0.5, 0.75, 1)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        block.rows[i] = row
    end

    -- Two quiet one-line notes under the steps: quests the route is done with,
    -- and steps it passed over by itself. Each opens its list in the chat.
    local function NoteRow(onClick, tooltip)
        local row = CreateFrame("Button", nil, block)
        row:SetHeight(BLOCK_ROW_HEIGHT)
        row.text = row:CreateFontString(nil, "OVERLAY")
        row.text:SetPoint("LEFT", TEXT_X, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", onClick)
        row:SetScript("OnEnter", function(self)
            if QM.TrackerFrame and QM.TrackerFrame.combatHidden then return end
            GameTooltip:SetOwner(self, QM.UI.TooltipAnchor(self))
            tooltip(GameTooltip)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:Hide()
        return row
    end
    -- A click shows the list in a window (QM.ShowReport), or in the chat without one
    local function Report(titleKey, fn)
        return function()
            if QM.ShowReport then QM.ShowReport(titleKey, fn, Tracker) else fn(Tracker) end
        end
    end
    block.cleanupRow = NoteRow(Report("ROUTE_REPORT", Tracker.PrintCleanup),
        function(tip) Tracker:CleanupTooltip(tip) end)
    block.passedRow = NoteRow(Report("ROUTE_REPORT", Tracker.PrintSkipped),
        function(tip) Tracker:PassedTooltip(tip) end)

    block.confirmButton = TextButton(block, "ROUTE_CONFIRM", function()
        local step = Engine:ConfirmCurrent()
        if step then
            print(string.format("%s %s", L["MSG_PREFIX"],
                string.format(L["ROUTE_CONFIRMED"], Engine:StepLabel(step))))
        end
    end, function() return L["ROUTE_CONFIRM_DESC"] end)

    block.skipButton = TextButton(block, "ROUTE_SKIP", function()
        local step = Engine:SkipCurrent()
        if step then
            print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                string.format(L["ROUTE_SKIPPED"], Engine:StepLabel(step)), L["ROUTE_UNDO"]))
        end
    end, function() return L["ROUTE_SKIP_DESC"] end)

    block.undoButton = TextButton(block, "ROUTE_UNDO", function()
        local step = Engine:UndoLastDecision()
        if step then
            print(string.format("%s %s", L["MSG_PREFIX"],
                string.format(L["ROUTE_UNDONE"], Engine:StepLabel(step))))
        end
    end, function() return L["ROUTE_UNDO_DESC"] end)

    block.pauseButton = TextButton(block, "ROUTE_PAUSE", function()
        if Engine:IsPaused() then Engine:Resume() else Engine:Pause() end
    end, function()
        return Engine:IsPaused() and L["ROUTE_RESUME_DESC"] or L["ROUTE_PAUSE_DESC"]
    end)

    Block = block
    return block
end

-- ============================================================================
-- Drawing
-- ============================================================================

-- Draw the block at `yOffset` inside the tracker content and report the
-- vertical space used, exactly as the guide block does, so the tracker can
-- size itself without knowing what is in here.
function Tracker:Render(parent, yOffset)
    if not Engine:IsActive() or Settings().showInTracker == false then
        if Block then Block:Hide() end
        return 0
    end

    local block = BuildBlock(parent)
    local font = QM:GetFont()
    local trackerSettings = QM.TrackerSettings and QM:TrackerSettings() or QM.db.profile.tracker
    local size = tonumber(trackerSettings and trackerSettings.fontSize) or 11
    local small = math.max(8, size - 1)

    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", 1, -(yOffset + 4))
    block:SetWidth(parent:GetWidth() - 2)

    local active = Engine.active
    local title = active.route.name or active.routeId

    -- A test run is labelled, because it looks identical to the real thing by
    -- design - it is the real engine - and the one difference that matters is
    -- that nothing it does is being kept.
    if active.preview then
        title = "|cFF59A6F2[" .. L["ROUTE_PREVIEW_SHORT"] .. "]|r " .. title
    end

    -- Synthetic content is marked wherever it is shown. A demo route that
    -- looks like a real one is how a player ends up running into a wall in
    -- Elwynn Forest wondering why the addon is broken.
    if active.package.synthetic then
        title = "|cFFFF8800[" .. L["ROUTE_SYNTHETIC_SHORT"] .. "]|r " .. title
    end
    if active.paused then
        title = title .. " |cFF888888(" .. L["ROUTE_PAUSED"] .. ")|r"
    end

    local blockWidth = block:GetWidth()
    local total = #active.route.steps
    local position = math.min(active.index, total)

    -- Size the counter first, then give the title whatever is left. Sizing
    -- them the other way round meant a long route name in a narrow tracker
    -- ran underneath the counter.
    block.counter:SetFont(font, math.max(8, size - 2), TextFlags())
    block.counter:SetText(string.format("%d/%d", position, total))
    local counterWidth = math.min(block.counter:GetStringWidth() + 10, blockWidth * 0.4)

    block.title:SetFont(font, size, TextFlags())
    block.title:SetText(title)
    block.title:SetWidth(math.max(30, blockWidth - counterWidth - 12))

    -- The progress line, full width under the header.
    block.bar:ClearAllPoints()
    block.bar:SetPoint("TOPLEFT", 6, -(BLOCK_HEADER_HEIGHT - 2))
    block.bar:SetPoint("TOPRIGHT", -6, -(BLOCK_HEADER_HEIGHT - 2))
    block.bar:SetMinMaxValues(0, math.max(1, total))
    block.bar:SetValue(position)
    if Engine:IsFinished() then
        block.bar:SetStatusBarColor(DESIGN.success[1], DESIGN.success[2], DESIGN.success[3], 0.8)
    elseif active.paused then
        block.bar:SetStatusBarColor(DESIGN.textMuted[1], DESIGN.textMuted[2], DESIGN.textMuted[3], 0.7)
    else
        block.bar:SetStatusBarColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.7)
    end
    block.bar:Show()

    local used = BLOCK_HEADER_HEIGHT + BAR_HEIGHT + 2
    local shown = math.min(tonumber(Settings().stepsShown) or 4, MAX_ROWS)
    local upcoming = Engine:UpcomingSteps(shown)

    for i, row in ipairs(block.rows) do
        local entry = upcoming[i]
        if entry then
            local isCurrent = (i == 1)
            local rowFont = isCurrent and size or small

            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 2, -used)
            row:SetPoint("TOPRIGHT", -4, -used)

            local glyph, glyphColour = StatusGlyph(entry.status, isCurrent)
            row.glyph:SetFont(font, rowFont, TextFlags())
            row.glyph:SetText(glyph)
            row.glyph:SetTextColor(glyphColour[1], glyphColour[2], glyphColour[3])
            row.glyph:Show()
            row.current:SetShown(isCurrent)
            if isCurrent and row.stepIndex ~= entry.index and QM.UI.IsAstral() then
                QM.UI.FadeIn(row.current, 0.22, 4)
            end

            row.text:SetFont(font, rowFont, TextFlags())
            row.text:SetText((QM.UI and QM.UI.ToneText or function(t) return t end)(RowText(entry)))
            row.text:SetTextColor(StatusColor(entry.status, isCurrent))
            row.entry, row.stepIndex = entry, entry.index
            row:Show()
            used = used + BLOCK_ROW_HEIGHT
        else
            row.entry, row.stepIndex = nil, nil
            row:Hide()
        end
    end

    if #upcoming == 0 then
        local row = block.rows[1]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 2, -used)
        row:SetPoint("TOPRIGHT", -4, -used)
        row.glyph:Hide()
        row.current:Hide()
        row.text:SetFont(font, small, TextFlags())
        row.text:SetText(Engine:IsFinished() and L["ROUTE_DONE"] or L["ROUTE_NO_STEPS"])
        row.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
        row.entry, row.stepIndex = nil, nil
        row:Show()
        used = used + BLOCK_ROW_HEIGHT
    end

    -- The notes: quests the route is done with (red when one has failed),
    -- steps passed over. Neither takes room when there is nothing to say.
    local function Note(row, text, color)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 2, -used)
        row:SetPoint("TOPRIGHT", -4, -used)
        row.text:SetFont(font, small, TextFlags())
        row.text:SetText(text)
        row.text:SetTextColor(color[1], color[2], color[3])
        row:Show()
        used = used + BLOCK_ROW_HEIGHT
    end

    block.cleanupRow:Hide()
    block.passedRow:Hide()

    if Settings().cleanupHints ~= false and not active.paused then
        local orphans = Engine:OrphanedQuests()
        if #orphans > 0 then
            Note(block.cleanupRow,
                string.format("%s: %d", L["ROUTE_CLEANUP_ROW"], #orphans),
                orphans[1].reason == "failed" and DESIGN.error or DESIGN.textGray)
        end
    end

    local passed = Engine:PassedSteps()
    if #passed > 0 then
        Note(block.passedRow,
            string.format("%s: %d", L["ROUTE_PASSED_ROW"], #passed), DESIGN.textGray)
    end

    -- The buttons that apply. Confirm is only offered on a step that actually
    -- needs confirming, so it is never a button that does nothing.
    local current = Engine:CurrentStep()
    local needsConfirm = current and not Schema.StepAutoDetects(current)

    local buttons = {}
    if needsConfirm and not active.paused then buttons[#buttons + 1] = block.confirmButton end
    if current and not active.paused then buttons[#buttons + 1] = block.skipButton end
    if Engine:HasUndo() then buttons[#buttons + 1] = block.undoButton end
    buttons[#buttons + 1] = block.pauseButton

    for _, button in ipairs({block.confirmButton, block.skipButton, block.undoButton, block.pauseButton}) do
        button:Hide()
    end

    -- The tracker is resizable, and four buttons in a narrow one used to run
    -- their labels into each other. The font steps down and the label is cut
    -- to what actually fits, so the row degrades instead of overlapping. The
    -- tooltip still carries the full wording.
    local width = (blockWidth - 12) / math.max(1, #buttons)
    local buttonFont = width < 52 and math.max(7, small - 1) or small
    local charLimit = math.max(3, math.floor((width - 6) / (buttonFont * 0.55)))

    for i, button in ipairs(buttons) do
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", 6 + (i - 1) * width, -used)
        button:SetWidth(width)
        button.text:SetFont(font, buttonFont, TextFlags())

        local label
        if button == block.pauseButton then
            label = Engine:IsPaused() and L["ROUTE_RESUME"] or L["ROUTE_PAUSE"]
        else
            label = L[button.labelKey]
        end

        if #label > charLimit then
            label = label:sub(1, math.max(1, charLimit - 1)) .. "."
        end

        button.text:SetText(label)
        button:Show()
    end

    used = used + BLOCK_BUTTON_HEIGHT + 2
    block:SetHeight(used)
    block:Show()

    return used + 4
end

-- Chat listing of the route from here on (/qm route list)
-- Everything at once, for the report window: status, the next steps, the
-- passed ones, the quests the route left behind
function Tracker:PrintReport()
    local Engine = Routes.Engine
    if Engine and Engine.PrintStatus then Engine:PrintStatus() end
    Say(" ")
    self:PrintRoute(10)
    Say(" ")
    self:PrintSkipped()
    Say(" ")
    self:PrintCleanup()
end

function Tracker:PrintRoute(count)
    local P = L["MSG_PREFIX"] .. " "

    if not Engine:IsActive() then
        Say(P .. L["ROUTE_NONE_ACTIVE"])
        return
    end

    local active = Engine.active
    Say("|cFFFFD700--- " .. (active.route.name or active.routeId) .. " ---|r")

    if active.package.synthetic then
        Say("|cFFFF8800" .. L["ROUTE_SYNTHETIC_WARNING"] .. "|r")
    end

    for i, entry in ipairs(Engine:UpcomingSteps(count or 10)) do
        local marker = (i == 1) and AccentCode() or "|cFF888888"

        -- StatusGlyph returns the glyph and its colour. Taking both
        -- deliberately: relying on Lua truncating a multi-value call because
        -- it happens not to be the last argument is the kind of thing that
        -- breaks silently the next time an argument is added.
        local glyph, colour = StatusGlyph(entry.status, i == 1)
        local tint = string.format("|cFF%02X%02X%02X",
            math.floor(colour[1] * 255), math.floor(colour[2] * 255), math.floor(colour[3] * 255))

        Say(string.format("  %s%d.|r %s%s|r %s", marker, entry.index,
            tint, glyph, Engine:StepLabel(entry.step)))
    end

    Say(string.format("%s%d/%d", P, math.min(active.index, #active.route.steps), #active.route.steps))
end
