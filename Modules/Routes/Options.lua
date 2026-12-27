--[[
    QuestMaster Routes - Settings tab
    ---------------------------------
    Everything to do with routes lives in the QuestMaster settings panel, as one
    more tab in the sidebar that is already there. There is no second settings
    window, and no widget in here is a new invention: the card, the toggle, the
    slider and the button all come from QM.OptionsUI, the same factory every
    other tab uses. A change to the palette or the spacing reaches this tab
    without anyone touching it.

    The cards, in the order someone needs them:

      Library     what is installed, which route is playing, and whether a
                  newer version of it is available
      Playback    how an active route behaves
      Transfer    paste a package in, copy one out
      Author      the editor, the recorder, and the test packages

    The author card is only drawn when author mode is on, because a customer
    who bought a route has no use for a recorder and every reason not to press
    the buttons on one.

    The import path deliberately has two steps. Pasting text shows what
    importing it would do - what it is, whose it is, what it would replace, and
    exactly which finished steps would survive - and only then is there a button
    that changes anything. Closing the window at any point before that button
    leaves the installation untouched, because the code that could change it has
    not been reached.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema
local Library = Routes.Library
local Progress = Routes.Progress
local Engine = Routes.Engine
local Preview = Routes.Preview
local Transfer = Routes.Transfer
local Editor = Routes.Editor
local Author = Routes.Author
local Codec = Routes.Codec
local TestPackages = Routes.TestPackages

local UI = QM.OptionsUI
local COLORS = UI and UI.COLORS
local FONT_SIZES = UI and UI.FONT_SIZES

local function Settings()
    return (QM.db and QM.db.profile and QM.db.profile.routes) or {}
end

-- ============================================================================
-- Redrawing
-- ============================================================================
-- Deferred by a frame: almost every caller is a button inside the tab, and
-- rebuilding the tab hides and unparents the widget whose click handler is
-- still running. Letting the click finish first costs nothing.

local function RedrawNow()
    if QM.IsSettingsOpen and QM:IsSettingsOpen() then
        QM:SelectTab("routes")
    end
end

local redrawPending = false

local function Redraw()
    if not (C_Timer and C_Timer.After) then RedrawNow() return end
    if redrawPending then return end
    redrawPending = true
    C_Timer.After(0, function()
        redrawPending = false
        RedrawNow()
    end)
end

-- ============================================================================
-- Shared pieces
-- ============================================================================

-- ============================================================================
-- Measuring
-- ============================================================================
-- Card heights used to be guessed, and two of them were wrong: the playback
-- card overflowed its own frame by 4px normally and by 20px during a test
-- run, clipping the bottom slider. Guessing is the problem, so nothing is
-- guessed any more - every widget's height is a named constant taken from
-- Modules\Options.lua, and each card adds up exactly what it is about to draw
-- before it creates itself.

local H = {
    toggle   = 42,   -- CreateToggle:   rowHeight 38 + 4
    slider   = 56,   -- CreateSlider:   rowHeight 52 + 4
    dropdown = 54,   -- CreateDropdown: rowHeight 50 + 4
    button   = 36,   -- CreateButton
    input    = 28,   -- CreateInput
    row      = 32,   -- a ListRow with a sub-line
    rowFlat  = 22,   -- a ListRow without one
    line     = 13,   -- one line of FONT_SIZES.small text, including spacing
    top      = 4,    -- every card's content starts here
    pad      = 6,
}

-- The width a card's content actually has to lay out in.
local function ContentWidth()
    return (UI.CONTENT_WIDTH or 480) - 24 - 16
end

-- How tall a wrapped paragraph will be. Deliberately generous: a card with a
-- little slack at the bottom looks fine, a card whose last control is cut off
-- does not. German runs roughly 20% longer than English, and every string here
-- is translated, so the estimate is made against the longer of the two.
local function MeasureParagraph(text, width)
    width = width or ContentWidth()
    -- FONT_SIZES.small is 10px; ~5.2px per character is conservative for
    -- FRIZQT__ at that size, and conservative is the right direction.
    local perLine = math.max(16, math.floor(width / 5.2))
    local lines = math.max(1, math.ceil(#tostring(text or "") / perLine))
    return lines * H.line + H.pad
end

-- Cutting a string at a byte offset splits multi-byte characters in half. In
-- an addon translated into German, Russian, Chinese, Korean and Portuguese
-- that is not a rare edge case - it is what happens to the first route name
-- with an umlaut in it. Back up to a character boundary before cutting.
--
-- UTF-8 continuation bytes are 10xxxxxx, i.e. 0x80-0xBF.
local function Utf8Safe(text, bytes)
    bytes = math.max(0, math.min(bytes, #text))
    -- Down to zero, not to one: when the very first character is multi-byte
    -- and there is no room for it, the answer is an empty string, not its
    -- lead byte on its own.
    while bytes > 0 do
        local byte = text:byte(bytes + 1)
        if not byte or byte < 0x80 or byte > 0xBF then break end
        bytes = bytes - 1
    end
    return text:sub(1, bytes)
end

local function Truncate(text, limit)
    text = tostring(text or "")
    if #text <= limit then return text end
    return Utf8Safe(text, math.max(1, limit - 1)) .. "…"
end

-- Truncate to a pixel width rather than a character count, so a name in a
-- wide panel is not cut at the same place as one in a narrow panel, and so
-- colour codes (which are characters but not pixels) do not count.
local function TruncateToWidth(text, pixels)
    text = tostring(text or "")
    local visible = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local limit = math.max(4, math.floor(pixels / 5.4))
    if #visible <= limit then return text end
    return Truncate(text, limit)
end

local function Paragraph(parent, y, text, colour)
    local font = parent:CreateFontString(nil, "OVERLAY")
    font:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    font:SetPoint("TOPLEFT", 4, y)
    font:SetWidth((parent.contentWidth or parent:GetWidth()) - 16)
    font:SetJustifyH("LEFT")
    font:SetSpacing(2)
    font:SetText(text)
    colour = colour or COLORS.textGray
    font:SetTextColor(colour[1], colour[2], colour[3])
    return font, y - MeasureParagraph(text)
end

-- A row with a label, a sub-line and up to three small buttons on the right.
local function ListRow(parent, y, label, sublabel, actions)
    local row = CreateFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", 4, y)
    row:SetPoint("TOPRIGHT", -4, y)
    row:SetHeight(sublabel and 30 or 20)

    local buttonWidth = 66
    -- A button may have a width of its own (the small "x" to remove a package)
    local function Width(action) return action.width or buttonWidth end
    local reserved = 4
    for _, action in ipairs(actions) do reserved = reserved + Width(action) + 4 end

    -- The row knows how much space the buttons take, so it is the row that
    -- truncates - not each caller guessing a character count. Two rows with
    -- different numbers of buttons get different amounts of text, which is
    -- the point, and a name can never push a button off the edge.
    local textWidth = (parent.contentWidth or parent:GetWidth() or 456) - reserved - 12

    local title = row:CreateFontString(nil, "OVERLAY")
    title:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    title:SetPoint("TOPLEFT", 4, -2)
    title:SetPoint("TOPRIGHT", -reserved, -2)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(TruncateToWidth(label, textWidth))
    title:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    if sublabel then
        local sub = row:CreateFontString(nil, "OVERLAY")
        sub:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        sub:SetPoint("TOPLEFT", 4, -14)
        sub:SetPoint("TOPRIGHT", -reserved, -14)
        sub:SetJustifyH("LEFT")
        sub:SetWordWrap(false)
        -- The sub-line is a smaller font, so it fits proportionally more.
        sub:SetText(TruncateToWidth(sublabel, textWidth * 1.15))
        sub:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    end

    for i, action in ipairs(actions) do
        local button = CreateFrame("Button", nil, row, "BackdropTemplate")
        button:SetSize(Width(action), 18)
        QM.UI.NineSlice(button, QM.UI.ArtRef("classic_tool"), 6, nil, nil, "BACKGROUND", 2)
        local offset = 0
        for j = i + 1, #actions do offset = offset + Width(actions[j]) + 4 end
        button:SetPoint("TOPRIGHT", -offset, -2)
        button:SetBackdrop(QM:GetBackdrop("card"))
        button:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 1)
        button:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

        button.text = button:CreateFontString(nil, "OVERLAY")
        button.text:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        button.text:SetPoint("CENTER")
        button.text:SetText(action.text)

        local tint = action.danger and COLORS.error or COLORS.textWhite
        button.text:SetTextColor(tint[1], tint[2], tint[3])

        button:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
            if action.tooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(action.tooltip, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        button:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
            GameTooltip:Hide()
        end)
        button:SetScript("OnClick", action.onClick)
        if QM.UI.IsAstral() then
            local band = QM.UI.FolioBand(button, action.danger and "book_tab" or "track_chapter", 0, nil, 6)
            button.text:SetTextColor(1, action.danger and 0.79 or 0.91, action.danger and 0.65 or 0.56)
            band:SetColor(0.88, 0.88, 0.88, 1)
            button:HookScript("OnEnter", function() band:SetColor(1, 1, 1, 1) end)
            button:HookScript("OnLeave", function() band:SetColor(0.88, 0.88, 0.88, 1) end)
        end
    end

    return y - (sublabel and 32 or 22)
end

-- ============================================================================
-- Removing an imported package
-- ============================================================================
-- There was no way to get rid of an imported package. A bundled one cannot
-- go (it comes back from the addon folder at the next login); an imported
-- one can, after a question. Its saved progress stays, in case it is
-- imported again. Found missing by SushiCode (QuestMasterCompanion).

local REMOVE_POPUP = "QUESTMASTER_REMOVE_ROUTE_PACKAGE"

function Routes.RemovePackage(packageId)
    local Library, Engine = Routes.Library, Routes.Engine
    if not (Library and Library.Remove) or (Library.IsBuiltin and Library:IsBuiltin(packageId)) then return false end
    local pkg = Library.Get and Library:Get(packageId)
    local name = (pkg and pkg.name ~= "" and pkg.name) or tostring(packageId)
    -- Playing it: stopped first
    if Engine and Engine.active and Engine.active.packageId == packageId and Engine.Stop then Engine:Stop() end
    local ok, why = Library:Remove(packageId)
    if ok then
        print(string.format("%s " .. L["ROUTE_REMOVED"], L["MSG_PREFIX"], name))
    else
        print(string.format("%s " .. L["ROUTE_REMOVE_FAILED"], L["MSG_PREFIX"], name, tostring(why)))
    end
    return ok
end

local function ConfirmRemove(packageId, name, routeCount)
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        return Routes.RemovePackage(packageId)
    end
    if not StaticPopupDialogs[REMOVE_POPUP] then
        StaticPopupDialogs[REMOVE_POPUP] = {
            text = L["ROUTE_REMOVE_CONFIRM"],
            button1 = L["ROUTE_REMOVE_BUTTON"],
            button2 = CANCEL or "Cancel",
            OnAccept = function(_, data)
                if data and data.packageId then Routes.RemovePackage(data.packageId) end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    local label = tostring(name or packageId)
    if routeCount and routeCount > 1 then label = label .. " (" .. routeCount .. ")" end
    StaticPopup_Show(REMOVE_POPUP, label, nil, {packageId = packageId})
end

-- ============================================================================
-- The transfer window: one window for import and export
-- ============================================================================
-- Export fills it and selects everything, so Ctrl+C is all that is left.
-- Import starts empty and reports what it found - and what accepting it would
-- do - before there is anything to press that changes the installation.

local TransferWindow = nil

local function BuildTransferWindow()
    if TransferWindow then return TransferWindow end

    local frame = CreateFrame("Frame", "QuestMasterRouteTransfer", UIParent, "BackdropTemplate")
    frame:SetSize(600, 460)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop(QM:GetBackdrop("panel"))
    frame.qmTrim = QM.UI.NineSlice(frame, QM.UI.ArtRef("track_frame"), 18, nil, nil, "BORDER", 4)
    frame.leather = QM.UI.NineSlice(frame, QM.UI.ArtRef("classic_hide"), 16, nil, nil, "BACKGROUND", 2)
    frame:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0.98)
    frame:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(QM:GetHeaderFont(), FONT_SIZES.title, "")
    QM.UI.GuildBand(frame, 27, 4)
    QM.UI.GuildBadge(frame, "guild_satchel", 25, 10, 5)
    frame.title:SetPoint("TOPLEFT", 41, -11)
    frame.title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    frame.hint = frame:CreateFontString(nil, "OVERLAY")
    frame.hint:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    frame.hint:SetPoint("TOPLEFT", 14, -32)
    frame.hint:SetPoint("TOPRIGHT", -14, -32)
    frame.hint:SetJustifyH("LEFT")
    frame.hint:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local scroll = QM.UI.ScrollFrame(frame, "QuestMasterRouteTransferScroll")
    scroll:SetPoint("TOPLEFT", 14, -52)
    scroll:SetPoint("TOPRIGHT", -32, -52)
    scroll:SetHeight(170)
    scroll.field = QM.UI.NineSlice(scroll, QM.UI.ArtRef("book_field"), 9, nil, nil, "BACKGROUND", 1)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(QM:GetFont(), 12, "")
    edit:SetWidth(540)
    -- Comfortably above the codec's own byte limit, which is the real bound.
    edit:SetMaxLetters(0)
    edit:SetTextInsets(8, 8, 6, 6)
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    scroll:SetScrollChild(edit)
    frame.edit = edit

    -- The preview panel. Everything Inspect worked out, before anything is
    -- written. Its own scroll frame, because an update to a package with
    -- several routes has more to say than fits.
    local previewScroll = QM.UI.ScrollFrame(frame, "QuestMasterRouteTransferPreview")
    previewScroll:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -10)
    previewScroll:SetPoint("BOTTOMRIGHT", -32, 80)

    local previewBody = CreateFrame("Frame", nil, previewScroll)
    previewBody:SetSize(540, 10)
    previewScroll:SetScrollChild(previewBody)
    frame.previewBody = previewBody
    frame.previewScroll = previewScroll

    frame.previewText = previewBody:CreateFontString(nil, "OVERLAY")
    frame.previewText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    frame.previewText:SetPoint("TOPLEFT", 2, -2)
    frame.previewText:SetWidth(530)
    frame.previewText:SetJustifyH("LEFT")
    frame.previewText:SetJustifyV("TOP")
    frame.previewText:SetSpacing(2)

    local function Button(label, x, onClick)
        local button = CreateFrame("Button", nil, frame, "BackdropTemplate")
        button:SetSize(120, 24)
        button:SetPoint("BOTTOMLEFT", x, 16)
        button:SetBackdrop(QM:GetBackdrop("card"))
        button:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 1)
        button:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        button.text = button:CreateFontString(nil, "OVERLAY")
        button.text:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        button.text:SetPoint("CENTER")
        button.text:SetText(label)
        button.text:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        button:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
        end)
        button:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end)
        button:SetScript("OnClick", onClick)
        button.plate = QM.UI.NineSlice(button, QM.UI.ArtRef("book_button"), 8, nil, nil, "BORDER", 2)
        button:HookScript("OnEnter", function() QM.UI.ClassicGleam(button) end)
        return button
    end

    frame.checkButton = Button(L["ROUTE_IMPORT_CHECK"], 14, function()
        if frame.onCheck then frame.onCheck(frame) end
    end)
    frame.confirmButton = Button(L["ROUTE_IMPORT_CONFIRM"], 142, function()
        if frame.onConfirm then frame.onConfirm(frame) end
    end)

    -- Carry-progress choice. Only shown when there is progress to carry.
    frame.carryButton = Button("", 270, function()
        frame.carry = not frame.carry
        frame.carryButton.text:SetText((frame.carry and "[x] " or "[ ] ") .. L["ROUTE_IMPORT_CARRY"])
    end)
    frame.carryButton:SetWidth(180)

    frame.closeButton = Button(L["CLOSE"], 460, function() frame:Hide() end)

    -- Bigger or smaller: the text box and the report take the width, the
    -- text box a share of the height (2.30.0)
    local function Lay(f, w, h)
        w, h = w or 600, h or 460
        edit:SetWidth(math.max(200, w - 60))
        previewBody:SetWidth(math.max(200, w - 60))
        f.previewText:SetWidth(math.max(190, w - 70))
        scroll:SetHeight(math.max(120, math.floor((h - 460) * 0.5 + 170)))
    end
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(frame, {key = "routeTransfer", minW = 600, minH = 460, onSize = Lay})
        Lay(frame, frame:GetWidth(), frame:GetHeight())
    end

    TransferWindow = frame
    return frame
end

local function ShowTransferWindow(opts)
    local frame = BuildTransferWindow()

    frame.title:SetText(opts.title or "")
    frame.hint:SetText(opts.hint or "")
    -- Every "|" doubled: the box would read "|n", "|r", "|h" as codes and a
    -- copy would take what it shows (Codec.ForEditBox). Import reads both forms.
    frame.edit:SetText(Codec.ForEditBox(opts.text or ""))
    frame.previewText:SetText("")
    frame.previewBody:SetHeight(10)
    frame.report = nil
    frame.carry = true

    frame.onCheck = opts.onCheck
    frame.onConfirm = opts.onConfirm

    if opts.onCheck then frame.checkButton:Show() else frame.checkButton:Hide() end
    -- Nothing to confirm until something has been checked.
    frame.confirmButton:Hide()
    frame.carryButton:Hide()

    frame:Show()
    if QM.UI.IsAstral() then QM.UI.FadeIn(frame, 0.16, 5) end
    frame.edit:SetFocus()
    if opts.selectAll then frame.edit:HighlightText() end

    return frame
end

-- Exposed, because the editor window exports through the same window.
Routes.ShowTransferWindow = ShowTransferWindow

-- Turn an inspection into the text the preview panel shows.
local function DescribeReport(report)
    local lines = {}

    local function Add(format, ...)
        if select("#", ...) > 0 then
            lines[#lines + 1] = string.format(format, ...)
        else
            lines[#lines + 1] = format
        end
    end

    if not report.ok then
        Add("|cFFF25959%s|r", L["ROUTE_IMPORT_FAILED"])
        for i = 1, math.min(#(report.errors or {}), 6) do
            Add("  • %s", report.errors[i])
        end
        return table.concat(lines, "\n")
    end

    local summary = report.summary

    Add(AccentCode() .. "%s|r", Truncate(summary.name, 60))
    if summary.synthetic then
        Add("|cFFFF8800[%s] %s|r", L["ROUTE_SYNTHETIC_SHORT"], L["ROUTE_SYNTHETIC_WARNING"])
    end

    Add("%s: %s      %s: %d      %s: %s",
        "Author", Truncate(summary.author or "?", 28),
        L["ROUTE_VERSION"], summary.contentVersion,
        "Language", tostring(summary.language or "?"))

    Add("%d %s, %d %s (%d %s)",
        summary.routes, L["ROUTE_ROUTES"], summary.steps, L["ROUTE_STEPS"],
        summary.manualSteps, L["ROUTE_MANUAL_STEPS"])

    if summary.productId or summary.origin then
        Add("|cFF888888%s  %s|r",
            summary.productId and ("product: " .. summary.productId) or "",
            summary.origin and ("origin: " .. Truncate(summary.origin, 40)) or "")
    end

    Add(" ")

    -- What this would do.
    local OUT = Transfer.OUTCOME
    if report.outcome == OUT.NEW then
        Add("|cFF55DD55%s|r", L["ROUTE_IMPORT_NEW"])
    elseif report.outcome == OUT.SAME then
        Add("|cFF888888%s|r", L["ROUTE_IMPORT_ALREADY"])
    elseif report.outcome == OUT.UPDATE then
        Add("|cFF55DD55" .. L["ROUTE_IMPORT_UPDATE"] .. "|r",
            summary.contentVersion, report.installedVersion)
    elseif report.outcome == OUT.DOWNGRADE then
        Add("|cFFFFAA00" .. L["ROUTE_IMPORT_DOWNGRADE"] .. "|r",
            summary.contentVersion, report.installedVersion)
    elseif report.outcome == OUT.REPLACE then
        Add("|cFFFFAA00" .. L["ROUTE_IMPORT_REPLACE"] .. "|r", summary.contentVersion)
    end

    if report.activeRoute then
        Add("|cFF59A6F2" .. L["ROUTE_IMPORT_ACTIVE_PIN"] .. "|r", report.activeRoute.contentVersion)
    end

    -- What it would cost, per route, computed rather than guessed.
    if #report.affected > 0 then
        Add(" ")
        for _, affected in ipairs(report.affected) do
            Add(L["ROUTE_IMPORT_PLAN"], Truncate(affected.name or affected.routeId, 30),
                affected.carried, affected.conflicts)
            for i = 1, math.min(#affected.plan.conflicts, 4) do
                local conflict = affected.plan.conflicts[i]
                Add("    |cFFFFAA00%s: %s|r", conflict.stepId, conflict.reason)
            end
            if #affected.plan.conflicts > 4 then
                Add("    |cFF888888+%d more|r", #affected.plan.conflicts - 4)
            end
        end
    end

    if #(report.warnings or {}) > 0 then
        Add(" ")
        for i = 1, math.min(#report.warnings, 5) do
            Add("|cFFFFAA00• %s|r", report.warnings[i])
        end
    end

    return table.concat(lines, "\n")
end

local function OpenImportWindow(prefill)
    local frame = ShowTransferWindow({
        title = L["ROUTE_IMPORT"],
        hint = L["ROUTE_IMPORT_HINT"],
        text = prefill or "",

        -- Inspecting writes nothing. This is the whole point of the split.
        onCheck = function(self)
            local report = Transfer:Inspect(self.edit:GetText())
            self.report = report

            self.previewText:SetText(DescribeReport(report))
            self.previewBody:SetHeight(math.max(10, self.previewText:GetStringHeight() + 12))
            self.previewScroll:SetVerticalScroll(0)

            if report.ok and report.outcome ~= Transfer.OUTCOME.SAME then
                self.confirmButton:Show()
            else
                self.confirmButton:Hide()
            end

            -- The carry choice only exists when there is progress to carry.
            local hasProgress = report.affected and #report.affected > 0
            if hasProgress then
                self.carry = true
                self.carryButton.text:SetText("[x] " .. L["ROUTE_IMPORT_CARRY"])
                self.carryButton:Show()
            else
                self.carryButton:Hide()
            end
        end,

        onConfirm = function(self)
            if not self.report then return end

            local ok, message, details = Transfer:Commit(self.report, {migrate = self.carry})
            if not ok then
                self.previewText:SetText("|cFFF25959" .. tostring(message) .. "|r")
                return
            end

            local lines = {"|cFF55DD55" .. tostring(message) .. "|r"}
            if details and details.carried and details.carried > 0 then
                lines[#lines + 1] = string.format("%d step(s) carried over, %d dropped.",
                    details.carried, details.conflicts or 0)
            end
            if details and details.activeStaysOn then
                lines[#lines + 1] = string.format(L["ROUTE_IMPORT_ACTIVE_PIN"], details.activeStaysOn)
            end

            self.previewText:SetText(table.concat(lines, "\n"))
            self.previewBody:SetHeight(math.max(10, self.previewText:GetStringHeight() + 12))
            self.confirmButton:Hide()
            self.carryButton:Hide()
            Redraw()
        end,
    })

    frame.previewText:SetText(L["ROUTE_IMPORT_WAITING"])
    frame.previewText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    return frame
end

-- 2.95.0: the same windows for the journey (Settings > Advanced, Modules\Routes\Journey.lua)
Routes.OpenImportWindow = function(prefill) return OpenImportWindow(prefill) end
Routes.ShowExportText = function(title, hint, text)
    return ShowTransferWindow({title = title, hint = hint, text = text, selectAll = true})
end

-- ============================================================================
-- Library card
-- ============================================================================

local function LibraryCard(content, y)
    local entries = Library:AllRoutes()
    local listed = math.min(#entries, 10)

    local height = H.top
        + MeasureParagraph(L["ROUTE_LIBRARY_EXPLAIN"])
        + (#entries == 0 and MeasureParagraph(L["ROUTE_LIBRARY_EMPTY"]) or 0)
        + listed * H.row
        + (#entries > listed and H.line or 0)
        + H.pad

    local card
    card, y = UI.Card(content, y, L["ROUTE_LIBRARY"], "Interface\\Icons\\INV_Misc_Book_11", height)
    local cy = -H.top

    _, cy = Paragraph(card.content, cy, L["ROUTE_LIBRARY_EXPLAIN"])

    if #entries == 0 then
        _, cy = Paragraph(card.content, cy, L["ROUTE_LIBRARY_EMPTY"], COLORS.textMuted)
    end

    local active = Engine.active
    local activePackageId = active and not active.preview and active.packageId
    local activeRouteId = active and not active.preview and active.routeId

    for i = 1, listed do
        local entry = entries[i]
        local route = entry.route
        local isActive = (entry.packageId == activePackageId and entry.routeId == activeRouteId)

        local label = route.name or route.routeId
        if entry.package.synthetic then
            label = "|cFFFF8800[" .. L["ROUTE_SYNTHETIC_SHORT"] .. "]|r " .. label
        end
        if isActive then
            label = AccentCode() .. "> |r" .. label
        end

        -- The version the player is actually on, which after an update is not
        -- necessarily the one in the library.
        local playingVersion = isActive and active.contentVersion or nil
        local currentVersion = entry.package.contentVersion

        local summary = Progress:Summary(entry.packageId, entry.routeId,
            playingVersion or currentVersion, #route.steps)

        local parts = {}
        if route.levelMin and route.levelMax then
            parts[#parts + 1] = string.format("%d-%d", route.levelMin, route.levelMax)
        end
        if route.faction then parts[#parts + 1] = route.faction end
        parts[#parts + 1] = string.format("%d %s", #route.steps, L["ROUTE_STEPS"])
        parts[#parts + 1] = "v" .. tostring(playingVersion or currentVersion)
        if summary.started then
            parts[#parts + 1] = string.format(L["ROUTE_PROGRESS_SHORT"],
                math.min(summary.index, #route.steps), #route.steps)
        end
        parts[#parts + 1] = Truncate(entry.package.author or entry.package.publisher or "?", 20)

        local fit, fitReason = Schema.ClientFit(entry.package)
        if not fit then
            parts[#parts + 1] = "|cFFF25959" .. Truncate(tostring(fitReason), 40) .. "|r"
        end

        -- A newer installed version than the one being played.
        local newer = playingVersion and Transfer:UpdateAvailable(entry.packageId, playingVersion)
        if newer then
            parts[#parts + 1] = "|cFF55DD55" .. string.format(L["ROUTE_UPDATE_AVAILABLE"], newer) .. "|r"
        end

        local actions = {}

        if isActive then
            actions[#actions + 1] = {
                text = L["ROUTE_STOP"],
                tooltip = L["ROUTE_STOP_DESC"],
                onClick = function() Engine:Stop(); Redraw() end,
            }
        else
            actions[#actions + 1] = {
                text = summary.started and L["ROUTE_CONTINUE"] or L["ROUTE_START"],
                tooltip = L["ROUTE_START_DESC"],
                onClick = function()
                    local ok, err = Engine:Start(entry.packageId, entry.routeId)
                    if not ok then print(L["MSG_PREFIX"] .. " " .. tostring(err)) end
                    Redraw()
                end,
            }
        end

        -- Switching to a newer version is its own decision, offered where the
        -- route is, and only when there is one to switch to.
        if newer then
            actions[#actions + 1] = {
                text = "v" .. newer,
                tooltip = string.format(L["ROUTE_SWITCH_DESC"]),
                onClick = function()
                    local plan = Transfer:PlanSwitch(entry.packageId, entry.routeId,
                        playingVersion, newer)
                    Transfer:Switch(entry.packageId, entry.routeId, playingVersion, newer, true)
                    if plan then
                        print(string.format("%s " .. L["ROUTE_IMPORT_PLAN"], L["MSG_PREFIX"],
                            route.name or entry.routeId, #plan.carried, #plan.conflicts))
                    end
                    Redraw()
                end,
            }
        else
            actions[#actions + 1] = {
                text = L["ROUTE_PREVIEW"],
                tooltip = L["ROUTE_PREVIEW_DESC"],
                onClick = function()
                    local ok, err = Preview:Start(entry.packageId, entry.routeId)
                    if not ok then print(L["MSG_PREFIX"] .. " " .. tostring(err)) end
                    Redraw()
                end,
            }
        end

        actions[#actions + 1] = {
            text = L["ROUTE_RESET"],
            danger = true,
            tooltip = L["ROUTE_RESET_DESC"],
            onClick = function()
                Progress:Reset(entry.packageId, entry.routeId, playingVersion or currentVersion)
                if isActive then Engine:ResetProgress() end
                Redraw()
            end,
        }

        -- An imported package can be removed (a bundled one cannot)
        if not entry.builtin then
            actions[#actions + 1] = {
                text = "x",
                width = 22,
                danger = true,
                tooltip = L["ROUTE_REMOVE_DESC"],
                onClick = function()
                    ConfirmRemove(entry.packageId, entry.package.name, #(entry.package.routes or {}))
                end,
            }
        end

        cy = ListRow(card.content, cy, label, table.concat(parts, "  |cFF555555·|r  "), actions)
    end

    if #entries > listed then
        Paragraph(card.content, cy, string.format("+%d", #entries - listed), COLORS.textMuted)
    end

    return y
end

-- ============================================================================
-- Playback card
-- ============================================================================

local function PlaybackCard(content, y)
    local previewing = Preview:IsActive()

    -- Add up exactly what is about to be drawn.
    local height = H.top
        + MeasureParagraph(L["ROUTE_PLAYBACK_EXPLAIN"])
        + (previewing and (MeasureParagraph(L["ROUTE_PREVIEW_ACTIVE"]) + H.button) or 0)
        + H.toggle * 3
        + H.slider * 2
        + H.button
        + H.pad

    local card
    card, y = UI.Card(content, y, L["ROUTE_PLAYBACK"],
        "Interface\\Icons\\Ability_Hunter_Pathfinding", height)
    local cy = -H.top

    _, cy = Paragraph(card.content, cy, L["ROUTE_PLAYBACK_EXPLAIN"])

    -- A test run is loud about being one, and endable from here.
    if previewing then
        _, cy = Paragraph(card.content, cy, L["ROUTE_PREVIEW_ACTIVE"], COLORS.blue)
        cy = UI.Button(card.content, cy, L["ROUTE_PREVIEW_STOP"], function()
            if Routes.Studio then Routes.Studio:StopPreview() else Preview:Stop() end
            Redraw()
        end)
    end

    cy = UI.Toggle(card.content, cy, L["ROUTE_SHOW_IN_TRACKER"], L["ROUTE_SHOW_IN_TRACKER_DESC"],
        function() return Settings().showInTracker ~= false end,
        function(v)
            Settings().showInTracker = v
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)

    cy = UI.Toggle(card.content, cy, L["ROUTE_AUTO_WAYPOINT"], L["ROUTE_AUTO_WAYPOINT_DESC"],
        function() return Settings().autoWaypoint ~= false end,
        function(v)
            Settings().autoWaypoint = v
            if v and Engine:IsActive() then Engine:SetWaypointToCurrent(true) end
        end)

    -- RestedXP's "announce step completion" (Engine:AnnounceSteps)
    cy = UI.Toggle(card.content, cy, L["ROUTE_ANNOUNCE_STEPS"], L["ROUTE_ANNOUNCE_STEPS_DESC"],
        function() return Settings().announceSteps == true end,
        function(v) Settings().announceSteps = v end)

    cy = UI.Slider(card.content, cy, L["ROUTE_STEPS_SHOWN"], 1, 6, 1,
        function() return Settings().stepsShown or 4 end,
        function(v)
            Settings().stepsShown = v
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)

    cy = UI.Slider(card.content, cy, L["ROUTE_ARRIVE_DISTANCE"], 5, 100, 5,
        function() return Settings().arriveDistance or 20 end,
        function(v) Settings().arriveDistance = v end,
        function(v) return string.format("%d %s", v, L["YARDS"]) end)

    -- What is loaded and playing, the next steps, the passed ones, and which
    -- questions this client can answer: in a window (were /qm route, list,
    -- skipped, cleanup)
    cy = UI.Button(card.content, cy, L["ROUTE_REPORT"], function()
        if QM.ShowReport then QM.ShowReport("ROUTE_REPORT", Routes.Tracker.PrintReport, Routes.Tracker) end
    end, L["ROUTE_REPORT_DESC"])

    return y
end

-- ============================================================================
-- Transfer card
-- ============================================================================

local function TransferCard(content, y)
    local height = H.top
        + MeasureParagraph(L["ROUTE_TRANSFER_EXPLAIN"])
        + H.button * 2
        + H.pad

    local card
    card, y = UI.Card(content, y, L["ROUTE_TRANSFER"], "Interface\\Icons\\INV_Letter_15", height)
    local cy = -H.top

    _, cy = Paragraph(card.content, cy, L["ROUTE_TRANSFER_EXPLAIN"])

    cy = UI.Button(card.content, cy, L["ROUTE_IMPORT"], function()
        OpenImportWindow()
    end)

    cy = UI.Button(card.content, cy, L["ROUTE_EXPORT"], function()
        local active = Engine.active
        local packageId = active and active.packageId
        if not packageId then
            print(L["MSG_PREFIX"] .. " " .. L["ROUTE_EXPORT_NEEDS_ACTIVE"])
            return
        end

        local text, err = Transfer:Export(packageId, active.contentVersion)
        if not text then
            print(L["MSG_PREFIX"] .. " " .. tostring(err))
            return
        end

        ShowTransferWindow({
            title = L["ROUTE_EXPORT"],
            hint = L["ROUTE_EXPORT_HINT"],
            text = text,
            selectAll = true,
        })
    end)

    return y
end

-- ============================================================================
-- Author card
-- ============================================================================

local function AuthorCard(content, y)
    local drafts = Author:AllDrafts()
    local listed = math.min(#drafts, 6)
    local recording = Author.recording and Author.current

    local height = H.top
        + MeasureParagraph(L["ROUTE_AUTHOR_EXPLAIN"])
        + H.button
        + (#drafts == 0 and MeasureParagraph(L["ROUTE_AUTHOR_NO_DRAFTS"]) or 0)
        + listed * H.row
        + (recording and (H.pad + MeasureParagraph(L["ROUTE_REC_ACTIVE"]) + H.button) or 0)
        + H.pad

    local card
    card, y = UI.Card(content, y, L["ROUTE_AUTHOR"], "Interface\\Icons\\INV_Misc_Note_04", height)
    local cy = -H.top

    _, cy = Paragraph(card.content, cy, L["ROUTE_AUTHOR_EXPLAIN"])

    -- The Route Studio (Modules\Routes\Studio.lua), the route editor
    cy = UI.Button(card.content, cy, L["STUDIO_TITLE"], function()
        if Routes.Studio then Routes.Studio:Toggle() end
    end, L["STUDIO_DESC"])

    if #drafts == 0 then
        _, cy = Paragraph(card.content, cy, L["ROUTE_AUTHOR_NO_DRAFTS"], COLORS.textMuted)
    end

    for i = 1, listed do
        local draft = drafts[i]
        local route = draft.routes[1]
        local routeId = route and route.routeId
        local recording = routeId and Author:IsRecording(draft.packageId, routeId)

        local label = draft.name or draft.packageId
        if recording then label = "|cFFFF4444●|r " .. label end

        local steps = 0
        for _, r in ipairs(draft.routes) do steps = steps + #r.steps end

        local problems = 0
        for _, r in ipairs(draft.routes) do
            local _, count = Editor:ValidateRoute(draft.packageId, r.routeId)
            problems = problems + count
        end

        local sub = string.format("%s  |cFF555555·|r  v%d  |cFF555555·|r  %d %s",
            Truncate(draft.packageId, 24), draft.contentVersion or 1, steps, L["ROUTE_STEPS"])
        if problems > 0 then
            sub = sub .. "  |cFF555555·|r  |cFFF25959" ..
                string.format(L["ROUTE_STEP_INVALID"], problems) .. "|r"
        end

        local actions = {
            {
                text = L["ROUTE_EDIT"],
                tooltip = L["STUDIO_DESC"],
                onClick = function()
                    if Routes.Studio then Routes.Studio:Show(draft.packageId) end
                end,
            },
        }

        if routeId then
            actions[#actions + 1] = {
                text = recording and L["ROUTE_REC_STOP"] or L["ROUTE_REC_START"],
                tooltip = L["ROUTE_REC_DESC"],
                onClick = function()
                    if recording then
                        Author:StopRecording()
                    else
                        Author:StartRecording(draft.packageId, routeId)
                    end
                    Redraw()
                end,
            }
        end

        actions[#actions + 1] = {
            text = L["ROUTE_EXPORT"],
            tooltip = L["ROUTE_EXPORT_DESC"],
            onClick = function()
                local text = Author:Export(draft.packageId)
                if not text then
                    print(L["MSG_PREFIX"] .. " " .. L["ROUTE_EXPORT_FAILED"])
                    return
                end
                ShowTransferWindow({
                    title = L["ROUTE_EXPORT"],
                    hint = L["ROUTE_EXPORT_HINT"],
                    text = text,
                    selectAll = true,
                })
            end,
        }

        cy = ListRow(card.content, cy, label, sub, actions)
    end

    -- Recording controls, only while something is being recorded.
    if Author.recording and Author.current then
        cy = cy - 6
        Paragraph(card.content, cy, L["ROUTE_REC_ACTIVE"], COLORS.gold)
        cy = cy - 22

        cy = UI.Button(card.content, cy, L["ROUTE_REC_HERE"], function()
            local step, err = Author:RecordHere()
            if step then
                print(string.format("%s %s", L["MSG_PREFIX"],
                    string.format(L["ROUTE_REC_ADDED"], step.stepId, step.kind)))
                Redraw()
            else
                print(L["MSG_PREFIX"] .. " " .. tostring(err))
            end
        end)
    end

    return y
end

-- ============================================================================
-- Test packages card
-- ============================================================================
-- The import path is only proved by importing. These load a marked synthetic
-- package into the import window - they do not install anything themselves,
-- so what gets exercised is decode, inspect, preview and commit, exactly as a
-- customer's paste would be.

local function TestPackagesCard(content, y)
    if not TestPackages then return y end

    local height = H.top
        + MeasureParagraph(L["ROUTE_TEST_PACKAGES_DESC"])
        + #TestPackages.list * H.button
        + H.pad

    local card
    card, y = UI.Card(content, y, L["ROUTE_TEST_PACKAGES"], "Interface\\Icons\\INV_Misc_Gear_02", height)
    local cy = -H.top

    _, cy = Paragraph(card.content, cy, L["ROUTE_TEST_PACKAGES_DESC"])

    for _, entry in ipairs(TestPackages.list) do
        cy = UI.Button(card.content, cy, string.format(L["ROUTE_LOAD_TEST"], entry.key), function()
            OpenImportWindow(entry.text)
        end)
    end

    return y
end

-- ============================================================================
-- The tab
-- ============================================================================

-- How this character is played. Routes can mark steps for group players,
-- hardcore characters or self-found play; a step for another playstyle is
-- passed over (when the author made it optional) or routed around.
local function PlaystyleCard(content, y)
    local function Style()
        QM.db.char.playstyle = QM.db.char.playstyle or {group = true, hardcore = "auto", selfFound = false}
        return QM.db.char.playstyle
    end
    local function Changed()
        -- Steps gated on the playstyle answer differently now
        local Engine = QM.Routes and QM.Routes.Engine
        if Engine and Engine.OnWorldChanged then Engine:OnWorldChanged() end
    end

    local card
    card, y = UI.Card(content, y, L["PLAYSTYLE"], "Interface\\Icons\\INV_Misc_GroupNeedMore",
        H.top + 2 * H.toggle + H.dropdown + H.pad)
    local cy = -H.top
    cy = UI.Toggle(card.content, cy, L["PLAYSTYLE_GROUP"], L["PLAYSTYLE_GROUP_DESC"],
        function() return Style().group ~= false end,
        function(v) Style().group = v; Changed() end)
    cy = UI.Toggle(card.content, cy, L["PLAYSTYLE_SELFFOUND"], L["PLAYSTYLE_SELFFOUND_DESC"],
        function() return Style().selfFound == true end,
        function(v) Style().selfFound = v; Changed() end)
    cy = UI.Dropdown(card.content, cy, L["PLAYSTYLE_HARDCORE"], {
            {value = "auto", text = L["PLAYSTYLE_HARDCORE_AUTO"]},
            {value = "yes", text = L["YES"]},
            {value = "no", text = L["NO"]},
        },
        function()
            local h = Style().hardcore
            if h == true then return "yes" elseif h == false then return "no" end
            return "auto"
        end,
        function(v)
            if v == "yes" then Style().hardcore = true
            elseif v == "no" then Style().hardcore = false
            else Style().hardcore = "auto" end
            Changed()
        end)
    return y
end

-- What the engine may pass over on its own, and the note about quests the
-- route is done with. Both skips are off until chosen: a step a player did
-- not decide to leave out is not left out.
local function PassOverCard(content, y)
    local function Changed()
        -- The answers of every step in view depend on these now
        local Engine = QM.Routes and QM.Routes.Engine
        if Engine and Engine.OnWorldChanged then Engine:OnWorldChanged() end
    end

    -- What was passed over and what the route is done with are listed here,
    -- built when the tab opens: they are not only a chat command
    local Tracker = QM.Routes and QM.Routes.Tracker
    local passed = Tracker and Tracker:PassedLines() or {}
    local orphans = Tracker and Tracker:CleanupLines() or {}
    local LIST_MAX = 8
    local function Shown(list) return math.max(1, math.min(#list, LIST_MAX)) + (#list > LIST_MAX and 1 or 0) end
    local listLines = 2 + Shown(passed) + Shown(orphans)

    local card
    card, y = UI.Card(content, y, L["ROUTE_PASSOVER"], "Interface\\Icons\\Ability_Rogue_Sprint",
        H.top + 3 * H.toggle + listLines * (H.line + H.pad) + H.pad)
    local cy = -H.top
    cy = UI.Toggle(card.content, cy, L["ROUTE_SKIP_OVERLEVELED"], L["ROUTE_SKIP_OVERLEVELED_DESC"],
        function() return Settings().skipOverleveled == true end,
        function(v) Settings().skipOverleveled = v; Changed() end)
    cy = UI.Toggle(card.content, cy, L["ROUTE_SKIP_PREREQ"], L["ROUTE_SKIP_PREREQ_DESC"],
        function() return Settings().skipMissingPrereq == true end,
        function(v) Settings().skipMissingPrereq = v; Changed() end)
    cy = UI.Toggle(card.content, cy, L["ROUTE_CLEANUP_HINTS"], L["ROUTE_CLEANUP_HINTS_DESC"],
        function() return Settings().cleanupHints ~= false end,
        function(v)
            Settings().cleanupHints = v
            if QM.UpdateTracker then QM:UpdateTracker() end
        end)

    local function List(head, list, none)
        local _
        _, cy = Paragraph(card.content, cy, head, COLORS.textWhite)
        if #list == 0 then
            _, cy = Paragraph(card.content, cy, none, COLORS.textMuted)
            return
        end
        for i = 1, math.min(#list, LIST_MAX) do
            _, cy = Paragraph(card.content, cy, list[i], COLORS.textGray)
        end
        if #list > LIST_MAX then
            _, cy = Paragraph(card.content, cy, string.format("+ %d", #list - LIST_MAX), COLORS.textMuted)
        end
    end
    local none = Engine and Engine:IsActive()
    List(L["ROUTE_PASSED_HEAD"], passed, none and L["ROUTE_PASSED_NONE"] or L["ROUTE_NONE_ACTIVE"])
    List(L["ROUTE_CLEANUP_HEAD"], orphans, none and L["ROUTE_CLEANUP_NONE"] or L["ROUTE_NONE_ACTIVE"])
    return y
end

function QM:CreateRoutesTab(content)
    if not UI then
        local warn = content:CreateFontString(nil, "OVERLAY")
        warn:SetFont(QM:GetFont(), 12, "")
        warn:SetPoint("TOPLEFT", 12, -12)
        warn:SetText("Modules\\Options.lua did not load.")
        return -40
    end

    local y = -8

    y = LibraryCard(content, y)
    y = PlaybackCard(content, y)
    y = PlaystyleCard(content, y)
    y = PassOverCard(content, y)
    y = TransferCard(content, y)

    local card
    -- Writing a route: the guide first (a newcomer has not found author mode yet), then the switch
    local introHeight = MeasureParagraph(L["HOWTO_INTRO"])
    card, y = UI.Card(content, y, L["ROUTE_AUTHOR_MODE"], "Interface\\Icons\\Trade_Engineering",
        H.top + introHeight + H.button + H.toggle + H.pad)
    local ay
    _, ay = Paragraph(card.content, -H.top, L["HOWTO_INTRO"])
    ay = UI.Button(card.content, ay, L["HOWTO_TITLE"], function()
        if Routes.HowTo then Routes.HowTo:Toggle() end
    end)
    UI.Toggle(card.content, ay, L["ROUTE_AUTHOR_MODE"], L["ROUTE_AUTHOR_MODE_DESC"],
        function() return Settings().authorMode == true end,
        function(v)
            Settings().authorMode = v
            if not v then
                Author:StopRecording()
                if Routes.Studio then Routes.Studio:Hide() end
            end
            Redraw()
        end)

    if Settings().authorMode then
        y = AuthorCard(content, y)
        y = TestPackagesCard(content, y)
    end

    -- Every tab sizes the scroll area to what it drew. Without this the Routes
    -- tab inherited the height of whichever tab was open before it, so with
    -- author mode on its last cards could not be scrolled to.
    content:SetHeight(math.abs(y) + 20)

    return y
end

-- Redraw when the library changes underneath the tab.
Library:OnChanged("optionsTab", Redraw)
