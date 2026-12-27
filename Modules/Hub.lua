--[[
    QuestMaster Hub
    ---------------
    One window for the journal, the statistics and the achievements (2.26.0),
    opened from the tracker's journal button (top right of its header) and
    from everywhere the journal was opened before (Journal:Toggle(page) comes
    here while Settings > Statistics "All-in-one window" is on - off, the old
    journal window opens as it did).

      header     QuestMaster, the character (name, level, class colour), the
                 achievement points
      sidebar    Journal: my journey, this zone, factions, search
                 Statistics: overview, session, zones, quest history, level
                 splits (2.30.0: everything the Dashboard window, the level
                 splits window and the tracker's fold-out showed)
                 Achievements: overview, recently earned
      size       the grip in the bottom right corner (2.30.0); the pages lay
                 out again at the new width. The details of the journal's
                 pages stay beside the list while it scrolls.
      pages      the journal's lists with a details card; tiles of big
                 numbers, bars of the top zones, the session's sections;
                 the achievements' banner, a tile per category, the closest
                 ones, cards with progress bars

    Data only from the modules that have it: Modules/Journal.lua (PageItems,
    Details, SessionSections, Search), QuestMaster.lua (GetStatsSummary,
    GetTopQuestZones), Modules/Achievements.lua. Nothing is stored here but
    the window's place and the last page.
]]

local addonName, QM = ...
local L = QM.L

QM.Hub = QM.Hub or {}
local Hub = QM.Hub

Hub.WIDTH, Hub.HEIGHT = 940, 600
local SIDEBAR, HEADER, PAD = 206, 72, 20
-- The smallest the window can be made: room for the sidebar and two columns
Hub.MIN_W, Hub.MIN_H = 780, 580
-- The content's width: the window's less the sidebar and the margins. The
-- window can be resized (2.30.0), so it is measured again on every refresh.
local CONTENT_W = Hub.WIDTH - SIDEBAR - PAD * 2
local function MeasureContent(f)
    local width = f and f.GetWidth and f:GetWidth() or Hub.WIDTH
    CONTENT_W = math.max(320, math.floor((width or Hub.WIDTH) - SIDEBAR - PAD * 2))
    return CONTENT_W
end

local WHITE = "Interface\\Buttons\\WHITE8x8"

-- ============================================================================
-- Settings
-- ============================================================================

local function Settings()
    local profile = QM.db and QM.db.profile
    if not profile then return {} end
    profile.hub = profile.hub or {}
    return profile.hub
end

function Hub:IsEnabled() return Settings().enabled ~= false end

-- ============================================================================
-- Small parts
-- ============================================================================

local function UI() return QM.UI end
local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end

local function Gold()
    if QM.UI and QM.UI.IsAstral and QM.UI.IsAstral() then return 1, 0.82, 0.32 end
    local accent = QM.currentTheme and QM.currentTheme.accent
    if accent then return accent[1], accent[2], accent[3] end
    return 0.95, 0.78, 0.25
end

local function Font(header)
    if header and QM.GetHeaderFont then return QM:GetHeaderFont() end
    return (QM.GetFont and QM:GetFont()) or "Fonts\\FRIZQT__.TTF"
end

-- A font string with its font set first (a text without one is refused)
local function Text(parent, size, r, g, b, flags, header)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(Font(header), size, flags or "")
    fs:SetTextColor(r or 1, g or 1, b or 1)
    fs:SetJustifyH("LEFT")
    return fs
end

local function Rect(parent, layer, r, g, b, a, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
    return t
end

-- A rounded card: the journal's drawn surface and outline where the kit has them
local function Card(frame, alpha, r, g, b)
    if UI() and UI().NineSlice and Icon("card") then
        frame.surface = UI().NineSlice(frame, Icon("card"), 10, nil, nil, "BACKGROUND", 0)
        frame.surface:SetColor(r or 1, g or 1, b or 1, alpha or 0.05)
        frame.outline = UI().NineSlice(frame, Icon("border"), 10, nil, nil, "BORDER", 0)
        frame.outline:SetColor(1, 1, 1, 0.07)
        if QM.UI.IsAstral() then
            frame.surface:SetTexture(Icon("book_case"))
            frame.surface:SetColor(1, 1, 1, 0.96)
            frame.outline:Hide()
        end
    else
        frame.surface = Rect(frame, "BACKGROUND", r or 1, g or 1, b or 1, alpha or 0.05)
        frame.surface:SetAllPoints()
    end
    return frame
end

local function Num(n)
    n = math.floor(tonumber(n) or 0)
    local s = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (s:gsub("^,", ""))
end

local function Short(n)
    n = tonumber(n) or 0
    if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    return Num(n)
end

local function Dur(seconds)
    seconds = math.floor(tonumber(seconds) or 0)
    if seconds <= 0 then return "-" end
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60
    if h > 0 then return string.format("%dh %02dm", h, m) end
    if m > 0 then return string.format("%dm %02ds", m, s) end
    return string.format("%ds", s)
end

-- A progress bar: bg, fill, a soft glow at the end; :Set(fraction, done)
local function Bar(parent, height)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(height or 6)
    bar.bg = Rect(bar, "BACKGROUND", 1, 1, 1, 0.07)
    bar.bg:SetAllPoints()
    bar.fill = Rect(bar, "ARTWORK", Gold())
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.fill:SetWidth(1)
    bar.spark = bar:CreateTexture(nil, "OVERLAY")
    bar.spark:SetSize((height or 6) * 2, (height or 6) * 2)
    bar.spark:SetPoint("CENTER", bar.fill, "RIGHT", 0, 0)
    bar.spark:SetTexture(Icon("guild_spark") or Icon("spark"))
    bar.spark:SetBlendMode("ADD")
    function bar:Set(fraction, done)
        fraction = math.max(0, math.min(1, tonumber(fraction) or 0))
        local width = self:GetWidth() or 0
        if width <= 0 then width = self.width or 100 end
        self.fill:SetShown(fraction > 0)
        self.fill:SetWidth(math.max(1, width * fraction))
        if done then
            self.fill:SetColorTexture(0.33, 0.85, 0.45, 0.95)
        else
            local r, g, b = Gold()
            self.fill:SetColorTexture(r, g, b, 0.95)
        end
        self.spark:SetShown(fraction > 0.02 and fraction < 0.99)
        self.fraction = fraction
    end
    return bar
end
Hub.Bar = Bar

-- A pill-shaped button
local function Button(parent, text, onClick, width)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 130, 24)
    b.bg = QM.UI.NineSlice(b, QM.UI.ArtRef("control"), 7, nil, nil, "BACKGROUND")
    b.bg:SetColor(1, 1, 1, 0.09)
    b.text = Text(b, 11, 0.9, 0.9, 0.93)
    b.text:SetPoint("CENTER")
    b.text:SetJustifyH("CENTER")
    b.text:SetWidth((width or 130) - 8)
    b.text:SetWordWrap(false)
    b.text:SetText(text)
    b:SetScript("OnEnter", function(s)
        local r, g, bl = Gold()
        s.bg:SetColor(r, g, bl, 0.22)
        s.text:SetTextColor(r, g, bl)
    end)
    b:SetScript("OnLeave", function(s)
        s.bg:SetColor(1, 1, 1, 0.09)
        s.text:SetTextColor(0.9, 0.9, 0.93)
    end)
    b:SetScript("OnClick", onClick)
    QM.UI.ClassicAction(b, b.text)
    return b
end

-- The medal of an achievement category (Media/Icons/medal_*)
Hub.CATEGORY_ICONS = {
    quests = "medal_bang", zones = "medal_explore", continents = "medal_crest", dungeons = "medal_door",
    levels = "medal_arrow", kinds = "medal_sword", factions = "medal_ring", chains = "medal_book",
    forever = "medal_wing", events = "medal_mug", records = "medal_coin", meta = "medal_crest",
}

-- ============================================================================
-- The window
-- ============================================================================

Hub.NAV = {
    {title = "HUB_SECTION_JOURNAL", items = {
        {key = "journey", label = "JOURNAL_JOURNEY", icon = "quests"},
        {key = "zone", label = "JOURNAL_ZONE", icon = "zone"},
        {key = "faction", label = "JOURNAL_FACTION", icon = "flag"},
        {key = "dungeons", label = "DUNGEON_TITLE", icon = "dungeon"},
        {key = "search", label = "SEARCH", icon = "search"},
    }},
    -- 3.1.0: the compendium - every story heard (Modules\Compendium.lua)
    -- 3.18.0: and the diary, all of it (it had a window of its own): the story, the days, the people, seen
    {title = "HUB_SECTION_STORIES", items = {
        {key = "diaryStory", label = "DIARY_STORY", icon = "note"},
        {key = "diary", label = "DIARY_DAYS", icon = "time"},
        {key = "people", label = "DIARY_PEOPLE", icon = "party"},
        {key = "diarySeen", label = "DIARY_SEEN", icon = "search"},
        {key = "storyPlaces", label = "COMPENDIUM_PLACES", icon = "zone"},
        {key = "storyBooks", label = "COMPENDIUM_BOOKS", icon = "svc_book"},
        {key = "storyBosses", label = "COMPENDIUM_BOSSES", icon = "dungeon"},
        -- 3.11.0: every line spoken lately (Modules\Voice.lua)
        {key = "storyHeard", label = "HEARD_TITLE", icon = "play"},
    }},
    {title = "HUB_SECTION_CHARACTER", items = {
        {key = "mentor", label = "MENTOR_TITLE", icon = "info"},
        {key = "gear", label = "GEAR_TITLE", icon = "mark_bag"},
        {key = "codex", label = "CODEX_TITLE", icon = "codex"},
    }},
    {title = "HUB_SECTION_STATS", items = {
        {key = "stats", label = "HUB_OVERVIEW", icon = "xp"},
        {key = "session", label = "JOURNAL_SESSION", icon = "time"},
        {key = "zones", label = "DASH_ZONES", icon = "zone"},
        {key = "history", label = "DASH_HISTORY", icon = "quests"},
        {key = "splits", label = "SPLITS_TITLE", icon = "go"},
        {key = "runreport", label = "RUN_TITLE", icon = "navigate"},
    }},
    {title = "HUB_SECTION_ACHIEVEMENTS", items = {
        {key = "achievements", label = "HUB_OVERVIEW", icon = "done"},
        {key = "recent", label = "HUB_RECENT", icon = "spark"},
    }},
}

-- Old page names (the journal's) to the hub's
local PAGE_ALIAS = {}

function Hub:Build()
    if self.frame then return self.frame end
    -- 2.66.0: made anew when the theme or the skin changes; a window that is open reopens
    if not self.restyleKnown and QM.UI and QM.UI.OnRestyle then
        self.restyleKnown = true
        QM.UI.OnRestyle(function()
            local f = self.frame
            if not f then return end
            local open = f:IsShown()
            f:Hide()
            self.frame = nil
            if open then self:Show(self.page) end
        end)
    end
    local f = CreateFrame("Frame", "QuestMasterHub", UIParent)
    f:SetSize(Hub.WIDTH, Hub.HEIGHT)
    local point = QM.db and QM.db.global and QM.db.global.hubPoint
    if type(point) == "table" and point[1] then
        f:SetPoint(point[1], UIParent, point[2] or point[1], point[3] or 0, point[4] or 0)
    else
        f:SetPoint("CENTER")
    end
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end
        local p, _, rp, x, y = s:GetPoint(1)
        if QM.db and QM.db.global and p then QM.db.global.hubPoint = {p, rp, x, y} end
    end)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterHub") end

    -- The body: the skin's darkest, a gold hairline at the top
    local r, g, b = 0.035, 0.038, 0.048
    if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
    if UI() and UI().NineSlice and Icon("card") then
        f.surface = UI().NineSlice(f, Icon("card"), 12, nil, nil, "BACKGROUND", 0)
        f.surface:SetColor(r, g, b, 0.98)
        if UI().WindowSurface then UI().WindowSurface(f.surface, r, g, b, 0.98, nil, "card") end
        f.outline = UI().NineSlice(f, Icon("border"), 12, nil, nil, "BORDER", 0)
        f.outline:SetColor(1, 1, 1, QM.SkinOutline and QM:SkinOutline(0.12) or 0.12)
    else
        f.surface = Rect(f, "BACKGROUND", r, g, b, 0.98)
        f.surface:SetAllPoints()
    end
    local gr, gg, gb = Gold()

    -- Header: a warm wash, the logo, QuestMaster, the character, the points
    f.header = CreateFrame("Frame", nil, f)
    f.header:SetPoint("TOPLEFT", 0, 0)
    f.header:SetPoint("TOPRIGHT", 0, 0)
    f.header:SetHeight(HEADER)
    local classic = QM.UI.IsAstral()
    if classic then
        QM.UI.ClassicWindow(f, f.header, HEADER, 0.98)
    else
        f.trim = QM.UI.NineSlice(f, QM.UI.ArtRef("window_frame"), 20, nil, nil, "BORDER", 1)
    end
    f.header.wash = f.header:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.header.wash:SetPoint("TOPLEFT", 6, -6)
    f.header.wash:SetPoint("BOTTOMRIGHT", -6, 0)
    if Icon("gradient") then
        f.header.wash:SetTexture(Icon("gradient"))
        f.header.wash:SetVertexColor(gr, gg, gb, 0.10)
    else
        f.header.wash:SetColorTexture(gr, gg, gb, 0.05)
    end
    f.header.line = Rect(f.header, "ARTWORK", gr, gg, gb, 0.45)
    f.header.line:SetHeight(1)
    f.header.line:SetPoint("BOTTOMLEFT", 16, 0)
    f.header.line:SetPoint("BOTTOMRIGHT", -16, 0)

    f.logo = f.header:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(classic and 92 or 46, 46)
    f.logo:SetPoint("LEFT", 20, classic and -5 or 0)
    f.logo:SetTexture(Icon(classic and "classic_crest" or "logo"))
    f.title = Text(f.header, 20, gr, gg, gb, "", true)
    f.title:SetPoint("TOPLEFT", f.logo, "TOPRIGHT", 12, -3)
    f.title:SetText(classic and "QuestMaster" or "Quest|cFFFFFFFFMaster|r")
    f.character = Text(f.header, 11, 0.75, 0.76, 0.8)
    f.character:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)

    f.close = CreateFrame("Button", nil, f.header)
    f.close:SetSize(24, 24)
    f.close:SetPoint("TOPRIGHT", -14, -14)
    for n = 1, 2 do
        local bar = f.close:CreateTexture(nil, "ARTWORK")
        bar:SetSize(12, 1.6)
        bar:SetPoint("CENTER")
        if classic then bar:SetColorTexture(1, 0.85, 0.43) else bar:SetColorTexture(0.62, 0.62, 0.66, 1) end
        bar:SetRotation(math.rad(n == 1 and 45 or -45))
    end
    f.close:SetScript("OnClick", function() f:Hide() end)
    QM.UI.ClassicAction(f.close)

    -- The points: a medal and the number, right of the header
    f.badge = CreateFrame("Button", nil, f.header)
    f.badge:SetSize(150, 36)
    f.badge:SetPoint("RIGHT", f.close, "LEFT", -18, -6)
    f.badge.medal = f.badge:CreateTexture(nil, "ARTWORK")
    f.badge.medal:SetSize(30, 30)
    f.badge.medal:SetPoint("RIGHT", 0, 0)
    f.badge.medal:SetTexture(Icon("medal_crest"))
    f.badge.value = Text(f.badge, 18, gr, gg, gb, "", true)
    f.badge.value:SetPoint("RIGHT", f.badge.medal, "LEFT", -8, 5)
    f.badge.value:SetJustifyH("RIGHT")
    f.badge.label = Text(f.badge, 9, 0.6, 0.61, 0.66)
    f.badge.label:SetPoint("TOPRIGHT", f.badge.value, "BOTTOMRIGHT", 0, -1)
    f.badge.label:SetJustifyH("RIGHT")
    f.badge:SetScript("OnClick", function() Hub:Show("achievements") end)

    -- Sidebar
    f.side = CreateFrame("Frame", nil, f)
    f.side:SetPoint("TOPLEFT", 10, -(HEADER + 8))
    f.side:SetPoint("BOTTOMLEFT", 10, 10)
    f.side:SetWidth(SIDEBAR - 14)
    local sr, sg, sb = QM:SkinColor("sidebarBg")
    if classic then sr, sg, sb = 0.09, 0.055, 0.03 end
    f.side.bg = Rect(f.side, "BACKGROUND", sr, sg, sb, 0.76)
    f.side.bg:SetAllPoints()
    f.side.edge = Rect(f.side, "ARTWORK", 1, 1, 1, 0.05)
    f.side.edge:SetWidth(1)
    f.side.edge:SetPoint("TOPRIGHT")
    f.side.edge:SetPoint("BOTTOMRIGHT")
    if classic then f.side.spine = QM.UI.FolioSpine(f.side, "RIGHT", 1, 7) end
    -- The entries scroll when the window is too low for all of them (2.36.0)
    f.sideScroll = CreateFrame("ScrollFrame", nil, f.side)
    f.sideScroll:SetPoint("TOPLEFT", 0, 0)
    f.sideScroll:SetPoint("BOTTOMRIGHT", -1, 0)
    local list = CreateFrame("Frame", nil, f.sideScroll)
    list:SetSize(SIDEBAR - 15, 10)
    f.sideScroll:SetScrollChild(list)
    f.sideList = list
    f.sideScroll:EnableMouseWheel(true)
    f.sideScroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange() or 0
        s:SetVerticalScroll(math.max(0, math.min(range, (s:GetVerticalScroll() or 0) - delta * 40)))
    end)
    f.nav = {}
    local y = -10
    for _, section in ipairs(Hub.NAV) do
        local head = Text(list, 10, QM:SkinColor("textMuted"))
        if classic then head:SetTextColor(0.90, 0.71, 0.43) end
        head:SetPoint("TOPLEFT", 16, y)
        head:SetText(string.upper(L[section.title] or section.title))
        y = y - 20
        for _, item in ipairs(section.items) do
            local btn = CreateFrame("Button", nil, list)
            btn:SetHeight(30)
            btn:SetPoint("TOPLEFT", 6, y)
            btn:SetPoint("TOPRIGHT", -6, y)
            btn.key, btn.baseIcon = item.key, item.icon
            btn.sel = classic and QM.UI.FolioBand(btn, "book_tab")
                or QM.UI.NineSlice(btn, QM.UI.ArtRef("selection"), 8, nil, nil, "BACKGROUND")
            btn.sel:SetColor(gr, gg, gb, 0.16)
            btn.sel:Hide()
            btn.hover = Rect(btn, "BACKGROUND", 1, 1, 1, 0.05)
            btn.hover:SetAllPoints()
            btn.hover:Hide()
            btn.marker = Rect(btn, "ARTWORK", gr, gg, gb, 1)
            btn.marker:SetSize(3, 18)
            btn.marker:SetPoint("LEFT", 0, 0)
            btn.marker:Hide()
            btn.icon = btn:CreateTexture(nil, "ARTWORK")
            btn.icon:SetSize(16, 16)
            btn.icon:SetPoint("LEFT", 12, 0)
            btn.icon:SetTexture(Icon(item.icon))
            btn.icon:SetVertexColor(0.7, 0.71, 0.75)
            btn.label = Text(btn, 12, 0.86, 0.87, 0.9)
            btn.label:SetPoint("LEFT", btn.icon, "RIGHT", 10, 0)
            btn.label:SetPoint("RIGHT", item.key == "achievements" and -60 or -8, 0)
            btn.label:SetWordWrap(false)
            btn.label:SetText(L[item.label] or item.label)
            btn.count = Text(btn, 10, 0.55, 0.56, 0.62)
            btn.count:SetPoint("RIGHT", -8, 0)
            btn.count:SetJustifyH("RIGHT")
            btn:SetScript("OnEnter", function(s)
                if Hub.page ~= s.key then
                    s.hover:Show()
                    if QM.UI.IsAstral() then QM.UI.Pop(s.icon, 1.12) end
                end
            end)
            btn:SetScript("OnLeave", function(s) s.hover:Hide() end)
            btn:SetScript("OnClick", function(s) Hub:Show(s.key) end)
            f.nav[item.key] = btn
            y = y - 32
        end
        y = y - 10
    end
    list:SetHeight(-y)

    -- Content: a scrolling canvas right of the sidebar
    f.page = CreateFrame("Frame", nil, f)
    f.page:SetPoint("TOPLEFT", SIDEBAR + PAD - 6, -(HEADER + 12))
    f.page:SetPoint("BOTTOMRIGHT", -PAD, 14)
    f.pageTitle = Text(f.page, 18, 1, 1, 1, "", true)
    f.pageTitle:SetPoint("TOPLEFT", 0, 0)
    f.pageTitle:SetWordWrap(false)
    f.pageSub = Text(f.page, 11, QM:SkinColor("textMuted"))
    f.pageSub:SetPoint("TOPLEFT", f.pageTitle, "BOTTOMLEFT", 0, -4)
    f.pageSub:SetPoint("RIGHT", f.page, "RIGHT", classic and -236 or -200, 0)
    f.pageSub:SetWordWrap(false)
    if classic then
        f.pageTitle:SetTextColor(Gold())
        f.pageSub:SetTextColor(0.87, 0.78, 0.63)
        f.character:SetTextColor(1, 0.91, 0.72)
        f.badge.label:SetTextColor(1, 0.91, 0.72)
    end

    local scroll = CreateFrame("ScrollFrame", nil, f.page)
    scroll:SetPoint("TOPLEFT", 0, -46)
    scroll:SetPoint("BOTTOMRIGHT", -8, 0)
    f.canvas = CreateFrame("Frame", nil, scroll)
    f.canvas:SetSize(CONTENT_W, 10)
    scroll:SetScrollChild(f.canvas)
    f.scroll = scroll
    if UI() and UI().AttachScrollBar then f.scrollBar = UI().AttachScrollBar(scroll, {width = 3, gap = 3, fade = true}) end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange() or 0
        local value = math.max(0, math.min(range, (s:GetVerticalScroll() or 0) - delta * 50))
        if UI() and UI().SetScroll then UI().SetScroll(s, value) else s:SetVerticalScroll(value) end
        if f.scrollBar and f.scrollBar.Refresh then f.scrollBar:Refresh() end
    end)

    -- Tools above the content (search box, faction pick, back), shown per page
    f.searchBox = QM.UI.InputBox(f.page, "book_field")
    f.searchBox:SetSize(220, classic and 26 or 20)
    if classic then
        f.searchBox:SetTextInsets(29, 8, 0, 0)
        local lens = f.searchBox:CreateTexture(nil, "ARTWORK")
        lens:SetSize(17, 17)
        lens:SetTexture(Icon("folio_lens"))
        lens:SetPoint("LEFT", 7, 0)
        f.searchBox:HookScript("OnEditFocusGained", function() QM.UI.Pop(lens, 1.22) end)
    end
    f.searchBox:SetPoint("TOPRIGHT", -6, -4)
    f.searchBox:SetAutoFocus(false)
    f.searchBox:SetScript("OnTextChanged", function(s, user)
        if not user then return end
        QM.UI.SetScroll(f.scroll, 0)
        Hub:Refresh()
    end)
    f.searchBox:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    f.searchBox:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    f.searchBox:Hide()
    f.factionPick = Button(f.page, "", function(self)
        if not (QM.ShowContextMenu and QM.Journal) then return end
        local items = {{text = L["JOURNAL_FACTION"], isTitle = true}}
        for _, faction in ipairs(QM.Journal:Factions()) do
            items[#items + 1] = {text = faction.name, func = function()
                QM.Journal.factionId = faction.id
                Hub:Refresh()
            end}
        end
        QM:ShowContextMenu(items, self)
    end, 220)
    f.factionPick:SetPoint("TOPRIGHT", -6, -4)
    f.factionPick:Hide()
    -- The quest history's order: a click picks it, the same again turns it round
    f.sortPick = Button(f.page, "", function(self)
        if not QM.ShowContextMenu then return end
        local items = {{text = L["SORT_BY"], isTitle = true}}
        for _, key in ipairs(Hub.HISTORY_SORTS) do
            items[#items + 1] = {text = L[Hub.HISTORY_SORT_NAMES[key]], func = function()
                if Hub.historySort == key then Hub.historyDesc = not Hub.historyDesc
                else Hub.historySort, Hub.historyDesc = key, true end
                Hub:Refresh()
            end}
        end
        QM:ShowContextMenu(items, self)
    end, 150)
    f.sortPick:SetPoint("TOPRIGHT", f.searchBox, "TOPLEFT", -12, 0)
    f.sortPick:Hide()
    -- The level splits' run to compare with
    f.comparePick = Button(f.page, "", function(self)
        if not (QM.ShowContextMenu and QM.Splits) then return end
        local profile = QM.db and QM.db.profile
        local items = {{text = L["SPLITS_COMPARE"], isTitle = true},
            {text = L["SPLITS_COMPARE_NONE"], func = function()
                if profile and profile.levelSplits then profile.levelSplits.compareTo = nil end
                Hub:Refresh()
            end}}
        for _, entry in ipairs(QM.Splits:OtherRuns()) do
            local run = entry.run or {}
            local name = (run.name or entry.key) .. (run.previous and (" (" .. L["SPLITS_PREVIOUS"] .. ")") or "")
            items[#items + 1] = {text = string.format("%s  |cFF8A8A92%s %d|r", name, L["SPLITS_LEVEL_SHORT"], entry.top or 0), func = function()
                if profile and profile.levelSplits then profile.levelSplits.compareTo = entry.key end
                Hub:Refresh()
            end}
        end
        QM:ShowContextMenu(items, self)
    end, 220)
    f.comparePick:SetPoint("TOPRIGHT", -6, -4)
    f.comparePick:Hide()
    -- The run report as text for Discord (2.35.0)
    f.exportPick = Button(f.page, L["RUN_EXPORT"], function()
        if QM.RunReport then QM.RunReport:ShowExport() end
    end, 130)
    f.exportPick:SetPoint("TOPRIGHT", f.comparePick, "TOPLEFT", -12, 0)
    f.exportPick:Hide()
    f.back = Button(f.page, "< " .. (L["HUB_SECTION_ACHIEVEMENTS"] or ""), function() Hub:Show("achievements") end, 170)
    f.back:SetPoint("TOPRIGHT", -6, -4)
    f.back:Hide()

    f.pool = {}
    f.elapsed = 0
    f:SetScript("OnUpdate", function(s, dt)
        s.elapsed = s.elapsed + (dt or 0)
        if s.elapsed >= 2 and (Hub.page == "session" or Hub.page == "splits" or Hub.page == "runreport") then
            s.elapsed = 0
            Hub:Refresh()
        end
    end)
    -- Bigger or smaller with the grip in the bottom right corner; the page is laid out again
    if UI() and UI().MakeResizable then
        UI().MakeResizable(f, {key = "hub", minW = Hub.MIN_W, minH = Hub.MIN_H, onSize = function() Hub:Refresh() end})
    end
    f:Hide()
    self.frame = f
    return f
end

-- ============================================================================
-- Drawing: everything on the canvas comes from a pool per kind, hidden each time
-- ============================================================================

local function Take(f, kind, make)
    f.pool[kind] = f.pool[kind] or {list = {}, used = 0}
    local pool = f.pool[kind]
    pool.used = pool.used + 1
    local item = pool.list[pool.used]
    if not item then
        item = make(f.canvas)
        pool.list[pool.used] = item
    end
    item:ClearAllPoints()
    item:Show()
    return item
end

local function Release(f)
    if f.bookmark then f.bookmark:Hide() end
    for _, pool in pairs(f.pool) do
        for i = 1, #pool.list do pool.list[i]:Hide() end
        pool.used = 0
    end
end

local function MakeHeading(parent)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(22)
    QM.UI.GuildBand(h, 22, 0)
    h.text = Text(h, 11, Gold())
    h.text:SetPoint("LEFT", 13, 0)
    h.line = Rect(h, "ARTWORK", 1, 1, 1, 0.06)
    h.line:SetHeight(1)
    h.line:SetPoint("LEFT", h.text, "RIGHT", 10, 0)
    h.line:SetPoint("RIGHT", 0, 0)
    return h
end

local function Heading(f, y, text)
    local h = Take(f, "heading", MakeHeading)
    h:SetPoint("TOPLEFT", 0, y)
    h:SetPoint("TOPRIGHT", f.canvas, "TOPRIGHT", 0, y)
    h.text:SetText(string.upper(text or ""))
    return y - 28
end

local function MakeTile(parent)
    local t = Card(CreateFrame("Frame", nil, parent), 0.045)
    t:SetHeight(84)
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.stripe = Rect(t, "ARTWORK", Gold())
    t.stripe:SetPoint("TOPLEFT", 12, -1)
    t.stripe:SetPoint("TOPRIGHT", -12, -1)
    t.stripe:SetHeight(2)
    if QM.UI.IsAstral() then
        local glow = t:CreateTexture(nil, "BACKGROUND", nil, 2)
        glow:SetTexture(Icon("gradient"))
        glow:SetVertexColor(0.83, 0.52, 0.15, 0.18)
        glow:SetPoint("TOPLEFT", 5, -2)
        glow:SetPoint("TOPRIGHT", -5, -2)
        glow:SetHeight(56)
    end
    t.icon:SetSize(22, 22)
    t.icon:SetPoint("TOPLEFT", 14, -14)
    t.value = Text(t, 22, 1, 1, 1, "", true)
    t.value:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 10, 2)
    t.value:SetPoint("TOPRIGHT", -8, -12)
    t.value:SetWordWrap(false)
    t.label = Text(t, 11, 0.74, 0.78, 0.85)
    t.label:SetPoint("BOTTOMLEFT", 14, 12)
    t.label:SetPoint("BOTTOMRIGHT", -10, 12)
    if t.label.SetMaxLines then t.label:SetMaxLines(2) else t.label:SetWordWrap(false) end
    return t
end

-- A row of tiles: {icon, value, label}
local function Tiles(f, y, list, columns)
    columns = math.min(columns or 4, math.max(1, math.floor((CONTENT_W + 12) / 162)))
    local gap = 12
    local width = (CONTENT_W - gap * (columns - 1)) / columns
    for i, spec in ipairs(list) do
        local t = Take(f, "tile", MakeTile)
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        t:SetWidth(width)
        t:SetPoint("TOPLEFT", col * (width + gap), y - row * (84 + gap))
        t.icon:SetTexture(Icon(spec[1]))
        local r, g, b = Gold()
        t.stripe:SetColorTexture(r, g, b, 0.65)
        t.icon:SetVertexColor(r, g, b)
        t.value:SetFont(Font(true), 22, "")
        t.value:SetText(spec[2])
        if t.value:GetStringWidth() > width - 54 then t.value:SetFont(Font(true), 16, "") end
        t.label:SetText(spec[3])
        if UI() and UI().FadeIn then UI().FadeIn(t, 0.25, 6, (i - 1) * 0.03) end
    end
    local rows = math.ceil(#list / columns)
    return y - rows * (84 + gap)
end

local function MakeListRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(24)
    row.hover = Rect(row, "BACKGROUND", 1, 1, 1, 0.05)
    row.hover:SetAllPoints()
    row.hover:Hide()
    row.sel = Rect(row, "BACKGROUND", 1, 1, 1, 0.09)
    row.sel:SetAllPoints()
    row.sel:Hide()
    row.text = Text(row, 12, 0.9, 0.9, 0.93)
    row.text:SetPoint("LEFT", 10, 0)
    row.text:SetPoint("RIGHT", -64, 0)
    row.text:SetWordWrap(false)
    row.right = Text(row, 11, 0.69, 0.73, 0.81)
    row.right:SetPoint("RIGHT", -8, 0)
    row.right:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(s)
        if s.questId or s.tip then s.hover:Show() end
        if s.tip and GameTooltip then
            GameTooltip:SetOwner(s, QM.UI.TooltipAnchor(s))
            GameTooltip:SetText(s.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(s)
        s.hover:Hide()
        if s.tip and GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(s)
        if s.questId then
            Hub.selected = s.questId
            Hub:Refresh()
        end
    end)
    return row
end

local function MakeWideRow(parent)
    local row = MakeListRow(parent)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", 10, 0)
    row.text:SetPoint("RIGHT", -210, 0)
    return row
end

local function MakeSectionLabel(parent)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(22)
    h.text = Text(h, 11, Gold())
    h.text:SetPoint("BOTTOMLEFT", 4, 3)
    return h
end

local function MakeDetail(parent)
    local d = Card(CreateFrame("Frame", nil, parent), 0.04)
    d.title = Text(d, 15, 1, 1, 1, "", true)
    d.title:SetPoint("TOPLEFT", 16, -16)
    d.title:SetPoint("RIGHT", -16, 0)
    d.text = Text(d, 11, 0.85, 0.86, 0.9)
    d.text:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -12)
    d.text:SetPoint("RIGHT", -16, 0)
    d.text:SetJustifyV("TOP")
    d.text:SetSpacing(3)
    d.arrow = Button(d, L["JOURNAL_ARROW"], function()
        if Hub.selected and QM.Journal then QM.Journal:PointAtGiver(Hub.selected) end
    end, 140)
    d.arrow:SetPoint("BOTTOMLEFT", 16, 16)
    d.link = Button(d, L["LINK_IN_CHAT"], function()
        if Hub.selected and QM.LinkQuestToChat then QM:LinkQuestToChat(Hub.selected) end
    end, 120)
    d.link:SetPoint("LEFT", d.arrow, "RIGHT", 8, 0)
    return d
end

local function MakeBarRow(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(30)
    r.label = Text(r, 11, 0.88, 0.89, 0.92)
    r.label:SetPoint("TOPLEFT", 0, 0)
    r.label:SetPoint("RIGHT", -134, 0)
    r.label:SetWordWrap(false)
    r.value = Text(r, 11, 0.73, 0.77, 0.84)
    r.value:SetPoint("TOPRIGHT", 0, 0)
    r.value:SetJustifyH("RIGHT")
    r.bar = Bar(r, 5)
    r.bar:SetPoint("BOTTOMLEFT", 0, 4)
    r.bar:SetPoint("BOTTOMRIGHT", 0, 4)
    return r
end

local function MakeStatCard(parent)
    local c = Card(CreateFrame("Frame", nil, parent), 0.04)
    c.title = Text(c, 11, Gold())
    c.title:SetPoint("TOPLEFT", 14, -12)
    c.lines = {}
    return c
end

local function MakeAchCard(parent)
    local c = Card(CreateFrame("Frame", nil, parent), 0.04)
    c:SetHeight(82)
    c.medal = c:CreateTexture(nil, "ARTWORK")
    c.medal:SetSize(44, 44)
    c.medal:SetPoint("LEFT", 12, 2)
    c.name = Text(c, 12, 1, 1, 1, "", true)
    c.name:SetPoint("TOPLEFT", c.medal, "TOPRIGHT", 12, 0)
    c.name:SetPoint("RIGHT", -54, 0)
    c.name:SetWordWrap(false)
    c.desc = Text(c, 10, 0.62, 0.63, 0.68)
    c.desc:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -4)
    c.desc:SetPoint("RIGHT", -14, 0)
    c.desc:SetJustifyV("TOP")
    c.desc:SetHeight(26)
    c.bar = Bar(c, 5)
    c.bar:SetPoint("BOTTOMLEFT", c.medal, "BOTTOMRIGHT", 12, -6)
    c.bar:SetPoint("RIGHT", -70, 0)
    c.progress = Text(c, 10, 0.75, 0.76, 0.8)
    c.progress:SetPoint("LEFT", c.bar, "RIGHT", 8, 0)
    c.worth = Text(c, 14, Gold())
    c.worth:SetPoint("TOPRIGHT", -14, -12)
    c.worth:SetJustifyH("RIGHT")
    c:EnableMouse(true)
    return c
end

local function MakeCategoryTile(parent)
    local t = Card(CreateFrame("Button", nil, parent), 0.045)
    t:SetHeight(76)
    t.medal = t:CreateTexture(nil, "ARTWORK")
    t.medal:SetSize(38, 38)
    t.medal:SetPoint("LEFT", 12, 0)
    t.name = Text(t, 12, 1, 1, 1, "", true)
    t.name:SetPoint("TOPLEFT", t.medal, "TOPRIGHT", 10, -4)
    t.name:SetPoint("RIGHT", -10, 0)
    t.name:SetWordWrap(false)
    t.count = Text(t, 10, 0.62, 0.63, 0.68)
    t.count:SetPoint("TOPLEFT", t.name, "BOTTOMLEFT", 0, -4)
    t.bar = Bar(t, 4)
    t.bar:SetPoint("BOTTOMLEFT", t.medal, "BOTTOMRIGHT", 10, 2)
    t.bar:SetPoint("RIGHT", -12, 0)
    t.glow = Rect(t, "BACKGROUND", 1, 1, 1, 0.05, 1)
    t.glow:SetAllPoints()
    t.glow:Hide()
    t:SetScript("OnEnter", function(s) s.glow:Show() if UI() and UI().Pop then UI().Pop(s.medal, 1.08) end end)
    t:SetScript("OnLeave", function(s) s.glow:Hide() end)
    t:SetScript("OnClick", function(s) if s.cat then Hub:Show("ach:" .. s.cat) end end)
    return t
end

-- ============================================================================
-- Pages
-- ============================================================================

local Pages = {}
Hub.Pages = Pages

local function Achievements() return QM.Achievements end

-- The journal's lists, with the details card beside
local function JournalPage(f, page)
    local J = QM.Journal
    if not J then return 0 end
    local items = J:PageItems(page, page == "search" and (f.searchBox:GetText() or "") or nil) or {}
    local listWidth = math.floor(CONTENT_W * 0.52)
    local y = 0
    for _, item in ipairs(items) do
        if item.header then
            local h = Take(f, "section", MakeSectionLabel)
            h:SetPoint("TOPLEFT", 0, y)
            h:SetWidth(listWidth)
            h.text:SetText(item.header)
            y = y - 24
        else
            local row = Take(f, "row", MakeListRow)
            row:SetPoint("TOPLEFT", 0, y)
            row:SetWidth(listWidth)
            row.questId, row.tip = item.questId, item.tip
            row.text:SetText(item.text or "")
            row.right:SetText(item.right or "")
            row.sel:SetShown(item.questId ~= nil and item.questId == Hub.selected)
            y = y - 25
        end
    end
    -- The details card stays beside the list, in view while the list scrolls (it
    -- used to lie on the scrolling page and went up with a long list of factions)
    local detail = f.fixedDetail
    if not detail then
        detail = MakeDetail(f.page)
        f.fixedDetail = detail
    end
    detail:ClearAllPoints()
    detail:SetPoint("TOPLEFT", f.page, "TOPLEFT", listWidth + 16, -46)
    detail:SetPoint("BOTTOMRIGHT", f.page, "BOTTOMRIGHT", -8, 0)
    if detail.SetFrameLevel and f.scroll.GetFrameLevel then detail:SetFrameLevel((f.scroll:GetFrameLevel() or 1) + 5) end
    detail:Show()
    if Hub.selected and J.Details then
        local title, lines = J:Details(Hub.selected)
        detail.title:SetText(title or "")
        detail.text:SetText(table.concat(lines or {}, "\n"))
        detail.arrow:Show(); detail.link:Show()
    else
        detail.title:SetText(L["HUB_PICK_QUEST"])
        detail.text:SetText(L["HUB_PICK_QUEST_DESC"])
        detail.arrow:Hide(); detail.link:Hide()
    end
    return math.max(-y, 10)
end

local TITLES = {
    journey = {"JOURNAL_JOURNEY", "HUB_SUB_JOURNEY"}, zone = {"JOURNAL_ZONE", "HUB_SUB_ZONE"},
    faction = {"JOURNAL_FACTION", "HUB_SUB_FACTION"}, search = {"SEARCH", "HUB_SUB_SEARCH"},
    stats = {"HUB_STATS_TITLE", "HUB_SUB_STATS"}, session = {"JOURNAL_SESSION", "HUB_SUB_SESSION"},
    zones = {"DASH_ZONES", "HUB_SUB_ZONES"}, history = {"DASH_HISTORY", "HUB_SUB_HISTORY"},
    splits = {"SPLITS_TITLE", "HUB_SUB_SPLITS"}, runreport = {"RUN_TITLE", "HUB_SUB_RUN"},
    mentor = {"MENTOR_TITLE", "HUB_SUB_MENTOR"}, gear = {"GEAR_TITLE", "HUB_SUB_GEAR"},
    codex = {"CODEX_TITLE", "HUB_SUB_CODEX"}, dungeons = {"DUNGEON_TITLE", "HUB_SUB_DUNGEONS"},
    achievements = {"HUB_ACH_TITLE", "HUB_SUB_ACH"}, recent = {"HUB_RECENT", "HUB_SUB_RECENT"},
    storyPlaces = {"COMPENDIUM_PLACES", "COMPENDIUM_SUB_PLACES"}, storyBooks = {"COMPENDIUM_BOOKS", "COMPENDIUM_SUB_BOOKS"},
    storyBosses = {"COMPENDIUM_BOSSES", "COMPENDIUM_SUB_BOSSES"}, storyHeard = {"HEARD_TITLE", "HEARD_SUB"},
    diary = {"DIARY_DAYS", "DIARY_SUB"}, people = {"DIARY_PEOPLE", "DIARY_PEOPLE_SUB"},
    diaryStory = {"DIARY_STORY", "DIARY_STORY_SUB"}, diarySeen = {"DIARY_SEEN", "DIARY_SEEN_SUB"},
}

for _, key in ipairs({"journey", "zone", "faction", "search"}) do
    Pages[key] = function(f) return JournalPage(f, key) end
end

Pages.stats = function(f)
    local summary = QM.GetStatsSummary and QM:GetStatsSummary() or {}
    local A = Achievements()
    local points = A and A.defs and A:Summary().points or 0
    local fastest = summary.fastestQuest and summary.fastestQuest.duration
    local y = Tiles(f, 0, {
        {"done", Num(summary.totalCompleted), L["QUESTS_COMPLETED"]},
        {"xp", Short(summary.totalXP), L["HUB_XP_FROM_QUESTS"]},
        {"time", Dur(summary.averageTime), L["AVG_QUEST_TIME"]},
        {"spark", Num(points), L["HUB_POINTS"]},
        {"quests", string.format("%.1f", summary.questsPerHour or 0), L["QUESTS_PER_HOUR"]},
        {"turnin", Num(summary.sessionCompleted), L["SESSION_QUESTS"]},
        {"abandon", Num(summary.totalAbandoned), L["HUB_ABANDONED"]},
        {"go", fastest and Dur(fastest) or "-", L["HUB_FASTEST"]},
    })
    y = y - 6
    -- The level: how far, as a big bar
    local xp, maxXP = UnitXP and UnitXP("player") or 0, UnitXPMax and UnitXPMax("player") or 0
    if maxXP > 0 then
        y = Heading(f, y, L["HUB_LEVEL_PROGRESS"])
        local r = Take(f, "barrow", MakeBarRow)
        r:SetPoint("TOPLEFT", 0, y)
        r:SetWidth(CONTENT_W)
        r.bar.width = CONTENT_W
        local level = UnitLevel and UnitLevel("player") or 1
        r.label:SetText(string.format(L["HUB_LEVEL_LINE"], level))
        r.value:SetText(string.format("%s / %s", Num(xp), Num(maxXP)))
        r.bar:Set(xp / maxXP)
        y = y - 40
    end
    -- Top zones: bars
    local zones = QM.GetTopQuestZones and QM:GetTopQuestZones(6) or {}
    if #zones > 0 then
        y = Heading(f, y, L["DASH_TOP_ZONES"])
        local top = zones[1].count or 1
        for _, z in ipairs(zones) do
            local r = Take(f, "barrow", MakeBarRow)
            r:SetPoint("TOPLEFT", 0, y)
            r:SetWidth(CONTENT_W)
            r.bar.width = CONTENT_W
            r.label:SetText(z.name or "")
            r.value:SetText(Num(z.count))
            r.bar:Set((z.count or 0) / math.max(1, top))
            y = y - 34
        end
    end
    return -y + 10
end

Pages.session = function(f)
    local J = QM.Journal
    local sections = J and J.SessionSections and J:SessionSections() or {}
    local gap = 14
    local width = (CONTENT_W - gap) / 2
    local heights = {0, 0}
    for _, section in ipairs(sections) do
        local col = heights[1] <= heights[2] and 1 or 2
        local card = Take(f, "statcard", MakeStatCard)
        card:SetWidth(width)
        card:SetPoint("TOPLEFT", (col - 1) * (width + gap), -heights[col])
        card.title:SetText(string.upper(section.title or ""))
        local ly = -34
        for i, row in ipairs(section.rows) do
            local line = card.lines[i]
            if not line then
                line = {label = Text(card, 11, 0.8, 0.81, 0.85), value = Text(card, 11, 1, 1, 1)}
                line.value:SetJustifyH("RIGHT")
                card.lines[i] = line
            end
            line.label:ClearAllPoints(); line.value:ClearAllPoints()
            line.label:SetPoint("TOPLEFT", 14, ly)
            line.value:SetPoint("TOPRIGHT", -14, ly)
            line.label:SetText(row[1]); line.value:SetText(row[2])
            line.label:Show(); line.value:Show()
            ly = ly - 18
        end
        for i = #section.rows + 1, #card.lines do card.lines[i].label:Hide(); card.lines[i].value:Hide() end
        local h = -ly + 10
        card:SetHeight(h)
        heights[col] = heights[col] + h + gap
    end
    local y = -math.max(heights[1], heights[2])
    -- The two resets, as on the journal's page
    local reset = Take(f, "resets", function(parent)
        local holder = CreateFrame("Frame", nil, parent)
        holder:SetSize(300, 26)
        holder.xp = Button(holder, L["RESET_XP"], function()
            if QM.ResetXPTracker then QM:ResetXPTracker() end
            Hub:Refresh()
        end, 140)
        holder.xp:SetPoint("LEFT", 0, 0)
        holder.session = Button(holder, L["RESET_SESSION"], function()
            if QM.ResetSessionStats then QM:ResetSessionStats() end
            Hub:Refresh()
        end, 140)
        holder.session:SetPoint("LEFT", holder.xp, "RIGHT", 10, 0)
        return holder
    end)
    reset:SetPoint("TOPLEFT", 0, y - 4)
    return -y + 40
end

-- Where the quests were done: each zone, its quests done of those it has
-- (the Dashboard window's zones)
function Hub.ZoneList()
    local list = {}
    -- 2.75.0: every zone with a quest done, by the game's completed flags (ZoneProgressList)
    for _, z in ipairs(QM.ZoneProgressList and QM:ZoneProgressList() or {}) do
        list[#list + 1] = {name = z.name, done = z.done, total = z.total,
            share = z.total > 0 and math.min(1, z.done / z.total) or 0}
    end
    table.sort(list, function(a, b)
        if a.share ~= b.share then return a.share > b.share end
        return a.name < b.name
    end)
    return list
end

local function Note(f, y, text)
    local h = Take(f, "section", MakeSectionLabel)
    h:SetPoint("TOPLEFT", 0, y)
    h:SetWidth(CONTENT_W)
    h.text:SetText(text)
    return y - 30
end

Pages.zones = function(f)
    local list = Hub.ZoneList()
    if #list == 0 then return -Note(f, 0, L["DASH_NO_ZONE_DATA"]) + 10 end
    local done, total = 0, 0
    for _, z in ipairs(list) do done, total = done + z.done, total + z.total end
    local y = Heading(f, 0, L["DASH_OVERALL_PROGRESS"])
    local function BarLine(label, value, share, full)
        local r = Take(f, "barrow", MakeBarRow)
        r:SetPoint("TOPLEFT", 0, y)
        r:SetWidth(CONTENT_W)
        r.bar.width = CONTENT_W
        r.label:SetText(label)
        r.value:SetText(value)
        r.bar:Set(share, full)
        y = y - 34
    end
    local all = total > 0 and done / total or 0
    BarLine(string.format("%d / %d", done, total), string.format("%d%%", math.floor(all * 100 + 0.5)), all, all >= 1)
    y = Heading(f, y - 6, L["DASH_ZONES"])
    for _, z in ipairs(list) do
        BarLine(z.name, string.format("%d / %d  |cFF8A8A92%d%%|r", z.done, z.total, math.floor(z.share * 100 + 0.5)), z.share, z.share >= 1)
    end
    return -y + 10
end

-- The quest history, searched and in the order picked (the Dashboard window's history)
Hub.HISTORY_SORTS = {"time", "name", "level", "duration"}
Hub.HISTORY_SORT_NAMES = {time = "DASH_SORT_TIME", name = "DASH_SORT_NAME", level = "DASH_SORT_LEVEL", duration = "DASH_SORT_DURATION"}
Hub.historySort, Hub.historyDesc = "time", true
Hub.HISTORY_SHOWN = 300

function Hub.HistoryList(search)
    return QM:FilteredQuestHistory(search, Hub.historySort, Hub.historyDesc)
end

Pages.history = function(f)
    local list, total = Hub.HistoryList(f.searchBox:GetText())
    if total == 0 then return -Note(f, 0, L["DASH_NO_HISTORY"]) + 10 end
    if #list == 0 then return -Note(f, 0, L["SEARCH_NO_RESULT"]) + 10 end
    local y = Heading(f, 0, string.format(L["DASH_SHOWING_ENTRIES"], math.min(#list, Hub.HISTORY_SHOWN), total))
    for i = 1, math.min(#list, Hub.HISTORY_SHOWN) do
        local entry = list[i]
        local row = Take(f, "wide", MakeWideRow)
        row:SetPoint("TOPLEFT", 0, y)
        row:SetWidth(CONTENT_W)
        row.questId, row.tip = nil, entry.title
        row.sel:Hide()
        local xp = (entry.xp or 0) > 0 and ("  |cFF8A8A92+" .. Short(entry.xp) .. " XP|r") or ""
        row.text:SetText(string.format("|cFF8A8A92[%s]|r %s%s", tostring(entry.level or "?"), entry.title or "?", xp))
        local when = (entry.timestamp and date) and date("%Y-%m-%d %H:%M", entry.timestamp) or ""
        row.right:SetText(string.format("%s   %s", (entry.duration or 0) > 0 and Dur(entry.duration) or "-", when))
        y = y - 25
    end
    if #list > Hub.HISTORY_SHOWN then
        y = Note(f, y - 4, string.format(L["HUB_HISTORY_MORE"], #list - Hub.HISTORY_SHOWN))
    end
    return -y + 10
end

-- How long each level took, against the run picked (the level splits window)
Pages.splits = function(f)
    local S = QM.Splits
    if not S then return 0 end
    local compare = S:CompareRun()
    local y = 0
    local level = S.baseline and S.baseline.level
    y = Tiles(f, y, {
        {"time", level and S.Format(S:CurrentLevelTime()) or "-", level and string.format(L["HUB_SPLITS_ON_LEVEL"], level) or L["SPLITS_WAITING"]},
        {"go", S.Format(S:TotalTime()), L["JOURNAL_PLAYED"]},
        {"xp", S.AverageLevelTime and S.Format(S:AverageLevelTime()) or "-", L["AVERAGE_PER_LEVEL"]},
    }, 3)
    y = Heading(f, y - 4, compare and string.format(L["HUB_SPLITS_VS"], compare.name or "?") or L["SPLITS_TITLE"])
    local rows = S:Rows(60)
    if #rows == 0 then return -Note(f, y, L["SPLITS_EMPTY"]) + 10 end
    for i = #rows, 1, -1 do
        local row = rows[i]
        local line = Take(f, "wide", MakeWideRow)
        line:SetPoint("TOPLEFT", 0, y)
        line:SetWidth(CONTENT_W)
        line.questId, line.tip = nil, nil
        line.sel:Hide()
        line.text:SetText(string.format("%s %d   |cFF8A8A92%s|r", L["SPLITS_LEVEL_SHORT"], row.level, S.Format(row.at)))
        line.right:SetText(string.format("%s   %s", row.duration and S.Format(row.duration) or "-", S.FormatDelta(row.delta)))
        y = y - 25
    end
    return -y + 10
end

-- Where the time of the run went (Modules/RunReport.lua): the states as bars,
-- against the run compared with; what to look at; each level; the slowest
-- steps of each route played
Pages.runreport = function(f)
    local R, S = QM.RunReport, QM.Splits
    if not (R and S) then return 0 end
    if not R:IsEnabled() then return -Note(f, 0, L["RUN_OFF"]) + 10 end
    local mine = R:Report()
    local all = R:Totals(mine)
    if all.time < 1 then return -Note(f, 0, L["RUN_EMPTY"]) + 10 end
    local current = UnitLevel and UnitLevel("player") or nil
    local theirs, theirName = R:CompareReport()
    local biggest, share = R:Biggest(all)
    local y = Tiles(f, 0, {
        {"time", S.Format(all.time), L["RUN_RECORDED"]},
        {"turnin", Num(all.quests), L["QUESTS_COMPLETED"]},
        {"xp", all.xp > 0 and string.format("%d%%", math.floor(all.questXP / all.xp * 100 + 0.5)) or "-", L["RUN_QUEST_XP_SHARE"]},
        {"abandon", Num(all.deaths), L["RUN_DEATHS"]},
    })
    -- the states; against the other run over the levels both finished
    local common = R:CommonLevels(mine, theirs, current)
    local a, b
    if #common > 0 then a, b = R:Totals(mine, common), R:Totals(theirs, common) end
    y = Heading(f, y - 4, (#common > 0) and string.format(L["RUN_WHERE_VS"], theirName or "?", common[1], common[#common]) or L["RUN_WHERE"])
    for _, kind in ipairs(R.KINDS) do
        local v = all.t[kind] or 0
        if v > 0 or (a and (b.t[kind] or 0) > 0) then
            local r = Take(f, "barrow", MakeBarRow)
            r:SetPoint("TOPLEFT", 0, y)
            r:SetWidth(CONTENT_W)
            r.bar.width = CONTENT_W
            r.label:SetText(L[R.KIND_NAMES[kind]] or kind)
            local delta = a and S.FormatDelta((a.t[kind] or 0) - (b.t[kind] or 0)) or ""
            r.value:SetText(string.format("%s  |cFF8A8A92%d%%|r  %s", S.Format(v), math.floor(v / all.time * 100 + 0.5), delta))
            r.bar:Set(v / all.time)
            y = y - 34
        end
    end
    -- what to look at
    local hints = R:Hints(mine, theirs, current)
    if #hints > 0 then
        y = Heading(f, y - 4, L["RUN_TIPS"])
        for _, hint in ipairs(hints) do
            local row = Take(f, "wide", MakeWideRow)
            row:SetPoint("TOPLEFT", 0, y)
            row:SetWidth(CONTENT_W)
            row.questId, row.tip = nil, nil
            row.sel:Hide()
            row.text:SetText(R:HintText(hint))
            row.right:SetText("")
            y = y - 25
        end
    end
    -- each level, newest first: the time and its three biggest parts
    y = Heading(f, y - 4, L["RUN_PER_LEVEL"])
    local levels = R:Levels(mine)
    for i = #levels, 1, -1 do
        local level = levels[i]
        local e = mine.levels[level]
        local total = R:LevelTime(e)
        if total >= 1 then
            local parts = {}
            for _, kind in ipairs(R.KINDS) do
                if (e.t[kind] or 0) > 0 then parts[#parts + 1] = {kind = kind, v = e.t[kind]} end
            end
            table.sort(parts, function(p, q) return p.v > q.v end)
            local text = {}
            for j = 1, math.min(3, #parts) do
                text[j] = string.format("%s %d%%", L[R.KIND_NAMES[parts[j].kind]] or parts[j].kind, math.floor(parts[j].v / total * 100 + 0.5))
            end
            local row = Take(f, "wide", MakeWideRow)
            row:SetPoint("TOPLEFT", 0, y)
            row:SetWidth(CONTENT_W)
            row.questId, row.tip = nil, nil
            row.sel:Hide()
            row.text:SetText(string.format("%s %d   %s%s", L["SPLITS_LEVEL_SHORT"], level, S.Format(total),
                level == current and ("  |cFF8A8A92" .. L["RUN_NOW"] .. "|r") or ""))
            row.right:SetText("|cFF8A8A92" .. table.concat(text, "   ") .. "|r")
            y = y - 25
        end
    end
    -- the routes played: their slowest steps
    for _, entry in ipairs(R:Routes(mine)) do
        y = Heading(f, y - 4, string.format(L["RUN_ROUTE_SLOWEST"], entry.route.name or entry.key, S.Format(entry.route.time)))
        for _, step in ipairs(R:SlowestSteps(entry.route, 8)) do
            local row = Take(f, "wide", MakeWideRow)
            row:SetPoint("TOPLEFT", 0, y)
            row:SetWidth(CONTENT_W)
            row.questId, row.tip = nil, nil
            row.sel:Hide()
            row.text:SetText((step.index and ("|cFF8A8A92" .. step.index .. ".|r ") or "") .. (step.label or ""))
            row.right:SetText(S.Format(step.time))
            y = y - 25
        end
    end
    return -y + 10
end

-- The mentor (Modules/Mentor.lua): a card per topic, what needs doing first
local function MakeMentorCard(parent)
    local c = Card(CreateFrame("Frame", nil, parent), 0.04)
    c:SetHeight(74)
    c.mark = Rect(c, "ARTWORK", Gold())
    c.mark:SetWidth(3)
    c.mark:SetPoint("TOPLEFT", 0, -10)
    c.mark:SetPoint("BOTTOMLEFT", 0, 10)
    c.title = Text(c, 12, 1, 1, 1, "", true)
    c.title:SetPoint("TOPLEFT", 16, -14)
    c.title:SetPoint("RIGHT", -170, 0)
    c.text = Text(c, 11, 0.75, 0.76, 0.8)
    c.text:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
    c.text:SetPoint("RIGHT", -170, 0)
    c.bar = Bar(c, 5)
    c.bar:SetPoint("BOTTOMLEFT", 16, 12)
    c.bar:SetPoint("RIGHT", -170, 0)
    c.action = Button(c, "", function(s) if s.fn then s.fn() end end, 140)
    c.action:SetPoint("TOPRIGHT", -16, -12)
    c.hide = Button(c, L["MENTOR_HIDE"], function(s)
        if s.kind and QM.Mentor then QM.Mentor:Hide(s.kind) end
    end, 140)
    c.hide:SetPoint("TOPRIGHT", c.action, "BOTTOMRIGHT", 0, -4)
    return c
end

Pages.mentor = function(f)
    local M = QM.Mentor
    if not M then return 0 end
    local tips = {}
    for _, tip in ipairs(M:Tips()) do tips[tip.kind] = true end
    local y = 0
    for _, topic in ipairs(M:Topics()) do
        local c = Take(f, "mentor", MakeMentorCard)
        c:SetPoint("TOPLEFT", 0, y)
        c:SetWidth(CONTENT_W)
        c.title:SetText(topic.title or "")
        if topic.attention then c.title:SetTextColor(Gold()) else c.title:SetTextColor(0.8, 0.81, 0.85) end
        c.mark:SetShown(topic.attention == true)
        c.text:SetText(topic.text or "")
        if topic.progress then
            c.bar.width = CONTENT_W - 186
            c.bar:Show()
            c.bar:Set(topic.progress, topic.progress >= 1)
        else
            c.bar:Hide()
        end
        c.action.fn = topic.action
        c.action.text:SetText(topic.actionLabel or "")
        c.action:SetShown(topic.action ~= nil)
        c.hide.kind = topic.kind
        c.hide:SetShown(tips[topic.kind] == true)
        y = y - 84
    end
    return -y + 10
end

-- Gear help (Modules/Gear.lua): the upgrades in the bags, the role, the weights
local function MakeGearRow(parent)
    local c = Card(CreateFrame("Button", nil, parent), 0.04)
    c:SetHeight(52)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(32, 32)
    c.icon:SetPoint("LEFT", 12, 0)
    c.name = Text(c, 12, 1, 1, 1)
    c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 10, -1)
    c.name:SetPoint("RIGHT", -290, 0)
    c.name:SetWordWrap(false)
    c.sub = Text(c, 10, 0.6, 0.61, 0.66)
    c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 10, 1)
    c.sub:SetPoint("RIGHT", -290, 0)
    c.sub:SetWordWrap(false)
    c.gain = Text(c, 15, 0.33, 0.87, 0.33, "", true)
    c.gain:SetPoint("RIGHT", -210, 0)
    c.gain:SetJustifyH("RIGHT")
    c.ignore = Button(c, L["GEAR_IGNORE"], function(s) if s.id and QM.Gear then QM.Gear:Ignore(s.id) end end, 90)
    c.ignore:SetPoint("RIGHT", -12, 0)
    c.equip = Button(c, L["GEAR_EQUIP"], function(s) if s.entry and QM.Gear then QM.Gear:Equip(s.entry) end end, 90)
    c.equip:SetPoint("RIGHT", c.ignore, "LEFT", -8, 0)
    c:SetScript("OnEnter", function(s)
        if s.link and GameTooltip then
            GameTooltip:SetOwner(s, QM.UI.TooltipAnchor(s))
            pcall(GameTooltip.SetHyperlink, GameTooltip, s.link)
            GameTooltip:Show()
        end
    end)
    c:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return c
end

-- A line of text with up to two buttons on the right
local function MakeGearBar(parent)
    local c = Card(CreateFrame("Frame", nil, parent), 0.04)
    c:SetHeight(44)
    c.text = Text(c, 12, 1, 1, 1)
    c.text:SetPoint("LEFT", 14, 0)
    c.text:SetPoint("RIGHT", -310, 0)
    c.text:SetWordWrap(false)
    c.second = Button(c, "", function(s) if s.fn then s.fn() end end, 140)
    c.second:SetPoint("RIGHT", -12, 0)
    c.first = Button(c, "", function(s) if s.fn then s.fn() end end, 140)
    c.first:SetPoint("RIGHT", c.second, "LEFT", -8, 0)
    return c
end

local function GearBar(f, y, text, first, firstFn, second, secondFn)
    local c = Take(f, "gearbar", MakeGearBar)
    c:SetPoint("TOPLEFT", 0, y)
    c:SetWidth(CONTENT_W)
    c.text:SetText(text)
    c.first.text:SetText(first or "")
    c.first.fn = firstFn
    c.first:SetShown(firstFn ~= nil)
    c.second.text:SetText(second or "")
    c.second.fn = secondFn
    c.second:SetShown(secondFn ~= nil)
    return y - 52
end

local function MakeWeightCell(parent)
    local c = Card(CreateFrame("Frame", nil, parent), 0.035)
    c:SetHeight(30)
    c.label = Text(c, 11, 0.8, 0.81, 0.85)
    c.label:SetPoint("LEFT", 10, 0)
    c.label:SetPoint("RIGHT", -100, 0)
    c.label:SetWordWrap(false)
    c.value = Text(c, 12, 1, 1, 1, "", true)
    c.value:SetPoint("RIGHT", -62, 0)
    c.value:SetJustifyH("RIGHT")
    c.minus = Button(c, "-", function(s) if QM.Gear and s.stat then QM.Gear:Nudge(s.stat, -1) end end, 24)
    c.minus:SetPoint("RIGHT", -34, 0)
    c.plus = Button(c, "+", function(s) if QM.Gear and s.stat then QM.Gear:Nudge(s.stat, 1) end end, 24)
    c.plus:SetPoint("RIGHT", -6, 0)
    return c
end

local function MakeGearNote(parent)
    local h = CreateFrame("Frame", nil, parent)
    h.text = Text(h, 11, 0.6, 0.61, 0.66)
    h.text:SetPoint("TOPLEFT", 4, 0)
    h.text:SetWordWrap(true)
    return h
end

-- A weight as the page writes it: 1, 0.5, 0.01
function Hub.WeightText(value)
    local text = string.format("%.3f", tonumber(value) or 0):gsub("0+$", ""):gsub("%.$", "")
    return text
end

Pages.gear = function(f)
    local G = QM.Gear
    if not G then return 0 end
    local y = 0
    local role, source = G:Role()
    local sourceText = L[source == "pick" and "GEAR_ROLE_PICKED" or (source == "talents" and "GEAR_ROLE_TALENTS" or "GEAR_ROLE_CLASS")]
    y = GearBar(f, y, string.format(L["GEAR_ROLE_LINE"], G:RoleName(role), sourceText),
        L["GEAR_ROLE_CHANGE"], function() G:CycleRole() end,
        L["GEAR_RESET"], G:Changes(role) > 0 and function() G:ResetWeights(role) end or nil)

    y = Heading(f, y - 6, L["GEAR_UPGRADES"])
    local list = G:Upgrades()
    if #list == 0 then y = Note(f, y, L["GEAR_NONE"]) end
    for _, entry in ipairs(list) do
        local c = Take(f, "gearrow", MakeGearRow)
        c:SetPoint("TOPLEFT", 0, y)
        c:SetWidth(CONTENT_W)
        c.link = entry.link
        c.icon:SetTexture(entry.info.icon)
        c.name:SetText(entry.link)
        local slotName = _G[G.SLOT_NAMES[entry.result.slot] or ""] or ""
        local old = entry.result.oldLink and G.ItemInfo(entry.result.oldLink)
        c.sub:SetText(old and string.format(L["GEAR_INSTEAD"], slotName, old.name)
            or string.format(L["GEAR_EMPTY_IN"], slotName))
        local pct = G.Percent(entry.result)
        c.gain:SetText(pct and string.format("+%d%%", pct) or L["GEAR_EMPTY_SLOT"])
        c.equip.entry = entry
        c.ignore.id = entry.id
        y = y - 60
    end
    local ignored = G:IgnoredCount()
    if ignored > 0 then
        y = GearBar(f, y, string.format(L["GEAR_IGNORED"], ignored), nil, nil,
            L["GEAR_IGNORED_CLEAR"], function() G:ClearIgnored() end)
    end

    y = Heading(f, y - 6, L["GEAR_WEIGHTS"])
    local weights, suggested = G:Weights(role), G:Suggested(role)
    local columns, gap = 4, 8
    local width = (CONTENT_W - gap * (columns - 1)) / columns
    for i, stat in ipairs(G.STATS) do
        local c = Take(f, "gearweight", MakeWeightCell)
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        c:SetWidth(width)
        c:SetPoint("TOPLEFT", col * (width + gap), y - row * 36)
        c.label:SetText(L["GEAR_STAT_" .. stat] or stat)
        local value = weights[stat] or 0
        c.value:SetText(Hub.WeightText(value))
        if value ~= (suggested[stat] or 0) then c.value:SetTextColor(Gold()) else c.value:SetTextColor(1, 1, 1) end
        c.minus.stat, c.plus.stat = stat, stat
    end
    y = y - math.ceil(#G.STATS / columns) * 36 - 6

    local note = Take(f, "gearnote", MakeGearNote)
    note:SetPoint("TOPLEFT", 0, y)
    note:SetWidth(CONTENT_W)
    note.text:SetWidth(CONTENT_W - 8)
    local text = L["GEAR_NOTE"]
    if QM.isClassicLine or QM.isClassic or QM.isForever then text = text .. " " .. L["GEAR_NOTE_CLASSIC"] end
    note.text:SetText(text)
    local height = (note.text.GetStringHeight and note.text:GetStringHeight()) or 30
    note:SetHeight(height + 4)
    y = y - height - 14
    return -y + 10
end

-- An achievement as a card
local function DrawAchievement(f, def, x, y, width)
    local A = Achievements()
    local c = Take(f, "achcard", MakeAchCard)
    c:SetWidth(width)
    c:SetPoint("TOPLEFT", x, y)
    local earned = A:IsEarned(def.id)
    c.medal:SetTexture(Icon(Hub.CATEGORY_ICONS[def.cat] or "medal_crest"))
    if c.medal.SetDesaturated then c.medal:SetDesaturated(not earned) end
    c.medal:SetAlpha(earned and 1 or 0.45)
    c.name:SetText(def.name)
    c.name:SetTextColor(earned and 0.4 or 1, earned and 0.88 or 1, earned and 0.5 or 1)
    local desc = def.desc or ""
    local at = A:Store().earned[def.id]
    if earned and type(at) == "number" and at > 0 and date then
        desc = desc .. "  |cFF55DD55" .. string.format(L["ACH_EARNED_ON"], date("%Y-%m-%d", at)) .. "|r"
    end
    c.desc:SetText(desc)
    c.bar.width = width - 140
    c.bar:Set(earned and 1 or (def.need > 0 and def.have / def.need or 0), earned)
    c.progress:SetText(A.Progress and A.Progress(def) or "")
    c.worth:SetText(tostring(def.points))
    return c
end

local function AchievementGrid(f, y, list)
    local gap = 12
    local width = (CONTENT_W - gap) / 2
    for i, def in ipairs(list) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        DrawAchievement(f, def, col * (width + gap), y - row * (82 + gap), width)
    end
    return y - math.ceil(#list / 2) * (82 + gap)
end

-- What is earned, newest first
local function Recent(n)
    local A = Achievements()
    local list = {}
    if not (A and A.defs) then return list end
    local earned = A:Store().earned
    for _, def in ipairs(A.defs) do
        if type(earned[def.id]) == "number" then list[#list + 1] = def end
    end
    table.sort(list, function(a, b)
        local ta, tb = earned[a.id] or 0, earned[b.id] or 0
        if ta ~= tb then return ta > tb end
        return a.id < b.id
    end)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end
Hub.Recent = Recent

Pages.achievements = function(f)
    local A = Achievements()
    if not A then return 0 end
    if not A:IsEnabled() then
        local h = Take(f, "section", MakeSectionLabel)
        h:SetPoint("TOPLEFT", 0, 0)
        h:SetWidth(CONTENT_W)
        h.text:SetText(L["ACH_OFF"])
        return 40
    end
    if not A.defs then
        local h = Take(f, "section", MakeSectionLabel)
        h:SetPoint("TOPLEFT", 0, 0)
        h:SetWidth(CONTENT_W)
        h.text:SetText(L["ACH_COUNTING"])
        return 40
    end
    local s = A:Summary()
    -- The banner: points, how many, one long bar, the account's best
    local banner = Take(f, "banner", function(parent)
        local b = Card(CreateFrame("Frame", nil, parent), 0.06, Gold())
        b:SetHeight(96)
        b.medal = b:CreateTexture(nil, "ARTWORK")
        b.medal:SetSize(60, 60)
        b.medal:SetPoint("LEFT", 18, 0)
        b.medal:SetTexture(Icon("guild_laurel") or Icon("medal_crest"))
        b.total = Text(b, 26, Gold())
        b.total:SetPoint("TOPLEFT", b.medal, "TOPRIGHT", 16, 2)
        b.count = Text(b, 12, 0.85, 0.86, 0.9)
        b.count:SetPoint("LEFT", b.total, "RIGHT", 14, -2)
        b.best = Text(b, 10, 0.62, 0.63, 0.68)
        b.best:SetPoint("TOPRIGHT", -18, -16)
        b.best:SetJustifyH("RIGHT")
        b.bar = Bar(b, 8)
        b.bar:SetPoint("BOTTOMLEFT", b.medal, "BOTTOMRIGHT", 16, 4)
        b.bar:SetPoint("RIGHT", -18, 0)
        return b
    end)
    banner:SetPoint("TOPLEFT", 0, 0)
    banner:SetWidth(CONTENT_W)
    banner.total:SetText(string.format(L["HUB_POINTS_LINE"], Num(s.points)))
    banner.count:SetText(string.format(L["HUB_COUNT_LINE"], s.count, s.total))
    local bestKey, best = A:Best()
    banner.best:SetText(bestKey and best and string.format(L["ACH_BEST"], bestKey, best.points or 0) or "")
    banner.bar.width = CONTENT_W - 120
    banner.bar:Set(s.total > 0 and s.count / s.total or 0, s.total > 0 and s.count == s.total)
    local y = -110

    -- A tile per category
    y = Heading(f, y, L["HUB_CATEGORIES"])
    local byCat = {}
    for _, def in ipairs(A.defs) do
        local c = byCat[def.cat] or {done = 0, total = 0}
        c.total = c.total + 1
        if A:IsEarned(def.id) then c.done = c.done + 1 end
        byCat[def.cat] = c
    end
    local cats = {}
    for _, cat in ipairs(A.CATEGORIES) do if byCat[cat] then cats[#cats + 1] = cat end end
    local gap, columns = 12, 3
    local width = (CONTENT_W - gap * (columns - 1)) / columns
    for i, cat in ipairs(cats) do
        local t = Take(f, "cattile", MakeCategoryTile)
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        t:SetWidth(width)
        t:SetPoint("TOPLEFT", col * (width + gap), y - row * (76 + gap))
        t.cat = cat
        t.medal:SetTexture(Icon(Hub.CATEGORY_ICONS[cat] or "medal_crest"))
        t.name:SetText(L[A.CATEGORY_NAMES[cat]] or cat)
        local c = byCat[cat]
        t.count:SetText(string.format("%d / %d", c.done, c.total))
        t.bar.width = width - 70
        t.bar:Set(c.done / math.max(1, c.total), c.done == c.total)
        if UI() and UI().FadeIn then UI().FadeIn(t, 0.25, 6, (i - 1) * 0.025) end
    end
    y = y - math.ceil(#cats / columns) * (76 + gap) - 4

    -- The closest ones
    local near = A:Nearest(4)
    if #near > 0 then
        y = Heading(f, y, L["HUB_ALMOST"])
        y = AchievementGrid(f, y, near)
    end
    return -y + 10
end

Pages.recent = function(f)
    local list = Recent(30)
    if #list == 0 then
        local h = Take(f, "section", MakeSectionLabel)
        h:SetPoint("TOPLEFT", 0, 0)
        h:SetWidth(CONTENT_W)
        h.text:SetText(L["HUB_NONE_YET"])
        return 40
    end
    return -AchievementGrid(f, 0, list) + 10
end

-- One category's achievements
local function CategoryPage(f, cat)
    local A = Achievements()
    if not (A and A.defs) then return 0 end
    local list, done = {}, {}
    for _, def in ipairs(A.defs) do
        if def.cat == cat then
            if A:IsEarned(def.id) then done[#done + 1] = def else list[#list + 1] = def end
        end
    end
    -- what is left first, closest first; then what is done
    table.sort(list, function(a, b)
        local pa, pb = a.have / math.max(1, a.need), b.have / math.max(1, b.need)
        if pa ~= pb then return pa > pb end
        return a.id < b.id
    end)
    for _, def in ipairs(done) do list[#list + 1] = def end
    return -AchievementGrid(f, 0, list) + 10
end

-- A row that does something when clicked
local function MakeActionRow(parent)
    local row = MakeWideRow(parent)
    row:SetScript("OnEnter", function(s)
        if s.fn then s.hover:Show() end
        if s.tip and GameTooltip then
            GameTooltip:SetOwner(s, QM.UI.TooltipAnchor(s))
            GameTooltip:SetText(s.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnClick", function(s) if s.fn then s.fn() end end)
    return row
end

local function ActionRow(f, y, text, right, fn, tip)
    local row = Take(f, "actionrow", MakeActionRow)
    row:SetPoint("TOPLEFT", 0, y)
    row:SetWidth(CONTENT_W)
    row.text:SetText(text)
    row.right:SetText(right or "")
    row.fn = fn
    row.tip = tip
    return y - 24
end

-- The class codex (Modules/Codex.lua, 2.64.0)
local function MakeCodexNote(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetHeight(24)
    c.box = QM.UI.InputBox(c, "book_field")
    c.box:SetPoint("TOPLEFT", 0, 0)
    c.box:SetPoint("TOPRIGHT", 0, 0)
    c.box:SetHeight(22)
    c.box:SetMaxLetters(250)
    c.box:SetScript("OnTextChanged", function(s, user)
        if user and QM.Codex then QM.Codex:SetNote(s:GetText()) end
    end)
    return c
end

Pages.codex = function(f)
    local C, Gear = QM.Codex, QM.Gear
    if not C then return 0 end
    local y = 0
    local role = Gear and Gear:Role()
    local className = UnitClass and UnitClass("player") or ""
    if Gear then
        y = GearBar(f, y, className .. " - " .. (Gear:RoleName(role) or ""),
            L["GEAR_ROLE_CHANGE"], function() Gear:CycleRole(); Hub:Refresh() end,
            L["CODEX_WEIGHTS"], function() Hub:Show("gear") end)
    end

    -- the stats that count
    local stats = C:StatOrder(role, 8)
    if #stats > 0 then
        y = Heading(f, y - 6, L["CODEX_STATS"])
        local top = stats[1].value
        for _, entry in ipairs(stats) do
            local r = Take(f, "barrow", MakeBarRow)
            r:SetPoint("TOPLEFT", 0, y)
            r:SetWidth(CONTENT_W)
            r.label:SetText(L["GEAR_STAT_" .. entry.stat] or entry.stat)
            r.value:SetText(Hub.WeightText(entry.value))
            r.bar.width = CONTENT_W
            r.bar:Set(entry.value / top, false)
            y = y - 32
        end
    end

    -- talents
    y = Heading(f, y - 6, L["CODEX_TALENTS"])
    local trees = C:Trees()
    if #trees == 0 then
        y = Note(f, y, L["CODEX_NO_TREES"])
    else
        local n = C:SuggestedTree(role)
        local tree = trees[n] or trees[1]
        y = GearBar(f, y, string.format(L["CODEX_TREE_SUGGEST"], Gear and Gear:RoleName(role) or "", tree.name),
            L["CODEX_TREE_CHANGE"], function() C:CycleTree(role) end,
            L["CODEX_OPEN_TALENTS"], QM.Mentor and function() QM.Mentor:OpenTalents() end or nil)
        for i, entry in ipairs(trees) do
            y = ActionRow(f, y, (i == n and QM.UI.AccentCode() or "") .. entry.name .. (i == n and "|r" or ""),
                string.format(L["CODEX_TREE_POINTS"], entry.points))
        end
        y = Note(f, y, L["CODEX_TREE_NOTE"])
    end

    -- trainers
    y = Heading(f, y - 6, L["CODEX_TRAINERS"])
    local function Trainer(key, label)
        local near = C:Near(key)
        y = ActionRow(f, y, label .. ": " .. (near and near.name or L["CODEX_NONE_NEAR"]), near and near.distance or "",
            near and function() C:GoTo(key) end or nil, near and L["CODEX_GO"] or nil)
        return near
    end
    Trainer("classtrainer", L["TOWN_CLASSTRAINER"])
    local master = Trainer("weaponmaster", L["TOWN_WEAPONMASTER"])
    local skills = master and C:WeaponSkills(master.id) or {}
    if #skills > 0 then y = Note(f, y, string.format(L["CODEX_WEAPON_SKILLS"], table.concat(skills, ", "))) end

    -- spells by level
    y = Heading(f, y - 6, L["CODEX_SPELLS"])
    local spells, total = C:Spells(30)
    if not C:KnownAny() then
        y = Note(f, y, L["CODEX_SPELLS_EMPTY"])
    elseif total == 0 then
        y = Note(f, y, L["CODEX_SPELLS_NONE"])
    else
        local M = QM.Mentor
        for _, spell in ipairs(spells) do
            local name = spell.name .. ((spell.rank and spell.rank ~= "") and (" |cFF8A8A92" .. spell.rank .. "|r") or "")
            local when = spell.ready and ("|cFF59D973" .. L["CODEX_SPELL_READY"] .. "|r")
                or string.format(L["CODEX_SPELL_LATER"], spell.level or 0)
            y = ActionRow(f, y, name, when .. ((M and spell.cost and spell.cost > 0) and ("  " .. M.Money(spell.cost)) or ""))
        end
        if total > #spells then y = Note(f, y, string.format(L["CODEX_SPELLS_MORE"], total - #spells)) end
        y = Note(f, y, string.format(L["CODEX_SPELLS_SEEN"], C:Store().visited or 0))
    end

    -- notes
    y = Heading(f, y - 6, L["CODEX_NOTES"])
    local note = Take(f, "codexnote", MakeCodexNote)
    note:SetPoint("TOPLEFT", 0, y)
    note:SetWidth(CONTENT_W)
    if not note.box:HasFocus() then note.box:SetText(C:Note()) end
    y = y - 28
    y = Note(f, y, L["CODEX_NOTES_HINT"])
    return -y + 10
end

-- The dungeon journal (Modules/DungeonJournal.lua)
local DUNGEON_STATES = {done = "DUNGEON_STATE_DONE", log = "DUNGEON_STATE_LOG", open = "DUNGEON_STATE_OPEN",
    level = "DUNGEON_STATE_LEVEL", prerequisite = "DUNGEON_STATE_PREREQ"}
local DUNGEON_COLOURS = {done = "|cFF59D973", log = "|cFFFFD700", open = "|cFFDDDDDD", level = "|cFF888888", prerequisite = "|cFF888888"}

Pages.dungeons = function(f)
    local D = QM.DungeonJournal
    if not D then return 0 end
    local list = D:List()
    if #list == 0 then return -Note(f, 0, L["DUNGEON_NONE"]) + 10 end
    local y = 0
    local dungeon = Hub.dungeon
    if not dungeon then
        for _, entry in ipairs(list) do
            local quests, done = D:Quests(entry)
            local level = D:LevelText(entry)
            local name = entry.name .. (level and ("  |cFF8A8A92" .. string.format(L["DUNGEON_LEVELS"], level) .. "|r") or "")
            y = ActionRow(f, y, name, #quests > 0 and string.format(L["DUNGEON_QUESTS_DONE"], done, #quests) or "",
                function() Hub.dungeon = entry; Hub:Refresh() end)
        end
        return -y + 10
    end
    local quests, done = D:Quests(dungeon)
    local level = D:LevelText(dungeon)
    y = GearBar(f, y, dungeon.name .. (level and ("  |cFF8A8A92" .. string.format(L["DUNGEON_LEVELS"], level) .. "|r") or ""),
        L["DUNGEON_BACK"], function() Hub.dungeon = nil; Hub:Refresh() end,
        L["DUNGEON_GO"], #dungeon.places > 0 and function() D:GoToEntrance(dungeon) end or nil)
    y = Heading(f, y - 6, L["DUNGEON_JOURNAL_QUESTS"] .. ((#quests > 0) and (" " .. done .. "/" .. #quests) or ""))
    if #quests == 0 then y = Note(f, y, L["DUNGEON_NO_QUESTS"]) end
    for _, quest in ipairs(quests) do
        y = ActionRow(f, y, (quest.level and ("[" .. quest.level .. "] ") or "") .. tostring(quest.title),
            (quest.state == "log" and QM.UI.AccentCode() or DUNGEON_COLOURS[quest.state] or "") .. L[DUNGEON_STATES[quest.state]] .. "|r",
            function() D:GoToQuest(quest.id, quest.title) end, L["DUNGEON_QUEST_TIP"])
    end
    y = Heading(f, y - 6, L["DUNGEON_ENEMIES"])
    if #dungeon.enemies == 0 then y = Note(f, y, L["DUNGEON_NO_ENEMIES"]) end
    for _, enemy in ipairs(dungeon.enemies) do
        y = ActionRow(f, y, tostring(enemy.name), enemy.level and string.format(L["DUNGEON_LEVELS"], tostring(enemy.level)) or "")
    end
    if dungeon.elites > 0 then y = Note(f, y, string.format(L["DUNGEON_ELITES"], dungeon.elites)) end
    return -y + 10
end

-- 3.1.0: the compendium (Modules/Compendium.lua) - what was heard of a kind, a click opens it
-- on the dialogue window's parchment. At most STORY_ROWS rows: hundreds of places add up.
Hub.STORY_ROWS = 300
local STORY_KINDS = {storyPlaces = "places", storyBooks = "books", storyBosses = "bosses"}

-- 3.11.0: the pages with the search box (the journal's search, the history; the stories, what
-- was heard and the people since 3.11.0)
Hub.SEARCH_PAGES = {search = true, history = true, storyPlaces = true, storyBooks = true, storyBosses = true,
    storyHeard = true, people = true, diary = true, diaryStory = true, diarySeen = true}
local function Searched(f)
    local text = f and f.searchBox and f.searchBox.GetText and f.searchBox:GetText() or ""
    text = type(text) == "string" and text:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    return text
end
local function Matches(search, ...)
    if search == "" then return true end
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v and tostring(v):lower():find(search, 1, true) then return true end
    end
    return false
end
Hub.Matches = Matches

local function StoryPage(f, kind)
    local C = QM.Compendium
    if not C then return 0 end
    local list = C:Entries(kind)
    -- 3.11.0: the search
    local search = Searched(f)
    if list and search ~= "" then
        local found = {}
        for _, entry in ipairs(list) do
            if Matches(search, entry.title, entry.sub) then found[#found + 1] = entry end
        end
        list = found
    end
    if not list then return -Note(f, 0, L["COMPENDIUM_NO_PACK_" .. string.upper(kind)]) + 10 end
    local total = C:Total(kind)
    local y = Tiles(f, 0, {
        {C.ICON[kind] or "codex", string.format("%d", #list), L["COMPENDIUM_HEARD"]},
        {"quests", string.format("%d", total), L["COMPENDIUM_IN_PACK"]},
    }, 2)
    y = y - 6
    if #list == 0 then return -Note(f, y, L["COMPENDIUM_EMPTY_" .. string.upper(kind)]) + 10 end
    y = Note(f, y, L["COMPENDIUM_HINT"])
    for i, entry in ipairs(list) do
        if i > Hub.STORY_ROWS then
            y = Note(f, y, string.format(L["COMPENDIUM_MORE"], #list - Hub.STORY_ROWS))
            break
        end
        y = ActionRow(f, y, tostring(entry.title), tostring(entry.sub or ""), function() C:Open(entry) end, L["COMPENDIUM_TIP"])
    end
    return -y + 10
end

for page, kind in pairs(STORY_KINDS) do
    Pages[page] = function(f) return StoryPage(f, kind) end
end

-- 3.11.0: what was heard lately - every line spoken, the newest first; a click plays it again
Hub.HEARD_ROWS = 200
Pages.storyHeard = function(f)
    local V = QM.Voice
    if not (V and V.Heard) then return 0 end
    local all = V:HeardStore()
    local list = V:Heard(Searched(f))
    local y = Tiles(f, 0, {
        {"play", string.format("%d", #all), L["HEARD_COUNT"]},
        {"time", (all[1] and all[1].t and date) and date("%H:%M", all[1].t) or "-", L["HEARD_LAST"]},
    }, 2)
    y = y - 6
    if #all == 0 then return -Note(f, y, L["HEARD_NONE"]) + 10 end
    y = Note(f, y, L["HEARD_HINT"])
    for i, item in ipairs(list) do
        if i > Hub.HEARD_ROWS then break end
        local who = item.speaker and item.speaker ~= "" and item.speaker or L["HEARD_NARRATOR"]
        local when = (item.t and date) and date("%d.%m. %H:%M", item.t) or ""
        y = ActionRow(f, y, tostring(who) .. "  |cFF8A8A92" .. tostring(item.title or "") .. "|r", when,
            function() V:PlayHeard(item) end, item.text and (item.text:sub(1, 300)) or L["HEARD_PLAY"])
    end
    return -y + 10
end

-- 3.18.0 (the author: "the diary under Stories, so that there are not several windows but all in the journal
-- window"): the diary's chapters as pages here - a list on the left (the search above it finds in the names, the
-- notes and the marks), the page on the right: the words, for a part of the story its map, the note and the mark.
Hub.DIARY_ROWS = 200
Hub.DIARY_PAGES = {diaryStory = "story", diary = "days", people = "people", diarySeen = "seen"}
Hub.DIARY_PAGE_OF = {story = "diaryStory", days = "diary", people = "people", seen = "diarySeen"}

-- Ink on the page, gold on leather. Only change the display string.
local function DiaryText(text, astral, paper)
    if not astral then return text end
    if paper then return (text:gsub("|c%x%x%x%x%x%x%x%x", "|cFF65320F")) end
    return (text:gsub("|cFF8A5A2B", "|cFFFFDA92"))
end

local function MakeDiaryRow(parent)
    local row = MakeListRow(parent)
    row.pin = row:CreateTexture(nil, "ARTWORK")
    row.pin:SetSize(15, 15)
    row.pin:SetPoint("LEFT", 7, 0)
    row.right:SetWordWrap(false)
    row:SetScript("OnEnter", function(s)
        s.hover:Show()
        if QM.UI.IsAstral() then QM.UI.Pop(s.pin, 1.14) end
    end)
    row:SetScript("OnClick", function(s)
        if s.diaryKey then
            local page = Hub.frame and Hub.frame.diaryCard
            if page and page.listIndex and s.diaryIndex and s.diaryKey ~= page.shownKey then
                page.direction = s.diaryIndex > page.listIndex and 1 or -1
            end
            Hub.diarySelected = s.diaryKey
            Hub:Refresh()
        end
    end)
    return row
end

-- Edit a copy tied to the entry that opened it. A refresh can change
-- the search result or the selection while the player is writing.
local function EditDiaryNote(diary, key)
    local f = Hub.frame
    if not key then return end
    if not QM.UI.IsAstral() then diary:AskNote(); return end
    local modal = f.noteEditor
    if not modal then
        modal = CreateFrame("Frame", nil, f)
        f.noteEditor = modal
        modal:Hide()
        modal:SetAllPoints()
        modal:SetFrameLevel(f:GetFrameLevel() + 40)
        modal:EnableMouse(true)
        modal:EnableMouseWheel(true)
        modal:SetScript("OnMouseWheel", function() end)
        local veil = Rect(modal, "BACKGROUND", 0.03, 0.01, 0, 0.64)
        veil:SetAllPoints()
        local panel = Card(CreateFrame("Frame", nil, modal))
        panel:SetPoint("CENTER")
        panel:SetSize(476, 268)
        QM.UI.FolioBand(panel, "track_chapter", 5, 40)
        local plume = panel:CreateTexture(nil, "ARTWORK")
        plume:SetTexture(Icon("folio_story"))
        plume:SetSize(26, 26)
        plume:SetPoint("TOPLEFT", 18, -12)
        local title = Text(panel, 13, 1, 0.87, 0.55, "", true)
        title:SetPoint("LEFT", plume, "RIGHT", 7, 0)
        title:SetWidth(398)
        title:SetText(L["DIARY_NOTE_ASK"])
        local paper = CreateFrame("Frame", nil, panel)
        paper:SetPoint("TOPLEFT", 13, -51)
        paper:SetSize(450, 160)
        modal.sheet = QM.UI.NineSlice(paper, Icon("book_paper"), 14)
        local scroll = QM.UI.ScrollFrame(paper)
        scroll:SetPoint("TOPLEFT", 14, -12)
        scroll:SetPoint("BOTTOMRIGHT", -20, 12)
        local edit = CreateFrame("EditBox", nil, scroll)
        modal.edit = edit
        edit:SetSize(415, 136)
        edit:SetFont(Font(), 13, "")
        edit:SetTextColor(0.20, 0.09, 0.04)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetMaxLetters(diary.NOTE_MAX)
        if edit.SetMaxBytes then edit:SetMaxBytes(diary.NOTE_MAX) end
        scroll:SetScrollChild(edit)
        scroll:EnableMouse(true)
        scroll:SetScript("OnMouseDown", function() edit:SetFocus() end)
        edit:SetScript("OnCursorChanged", function(_, _, y, _, h)
            local pos = scroll:GetVerticalScroll()
            if -y < pos then QM.UI.SetScroll(scroll, math.max(0, -y))
            elseif -y + h > pos + scroll:GetHeight() then QM.UI.SetScroll(scroll, -y + h - scroll:GetHeight()) end
        end)
        local function Save()
            if modal.entry and diary:SetNote(modal.entry, edit:GetText()) then
                modal:Hide()
                if f.diaryCard then QM.UI.AstralFlare(f.diaryCard, f.diaryCard.rule) end
            end
        end
        local function Cancel() modal:Hide() end
        edit:SetScript("OnEscapePressed", Cancel)
        modal.save = Button(panel, L["SAVE"], Save, 126)
        modal.save:SetPoint("BOTTOMRIGHT", -18, 17)
        modal.cancel = Button(panel, CANCEL or "Cancel", Cancel, 126)
        modal.cancel:SetPoint("RIGHT", modal.save, "LEFT", -8, 0)
        modal:SetScript("OnHide", function()
            edit:ClearFocus()
            modal.entry = nil
            edit:SetText("")
        end)
        f:HookScript("OnHide", Cancel)
        modal.panel = panel
    end
    modal.entry = key
    modal:Show()
    modal.edit:SetText(diary:NoteOf(key) or "")
    modal.edit:SetFocus()
    modal.edit:SetCursorPosition(0)
    QM.UI.FadeIn(modal.panel, 0.17, 5)
end

-- Neighbours come from the filtered list, even beyond the first pool of 200 rows.
local function DiaryFooter(card)
    local foot = CreateFrame("Frame", nil, card)
    foot:SetPoint("BOTTOMLEFT", 17, 8)
    foot:SetPoint("BOTTOMRIGHT", -10, 8)
    foot:SetHeight(32)
    foot.count = Text(foot, 13, 0.30, 0.13, 0.05, "", true)
    foot.count:SetPoint("CENTER")
    local function Turn(direction)
        local b = CreateFrame("Button", nil, foot)
        b:SetSize(34, 25)
        b:SetPoint("CENTER", foot, "CENTER", direction * 65, 0)
        QM.UI.ClassicAction(b)
        b.arrow = b:CreateTexture(nil, "ARTWORK")
        b.arrow:SetPoint("CENTER")
        b.arrow:SetSize(16, 16)
        b.arrow:SetTexture(Icon("folio_turn"))
        if direction < 0 then b.arrow:SetTexCoord(1, 0, 0, 1) end
        b:HookScript("OnEnter", function() if b.target then QM.UI.Pop(b.arrow, 1.17) end end)
        b:SetScript("OnClick", function()
            if not b.target then return end
            card.direction = direction
            Hub.diarySelected = b.target
            Hub:Refresh()
        end)
        return b
    end
    foot.prev, foot.nextPage = Turn(-1), Turn(1)
    local function Target(b, item)
        b.target = item and item.key
        b:SetEnabled(item ~= nil)
        b:SetAlpha(item and 1 or 0.45)
    end
    function foot:Update(list, index)
        self:SetShown(index ~= nil)
        if not index then return end
        self.count:SetText(index .. " / " .. #list)
        Target(self.prev, list[index-1])
        Target(self.nextPage, list[index+1])
    end
    return foot
end

local function MakeDiaryCard(parent)
    local d = Card(CreateFrame("Frame", nil, parent), 0.04)
    if QM.UI.IsAstral() then
        d.letterhead = QM.UI.FolioBand(d, "track_chapter", 5, 48, 15)
        d.banner = d.letterhead.mid
    else
        d.banner = d:CreateTexture(nil, "BACKGROUND")
        d.banner:SetPoint("TOPLEFT", 5, -5)
        d.banner:SetPoint("TOPRIGHT", -5, -5)
    end
    d.rule = d:CreateTexture(nil, "ARTWORK")
    d.rule:SetPoint("TOPLEFT", d.banner, "BOTTOMLEFT", 10, 4)
    d.rule:SetPoint("TOPRIGHT", d.banner, "BOTTOMRIGHT", -10, 4)
    d.rule:SetHeight(8)
    d.rule:SetTexture(Icon("classic_zone"))
    if QM.UI.IsAstral() then
        d.spine = QM.UI.FolioSpine(d, "LEFT", 6, 12)
        d.chapterIcon = d:CreateTexture(nil, "ARTWORK")
        d.chapterIcon:SetSize(29, 29)
        d.chapterIcon:SetPoint("TOPLEFT", 19, -14)
        d.footer = DiaryFooter(d)
        -- Printed under the text, outside the scrolling canvas and its map.
        d.watermark = d:CreateTexture(nil, "BACKGROUND", nil, 1)
        d.watermark:SetTexture(Icon("track_rose"))
        d.watermark:SetVertexColor(1, 1, 1, 0.085)
        d.watermark:SetPoint("BOTTOMRIGHT", -21, 43)
        d.watermark:Hide()
        d.rule:ClearAllPoints()
        d.rule:SetPoint("CENTER", d.banner, "BOTTOM", 0, 0)
        d.rule:SetSize(128, 16)
        d.rule:SetTexture(Icon("book_rule"))
    end
    d.title = Text(d, 15, 1, 1, 1, "", true)
    d.title:SetPoint("TOPLEFT", 16, -14)
    d.title:SetPoint("RIGHT", -250, 0)
    if d.title.SetWordWrap then d.title:SetWordWrap(false) end
    d.sub = Text(d, 10, 0.6, 0.61, 0.66)
    d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -4)
    d.note = Button(d, L["DIARY_NOTE_WRITE"], function()
        local D = QM.Diary
        if D then D.selected = Hub.diarySelected; EditDiaryNote(D, Hub.diarySelected) end
    end, 120)
    d.note:SetPoint("TOPRIGHT", -16, -14)
    d.tag = Button(d, L["DIARY_TAG"], function()
        local D = QM.Diary
        if D then D.selected = Hub.diarySelected; D:NextTag() end
    end, 110)
    d.tag:SetPoint("RIGHT", d.note, "LEFT", -6, 0)
    local S = QM.Diary and QM.Diary.Story
    d.scroll = (UI() and UI().ScrollFrame and UI().ScrollFrame(d)) or CreateFrame("ScrollFrame", nil, d)
    d.body = CreateFrame("Frame", nil, d.scroll)
    d.body:SetSize(300, 10)
    d.scroll:SetScrollChild(d.body)
    -- Map, legend and prose share the scroll child. The title and actions stay put.
    if S and S.MakeMap then d.map = S:MakeMap(d.body, 360, 210) end
    d.text = Text(d.body, QM.UI.IsAstral() and 13 or 12, 0.86, 0.87, 0.9)
    d.text:SetPoint("TOPLEFT", 0, 0)
    d.text:SetJustifyV("TOP")
    if d.text.SetSpacing then d.text:SetSpacing(3) end
    if d.text.SetWordWrap then d.text:SetWordWrap(true) end
    return d
end

local function DiaryPage(f, chapter)
    local D = QM.Diary
    if not D then return 0 end
    pcall(D.Tick, D)
    D.chapter = chapter
    D.search = Searched(f)
    local list = D:Searched(D:List())
    local astral = QM.UI.IsAstral()
    local sel = Hub.diarySelected
    local index
    for i, item in ipairs(list) do
        if item.key == sel then index = i; break end
    end
    if not index then
        index = list[1] and 1 or nil
        sel = list[1] and list[1].key or nil
    end
    Hub.diarySelected, D.selected = sel, sel
    local listWidth = math.floor(CONTENT_W * 0.38)
    if astral then
        -- Preserve 260 px for the heading beside its chapter icon at minimum width.
        listWidth = math.max(110, math.min(324, listWidth, CONTENT_W - 348))
    end
    local y = 0
    if #list == 0 then
        y = Note(f, y, chapter == "people" and L["DIARY_NO_PEOPLE"] or (chapter == "seen" and L["DIARY_NO_SEEN"]) or L["DIARY_NO_DAYS"])
    end
    local first = astral and index and (math.floor((index - 1) / Hub.DIARY_ROWS) * Hub.DIARY_ROWS + 1) or 1
    for i = first, math.min(#list, first + Hub.DIARY_ROWS - 1) do
        local item = list[i]
        local row = Take(f, "diaryRow", MakeDiaryRow)
        row:SetPoint("TOPLEFT", 0, y)
        row:SetWidth(listWidth)
        row.diaryKey, row.diaryIndex = item.key, i
        row.text:SetText(DiaryText(item.label or "", astral))
        row.right:SetText(item.right or "")
        local selected = item.key == sel
        row.sel:SetShown(selected and not astral)
        -- Only one entry can be selected. Move a single plate behind it
        -- instead of building three more textures for each of 200 rows.
        if selected and astral then
            if not f.bookmark then
                f.bookmark = QM.UI.ThreeSlice(f.canvas, Icon("book_tab"), "BACKGROUND", 2, 0.125)
                f.bookmark:SetCapWidth(12)
            end
            local mid = f.bookmark.mid
            mid:ClearAllPoints()
            mid:SetPoint("TOPLEFT", row, "TOPLEFT", 12, 0)
            mid:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -12, 0)
            f.bookmark:Show()
        end
        row.pin:SetShown(astral)
        row:SetHeight(astral and 40 or 24)
        row.text:ClearAllPoints()
        row.right:ClearAllPoints()
        if astral then
            row.pin:SetSize(selected and 13 or 17, selected and 28 or 17)
            row.pin:SetTexture(Icon(selected and "book_ribbon" or "folio_" .. chapter))
            row.text:SetTextColor(1, 0.91, 0.72)
            row.text:SetPoint("TOPLEFT", 29, -5)
            row.text:SetPoint("TOPRIGHT", -8, -5)
            row.right:SetPoint("TOPLEFT", 29, -22)
            row.right:SetPoint("TOPRIGHT", -8, -22)
            row.right:SetJustifyH("LEFT")
            row.right:SetTextColor(0.85, 0.72, 0.54)
        else
            row.sel:SetColorTexture(1, 1, 1, 0.09)
            row.text:SetPoint("LEFT", 10, 0)
            row.text:SetPoint("RIGHT", -64, 0)
            row.right:SetPoint("RIGHT", -8, 0)
            row.right:SetJustifyH("RIGHT")
            row.right:SetTextColor(0.69, 0.73, 0.81)
        end
        y = y - (astral and 43 or 25)
    end
    -- the page beside the list, in view while the list scrolls
    local card = f.diaryCard
    if not card then
        card = MakeDiaryCard(f.page)
        f.diaryCard = card
    end
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", f.page, "TOPLEFT", listWidth + 16, -46)
    card:SetPoint("BOTTOMRIGHT", f.page, "BOTTOMRIGHT", -8, 0)
    if card.SetFrameLevel and f.scroll and f.scroll.GetFrameLevel then card:SetFrameLevel((f.scroll:GetFrameLevel() or 1) + 5) end
    card:Show()
    local title, sub, paragraphs, sitting = D:PageFor(sel)
    card.title:SetText(title or "")
    card.sub:SetText(sub or "")
    local kind = sel and sel:sub(1, 2)
    card.note:SetShown(sel ~= nil)
    card.tag:SetShown(kind == "p:" or kind == "s:")
    local holder = sel and D:NoteHolder(sel)
    card.tag.text:SetText(holder and holder.tag and L["DIARY_TAG_" .. string.upper(holder.tag)] or L["DIARY_TAG"])
    -- At minimum width two actions previously left almost no space for a name.
    local cardW = CONTENT_W - listWidth - 18
    local left = astral and 54 or 16
    if card.footer then
        card.listIndex = index
        card.footer:Update(list, index)
        card.chapterIcon:SetTexture(Icon("folio_" .. chapter))
    end
    local actions = card.tag:IsShown() and 236 or (card.note:IsShown() and 120 or 0)
    card.title:ClearAllPoints()
    card.title:SetWordWrap(false)
    card.title:SetWidth(0)
    local titleWidth = card.title:GetStringWidth()
    local stacked = actions > 0 and (titleWidth + actions + left + 28 > cardW or cardW < 430)
    card.title:SetPoint("TOPLEFT", left, -14)
    local room = cardW - left - 16 - ((stacked or actions == 0) and 0 or actions + 10)
    -- Let a long chapter title use a second line. Move the controls and
    -- the reading area together, then restore both for the next short title.
    local extra = 0
    if astral and card.title.SetMaxLines then
        local wrap = titleWidth > room
        card.title:SetWordWrap(wrap)
        card.title:SetMaxLines(wrap and 2 or 1)
        extra = wrap and 20 or 0
    end
    card.title:SetWidth(room)
    card.sub:SetWidth(room)
    card.sub:SetWordWrap(false)
    card.note:ClearAllPoints()
    card.note:SetPoint("TOPRIGHT", -16, stacked and (-53 - extra) or -11)
    local top = (stacked and 94 or 62) + extra
    card.banner:SetHeight(top - 14)
    if card.letterhead then card.letterhead:Show() else card.banner:Hide() end
    card.rule:SetShown(astral)
    card.surface:SetTexture(Icon(astral and "book_paper" or "card"))
    card.surface:SetColor(1, 1, 1, astral and 0.96 or 0.04)
    if astral then
        card.surface:SetCorner(16)
        card.title:SetTextColor(Gold())
        card.sub:SetTextColor(1, 0.91, 0.72)
        card.text:SetTextColor(0.21, 0.12, 0.05)
    end
    local bodyW = cardW - (astral and 48 or 40)
    local mapShown = false
    if card.map and D.Story then
        -- Leave space to scroll the page outside the map, whose wheel zooms.
        local height = math.max(Hub.MIN_H, f:GetHeight() or Hub.HEIGHT)
        local w = math.min(bodyW, math.floor((height - HEADER - top - 192) / 0.58))
        card.map.mapW, card.map.mapH = w, math.floor(w * 0.58)
        card.map:SetSize(card.map.mapW, card.map.mapH)
        if card.map.legend then
            card.map.legend:SetWidth(w)
            card.map.legend:SetWordWrap(false)
        end
        card.map:ClearAllPoints()
        card.map:SetPoint("TOP", card.body, "TOP", 0, 0)
        mapShown = sitting ~= nil and D.Story:DrawMap(card.map, sitting) or false
        if not mapShown then
            card.map:Hide()
            if card.map.caption then card.map.caption:SetText("") end
        end
    end
    if card.watermark then
        local size = math.min(152, math.floor(bodyW * 0.38))
        card.watermark:SetSize(size, size)
        card.watermark:SetShown(sel ~= nil and not mapShown and bodyW >= 300)
    end
    local offset = mapShown and (card.map.mapH + 48) or 0
    card.scroll:ClearAllPoints()
    card.scroll:SetPoint("TOPLEFT", card, "TOPLEFT", astral and 24 or 16, -top)
    card.scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -22, astral and sel and 42 or 12)
    card.body:SetWidth(bodyW)
    card.text:ClearAllPoints()
    card.text:SetPoint("TOPLEFT", 0, -offset)
    card.text:SetWidth(bodyW)
    card.text:SetText(DiaryText(table.concat(paragraphs or {}, "\n\n"), astral, true))
    card.body:SetHeight(offset + (card.text:GetStringHeight() or 0) + 10)
    local direction = card.direction
    card.direction = nil
    if card.shownKey ~= sel or card.chapter ~= chapter then
        local chapterChanged = card.chapter ~= chapter
        card.shownKey, card.chapter = sel, chapter
        QM.UI.SetScroll(card.scroll, 0)
        if astral then
            -- A filter can select another entry on every keystroke.
            -- Reserve the page turn for navigation the reader initiated.
            QM.UI.TurnPage(card, direction, bodyW)
            if direction or chapterChanged then
                QM.UI.FadeIn(card.title, 0.17, 5)
                QM.UI.FadeIn(card.body, 0.21, 6 * (direction or 1), 0.045)
                QM.UI.Pop(card.chapterIcon, 1.13)
                QM.UI.TrackerSpark(card, card.chapterIcon)
            else
                QM.UI.TrackerSpark(card, nil)
            end
            if index then f.revealDiaryRow = index - first end
        end
    elseif card.curl and card.curl:IsShown() and (card.turnWidth ~= bodyW or not QM.UI.AnimationsOn()) then
        QM.UI.TurnPage(card, nil)
    end
    card.turnWidth = bodyW
    if card.trackerSpark and not QM.UI.AnimationsOn() then QM.UI.TrackerSpark(card, nil) end
    if card.scroll.bar and card.scroll.bar.Refresh then card.scroll.bar:Refresh() end
    return math.max(-y, 10)
end
Hub.DiaryPage = DiaryPage

for page, chapter in pairs(Hub.DIARY_PAGES) do
    Pages[page] = function(f) return DiaryPage(f, chapter) end
end

-- Open the diary at a chapter (and one of its days, people, parts of the story)
function Hub:ShowDiary(chapter, key)
    chapter = chapter or "story"
    local page = self.DIARY_PAGE_OF[chapter] or "diaryStory"
    local D = QM.Diary
    if D and key then
        D.chapter = chapter
        self.diarySelected = D:Prefix() .. tostring(key)
    end
    local keep = self.diarySelected
    local f = self:Show(page)
    if key then
        self.diarySelected = keep
        self:Refresh()
    end
    return f ~= nil
end


-- ============================================================================
-- Showing
-- ============================================================================

function Hub:Character()
    local name = UnitName and UnitName("player") or "?"
    local level = UnitLevel and UnitLevel("player") or 1
    local className, classFile = "", nil
    if UnitClass then className, classFile = UnitClass("player") end
    local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    local hex = color and string.format("%02x%02x%02x", math.floor(color.r * 255 + 0.5), math.floor(color.g * 255 + 0.5), math.floor(color.b * 255 + 0.5)) or "dddddd"
    return string.format("|cFF%s%s|r   %s", hex, name, string.format(L["HUB_LEVEL_CLASS"], level, className or ""))
end

local pageIcons = {
    journey = "guild_road", zone = "folio_map", faction = "guild_shield", dungeons = "guild_crypt",
    search = "folio_lens", storyPlaces = "folio_guide", storyBooks = "folio_journal",
    storyBosses = "guild_hunt", storyHeard = "guild_voice", mentor = "folio_people",
    gear = "guild_satchel", codex = "folio_story", stats = "folio_stats",
    session = "guild_hour", zones = "folio_map", history = "guild_quill", splits = "folio_days",
    runreport = "guild_wing", achievements = "guild_laurel", recent = "folio_gem",
}

function Hub:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local page = self.page or "journey"
    MeasureContent(f)
    f.canvas:SetWidth(CONTENT_W)
    local astral = QM.UI.IsAstral()
    f.trim:SetShown(astral)
    for key, btn in pairs(f.nav) do
        local on = key == page or (key == "achievements" and page:sub(1, 4) == "ach:")
        local chapter = Hub.DIARY_PAGES[key]
        local art = chapter and "folio_" .. chapter or pageIcons[key]
        local size = astral and art and 21 or 16
        btn.icon:SetTexture(Icon(astral and art or btn.baseIcon))
        btn.icon:SetSize(size, size)
        if on and not btn.sel:IsShown() and astral then
            QM.UI.FadeIn(btn.label, 0.16, 5)
            QM.UI.ClassicGleam(btn)
        end
        btn.sel:SetShown(on)
        btn.marker:SetShown(on and not astral)
        local r, g, b = Gold()
        if on and astral then btn.sel:SetColor(1, 1, 1, 1)
        elseif on then btn.sel:SetColor(r, g, b, 0.16) end
        if art and astral then
            local light = on and 1 or 0.85
            btn.icon:SetVertexColor(light, light, light)
            btn.label:SetTextColor(1, on and 0.89 or 0.81, on and 0.45 or 0.66)
        elseif on then btn.icon:SetVertexColor(r, g, b); btn.label:SetTextColor(1, 1, 1)
        elseif astral then btn.icon:SetVertexColor(0.85, 0.7, 0.48); btn.label:SetTextColor(0.93, 0.84, 0.68)
        else btn.icon:SetVertexColor(0.7, 0.71, 0.75); btn.label:SetTextColor(0.86, 0.87, 0.9) end
    end
    -- the counts in the sidebar
    local A = Achievements()
    if A and A.defs then
        local s = A:Summary()
        f.nav.achievements.count:SetText(string.format("%d/%d", s.count, s.total))
        f.badge.value:SetText(Num(s.points))
    else
        f.nav.achievements.count:SetText("")
        f.badge.value:SetText("-")
    end
    f.badge.label:SetText(L["HUB_POINTS"])
    f.character:SetText(self:Character())

    -- title, tools
    local cat = page:sub(1, 4) == "ach:" and page:sub(5) or nil
    if cat and A then
        f.pageTitle:SetText(L[A.CATEGORY_NAMES[cat]] or cat)
        f.pageSub:SetText(L["HUB_SUB_CATEGORY"])
    else
        local t = TITLES[page] or {page, ""}
        f.pageTitle:SetText(L[t[1]] or t[1])
        f.pageSub:SetText(L[t[2]] or "")
    end
    f.searchBox:SetShown(Hub.SEARCH_PAGES[page] == true)
    f.factionPick:SetShown(page == "faction")
    f.sortPick:SetShown(page == "history")
    f.comparePick:SetShown(page == "splits" or page == "runreport")
    f.exportPick:SetShown(page == "runreport")
    f.back:SetShown(cat ~= nil)
    -- Keep long translated titles clear of the active tools at the minimum width.
    local reserved = 0
    if page == "history" or page == "runreport" then
        reserved = 390
    elseif f.searchBox:IsShown() or f.comparePick:IsShown() or f.factionPick:IsShown() then
        reserved = 236
    elseif cat then
        reserved = 186
    end
    f.pageTitle:SetWidth(math.max(80, CONTENT_W - reserved))
    if page == "history" then
        local name = L[Hub.HISTORY_SORT_NAMES[Hub.historySort or "time"]] or ""
        f.sortPick.text:SetText(string.format("%s: %s %s", L["SORT_BY"], name, Hub.historyDesc ~= false and "v" or "^"))
    end
    if (page == "splits" or page == "runreport") and QM.Splits then
        local compare = QM.Splits:CompareRun()
        f.comparePick.text:SetText(L["SPLITS_COMPARE"] .. ": " .. (compare and (compare.name or "?") or L["SPLITS_COMPARE_NONE"]) .. "  v")
    end
    if f.fixedDetail then f.fixedDetail:Hide() end
    -- Keep the reading area mounted across refreshes. Hiding it here
    -- interrupts page animations and loses focus on every search change.
    if f.diaryCard and f.diaryCard:IsShown() and not (Hub.DIARY_PAGES[page] and QM.Diary) then
        QM.UI.TurnPage(f.diaryCard, nil)
        QM.UI.TrackerSpark(f.diaryCard, nil)
        f.diaryCard:Hide()
    end
    if page == "faction" and QM.Journal then
        local id = QM.Journal:CurrentFaction()
        f.factionPick.text:SetText(id and (QM.Journal:FactionName(id) .. "  v") or L["JOURNAL_NO_FACTION"])
    end

    Release(f)
    local height
    if cat then height = CategoryPage(f, cat)
    elseif Pages[page] then height = Pages[page](f)
    else height = 0 end
    f.canvas:SetHeight(math.max(10, height or 0))
    if f.revealDiaryRow then
        local top = f.revealDiaryRow * 43
        local pos, visible = f.scroll:GetVerticalScroll(), f.scroll:GetHeight()
        if top < pos then QM.UI.SetScroll(f.scroll, top)
        elseif top + 40 > pos + visible then QM.UI.SetScroll(f.scroll, top + 40 - visible) end
        f.revealDiaryRow = nil
    end
    if f.scrollBar and f.scrollBar.Refresh then f.scrollBar:Refresh() end
end

function Hub:Show(page)
    local f = self:Build()
    page = PAGE_ALIAS[page] or page or Settings().page or "journey"
    if page ~= self.page then
        self.selected = nil
        self.dungeon = nil
        self.diarySelected = nil
        -- a search is for its own page: the journal's search or the quest history
        if f.searchBox and Hub.SEARCH_PAGES[self.page or ""] then f.searchBox:SetText("") end
        if f.scroll then
            if UI() and UI().SetScroll then UI().SetScroll(f.scroll, 0) else f.scroll:SetVerticalScroll(0) end
        end
    end
    self.page = page
    if page:sub(1, 4) ~= "ach:" then Settings().page = page end
    f:Show()
    self:Refresh()
    if UI() and UI().FadeIn then UI().FadeIn(f.canvas, 0.18, 4) end
    -- an old list of achievements is counted again, then shown
    local A = Achievements()
    if A and (page == "achievements" or page == "recent" or page:sub(1, 4) == "ach:" or page == "stats") then
        A:ScanIfStale(function() Hub:Refresh() end)
    end
    return f
end

function Hub:IsShown() return self.frame ~= nil and self.frame:IsShown() end

-- Open, or close when it is open and no page is asked for
function Hub:Toggle(page)
    if self:IsShown() and not page then
        self.frame:Hide()
        return
    end
    return self:Show(page)
end
