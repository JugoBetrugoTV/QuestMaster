--[[
    QuestMaster Statistics Dashboard Module
    Standalone popup window with zone progress, quest history, and statistics
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
local L = QM.L

local DashboardFrame = nil

-- Design constants matching main UI
local DESIGN = QM.UI.Palette()

-- Active tab in the dashboard
local activeTab = "overview"

-- History filter state
local historyFilter = {
    search = "",
    sortBy = "time",  -- "time", "name", "level", "duration"
    sortDesc = true,
}

-- ============================================================================
-- Helper Functions
-- ============================================================================

local function FormatTime(seconds)
    if not seconds or seconds <= 0 then return "0m" end
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = math.floor(seconds % 60)
    if h > 0 then
        return string.format("%dh %dm", h, m)
    elseif m > 0 then
        return string.format("%dm %ds", m, s)
    else
        return string.format("%ds", s)
    end
end

local function FormatNumber(n)
    if not n then return "0" end
    if n >= 1000000 then
        return string.format("%.1fM", n / 1000000)
    elseif n >= 1000 then
        return string.format("%.1fK", n / 1000)
    end
    return tostring(math.floor(n))
end

-- ============================================================================
-- Dashboard Frame Creation
-- ============================================================================

function QM:InitializeDashboard()
    if DashboardFrame then return end

    DashboardFrame = CreateFrame("Frame", "QuestMasterDashboardFrame", UIParent, "BackdropTemplate")
    DashboardFrame:SetSize(520, 480)
    DashboardFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    DashboardFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    DashboardFrame:SetMovable(true)
    DashboardFrame:EnableMouse(true)
    DashboardFrame:RegisterForDrag("LeftButton")
    DashboardFrame:SetClampedToScreen(true)

    -- Dark background
    DashboardFrame:SetBackdrop(QM:GetBackdrop("panel"))
    DashboardFrame:SetBackdropColor(DESIGN.bgDarkest[1], DESIGN.bgDarkest[2], DESIGN.bgDarkest[3], 0.98)
    if QM.UI and QM.UI.WindowSurface then
        QM.UI.WindowSurface(DashboardFrame, DESIGN.bgDarkest, nil, nil, 0.98,
            DashboardFrame.SetBackdropColor)
    end

    -- Drag
    DashboardFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    DashboardFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end end)

    -- ===== HEADER =====
    local header = CreateFrame("Frame", nil, DashboardFrame, "BackdropTemplate")
    header:SetHeight(44)
    QM.UI.WindowTrim(DashboardFrame, 12)
    QM.UI.GuildBand(header, 40, 0)
    header:SetPoint("TOPLEFT", 4, -4)
    header:SetPoint("TOPRIGHT", -4, -4)
    header:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})

    -- Header accents
    local accentTop = header:CreateTexture(nil, "ARTWORK")
    accentTop:SetHeight(2)
    accentTop:SetPoint("TOPLEFT", 0, 0)
    accentTop:SetPoint("TOPRIGHT", 0, 0)

    local accent = header:CreateTexture(nil, "ARTWORK")
    accent:SetHeight(2)
    accent:SetPoint("BOTTOMLEFT", 0, 0)
    accent:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Header icon
    local hIcon = header:CreateTexture(nil, "ARTWORK")
    hIcon:SetSize(30, 30)
    hIcon:SetPoint("LEFT", 10, 0)
    header:HookScript("OnShow", function() QM.UI.GuildFlash(header, hIcon) end)

    -- Title
    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFont(QM:GetFont(), 13, "")
    title:SetPoint("LEFT", hIcon, "RIGHT", 8, 0)

    -- Close button
    local closeBtn = QM.UI.CloseButton(header)
    closeBtn:SetPoint("RIGHT", -8, 0)
    closeBtn:SetScript("OnClick", function() DashboardFrame:Hide() end)

    -- ===== TAB BAR =====
    local tabBar = CreateFrame("Frame", nil, DashboardFrame, "BackdropTemplate")
    tabBar:SetHeight(32)
    tabBar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    tabBar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
    tabBar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})

    local tabs = {
        {id = "overview", label = L["DASH_OVERVIEW"]},
        {id = "zones", label = L["DASH_ZONES"]},
        {id = "history", label = L["DASH_HISTORY"]},
    }

    DashboardFrame.tabButtons = {}
    local tabWidth = (DashboardFrame:GetWidth() - 20) / #tabs
    for i, tab in ipairs(tabs) do
        local btn = CreateFrame("Button", nil, tabBar)
        btn:SetSize(tabWidth, 30)
        btn:SetPoint("LEFT", (i - 1) * tabWidth + 6, 0)

        btn.band = QM.UI.NineSlice(btn, QM.UI.ArtRef("classic_zone"), 8, nil, nil, "BACKGROUND", 1)
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints()
        btn.bg:SetColorTexture(0, 0, 0, 0)

        btn.text = btn:CreateFontString(nil, "OVERLAY")
        btn.text:SetFont(QM:GetFont(), 11, "")
        btn.text:SetPoint("CENTER")
        btn.text:SetText(tab.label)
        btn.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])

        btn.underline = btn:CreateTexture(nil, "ARTWORK")
        btn.underline:SetHeight(2)
        btn.underline:SetPoint("BOTTOMLEFT", 4, 0)
        btn.underline:SetPoint("BOTTOMRIGHT", -4, 0)
        btn.underline:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0)

        btn.tabId = tab.id
        btn:SetScript("OnClick", function(self)
            QM:SelectDashboardTab(self.tabId)
        end)
        btn:SetScript("OnEnter", function(self)
            if activeTab ~= self.tabId then
                self.bg:SetColorTexture(DESIGN.bgLight[1], DESIGN.bgLight[2], DESIGN.bgLight[3], 0.5)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if activeTab ~= self.tabId then
                self.bg:SetColorTexture(0, 0, 0, 0)
            end
        end)

        DashboardFrame.tabButtons[tab.id] = btn
    end

    -- ===== CONTENT AREA with scroll =====
    local contentContainer = CreateFrame("Frame", nil, DashboardFrame)
    contentContainer:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 4, -4)
    contentContainer:SetPoint("BOTTOMRIGHT", DashboardFrame, "BOTTOMRIGHT", -4, 4)

    local scrollFrame = QM.UI.ScrollFrame(contentContainer)
    scrollFrame:SetPoint("TOPLEFT")
    scrollFrame:SetPoint("BOTTOMRIGHT", -9, 0)
    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(math.max(1, scrollFrame:GetWidth()), 1)
    scrollFrame:SetScrollChild(content)
    scrollFrame:HookScript("OnSizeChanged", function(_, width)
        content:SetWidth(math.max(1, width))
    end)
    tabBar:SetScript("OnSizeChanged", function(_, width)
        local w = (width - 12) / #tabs
        for i, tab in ipairs(tabs) do
            local button = DashboardFrame.tabButtons[tab.id]
            button:SetWidth(w)
            button:SetPoint("LEFT", (i - 1) * w + 6, 0)
        end
    end)

    DashboardFrame.scrollFrame = scrollFrame
    DashboardFrame.content = content

    local function PaintHeader()
        DashboardFrame:SetBackdropBorderColor(DESIGN.border[1], DESIGN.border[2], DESIGN.border[3], 0.9)
        header:SetBackdropColor(DESIGN.bgMedium[1], DESIGN.bgMedium[2], DESIGN.bgMedium[3], 1)
        accentTop:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.6)
        accent:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.4)
        if QM.UI.IsAstral() then
            title:SetText("|cFFFFD777QuestMaster|r  |cFFE5CBA0" .. L["DASHBOARD_TITLE"] .. "|r")
        else
            title:SetText(AccentCode() .. "Quest|r|cFFFFFFFFMaster|r |cFFAAB6C8" .. L["DASHBOARD_TITLE"] .. "|r")
        end
        tabBar:SetBackdropColor(DESIGN.bgDark[1], DESIGN.bgDark[2], DESIGN.bgDark[3], 1)
        hIcon:SetTexture(QM.UI.Icon("guild_hour") or QM.UI.Icon("logo"))
        hIcon:SetVertexColor(1, 1, 1)
    end
    PaintHeader()
    QM.UI.OnRestyle(function()
        PaintHeader()
        if DashboardFrame:IsShown() then QM:SelectDashboardTab(activeTab) end
    end)

    -- Bigger or smaller: the tab is drawn again when the grip is let go
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(DashboardFrame, {key = "dashboard", minW = 480, minH = 360, onSize = function() QM:SelectDashboardTab(activeTab) end, live = false})
    end
    DashboardFrame:Hide()
    tinsert(UISpecialFrames, "QuestMasterDashboardFrame")
    QM.DashboardFrame = DashboardFrame
end

-- ============================================================================
-- Tab Selection
-- ============================================================================

function QM:SelectDashboardTab(tabId)
    activeTab = tabId

    -- Update tab button visuals
    for id, btn in pairs(DashboardFrame.tabButtons) do
        btn.band:SetShown(id == tabId)
        if id == tabId then
            btn.text:SetTextColor(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3])
            btn.bg:SetColorTexture(DESIGN.bgMedium[1], DESIGN.bgMedium[2], DESIGN.bgMedium[3], 0.8)
            btn.underline:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0.8)
        else
            btn.text:SetTextColor(DESIGN.textGray[1], DESIGN.textGray[2], DESIGN.textGray[3])
            btn.bg:SetColorTexture(0, 0, 0, 0)
            btn.underline:SetColorTexture(DESIGN.gold[1], DESIGN.gold[2], DESIGN.gold[3], 0)
        end
    end

    local content = DashboardFrame.content
    content.pages = content.pages or {}
    for id, other in pairs(content.pages) do
        if id ~= tabId then other:Hide() end
    end
    local page = content.pages[tabId]
    if not page then
        page = CreateFrame("Frame", nil, content)
        page:SetPoint("TOPLEFT", 8, -8)
        page.rows = {}
        content.pages[tabId] = page
    end
    page:SetWidth(math.max(400, content:GetWidth() - 16))
    page:Show()
    if tabId == "overview" then
        self:RenderOverviewTab(page)
    elseif tabId == "zones" then
        self:RenderZonesTab(page)
    elseif tabId == "history" then
        self:RenderHistoryTab(page)
    end
    content:SetHeight(page:GetHeight() + 16)
    QM.UI.SetScroll(DashboardFrame.scrollFrame, 0)
    DashboardFrame.scrollFrame.bar:Refresh()
end

-- Keep each page and its rows. WoW frames live for the entire session.
local function Row(page, i, y, height, card)
    local row = page.rows[i]
    if not row then
        row = CreateFrame("Frame", nil, page)
        page.rows[i] = row
        if card then
            row.bg = QM.UI.NineSlice(row, QM.UI.Icon("card"), 8, nil, nil, "BACKGROUND")
        else
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints()
        end
    end
    if card then
        if QM.UI.IsAstral() then
            row.bg:SetTexture(QM.UI.Icon("classic_panel"))
            row.bg:SetColor(1, 1, 1, 1)
        else
            row.bg:SetTexture(QM.UI.Icon("card"))
            row.bg:SetColor(unpack(DESIGN.bgCard))
        end
    else
        row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.045 or 0)
    end
    row:SetSize(page:GetWidth(), height)
    row:SetPoint("TOPLEFT", 0, -y)
    row:Show()
    return row
end

local function Finish(page, used, height)
    for i = used + 1, #page.rows do page.rows[i]:Hide() end
    page:SetHeight(height + 8)
end

-- Fixed-width numeric columns leave the remaining space for translated titles.
local function Cell(row, key, text, x, width, size, color, align, dy)
    local label = row[key]
    if not label then
        label = row:CreateFontString(nil, "OVERLAY")
        label:SetWordWrap(false)
        row[key] = label
    end
    label:SetFont(QM:GetFont(), size, "")
    label:SetPoint("LEFT", x, dy or 0)
    label:SetWidth(math.max(1, width))
    label:SetJustifyH(align or "LEFT")
    label:SetTextColor(unpack(color))
    label:SetText(text)
end

function QM:RenderOverviewTab(page)
    local summary = self:GetStatsSummary()
    local width = page:GetWidth()
    local cardWidth = (width - 16) / 3
    local function Stat(i, label, value, color)
        local card = Row(page, i, 0, 68, true)
        card:SetWidth(cardWidth)
        card:SetPoint("TOPLEFT", (i - 1) * (cardWidth + 8), 0)
        Cell(card, "value", value, 4, cardWidth - 8, 21, color, "CENTER", 10)
        Cell(card, "label", label, 4, cardWidth - 8, 11, DESIGN.textGray, "CENTER", -14)
    end
    Stat(1, L["QUESTS_COMPLETED"], summary.totalCompleted or 0, DESIGN.success)
    Stat(2, L["TOTAL_XP_GAINED"], FormatNumber(summary.totalXP), DESIGN.blue)
    Stat(3, L["QUESTS_PER_HOUR"], string.format("%.1f", summary.questsPerHour or 0), DESIGN.warning)

    local used, y = 3, 76
    local function Line(label, value, color)
        used = used + 1
        local row = Row(page, used, y, 26)
        local split = math.floor(width * 0.43)
        Cell(row, "label", label, 8, value and split - 16 or width - 16, 11, value and DESIGN.textGray or DESIGN.gold)
        Cell(row, "value", value or "", split, width - split - 8, 11, color or DESIGN.textWhite, "RIGHT")
        y = y + 26
    end
    Line(L["DASH_DETAILED_STATS"])
    Line(L["AVG_QUEST_TIME"], FormatTime(summary.averageTime))
    Line(L["SESSION_QUESTS"], summary.sessionCompleted or 0, DESIGN.success)
    Line(L["SESSION_XP"], FormatNumber(summary.sessionXP), DESIGN.blue)
    local function Record(label, entry, color)
        if entry then Line(label, FormatTime(entry.duration) .. "  " .. (entry.title or "?"), color) end
    end
    Record(L["DASH_FASTEST_QUEST"], summary.fastestQuest, DESIGN.success)
    Record(L["DASH_SLOWEST_QUEST"], summary.slowestQuest, DESIGN.warning)
    if summary.topZones and #summary.topZones > 0 then
        y = y + 8
        Line(L["DASH_TOP_ZONES"])
        for i, zone in ipairs(summary.topZones) do
            Line("#" .. i .. "  " .. zone.name, zone.count .. " " .. L["QUESTS_COMPLETED"], DESIGN.gold)
        end
    end
    Finish(page, used, y)
end

function QM:RenderZonesTab(page)
    local zones = QM.Hub.ZoneList()
    local done, total = 0, 0
    for _, zone in ipairs(zones) do
        done, total = done + zone.done, total + zone.total
    end
    local width = page:GetWidth()
    local function Progress(i, name, count, max)
        local row = Row(page, i, (i - 1) * 44, 42, true)
        local share = max > 0 and math.min(1, count / max) or 0
        local color = share == 1 and DESIGN.success or DESIGN.gold
        Cell(row, "label", name, 10, width - 160, 11, DESIGN.textWhite, "LEFT", 6)
        Cell(row, "value", string.format("%d / %d    %.0f%%", count, max, share * 100),
            width - 148, 138, 11, color, "RIGHT", 6)
        if not row.bar then
            row.bar = QM.Hub.Bar(row, 5)
            row.bar:SetPoint("BOTTOMLEFT", 10, 7)
        end
        row.bar:SetWidth(width - 20)
        row.bar:Set(share, share == 1)
    end
    Progress(1, L["DASH_OVERALL_PROGRESS"], done, total)
    for i, zone in ipairs(zones) do Progress(i + 1, zone.name, zone.done, zone.total) end
    Cell(page, "empty", #zones == 0 and L["DASH_NO_ZONE_DATA"] or "", 0, width, 11, DESIGN.textGray, "CENTER", -20)
    Finish(page, #zones + 1, #zones == 0 and 88 or (#zones + 1) * 44)
end

local PAGE_SIZE = 50
local function HistoryControls(page)
    local box = QM.UI.InputBox(page)
    box:SetPoint("TOPLEFT", 0, -2)
    box:SetHeight(24)
    box:SetMaxLetters(40)
    box:SetText(historyFilter.search)
    page.search = box
    local hint = box:CreateFontString(nil, "OVERLAY")
    hint:SetPoint("LEFT", 8, 0)
    hint:SetFont(QM:GetFont(), 11, "")
    hint:SetTextColor(unpack(DESIGN.textMuted))
    hint:SetText(L["SEARCH"])
    box:SetScript("OnTextChanged", function(self)
        historyFilter.search = self:GetText()
        page.offset = 0
        QM:SelectDashboardTab("history")
    end)
    box:HookScript("OnHide", function(self) self:ClearFocus() end)
    page.hint = hint
    page.sort = {}
    for i, key in ipairs(QM.Hub.HISTORY_SORTS) do
        local button = QM.UI.PlainButton(page)
        button:SetScript("OnClick", function()
            if historyFilter.sortBy == key then
                historyFilter.sortDesc = not historyFilter.sortDesc
            else
                historyFilter.sortBy, historyFilter.sortDesc = key, true
            end
            page.offset = 0
            QM:SelectDashboardTab("history")
        end)
        page.sort[i] = button
    end
    local function Pager(x, label, step)
        local button = QM.UI.PlainButton(page)
        button:SetSize(36, 20)
        button:SetPoint("TOPRIGHT", x, -32)
        button:SetText(label)
        button:SetScript("OnClick", function()
            page.offset = page.offset + step * PAGE_SIZE
            QM:SelectDashboardTab("history")
        end)
        return button
    end
    page.prev = Pager(-40, "<", -1)
    page.next = Pager(0, ">", 1)
    page.count = page:CreateFontString(nil, "OVERLAY")
    page.count:SetPoint("TOPLEFT", 6, -36)
end

function QM:RenderHistoryTab(page)
    if not page.search then HistoryControls(page) end
    local width = page:GetWidth()
    local buttonWidth = math.floor(width * 0.16)
    local searchWidth = width - 4 * buttonWidth
    page.search:SetWidth(searchWidth - 4)
    page.hint:SetShown(historyFilter.search == "")
    for i, key in ipairs(QM.Hub.HISTORY_SORTS) do
        local button = page.sort[i]
        button:SetPoint("TOPLEFT", searchWidth + (i - 1) * buttonWidth, -2)
        button:SetSize(buttonWidth - 4, 24)
        local text = L[QM.Hub.HISTORY_SORT_NAMES[key]]
        if historyFilter.sortBy == key then
            text = AccentCode() .. text .. (historyFilter.sortDesc and " v" or " ^") .. "|r"
        end
        button:SetText(text)
    end
    local list, total = self:FilteredQuestHistory(historyFilter.search, historyFilter.sortBy, historyFilter.sortDesc)
    local last = math.max(0, math.ceil(#list / PAGE_SIZE) - 1) * PAGE_SIZE
    local offset = math.max(0, math.min(page.offset or 0, last))
    page.offset = offset
    local shown = math.min(#list - offset, PAGE_SIZE)
    page.prev:SetShown(last > 0)
    page.next:SetShown(last > 0)
    page.prev:SetEnabled(offset > 0)
    page.next:SetEnabled(offset < last)
    page.count:SetFont(QM:GetFont(), 11, "")
    page.count:SetTextColor(unpack(DESIGN.textGray))
    local count = string.format(L["DASH_SHOWING_ENTRIES"], #list, total)
    if last > 0 then count = string.format("%d - %d    /    %s", offset + 1, offset + shown, count) end
    page.count:SetText(shown > 0 and count or (total == 0 and L["DASH_NO_HISTORY"] or L["SEARCH_NO_RESULT"]))

    local function Columns(i, title, level, xp, duration, stamp)
        local row = Row(page, i, 58 + (i - 1) * 23, 23)
        local x = width - 244
        local header = i == 1 and DESIGN.gold
        Cell(row, "title", title, 6, x - 10, 11, header or DESIGN.textWhite)
        Cell(row, "level", level, x, 38, 11, header or DESIGN.textGray, "CENTER")
        Cell(row, "xp", xp, x + 40, 46, 11, header or DESIGN.blue, "RIGHT")
        Cell(row, "duration", duration, x + 90, 62, 11, header or DESIGN.textGray, "RIGHT")
        Cell(row, "stamp", stamp, x + 156, 82, 11, header or DESIGN.textMuted, "RIGHT")
    end
    Columns(1, L["DASH_COL_QUEST"], L["DASH_COL_LEVEL"], L["DASH_COL_XP"], L["DASH_COL_TIME"], L["DASH_COL_DATE"])
    for i = 1, shown do
        local entry = list[offset + i]
        Columns(i + 1, entry.title or "?", entry.level or "?", FormatNumber(entry.xp),
            FormatTime(entry.duration), entry.timestamp and date("%m/%d %H:%M", entry.timestamp) or "-")
    end
    Finish(page, shown + 1, 58 + (shown + 1) * 23)
end

-- ============================================================================
-- Toggle / Show Dashboard
-- ============================================================================

function QM:ToggleDashboard()
    -- Its overview, zones and history are the hub's statistics pages (2.30.0);
    -- with the all-in-one window switched off this window opens as it did
    if self.Hub and self.Hub.IsEnabled and self.Hub:IsEnabled() then
        self.Hub:Toggle("stats")
        return
    end
    if not DashboardFrame then
        self:InitializeDashboard()
    end

    if DashboardFrame:IsShown() then
        DashboardFrame:Hide()
    else
        DashboardFrame:Show()
        DashboardFrame:Raise()
        self:SelectDashboardTab(activeTab)
    end
end

function QM:ShowDashboard()
    if self.Hub and self.Hub.IsEnabled and self.Hub:IsEnabled() then
        self.Hub:Show("stats")
        return
    end
    if not DashboardFrame then
        self:InitializeDashboard()
    end
    DashboardFrame:Show()
    DashboardFrame:Raise()
    self:SelectDashboardTab(activeTab)
end
