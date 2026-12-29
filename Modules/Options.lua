--[[
    QuestMaster Options Module
    Premium settings panel inspired by SWTOR, GW2, and modern MMO UIs
    Clean, elegant design with proper spacing and boundaries
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function Themed(r, g, b, a)
    if QM.UI and QM.UI.Themed then return QM.UI.Themed(r, g, b, a) end
    return r, g, b, a
end
local L = QM.L

local SettingsFrame = nil
local activeMenus = {}

-- ============================================================================
-- Design System - SWTOR/GW2 Inspired Colors
-- ============================================================================

local COLORS = QM.UI.Palette(true, {
    blueDark = {0.2, 0.4, 0.7},
    textBright = {1, 1, 1},
    textDark = {0.3, 0.3, 0.3},
    enabled = {0.35, 0.85, 0.45},
    enabledDark = {0.2, 0.5, 0.25},
    disabled = {0.35, 0.35, 0.4},
    borderGold = {0.55, 0.45, 0.2},
})

-- Table to store theme-dependent elements for refresh
local themedElements = {}

-- Register themed element for refresh (forward declaration)
local function RegisterThemedElement(element, elemType, alpha)
    table.insert(themedElements, {element = element, type = elemType, alpha = alpha})
end

-- Layout Constants
-- The width of a card: follows the window (the settings window can be
-- resized; the tabs are drawn again at the new width when it is let go)
local CONTENT_WIDTH = 480
local SIDEBAR_WIDTH = 170
local WINDOW_WIDTH, WINDOW_HEIGHT = 780, 650       -- the first size
local WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT = 600, 560
-- What is left of the window's width for a card: the sidebar, the margins,
-- the scroll bar (700 -> 480, as it always was)
local function CardWidthFor(windowWidth)
    return math.max(380, math.min(760, math.floor(windowWidth - 220)))
end

-- 2.89.0: two columns of cards when the window is wide enough (Appearance > Settings
-- window, account-wide like the window's size; on unless switched off). Each column at
-- least TWO_COLUMN_CARD wide; the tabs that lay out more than cards keep one column.
local TWO_COLUMN_CARD = 420
local COLUMN_GAP = 12
local COLUMNS = 1
local ONE_COLUMN_TABS = {routes = true, credits = true}
local function TwoColumnsWanted()
    return not (QM.db and QM.db.global and QM.db.global.settingsTwoColumns == false)
end
local function ColumnsFor(windowWidth, tabId)
    local room = math.floor((windowWidth or 0) - 220)
    if tabId and ONE_COLUMN_TABS[tabId] then return 1, CardWidthFor(windowWidth) end
    if TwoColumnsWanted() and room >= 2 * TWO_COLUMN_CARD + COLUMN_GAP then
        return 2, math.floor((room - COLUMN_GAP) / 2)
    end
    return 1, CardWidthFor(windowWidth)
end
QM.SettingsColumnsFor = ColumnsFor
-- Forward: defined below the card (a card's header folds it and lays out again)
local RelayoutCards
local TOGGLE_WIDTH = 44
local TOGGLE_HEIGHT = 22
local CARD_PADDING = 12
local CARD_GAP = 14          -- 3.21.0: between two cards (10 before)
local ITEM_SPACING = 42

-- A hairline, a hover or a soft fill that is white on a dark window: ink on parchment
local function InkA(alpha)
    local r, g, b = 1, 1, 1
    if QM.UI and QM.UI.Ink then r, g, b = QM.UI.Ink() end
    return r, g, b, alpha
end

local FONT_SIZES = {
    huge = 20,
    large = 14,
    title = 12,
    normal = 11,
    small = 10,
    tiny = 9,
}

-- Tab Configuration
-- Store locale KEYS, not resolved strings: this table is built when the file
-- loads, which happens before the saved language is applied. Resolving the
-- text here would freeze the sidebar to the game client language.
-- In groups (2.30.0): a heading above the first tab of each - the quests, the
-- way there, the character, the addon itself
local TABS = {
    {id = "general", nameKey = "TAB_GENERAL", icon = "Interface\\Icons\\INV_Misc_Gear_01", descKey = "TAB_GENERAL_DESC"},
    -- everything about the look, in one place (2.41.0; Modules\Settings\Appearance.lua)
    {id = "appearance", nameKey = "TAB_APPEARANCE", icon = "Interface\\Icons\\INV_Misc_Gem_Variety_02", descKey = "TAB_APPEARANCE_DESC"},
    -- 2.89.0: the quest voices, a tab of their own (Modules\Settings\Voice.lua; one card on General before)
    {id = "voice", nameKey = "TAB_VOICE", icon = "Interface\\Icons\\INV_Misc_Book_09", descKey = "TAB_VOICE_DESC"},
    {id = "tracker", nameKey = "TAB_TRACKER", icon = "Interface\\Icons\\INV_Misc_Note_01", descKey = "TAB_TRACKER_DESC", group = "SET_GROUP_QUESTS"},
    {id = "guide", nameKey = "TAB_GUIDE", icon = "Interface\\Icons\\INV_Misc_Map_01", descKey = "TAB_GUIDE_DESC"},
    {id = "routes", nameKey = "TAB_ROUTES", icon = "Interface\\Icons\\INV_Scroll_03", descKey = "TAB_ROUTES_DESC"},
    {id = "auto", nameKey = "TAB_AUTOMATION", icon = "Interface\\Icons\\Spell_Nature_TimeStop", descKey = "TAB_AUTOMATION_DESC"},
    -- 3.21.0 (the author: fewer tabs): the map and the arrow, the journal and the group, the
    -- statistics and the helpers each one tab; the credits a button on Advanced (QM.SETTINGS_TAB_PARTS)
    {id = "map", nameKey = "TAB_MAP_ARROW", icon = "Interface\\WorldMap\\UI-World-Icon", descKey = "TAB_MAP_ARROW_DESC", group = "SET_GROUP_WORLD"},
    {id = "journal", nameKey = "TAB_JOURNAL_GROUP", icon = "Interface\\Icons\\INV_Misc_Book_09", descKey = "TAB_JOURNAL_GROUP_DESC", group = "SET_GROUP_CHARACTER"},
    {id = "stats", nameKey = "TAB_STATS_HELPERS", icon = "Interface\\Icons\\INV_Misc_PocketWatch_02", descKey = "TAB_STATS_HELPERS_DESC"},
    {id = "advanced", nameKey = "TAB_ADVANCED", icon = "Interface\\Icons\\Trade_Engineering", descKey = "TAB_ADVANCED_DESC", group = "SET_GROUP_ADDON"},
}
-- 3.21.0: the tabs that are two of the old ones, built one after the other into the same page
QM.SETTINGS_TAB_PARTS = {map = {"arrow", "map"}, journal = {"journal", "social"}, stats = {"stats", "helpers"}}
-- ... and where an old tab's name leads now (and the credits page: Advanced lit in the sidebar)
QM.SETTINGS_TAB_HOME = {arrow = "map", social = "journal", helpers = "stats", credits = "advanced"}
-- the section an old tab's name opens at
local PART_SECTION = {arrow = "arrow", social = "party", helpers = "reminders", map = "marks"}
-- the height of a group's heading in the sidebar
local GROUP_HEAD = 18
local function GroupCount()
    local n = 0
    for _, tab in ipairs(TABS) do if tab.group then n = n + 1 end end
    return n
end

-- ============================================================================
-- Settings controls and tracker artwork
-- ============================================================================
-- Astral shares the tracker’s leather and brass. Other skins retain their
-- existing surface colours and rounded controls.

local UI = QM.UI
local function Icon(name) return UI and UI.Icon and UI.Icon(name) or nil end

-- A rounded surface behind a frame, with a hairline if asked
local function Rounded(frame, corner, r, g, b, a, outlineAlpha, sublevel)
    local surface = UI.NineSlice(frame, Icon("card"), corner or 6, nil, nil, "BACKGROUND", sublevel or 0)
    surface:SetColor(r, g, b, a)
    local outline
    if outlineAlpha then
        outline = UI.NineSlice(frame, Icon("border"), corner or 6, nil, nil, "BORDER", sublevel or 0)
        outline:SetColor(InkA(outlineAlpha))
    end
    return surface, outline
end

-- A round dot (the pill artwork with no middle), centred on `anchor`
local function Circle(owner, anchor, size, layer, sublevel)
    local dot = UI.ThreeSlice(owner, Icon("knob") or Icon("pill"), layer or "ARTWORK", sublevel or 0)
    dot.mid:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    dot.mid:SetSize(0.01, size)
    dot:SetCapWidth(size / 2)
    return dot
end

-- A pill filling a frame, its round ends inside the frame's edges
local function PillIn(frame, height, layer, sublevel)
    local pill = UI.ThreeSlice(frame, Icon("pill"), layer or "BACKGROUND", sublevel or 0)
    local cap = height / 2
    pill.mid:SetPoint("TOPLEFT", frame, "TOPLEFT", cap, 0)
    pill.mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -cap, 0)
    pill:SetCapWidth(cap)
    return pill
end

-- A small drawn chevron ("v"), two rotated bars
local function Chevron(owner, anchor, x, r, g, b)
    local bars = {}
    for n = 1, 2 do
        local bar = owner:CreateTexture(nil, "ARTWORK")
        bar:SetSize(6, 1.5)
        bar:SetColorTexture(r, g, b, 0.9)
        bar:SetPoint("CENTER", anchor, "RIGHT", x + (n == 1 and -2.1 or 2.1), 0)
        bar:SetRotation(math.rad(n == 1 and -45 or 45))
        bars[n] = bar
    end
    return bars
end

-- A tab's background, in either skin
local function TabBackground(tab, r, g, b, a)
    if tab.surface then
        if UI.IsAstral() then
            local selected = r == COLORS.sidebarActive[1] and g == COLORS.sidebarActive[2]
            tab.surface:SetColor(1, 1, 1, a == 0 and 0 or (selected and 1 or 0.48))
        elseif a == 0 then
            tab.surface:SetColor(InkA(0))
        elseif r == COLORS.sidebarActive[1] and g == COLORS.sidebarActive[2] then
            tab.surface:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.14)
        else
            tab.surface:SetColor(InkA(0.05))
        end
    else
        tab:SetBackdropColor(r, g, b, a)
    end
end

-- Each tab's symbol from the icon set (white, tinted: grey, gold when active)
local TAB_GLYPHS = {
    appearance = "brush", social = "party",
    general = "settings", tracker = "quests", guide = "go", routes = "zone", arrow = "navigate",
    map = "flag", stats = "time", dashboard = "xp", auto = "rebuild", advanced = "sort", credits = "info",
    journal = "done", voice = "play", helpers = "help",
}

-- ============================================================================
-- Utility Functions
-- ============================================================================

local function CloseAllMenus()
    for _, menu in pairs(activeMenus) do
        if menu and menu:IsShown() then menu:Hide() end
    end
    wipe(activeMenus)
end

-- ============================================================================
-- UI Components with Fixed Boundaries
-- ============================================================================

-- Section Card with proper sizing
-- `contentHeight` may be left out: after a tab is built RelayoutCards gives every
-- card the height of what it holds (the tabs from General to Advanced leave it
-- out since 2.18.0; Credits and Routes, which put more than cards on the page,
-- still say it)
local function CreateCard(parent, y, title, iconPath, contentHeight)
    local cardHeight = (contentHeight or 40) + 44  -- Header + padding

    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetSize(CONTENT_WIDTH, cardHeight)
    card:SetPoint("TOPLEFT", 8, y)

    -- Like the tracker's cards: rounded, a hairline; the title in small
    -- capitals beside a gold tick, a line fading out to its right
    local astral = UI.IsAstral()
    if astral then
        card.surface = UI.NineSlice(card, Icon("book_case"), 12)
        card.band = UI.FolioBand(card, "track_chapter", 4, 27)
        card.surface:SetColor(1, 1, 1, 0.93)
    else
        Rounded(card, 8, 1, 1, 1, 0.035, 0.07)
    end
    local tick = card:CreateTexture(nil, "ARTWORK")
    if astral then
        tick:SetTexture(Icon("book_clasp"))
        tick:SetSize(17, 17)
        tick:SetPoint("LEFT", card, "TOPLEFT", 13, -17)
    else
        tick:SetSize(2, 12)
        tick:SetPoint("TOPLEFT", 12, -12)
        tick:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.9)
        RegisterThemedElement(tick, "accent", 0.9)
    end

    local titleText = card:CreateFontString(nil, "OVERLAY")
    titleText:SetFont(astral and QM.GetHeaderFont and QM:GetHeaderFont() or QM:GetFont(), FONT_SIZES.title, "")   -- 3.21.0: a size larger
    titleText:SetPoint("TOPLEFT", astral and 34 or 20, -11)
    titleText:SetText(astral and (title or "") or string.upper(title or ""))
    titleText:SetWordWrap(false)
    titleText:SetJustifyH("LEFT")
    if titleText:GetStringWidth() > CONTENT_WIDTH - 72 then titleText:SetWidth(CONTENT_WIDTH - 72) end
    titleText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    local line = card:CreateTexture(nil, "ARTWORK")
    line:SetTexture(Icon("chapter_rule") or Icon("divider"))
    line:SetHeight(8)
    line:SetPoint("LEFT", titleText, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", card, "TOPRIGHT", -12, -17)
    line:SetVertexColor(InkA(0.18))
    if astral then
        line:Hide()
        titleText:SetTextColor(1, 0.82, 0.32)
        card.fold = card:CreateTexture(nil, "BACKGROUND", nil, 2)
        card.fold:SetSize(20, 20)
        card.fold:SetPoint("CENTER", card, "TOPRIGHT", -20, -17)
        card.fold:SetTexture(Icon("book_box"))
    end

    -- Content area with fixed width
    card.content = CreateFrame("Frame", nil, card)
    card.content:SetPoint("TOPLEFT", CARD_PADDING, -36)
    card.content:SetPoint("BOTTOMRIGHT", -CARD_PADDING, CARD_PADDING)
    card.contentWidth = CONTENT_WIDTH - (CARD_PADDING * 2)
    card.title = title

    -- The header folds the card: only its body is hidden, nothing is gone,
    -- and the state is remembered (account-wide, per tab and card)
    card.chevron = {}
    for n = 1, 2 do
        local bar = card:CreateTexture(nil, "ARTWORK")
        bar:SetSize(7, 1.5)
        bar:SetColorTexture(InkA(0.45))
        card.chevron[n] = bar
    end
    local head = CreateFrame("Button", nil, card)
    head:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    head:SetHeight(32)
    head:SetFrameLevel(card:GetFrameLevel() + 2)
    card.head = head
    local function Chevron()
        local cx, cy = -22, -17
        local h = 7 * 0.35
        for n, bar in ipairs(card.chevron) do
            bar:ClearAllPoints()
            if astral then
                bar:SetPoint("CENTER", card.fold)
                bar:SetColorTexture(1, 0.85, 0.43)
                bar:SetShown(n == 1 or card.folded)
            elseif card.folded then
                bar:SetPoint("CENTER", card, "TOPRIGHT", cx, cy + (n == 1 and h or -h))
            else
                bar:SetPoint("CENTER", card, "TOPRIGHT", cx + (n == 1 and -h or h), cy)
            end
            bar:SetRotation(math.rad(astral and (n - 1) * 90 or (n == 1 and -45 or 45)))
        end
    end
    card.UpdateChevron = Chevron
    function card:SetFolded(folded, remember)
        local opening = self.folded and not folded
        self.folded = folded and true or false
        self.content:SetShown(not self.folded)
        if opening and remember and astral then
            UI.FadeIn(self.content, 0.16, 5)
            UI.Pop(tick, 1.18)
        end
        Chevron()
        if remember then
            local db = QM.db and QM.db.global
            if db then
                db.settingsFolded = db.settingsFolded or {}
                db.settingsFolded[self.foldKey] = self.folded or nil
            end
        end
    end
    head:SetScript("OnClick", function()
        local folded = not card.folded
        -- Shift: every card of the page the same way
        if IsShiftKeyDown and IsShiftKeyDown() then
            for _, other in ipairs(parent.qmCards or {}) do other:SetFolded(folded, true) end
        end
        card:SetFolded(folded, true)
        -- Even a shift-click lights only the section the player clicked.
        if astral then UI.TrackerSpark(card, tick) end
        if RelayoutCards then RelayoutCards(parent) end
        if SettingsFrame and SettingsFrame.scrollBar then SettingsFrame.scrollBar:Refresh() end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end)
    head:SetScript("OnEnter", function(self)
        if astral then UI.Pop(tick, 1.2)
        else tick:SetColorTexture(COLORS.goldBright[1], COLORS.goldBright[2], COLORS.goldBright[3], 1) end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(L["FOLD_ALL_HINT"], 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    head:SetScript("OnLeave", function()
        if not astral then tick:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.9) end
        if GameTooltip then GameTooltip:Hide() end
    end)
    card.foldKey = ((SettingsFrame and SettingsFrame.currentTab) or "") .. ":" .. tostring(title)
    local remembered = QM.db and QM.db.global and QM.db.global.settingsFolded
        and QM.db.global.settingsFolded[card.foldKey]
    card:SetFolded(remembered and true or false, false)

    parent.qmCards = parent.qmCards or {}
    parent.qmCards[#parent.qmCards + 1] = card

    return card, y - cardHeight - CARD_GAP
end

-- How far down a card's widgets actually reach, in pixels below the top of
-- its content area. nil when nothing in it can be measured.
local function MeasureCard(card)
    local deepest, unmeasurable
    local function consider(obj)
        if not (obj.IsShown and obj:IsShown()) then return end
        local point, relativeTo, _, _, y = obj:GetPoint(1)
        -- Anything placed relative to a sibling, or from the bottom, cannot
        -- be measured this way: then the card keeps its own height rather
        -- than being cut short.
        if not point or not y or not point:find("^TOP")
            or (relativeTo and relativeTo ~= card.content) then
            unmeasurable = true
            return
        end
        local bottom = -y + (obj:GetHeight() or 0)
        if not deepest or bottom > deepest then deepest = bottom end
    end
    for _, child in ipairs({card.content:GetChildren()}) do consider(child) end
    for _, region in ipairs({card.content:GetRegions()}) do consider(region) end
    if unmeasurable then return nil end
    return deepest
end

-- Every card's height was a number typed in by hand, and several were wrong:
-- controls spilled over the card below, or a card ended in empty space.
-- After a tab is built, each card is sized to what it holds and the cards
-- are stacked again. Tabs that put anything but cards straight into the
-- page are left exactly as they are.
RelayoutCards = function(content)
    -- A page that stacks itself (the credits page, 2.68.0)
    if content.qmStack then
        content.qmStack()
        return true
    end
    local cards = {}
    for _, card in ipairs(content.qmCards or {}) do
        if card:GetParent() == content and card:IsShown() then cards[#cards + 1] = card end
    end
    if #cards == 0 then return false end

    local isCard = {}
    for _, card in ipairs(cards) do isCard[card] = true end
    for _, child in ipairs({content:GetChildren()}) do
        if child:IsShown() and not isCard[child] then return false end
    end
    for _, region in ipairs({content:GetRegions()}) do
        if region:IsShown() then return false end
    end

    -- From the top of the page: the first card shown is not always the
    -- first one built (a section hides the cards before it). 2.89.0: in two
    -- columns each card goes under the shorter one, in the order built.
    local columns = math.max(1, COLUMNS)
    local tops = {}
    for c = 1, columns do tops[c] = -8 end
    for _, card in ipairs(cards) do
        local needed = MeasureCard(card)
        if card.folded then
            card:SetHeight(36)
        elseif needed then
            -- content area = card - 36 (header) - 12 (bottom padding)
            card:SetHeight(math.ceil(needed) + 4 + 44)
        end
        local column = 1
        for c = 2, columns do
            if tops[c] > tops[column] then column = c end
        end
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", 8 + (column - 1) * (CONTENT_WIDTH + COLUMN_GAP), tops[column])
        tops[column] = tops[column] - card:GetHeight() - CARD_GAP
    end
    local lowest = -8
    for c = 1, columns do lowest = math.min(lowest, tops[c]) end
    content:SetHeight(math.abs(lowest) + 20)
    return true
end

-- ============================================================================
-- The index of the settings (for the search box)
-- ============================================================================
-- While QM:BuildSettingsIndex walks the tabs, every control reports its label
-- and description here, with the tab and the card it sits in. Outside that
-- walk this does nothing.
local collecting = nil

local function IndexSetting(parent, label, desc)
    if not collecting or type(label) ~= "string" or label == "" then return end
    local card = parent and parent.GetParent and parent:GetParent()
    collecting[#collecting + 1] = {
        tab = SettingsFrame and SettingsFrame.currentTab,
        card = card and type(card.title) == "string" and card.title or nil,
        label = label,
        desc = type(desc) == "string" and desc or nil,
    }
end

-- Toggle Switch with FIXED boundaries
-- The switches on screen: a click on one may turn another on (a chip of the info bar
-- turns the statistics in the tracker on), and that one shows it at once (2.34.0)
local liveToggles = setmetatable({}, {__mode = "k"})

-- Every control on screen shows the state of the switches again (after a click on a
-- switch or a choice in a dropdown)
local function SyncLive(except)
    for other in pairs(liveToggles) do
        if other ~= except and other.Sync and other:IsShown() then pcall(other.Sync) end
    end
end

-- A sub-option (2.40.0): the last argument of a toggle, slider or dropdown is the
-- switch it belongs to - parentOn() says whether that one leaves it something to
-- do. It sits indented under it, a thin line joining them, and its words are dimmed
-- while parentOn() is false. Still clickable then: several switch their parent on.
local SUB_INDENT = 24          -- 3.21.0: a setting under another stands further in (18 before)

-- Compact rows (2.41.0, the default): a toggle is one line, its description shows
-- under the mouse; a slider and a dropdown sit beside their label. Detailed: each
-- setting with its description under it, the controls under their labels, as
-- before (Appearance > Settings window; account-wide, like the window's size).
local function Detailed()
    return QM.db and QM.db.global and QM.db.global.settingsDetailed == true or false
end
QM.SettingsDetailed = Detailed
local function Nest(row, parentOn, texts)
    if not parentOn then return end
    local branch = row:CreateTexture(nil, "BACKGROUND")
    branch:SetWidth(1)
    branch:SetPoint("TOPLEFT", row, "TOPLEFT", 7 - SUB_INDENT, 2)
    branch:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 7 - SUB_INDENT, -2)
    branch:SetColorTexture(InkA(0.14))
    row.branch = branch
    row.Dim = function()
        local ok, on = pcall(parentOn)
        local alpha = (ok and not on) and 0.45 or 1
        row.dimmed = alpha < 1
        for _, text in ipairs(texts) do
            if text then text:SetAlpha(alpha) end
        end
    end
    row.Dim()
    -- a slider or a dropdown has no state of its own to show: only the dimming
    if not row.Sync then
        row.Sync = row.Dim
        liveToggles[row] = true
    end
end

local function CreateToggle(parent, y, label, desc, getValue, setValue, parentOn)
    IndexSetting(parent, label, desc)
    local compact = not Detailed()
    local rowHeight = compact and 28 or 38
    local indent = parentOn and SUB_INDENT or 0
    local contentWidth = (parent.contentWidth or (parent:GetWidth() - 24)) - indent
    local textWidth = contentWidth - TOGGLE_WIDTH - 20  -- Space for toggle + gap

    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(contentWidth, rowHeight)
    row:SetPoint("TOPLEFT", indent, y)

    -- Label (left side, constrained width)
    local labelText = row:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    labelText:SetPoint("TOPLEFT", 0, compact and -7 or -4)
    labelText:SetWidth(textWidth)
    labelText:SetJustifyH("LEFT")
    labelText:SetText(label)
    labelText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    -- Description (left side, constrained width); compact: under the mouse
    local descText
    if desc and not compact then
        descText = row:CreateFontString(nil, "OVERLAY")
        descText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        descText:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -2)
        descText:SetWidth(textWidth)
        descText:SetJustifyH("LEFT")
        descText:SetText(desc)
        descText:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
    end
    -- The row is as tall as its words (a long description, or a language
    -- with long words, wrapped to a third line and ran into the next
    -- control): 4 above, the label, 2, the description, 4 below
    do
        local edge = compact and 7 or 4
        local wanted = edge + (labelText:GetStringHeight() or 0)
        if descText then wanted = wanted + 2 + (descText:GetStringHeight() or 0) end
        wanted = math.ceil(wanted + edge)
        if wanted > rowHeight then
            rowHeight = wanted
            row:SetHeight(rowHeight)
        end
    end

    -- A hairline under the row and a quiet highlight under the mouse
    row.hairline = row:CreateTexture(nil, "BACKGROUND")
    row.hairline:SetHeight(1)
    row.hairline:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, -2)
    row.hairline:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, -2)
    row.hairline:SetColorTexture(InkA(0.04))
    row.glow = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.glow:SetPoint("TOPLEFT", row, "TOPLEFT", -6, 2)
    row.glow:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 6, -2)
    row.glow:SetColorTexture(InkA(0))

    local astral = UI.IsAstral()
    local track = CreateFrame("Frame", nil, row)
    track:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.track = track
    local hovered = false
    local paint
    if astral then
        track:SetSize(22, 22)
        track.box = track:CreateTexture(nil, "BACKGROUND")
        track.box:SetAllPoints()
        track.box:SetTexture(Icon("book_box"))
        row.check = track:CreateTexture(nil, "OVERLAY")
        row.check:SetPoint("CENTER")
        row.check:SetSize(20, 20)
        row.check:SetTexture(Icon("book_check"))
        paint = function(enabled)
            row.check:SetShown(enabled and true or false)
            local shade = hovered and 1 or 0.85
            track.box:SetVertexColor(shade, shade, shade)
        end
    else
        track:SetSize(TOGGLE_WIDTH, TOGGLE_HEIGHT)
        track.pill = PillIn(track, TOGGLE_HEIGHT, "BACKGROUND")
        local knob = CreateFrame("Frame", nil, track)
        knob:SetSize(TOGGLE_HEIGHT - 4, TOGGLE_HEIGHT - 4)
        knob:SetFrameLevel(track:GetFrameLevel() + 1)
        knob.dot = Circle(knob, knob, TOGGLE_HEIGHT - 4, "ARTWORK")
        row.knob = knob
        local stateIcon = knob:CreateTexture(nil, "OVERLAY")
        stateIcon:SetSize(12, 12)
        stateIcon:SetPoint("CENTER")
        stateIcon:SetVertexColor(0.035, 0.105, 0.14)
        paint = function(enabled)
            knob:ClearAllPoints()
            stateIcon:SetTexture(Icon(enabled and "done" or "minus"))
            if enabled then
                track.pill:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], hovered and 1 or 0.85)
                knob:SetPoint("RIGHT", track, "RIGHT", -2, 0)
                knob.dot:SetColor(1, 1, 1, 1)
            else
                track.pill:SetColor(InkA(hovered and 0.2 or 0.12))
                knob:SetPoint("LEFT", track, "LEFT", 2, 0)
                knob.dot:SetColor(0.8, 0.81, 0.85, 1)
            end
        end
    end
    local function UpdateState(enabled, animate)
        paint(enabled)
        row.on = enabled and true or false
        if row.Dim then row.Dim() end
        if animate then
            if astral then
                UI.TrackerSpark(track, row.on and row.check or nil)
                UI.Pop(row.on and row.check or track, row.on and 1.18 or 1.07)
            else
                UI.Pop(row.knob or track, 1.18)
            end
        elseif astral and track.trackerSpark and (not row.on or not UI.AnimationsOn()) then
            UI.TrackerSpark(track, nil)
        end
    end

    UpdateState(getValue())
    Nest(row, parentOn, {labelText, descText})

    row.Sync = function() UpdateState(getValue()) end
    liveToggles[row] = true

    local function OnClick()
        local newVal = not getValue()
        setValue(newVal)
        UpdateState(newVal, true)
        SyncLive(row)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end
    row.Click = OnClick

    row.desc = compact and desc or nil
    row:SetScript("OnEnter", function()
        hovered = true; row.glow:SetColorTexture(InkA(0.035)); UpdateState(getValue())
        if row.desc and GameTooltip then
            GameTooltip:SetOwner(row, UI.TooltipAnchor(row))
            GameTooltip:SetText(label, 1, 1, 1, 1, true)
            GameTooltip:AddLine(row.desc, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        hovered = false; row.glow:SetColorTexture(InkA(0)); UpdateState(getValue())
        if row.desc and GameTooltip then GameTooltip:Hide() end
    end)

    track:EnableMouse(true)
    track:SetScript("OnMouseUp", OnClick)
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", OnClick)

    return y - rowHeight - 4
end

-- Slider with FIXED boundaries
local function CreateSlider(parent, y, label, minVal, maxVal, step, getValue, setValue, formatFunc, parentOn)
    IndexSetting(parent, label)
    local compact = not Detailed()
    local rowHeight = compact and 30 or 52
    local indent = parentOn and SUB_INDENT or 0
    local contentWidth = (parent.contentWidth or (parent:GetWidth() - 24)) - indent

    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(contentWidth, rowHeight)
    row:SetPoint("TOPLEFT", indent, y)

    -- Label
    local labelText = row:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    labelText:SetPoint("TOPLEFT", 0, compact and -8 or 0)
    labelText:SetText(label)
    labelText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    -- Value
    local valueText = row:CreateFontString(nil, "OVERLAY")
    valueText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    valueText:SetPoint("TOPRIGHT", 0, compact and -8 or 0)
    -- Compact: the label in the left part, the track between it and the value
    local labelWidth = compact and math.floor(contentWidth * 0.42) or nil
    local trackX = compact and (labelWidth + 12) or 0
    local trackWidth = compact and math.max(60, contentWidth - trackX - 52) or contentWidth
    if compact then
        labelText:SetWidth(labelWidth)
    else
        -- A long label (some languages) ends before the value instead of running into it
        labelText:SetPoint("TOPRIGHT", valueText, "TOPLEFT", -8, 0)
    end
    labelText:SetJustifyH("LEFT")
    labelText:SetWordWrap(false)
    local dv = formatFunc and formatFunc(getValue()) or string.format("%.1f", getValue())
    valueText:SetText(QM.UI.AccentCode() .. dv .. "|r")

    -- Track: a thin pill, the filled part gold
    local trackBg = CreateFrame("Frame", nil, row)
    trackBg:SetSize(trackWidth, 6)
    if compact then trackBg:SetPoint("TOPLEFT", trackX, -12) else trackBg:SetPoint("TOP", 0, -21) end
    if UI.IsAstral() then
        local rail = UI.ThreeSlice(trackBg, Icon("track_groove"), "BACKGROUND", 0, 0.09375)
        rail:SetCapWidth(6)
        rail.mid:SetPoint("TOPLEFT", trackBg, "TOPLEFT", 6, 1)
        rail.mid:SetPoint("BOTTOMRIGHT", trackBg, "BOTTOMRIGHT", -6, -1)
        trackBg.pill = rail
        trackBg.pill:SetColor(1, 1, 1, 1)
    else
        trackBg.pill = PillIn(trackBg, 6, "BACKGROUND")
        trackBg.pill:SetColor(InkA(0.1))
    end

    local fill = UI.ThreeSlice(trackBg, Icon("xp_fill") or Icon("pill"), "ARTWORK")
    fill:SetCapWidth(3)
    fill:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.9)
    row.fill, row.rail = fill, trackBg.pill

    -- Slider
    local slider = CreateFrame("Slider", nil, row)
    slider:SetSize(trackWidth, 16)
    if compact then slider:SetPoint("TOPLEFT", trackX, -7) else slider:SetPoint("TOP", 0, -16) end
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    slider:SetValue(getValue())
    slider:EnableMouse(true)

    -- Knob: a white dot with a soft glow, the glow brighter under the mouse
    local thumb = CreateFrame("Frame", nil, slider)
    thumb:SetSize(16, 16)
    thumb:SetFrameLevel(slider:GetFrameLevel() + 5)
    thumb.halo = thumb:CreateTexture(nil, "BACKGROUND")
    thumb.halo:SetTexture(Icon("glow"))
    thumb.halo:SetSize(30, 30)
    thumb.halo:SetPoint("CENTER")
    thumb.halo:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.35)
    if UI.IsAstral() then
        thumb.gem = thumb:CreateTexture(nil, "ARTWORK")
        thumb.gem:SetAllPoints()
        thumb.gem:SetTexture(Icon("book_clasp"))
    else
        thumb.dot = Circle(thumb, thumb, 14, "ARTWORK")
        thumb.dot:SetColor(1, 1, 1, 1)
    end
    row.thumb = thumb
    slider:SetScript("OnEnter", function()
        thumb.halo:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.7)
        if UI.IsAstral() then UI.Pop(thumb, 1.13) end
    end)
    slider:SetScript("OnLeave", function()
        thumb.halo:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.35)
    end)

    -- Invisible native thumb
    local nativeThumb = slider:CreateTexture(nil, "OVERLAY")
    nativeThumb:SetSize(1, 1)
    nativeThumb:SetColorTexture(0, 0, 0, 0)
    slider:SetThumbTexture(nativeThumb)

    local function UpdateSlider()
        local val = slider:GetValue()
        local pct = maxVal > minVal and (val - minVal) / (maxVal - minVal) or 0
        local w = trackBg:GetWidth()
        local px = math.max(0, math.min(w, pct * w))
        fill.mid:ClearAllPoints()
        fill.mid:SetPoint("LEFT", trackBg, "LEFT", 3, 0)
        fill.mid:SetSize(math.max(0.01, px - 6), 6)
        fill:SetShown(px > 0)
        thumb:ClearAllPoints()
        thumb:SetPoint("CENTER", trackBg, "LEFT", px, 0)
    end
    UpdateSlider()

    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value / step + 0.5) * step
        valueText:SetText(QM.UI.AccentCode() .. (formatFunc and formatFunc(value) or string.format("%.1f", value)) .. "|r")
        UpdateSlider()
        setValue(value)
    end)

    -- The wheel scrolls the page, as everywhere else in the window; with
    -- Shift held it moves the slider. Before, scrolling the settings changed
    -- whatever slider passed under the mouse.
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(self, delta)
        if IsShiftKeyDown and IsShiftKeyDown() then
            local v = math.max(minVal, math.min(maxVal, self:GetValue() + delta * step))
            self:SetValue(v)
            return
        end
        local scroll = SettingsFrame and SettingsFrame.scrollFrame
        local wheel = scroll and scroll:GetScript("OnMouseWheel")
        if wheel then wheel(scroll, delta) end
    end)

    -- Min/Max labels
    local minText = row:CreateFontString(nil, "OVERLAY")
    minText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    minText:SetPoint("TOPLEFT", trackBg, "BOTTOMLEFT", 0, -2)
    minText:SetText(formatFunc and formatFunc(minVal) or tostring(minVal))
    minText:SetTextColor(unpack(COLORS.textMuted))

    local maxText = row:CreateFontString(nil, "OVERLAY")
    maxText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    maxText:SetPoint("TOPRIGHT", trackBg, "BOTTOMRIGHT", 0, -2)
    maxText:SetText(formatFunc and formatFunc(maxVal) or tostring(maxVal))
    maxText:SetTextColor(unpack(COLORS.textMuted))
    -- compact: no room under the track; the value beside it says enough
    if compact then minText:Hide(); maxText:Hide() end

    Nest(row, parentOn, {labelText, valueText, minText, maxText})
    return y - rowHeight - 4
end

-- Dropdown with FIXED boundaries
-- A long menu shows this many entries and scrolls with the mouse wheel
local MENU_ROWS = 10
local MENU_STEP = 24

local function CreateDropdown(parent, y, label, options, getValue, setValue, parentOn)
    IndexSetting(parent, label)
    local compact = not Detailed()
    local rowHeight = compact and 32 or 50
    local indent = parentOn and SUB_INDENT or 0
    local contentWidth = (parent.contentWidth or (parent:GetWidth() - 24)) - indent
    -- compact: beside its label, half the row at most
    local dropdownWidth = compact and math.min(180, math.floor(contentWidth * 0.5)) or math.min(200, contentWidth)

    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(contentWidth, rowHeight)
    row:SetPoint("TOPLEFT", indent, y)

    -- Label
    local labelText = row:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    labelText:SetPoint("TOPLEFT", 0, compact and -9 or 0)
    labelText:SetText(label)
    labelText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    if compact then
        labelText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(dropdownWidth + 8), -9)
    else
        labelText:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    end
    labelText:SetJustifyH("LEFT")
    labelText:SetWordWrap(false)

    -- Dropdown button: rounded, a hairline that turns gold under the mouse
    local dropdown = CreateFrame("Frame", nil, row)
    dropdown:SetSize(dropdownWidth, 26)
    if compact then dropdown:SetPoint("TOPRIGHT", 0, -3) else dropdown:SetPoint("TOPLEFT", 0, -18) end
    local ddSurface, ddOutline = Rounded(dropdown, 6, 1, 1, 1, 0.06, 0.1)
    if UI.IsAstral() then
        dropdown.field = UI.NineSlice(dropdown, Icon("book_field"), 8, nil, nil, "BACKGROUND", 1)
    end
    row.dropdown = dropdown

    local currentText = dropdown:CreateFontString(nil, "OVERLAY")
    currentText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    currentText:SetPoint("LEFT", 10, 0)
    currentText:SetPoint("RIGHT", -24, 0)
    currentText:SetJustifyH("LEFT")
    currentText:SetWordWrap(false)
    currentText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    if UI.IsAstral() then
        dropdown.arrow = dropdown:CreateTexture(nil, "ARTWORK")
        dropdown.arrow:SetPoint("RIGHT", -6, 0)
        dropdown.arrow:SetSize(14, 14)
        dropdown.arrow:SetTexture(Icon("folio_turn"))
        dropdown.arrow:SetRotation(-math.pi / 2)
    else
        Chevron(dropdown, dropdown, -12, COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
    end

    local function UpdateDisplay()
        local val = getValue()
        for _, opt in ipairs(options) do
            if opt.value == val then
                if opt.font then
                    currentText:SetFont(opt.font, FONT_SIZES.normal, "")
                end
                currentText:SetText(opt.text)
                return
            end
        end
        currentText:SetText(options[1] and options[1].text or "")
    end
    UpdateDisplay()

    local menu = nil

    dropdown:EnableMouse(true)
    dropdown:SetScript("OnMouseUp", function()
        CloseAllMenus()

        if not menu then
            -- On the settings window, not inside the page: the page scrolls
            -- and cuts off whatever reaches past its edge. 2.65.0: the tour has
            -- choices too, and a list on a closed settings window did not show.
            menu = CreateFrame("Frame", nil, (SettingsFrame and SettingsFrame:IsShown() and SettingsFrame) or UIParent)
            menu:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -3)
            local shown = math.min(#options, MENU_ROWS)
            menu:SetSize(dropdownWidth, shown * MENU_STEP + 8)
            local menuSurface, menuOutline = Rounded(menu, 6, COLORS.bgMedium[1], COLORS.bgMedium[2], COLORS.bgMedium[3], 0.98, 0.12)
            if UI.IsAstral() then
                menuSurface:SetTexture(Icon("book_case"))
                if dropdown.arrow then
                    menu:HookScript("OnHide", function() dropdown.arrow:SetRotation(-math.pi / 2) end)
                end
                menuSurface:SetColor(1, 1, 1, 1)
            end
            menu:SetFrameStrata("TOOLTIP")
            menu:SetClampedToScreen(true)
            menu:EnableMouse(true)
            menu.buttons = {}
            menu.offset = 0
            local scrolls = #options > MENU_ROWS
            local rowWidth = dropdownWidth - 8 - (scrolls and 8 or 0)

            -- The slim bar on the right when there are more than fit
            if scrolls then
                local track = menu:CreateTexture(nil, "ARTWORK")
                track:SetWidth(3)
                track:SetPoint("TOPRIGHT", -5, -6)
                track:SetPoint("BOTTOMRIGHT", -5, 6)
                track:SetColorTexture(InkA(0.06))
                menu.thumb = menu:CreateTexture(nil, "OVERLAY")
                menu.thumb:SetWidth(3)
                menu.thumb:SetHeight(math.max(16, (shown * MENU_STEP - 4) * shown / #options))
                menu.thumb:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.6)
            end

            function menu:ScrollTo(offset)
                offset = math.max(0, math.min(#options - shown, math.floor(offset)))
                self.offset = offset
                for i, b in ipairs(self.buttons) do
                    local slot = i - offset
                    if slot >= 1 and slot <= shown then
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", 4, -4 - (slot - 1) * MENU_STEP)
                        b:Show()
                    else
                        b:Hide()
                    end
                end
                if self.thumb then
                    local room = shown * MENU_STEP - 4 - self.thumb:GetHeight()
                    local frac = (#options - shown) > 0 and offset / (#options - shown) or 0
                    self.thumb:ClearAllPoints()
                    self.thumb:SetPoint("TOPRIGHT", -5, -6 - room * frac)
                end
            end
            menu:EnableMouseWheel(true)
            menu:SetScript("OnMouseWheel", function(self, delta)
                self:ScrollTo(self.offset - delta * 3)
            end)

            for i, opt in ipairs(options) do
                local btn = CreateFrame("Button", nil, menu)
                btn:SetSize(rowWidth, 22)
                btn:SetPoint("TOPLEFT", 4, -4 - (i-1) * MENU_STEP)
                menu.buttons[i] = btn
                btn.value = opt.value

                local bg = btn:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0, 0, 0, 0)
                btn.bg = bg

                local txt = btn:CreateFontString(nil, "OVERLAY")
                -- opt.font lets an entry render in a script the default font
                -- cannot show (e.g. the language list itself)
                txt:SetFont(opt.font or QM:GetFont(), FONT_SIZES.normal, "")
                txt:SetPoint("LEFT", 8, 0)
                txt:SetText(opt.text)
                txt:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
                btn.text = txt
                -- A note beside it in the normal font (the entry's own may
                -- lack the letters)
                if opt.note then
                    local note = btn:CreateFontString(nil, "OVERLAY")
                    note:SetFont(QM:GetFont(), FONT_SIZES.small, "")
                    note:SetPoint("LEFT", txt, "RIGHT", 6, 0)
                    note:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
                    note:SetJustifyH("LEFT")
                    note:SetWordWrap(false)
                    note:SetText(opt.note)
                    btn.note = note
                end

                btn:SetScript("OnEnter", function()
                    bg:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.15)
                    txt:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
                end)
                btn:SetScript("OnLeave", function()
                    bg:SetColorTexture(0, 0, 0, 0)
                    txt:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
                end)
                btn:SetScript("OnClick", function()
                    setValue(opt.value)
                    UpdateDisplay()
                    -- the sub-options of this choice (the level filter's sliders) show it
                    SyncLive(row)
                    menu:Hide()
                    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                end)
            end
        end

        -- Opened with the current choice in view
        local current = getValue()
        for i, opt in ipairs(options) do
            if opt.value == current then menu:ScrollTo(i - math.ceil(MENU_ROWS / 2)); break end
        end
        if dropdown.arrow then
            dropdown.arrow:SetRotation(math.pi / 2)
            UI.Pop(dropdown.arrow, 1.18)
        end
        menu:Show()
        if UI.FadeIn then UI.FadeIn(menu, 0.12, 0) end
        table.insert(activeMenus, menu)
    end)

    -- The menu is not inside the page: it goes when its dropdown does (a
    -- tab change, the page rebuilt)
    dropdown:SetScript("OnHide", function() if menu then menu:Hide() end end)

    dropdown:SetScript("OnEnter", function()
        ddOutline:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.7)
        ddSurface:SetColor(InkA(0.09))
    end)
    dropdown:SetScript("OnLeave", function()
        ddOutline:SetColor(InkA(0.1))
        ddSurface:SetColor(InkA(0.06))
    end)

    Nest(row, parentOn, {labelText, currentText})
    return y - rowHeight - 4
end

-- Button with proper sizing
local function CreateButton(parent, y, text, onClick, tip)
    IndexSetting(parent, text)
    local contentWidth = parent.contentWidth or (parent:GetWidth() - 24)

    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(140, 28)
    btn:SetPoint("TOPLEFT", 0, y)
    local surface, outline = Rounded(btn, 6, 1, 1, 1, 0.07, 0.1)

    local btnText = btn:CreateFontString(nil, "OVERLAY")
    btnText:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    btnText:SetPoint("CENTER")
    btnText:SetText(text)
    btnText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
    -- As wide as its words (a long label in some languages), never wider than the card
    local wide = btnText.GetStringWidth and btnText:GetStringWidth() or 0
    if type(wide) == "number" and wide + 28 > 140 then
        btn:SetWidth(math.min(contentWidth, math.ceil(wide + 28)))
    end

    btn:SetScript("OnEnter", function(self)
        surface:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.18)
        outline:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.6)
        btnText:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        if tip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        surface:SetColor(InkA(0.07))
        outline:SetColor(InkA(0.1))
        btnText:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        if tip and GameTooltip then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function()
        onClick()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end)

    UI.ClassicAction(btn, btnText)
    btn.label = btnText
    return y - 36, btn
end

-- Input field with label
local function CreateInput(parent, y, label, width, placeholder, getValue, setValue)
    IndexSetting(parent, label)
    local contentWidth = parent.contentWidth or (parent:GetWidth() - 24)

    local labelText = parent:CreateFontString(nil, "OVERLAY")
    labelText:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    labelText:SetPoint("TOPLEFT", 0, y)
    labelText:SetText(label)
    labelText:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    local input = QM.UI.InputBox(parent, "book_field")
    input:SetSize(width or 80, 20)
    input:SetPoint("LEFT", labelText, "RIGHT", 8, 0)
    input:SetAutoFocus(false)
    input:SetMaxLetters(50)

    if placeholder then
        input:SetText(getValue and getValue() or "")
    end

    input:SetScript("OnEnterPressed", function(self)
        if setValue then setValue(self:GetText()) end
        self:ClearFocus()
    end)
    input:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    return input, y - 28
end

-- Multiline text display
local function CreateTextDisplay(parent, y, height)
    local display = parent:CreateFontString(nil, "OVERLAY")
    display:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    display:SetPoint("TOPLEFT", 0, y)
    display:SetPoint("TOPRIGHT", -8, y)
    display:SetJustifyH("LEFT")
    display:SetJustifyV("TOP")
    display:SetSpacing(2)
    display:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    return display, y - height
end

-- ============================================================================
-- Main Panel
-- ============================================================================

local function LookNow()
    return (QM.activeSkin or QM.DEFAULT_SKIN) .. "/" .. (QM.Design and QM.Design:Active() or "none")
end

function QM:CreateSettingsPanel()
    if SettingsFrame then return SettingsFrame end

    -- Clear themed elements list
    wipe(themedElements)

    -- The size it was left at (account-wide), within what the screen allows
    local screenW, screenH = UIParent:GetWidth() or 1024, UIParent:GetHeight() or 768
    local maxW, maxH = math.max(WINDOW_MIN_WIDTH, screenW - 40), math.max(WINDOW_MIN_HEIGHT, screenH - 40)
    local saved = QM.db and QM.db.global and QM.db.global.settingsWindow or {}
    local PANEL_WIDTH = math.floor(math.max(WINDOW_MIN_WIDTH, math.min(maxW, tonumber(saved.width) or WINDOW_WIDTH)))
    -- Tall enough for every sidebar entry, never taller than the screen
    local PANEL_HEIGHT = math.floor(math.max(WINDOW_MIN_HEIGHT,
        math.min(maxH, tonumber(saved.height) or math.min(WINDOW_HEIGHT, screenH - 40))))
    CONTENT_WIDTH = CardWidthFor(PANEL_WIDTH)
    if QM.OptionsUI then QM.OptionsUI.CONTENT_WIDTH = CONTENT_WIDTH end
    -- Entries share the sidebar's height; below 40 pixels each the second
    -- line (the description) is dropped rather than overlapping the next.
    local TAB_STEP = math.min(48, math.floor((PANEL_HEIGHT - 56 - 4 - 8 - GroupCount() * GROUP_HEAD) / #TABS))
    local TAB_HEIGHT = TAB_STEP - 4

    -- Main Frame
    SettingsFrame = CreateFrame("Frame", "QuestMasterSettings", UIParent, "BackdropTemplate")
    SettingsFrame:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    SettingsFrame:SetPoint("CENTER")
    SettingsFrame:SetFrameStrata("DIALOG")
    SettingsFrame:SetFrameLevel(100)
    SettingsFrame:SetMovable(true)
    SettingsFrame:EnableMouse(true)
    SettingsFrame:SetClampedToScreen(true)
    -- Escape closes it, like the journal and the tour (Crutchie's idea)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterSettings") end
    SettingsFrame:RegisterForDrag("LeftButton")
    SettingsFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    SettingsFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(self) end end)
    SettingsFrame:SetScript("OnMouseDown", CloseAllMenus)
    -- Resizable, like the tracker: from the corner and from the right and
    -- bottom edge. The cards follow the width when the mouse is let go.
    SettingsFrame:SetResizable(true)
    if SettingsFrame.SetResizeBounds then
        SettingsFrame:SetResizeBounds(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT, maxW, maxH)
    elseif SettingsFrame.SetMinResize then
        SettingsFrame:SetMinResize(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT)
        if SettingsFrame.SetMaxResize then SettingsFrame:SetMaxResize(maxW, maxH) end
    end

    SettingsFrame:SetBackdrop(QM:GetBackdrop("panel"))
    do  -- Window surface and shadow
        SettingsFrame:SetBackdropColor(0, 0, 0, 0)
        SettingsFrame:SetBackdropBorderColor(0, 0, 0, 0)
        SettingsFrame.surface = Rounded(SettingsFrame, 10, COLORS.bgDarkest[1], COLORS.bgDarkest[2], COLORS.bgDarkest[3], 0.97, QM:SkinOutline(0.1))
        -- the player's window opacity (Settings > Appearance)
        if UI.WindowSurface then
            UI.WindowSurface(SettingsFrame.surface, COLORS.bgDarkest, nil, nil, 0.97, nil, "card")
        end
        local shadow = CreateFrame("Frame", nil, SettingsFrame)
        shadow:SetPoint("TOPLEFT", SettingsFrame, "TOPLEFT", -18, 18)
        shadow:SetPoint("BOTTOMRIGHT", SettingsFrame, "BOTTOMRIGHT", 18, -18)
        shadow:SetFrameLevel(math.max(0, SettingsFrame:GetFrameLevel() - 1))
        if shadow.EnableMouse then shadow:EnableMouse(false) end
        SettingsFrame.shadow = UI.NineSlice(shadow, Icon("shadow"), 32, nil, nil, "BACKGROUND", -8)
        SettingsFrame.shadow:SetColor(0, 0, 0, 0.6)
    end

    -- ========== HEADER ==========
    local header = CreateFrame("Frame", nil, SettingsFrame)
    header:SetHeight(52)
    header:SetPoint("TOPLEFT", 4, -4)
    header:SetPoint("TOPRIGHT", -4, -4)
    SettingsFrame.header = header
    local classic = UI.IsAstral()
    if classic then
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT")
        header:SetPoint("TOPRIGHT")
        header:SetHeight(56)
        UI.ClassicWindow(SettingsFrame, header, 56, 0.97, "book_forge")
    end

    local headerBg = header:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    -- Glass: the window's own surface shows through
    headerBg:SetColorTexture(COLORS.bgMedium[1], COLORS.bgMedium[2], COLORS.bgMedium[3], 0)

    -- Top gold line (store for theme updates)
    header.accentTop = header:CreateTexture(nil, "ARTWORK")
    header.accentTop:SetHeight(1)
    header.accentTop:SetPoint("TOPLEFT", 0, 0)
    header.accentTop:SetPoint("TOPRIGHT", 0, 0)
    header.accentTop:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.4)

    -- Bottom gold line (store for theme updates)
    header.accent = header:CreateTexture(nil, "ARTWORK")
    header.accent:SetHeight(1)
    header.accent:SetPoint("BOTTOMLEFT", 0, 0)
    header.accent:SetPoint("BOTTOMRIGHT", 0, 0)
    header.accent:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.6)

    -- Icon
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetSize(classic and 72 or 40, classic and 36 or 40)
    icon:SetPoint("LEFT", 14, classic and -5 or 0)
    if classic then icon:SetTexture(Icon("classic_crest")) else UI.SetArt(icon, "logo") end
    header.crest = icon
    if classic then header.accentTop:Hide(); header.accent:Hide() end

    -- Title
    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFont(classic and QM.GetHeaderFont and QM:GetHeaderFont() or QM:GetFont(), FONT_SIZES.huge, "")
    title:SetPoint("LEFT", icon, "RIGHT", 12, 3)
    title:SetText(classic and "|cFFFFD154QuestMaster|r" or QM.UI.AccentCode() .. "Quest|r|cFFFFFFFFMaster|r")

    -- Subtitle
    local subtitle = header:CreateFontString(nil, "OVERLAY")
    subtitle:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -1)
    subtitle:SetTextColor(unpack(COLORS.textGray))
    subtitle:SetText(L["SETTINGS"])

    -- Version badge
    local badge = CreateFrame("Frame", nil, header)
    badge:SetSize(46, 16)
    badge:SetPoint("LEFT", title, "RIGHT", 8, 0)
    badge.pill = PillIn(badge, 16, "BACKGROUND")
    badge.pill:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.18)

    local badgeText = badge:CreateFontString(nil, "OVERLAY")
    badgeText:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
    badgeText:SetPoint("CENTER")
    -- Read from the TOC so this never drifts out of sync with the release
    badgeText:SetText(QM.UI.AccentCode() .. "v" .. (QM.version or "?") .. "|r")
    badge:SetWidth(math.max(46, math.ceil(badgeText:GetStringWidth()) + 14))

    -- Close button (using texture, not unicode)
    local closeBtn = CreateFrame("Button", nil, header)
    closeBtn:SetSize(28, 28)
    closeBtn:SetPoint("RIGHT", classic and -16 or -6, classic and -5 or 0)

    local closeBg = closeBtn:CreateTexture(nil, "BACKGROUND")
    closeBg:SetAllPoints()
    closeBg:SetColorTexture(0, 0, 0, 0)
    closeBtn.bg = closeBg

    -- X using lines (not unicode)
    local xLine1 = closeBtn:CreateTexture(nil, "ARTWORK")
    xLine1:SetSize(12, 2)
    xLine1:SetPoint("CENTER")
    xLine1:SetColorTexture(0.5, 0.5, 0.5, 1)
    xLine1:SetRotation(math.rad(45))

    local xLine2 = closeBtn:CreateTexture(nil, "ARTWORK")
    xLine2:SetSize(12, 2)
    xLine2:SetPoint("CENTER")
    xLine2:SetColorTexture(0.5, 0.5, 0.5, 1)
    xLine2:SetRotation(math.rad(-45))

    closeBtn:SetScript("OnEnter", function()
        closeBg:SetColorTexture(COLORS.error[1], COLORS.error[2], COLORS.error[3], 0.25)
        xLine1:SetColorTexture(COLORS.error[1], COLORS.error[2], COLORS.error[3], 1)
        xLine2:SetColorTexture(COLORS.error[1], COLORS.error[2], COLORS.error[3], 1)
    end)
    closeBtn:SetScript("OnLeave", function()
        closeBg:SetColorTexture(0, 0, 0, 0)
        xLine1:SetColorTexture(0.5, 0.5, 0.5, 1)
        xLine2:SetColorTexture(0.5, 0.5, 0.5, 1)
    end)
    closeBtn:SetScript("OnClick", function()
        SettingsFrame:Hide()
        CloseAllMenus()
        PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
    end)

    if classic then
        UI.ClassicAction(closeBtn)
        local function GoldCross()
            xLine1:SetColorTexture(1, 0.85, 0.43)
            xLine2:SetColorTexture(1, 0.85, 0.43)
        end
        GoldCross()
        closeBtn:HookScript("OnEnter", GoldCross)
        closeBtn:HookScript("OnLeave", GoldCross)
    end

    -- ========== LINKS ==========
    -- Twitch, Discord, PayPal: their own symbols at the top, left of the
    -- close button, in the order of Modules\Links.lua. A click shows the
    -- address in a box to copy (an addon cannot open a browser). An entry
    -- without an address is not drawn.
    do
        local CHIP, GAP = 24, 6
        local shown = {}
        for _, entry in ipairs(QM.SocialLinks or {}) do
            if type(entry.url) == "string" and entry.url ~= "" and Icon(entry.icon) then
                shown[#shown + 1] = entry
            end
        end
        header.linkChips = {}
        local previous
        for i = #shown, 1, -1 do        -- from the right: the first is leftmost
            local entry = shown[i]
            local chip = CreateFrame("Button", nil, header)
            chip:SetSize(CHIP, CHIP)
            if previous then
                chip:SetPoint("RIGHT", previous, "LEFT", -GAP, 0)
            else
                chip:SetPoint("RIGHT", closeBtn, "LEFT", -14, 0)
            end
            previous = chip
            chip.entry = entry
            -- A light plate: the logos are drawn in their own colours (a
            -- dark navy wordmark is lost on the dark window)
            chip.surface, chip.outline = Rounded(chip, 6, 0.93, 0.94, 0.97, 0.92, 0)
            chip.icon = chip:CreateTexture(nil, "ARTWORK")
            chip.icon:SetSize(CHIP - 6, CHIP - 6)
            chip.icon:SetPoint("CENTER")
            chip.icon:SetTexture(Icon(entry.icon))
            chip:SetScript("OnEnter", function(self)
                self.surface:SetColor(1, 1, 1, 1)
                self.outline:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.9)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(L[entry.label] or entry.label, COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
                if entry.desc and L[entry.desc] then GameTooltip:AddLine(L[entry.desc], 0.85, 0.85, 0.88, true) end
                GameTooltip:AddLine(L["SOCIAL_LINK_CLICK"], 0.6, 0.6, 0.65)
                GameTooltip:Show()
            end)
            chip:SetScript("OnLeave", function(self)
                self.surface:SetColor(0.93, 0.94, 0.97, 0.92)
                self.outline:SetColor(0, 0, 0, 0)
                GameTooltip:Hide()
            end)
            chip:SetScript("OnClick", function()
                CloseAllMenus()
                if QM.ShowSocialLink then QM.ShowSocialLink(entry) end
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)
            table.insert(header.linkChips, 1, chip)   -- left to right
        end
    end

    -- ========== SEARCH ==========
    -- A box between the title and the links: a word, and the settings that
    -- carry it are listed - one click opens the tab and the card, and lights
    -- the setting for a moment (Thews: "a setting search, similar to WoW
    -- Options"). The index is built on the first use (QM:BuildSettingsIndex).
    do
        local box = CreateFrame("EditBox", nil, header)
        box:SetHeight(30)   -- 3.21.0: larger (24 before)
        box:SetPoint("LEFT", badge, "RIGHT", 14, 0)
        box:SetPoint("RIGHT", (header.linkChips and header.linkChips[1]) or closeBtn, "LEFT", -14, 0)
        box:SetAutoFocus(false)
        box:SetFont(QM:GetFont(), FONT_SIZES.title, "")
        box:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        box:SetTextInsets(30, 8, 0, 0)
        box:SetMaxLetters(60)
        if UI.IsAstral() then
            box.surface, box.outline = Rounded(box, 8, 1, 1, 1, 1, 0.18)
            box.surface:SetTexture(Icon("book_field"))
        else
            box.surface, box.outline = Rounded(box, 6, 1, 1, 1, 0.07, 0.12)
        end

        box.glass = box:CreateTexture(nil, "OVERLAY")
        box.glass:SetSize(15, 15)
        box.glass:SetPoint("LEFT", 9, 0)
        box.glass:SetTexture(Icon(classic and "folio_lens" or "search"))
        if classic then box.glass:SetSize(18, 18)
        else box.glass:SetVertexColor(0.6, 0.6, 0.65) end

        box.hint = box:CreateFontString(nil, "OVERLAY")
        box.hint:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        box.hint:SetPoint("LEFT", 30, 0)
        box.hint:SetPoint("RIGHT", -8, 0)
        box.hint:SetJustifyH("LEFT")
        box.hint:SetWordWrap(false)
        box.hint:SetText(L["SEARCH_SETTINGS"])
        box.hint:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])

        box:SetScript("OnTextChanged", function(self)
            self.hint:SetShown(self:GetText() == "")
            QM:ShowSettingsSearch(self:GetText())
        end)
        box:SetScript("OnEditFocusGained", function(self)
            if classic then UI.Pop(self.glass, 1.2) end
            self.outline:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.7)
            CloseAllMenus()
            QM:ShowSettingsSearch(self:GetText())
        end)
        box:SetScript("OnEditFocusLost", function(self)
            self.outline:SetColor(InkA(0.12))
            -- A click on a result comes a moment after the focus left
            if C_Timer and C_Timer.After then
                C_Timer.After(0.25, function()
                    local popup = SettingsFrame and SettingsFrame.searchPopup
                    if popup and not popup:IsMouseOver() and not self:HasFocus() then popup:Hide() end
                end)
            end
        end)
        box:SetScript("OnEscapePressed", function(self)
            self:SetText("")
            self:ClearFocus()
        end)
        box:SetScript("OnEnterPressed", function(self)
            local popup = SettingsFrame and SettingsFrame.searchPopup
            local first = popup and popup:IsShown() and popup.rows[1].item
            if first then QM:OpenSetting(first) end
        end)
        SettingsFrame.searchBox = box
        SettingsFrame:HookScript("OnHide", function()
            box:SetText("")
            box:ClearFocus()
            if SettingsFrame.searchPopup then SettingsFrame.searchPopup:Hide() end
        end)
        -- The search's index made ready in the background as soon as the window is
        -- open (a tab a frame, 2.44.0): the first letter typed finds at once
        SettingsFrame:HookScript("OnShow", function()
            if C_Timer and C_Timer.After then
                C_Timer.After(0.3, function()
                    if SettingsFrame and SettingsFrame:IsShown() then QM:PrepareSettingsIndex() end
                end)
            end
        end)
    end

    -- ========== SIDEBAR ==========
    local sidebar = CreateFrame("Frame", nil, SettingsFrame, "BackdropTemplate")
    sidebar:SetWidth(SIDEBAR_WIDTH)
    sidebar:SetPoint("TOPLEFT", classic and 10 or 4, -56)
    sidebar:SetPoint("BOTTOMLEFT", classic and 10 or 4, classic and 10 or 4)
    sidebar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
    sidebar:SetBackdropColor(COLORS.sidebarBg[1], COLORS.sidebarBg[2], COLORS.sidebarBg[3], UI.IsAstral() and 0.72 or 0)

    -- Right border
    local sidebarBorder = sidebar:CreateTexture(nil, "ARTWORK")
    sidebarBorder:SetWidth(1)
    sidebarBorder:SetPoint("TOPRIGHT", 0, 0)
    sidebarBorder:SetPoint("BOTTOMRIGHT", 0, 0)
    sidebarBorder:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.5)

    if classic then
        sidebarBorder:Hide()
        SettingsFrame.spine = UI.FolioSpine(sidebar, "RIGHT", 0, 7)
    end
    SettingsFrame.tabs = {}
    SettingsFrame.groupHeads = {}
    SettingsFrame.currentTab = "general"

    for i, tabData in ipairs(TABS) do
        -- The group's heading (placed by LayoutSidebar)
        if tabData.group then
            local head = sidebar:CreateFontString(nil, "OVERLAY")
            head:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
            head:SetTextColor(unpack(COLORS.textMuted))
            head:SetText(string.upper(L[tabData.group] or tabData.group))
            head:SetJustifyH("LEFT")
            SettingsFrame.groupHeads[tabData.id] = head
        end
        local tab = CreateFrame("Button", nil, sidebar, "BackdropTemplate")
        tab:SetSize(SIDEBAR_WIDTH - 8, TAB_HEIGHT)
        tab:SetPoint("TOPLEFT", 4, -4 - (i-1) * TAB_STEP)
        tab.surface = classic and UI.FolioBand(tab, "book_tab") or Rounded(tab, 6, 1, 1, 1, 0)
        TabBackground(tab, 0, 0, 0, 0)

        -- Indicator
        tab.indicator = tab:CreateTexture(nil, "ARTWORK")
        tab.indicator:SetSize(3, math.max(16, TAB_HEIGHT - 12))
        tab.indicator:SetPoint("LEFT", 0, 0)
        tab.indicator:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
        if classic then
            tab.indicator:SetTexture(Icon("book_ribbon"))
            tab.indicator:SetWidth(11)
        end
        tab.indicator:Hide()

        -- Icon
        tab.icon = tab:CreateTexture(nil, "ARTWORK")
        local glyph = TAB_GLYPHS[tabData.id] and Icon(TAB_GLYPHS[tabData.id])
        if classic then
            tab.icon:SetSize(22, 22)
            tab.icon:SetPoint("LEFT", 11, 0)
            tab.icon:SetTexture(Icon("folio_" .. tabData.id))
        elseif glyph then
            -- The icon set's symbol, tinted
            tab.icon:SetSize(16, 16)
            tab.icon:SetPoint("LEFT", 14, 0)
            tab.icon:SetTexture(glyph)
        else
            tab.icon:SetSize(22, 22)
            tab.icon:SetPoint("LEFT", 12, 0)
            tab.icon:SetTexture(tabData.icon)
            tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            tab.icon:SetDesaturated(true)
        end
        if classic then tab.icon:SetVertexColor(0.85, 0.85, 0.85) else tab.icon:SetVertexColor(unpack(COLORS.textMuted)) end

        -- Name
        tab.name = tab:CreateFontString(nil, "OVERLAY")
        tab.name:SetFont(QM:GetFont(), FONT_SIZES.title, "")
        tab.name:SetPoint("LEFT", tab.icon, "RIGHT", 8, 3)
        tab.name:SetText(L[tabData.nameKey])
        tab.name:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

        -- Desc
        tab.desc = tab:CreateFontString(nil, "OVERLAY")
        tab.desc:SetFont(QM:GetFont(), FONT_SIZES.tiny, "")
        tab.desc:SetPoint("TOPLEFT", tab.name, "BOTTOMLEFT", 0, -1)
        tab.desc:SetText(L[tabData.descKey])
        tab.desc:SetTextColor(unpack(COLORS.textMuted))
        tab.desc:SetWordWrap(false)
        tab.desc:SetPoint("RIGHT", tab, "RIGHT", -4, 0)
        tab.name:SetPoint("RIGHT", tab, "RIGHT", -4, 3)
        tab.name:SetWordWrap(false)
        tab.name:SetJustifyH("LEFT")
        tab.desc:SetJustifyH("LEFT")
        if TAB_HEIGHT < 36 then
            tab.desc:Hide()
            tab.name:SetPoint("LEFT", tab.icon, "RIGHT", 8, 0)
        end

        tab.id = tabData.id

        tab:SetScript("OnEnter", function(self)
            if (QM.SETTINGS_TAB_HOME[SettingsFrame.currentTab] or SettingsFrame.currentTab) ~= self.id then
                TabBackground(self, COLORS.sidebarHover[1], COLORS.sidebarHover[2], COLORS.sidebarHover[3], 1)
                self.icon:SetDesaturated(false)
                if UI.IsAstral() then UI.Pop(self.icon, 1.13) end
                if classic then self.icon:SetVertexColor(1, 1, 1) else self.icon:SetVertexColor(0.8, 0.8, 0.8) end
            end
        end)

        tab:SetScript("OnLeave", function(self)
            if (QM.SETTINGS_TAB_HOME[SettingsFrame.currentTab] or SettingsFrame.currentTab) ~= self.id then
                TabBackground(self, 0, 0, 0, 0)
                self.icon:SetDesaturated(not classic)
                if classic then self.icon:SetVertexColor(0.85, 0.85, 0.85) else self.icon:SetVertexColor(unpack(COLORS.textMuted)) end
            end
        end)

        tab:SetScript("OnClick", function(self)
            CloseAllMenus()
            QM:SelectTab(self.id)
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end)

        SettingsFrame.tabs[tabData.id] = tab
    end

    -- The entries share the sidebar's height: laid out again for any height
    function SettingsFrame:LayoutSidebar(height)
        if classic then
            local wide = self:GetWidth() >= 710
            icon:SetTexture(Icon(wide and "classic_crest" or "classic_seal"))
            icon:SetSize(wide and 72 or 36, 36)
        end
        local step = math.min(48, math.floor(((height or self:GetHeight() or 600) - 56 - 4 - 8 - GroupCount() * GROUP_HEAD) / #TABS))
        -- (2.89.0: 28 - fifteen tabs and four headings in the smallest window; one line each there)
        step = math.max(28, step)
        local tabHeight = step - 4
        local y = -4
        for _, tabData in ipairs(TABS) do
            local tab = self.tabs[tabData.id]
            local head = self.groupHeads and self.groupHeads[tabData.id]
            if head then
                head:ClearAllPoints()
                head:SetPoint("TOPLEFT", self.tabs.general and self.tabs.general:GetParent() or tab:GetParent(), "TOPLEFT", 14, y - 6)
                y = y - GROUP_HEAD
            end
            if tab then
                tab:SetHeight(tabHeight)
                tab:ClearAllPoints()
                tab:SetPoint("TOPLEFT", 4, y)
                y = y - step
                tab.indicator:SetHeight(classic and 13 or math.max(16, tabHeight - 12))
                tab.name:ClearAllPoints()
                tab.name:SetPoint("RIGHT", tab, "RIGHT", -4, 3)
                if tabHeight < 36 then
                    tab.desc:Hide()
                    tab.name:SetPoint("LEFT", tab.icon, "RIGHT", 8, 0)
                else
                    tab.desc:Show()
                    tab.name:SetPoint("LEFT", tab.icon, "RIGHT", 8, 3)
                end
            end
        end
    end

    -- ========== CONTENT ==========
    local contentArea = CreateFrame("Frame", nil, SettingsFrame, "BackdropTemplate")
    contentArea:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 1, 0)
    contentArea:SetPoint("BOTTOMRIGHT", -4, 4)
    contentArea:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8"})
    contentArea:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0)

    -- A plain ScrollFrame with the slim bar from Modules\UIKit.lua. The
    -- Blizzard template drew a lone arrow, a grey square and a mismatched
    -- icon here on WoW Forever, with no track in between.
    local scrollFrame = CreateFrame("ScrollFrame", nil, contentArea)
    scrollFrame:SetPoint("TOPLEFT", 6, -6)
    scrollFrame:SetPoint("BOTTOMRIGHT", -16, 6)
    SettingsFrame.scrollFrame = scrollFrame
    SettingsFrame.scrollBar = QM.UI.AttachScrollBar(scrollFrame,
        {width = 5, gap = 5, color = {COLORS.gold[1], COLORS.gold[2], COLORS.gold[3]}})
    -- An open menu would float away from its dropdown
    scrollFrame:HookScript("OnVerticalScroll", CloseAllMenus)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(CONTENT_WIDTH + 16, 900)
    scrollFrame:SetScrollChild(content)
    SettingsFrame.content = content
    SettingsFrame.contentArea = contentArea

    -- The sections of the tab, as a row of small buttons above the cards
    -- (shown only on a tab that has more than one; see SECTIONS)
    local bar = CreateFrame("Frame", nil, contentArea)
    bar:SetPoint("TOPLEFT", contentArea, "TOPLEFT", 6, -4)
    bar:SetPoint("TOPRIGHT", contentArea, "TOPRIGHT", -16, -4)
    bar:SetHeight(26)
    bar.chips = {}
    bar:Hide()
    SettingsFrame.sectionBar = bar
    SettingsFrame.sectionOf = {}

    -- ========== RESIZING ==========
    do
        local function Handle(point, width, height)
            local handle = CreateFrame("Button", nil, SettingsFrame)
            handle:SetSize(width, height)
            handle:SetFrameLevel(SettingsFrame:GetFrameLevel() + 30)
            handle.point = point
            handle:SetScript("OnMouseDown", function(self, button)
                if button == "LeftButton" then
                    CloseAllMenus()
                    SettingsFrame.sizing = true
                    SettingsFrame:StartSizing(self.point)
                end
            end)
            handle:SetScript("OnMouseUp", function() QM:EndSettingsResize() end)
            return handle
        end
        local grip = Handle("BOTTOMRIGHT", 18, 18)
        grip:SetPoint("BOTTOMRIGHT", -2, 2)
        grip.tex = grip:CreateTexture(nil, "OVERLAY")
        grip.tex:SetAllPoints()
        grip.tex:SetTexture(Icon("grip"))
        grip.tex:SetAlpha(0.55)
        grip:SetScript("OnEnter", function(self)
            self.tex:SetAlpha(1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(L["SETTINGS_RESIZE"], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        grip:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.55); GameTooltip:Hide() end)
        SettingsFrame.grip = grip
        local right = Handle("RIGHT", 4, 6)
        right:SetPoint("TOPRIGHT", SettingsFrame, "TOPRIGHT", 0, -60)
        right:SetPoint("BOTTOMRIGHT", SettingsFrame, "BOTTOMRIGHT", 0, 24)
        right:SetWidth(4)
        local bottom = Handle("BOTTOM", 6, 6)
        bottom:SetPoint("BOTTOMLEFT", SettingsFrame, "BOTTOMLEFT", 24, 0)
        bottom:SetPoint("BOTTOMRIGHT", SettingsFrame, "BOTTOMRIGHT", -24, 0)
        bottom:SetHeight(6)
        SettingsFrame.edges = {right, bottom}
    end

    -- What changes while the window is dragged larger or smaller: the
    -- sidebar's entries and the content's width. The cards are drawn again
    -- when the mouse is let go (EndSettingsResize).
    SettingsFrame:SetScript("OnSizeChanged", function(frame, width, height)
        if not (width and height) then return end
        CONTENT_WIDTH = CardWidthFor(width)
        if QM.OptionsUI then QM.OptionsUI.CONTENT_WIDTH = CONTENT_WIDTH end
        if frame.content then frame.content:SetWidth(CONTENT_WIDTH + 16) end
        if frame.LayoutSidebar then frame:LayoutSidebar(height) end
        if frame.scrollBar and frame.scrollBar.Refresh then frame.scrollBar:Refresh() end
    end)
    SettingsFrame:LayoutSidebar(PANEL_HEIGHT)

    self:SelectTab("general")

    -- 3.6.0: the look it is built in (QM:RebuildSettingsWindow)
    SettingsFrame.builtLook = LookNow()
    SettingsFrame:Hide()
    return SettingsFrame
end

-- 3.6.0: the look changed (the design): the window built anew in it - its colours are taken when
-- its parts are made - on the tab it was on, open if it was

function QM:RebuildSettingsWindow()
    if not SettingsFrame then return false end
    -- only when the look is another than the one it was built in (a refresh is no reason)
    if SettingsFrame.builtLook == LookNow() then return false end
    local shown, tab = SettingsFrame:IsShown(), SettingsFrame.currentTab
    local point = {SettingsFrame:GetPoint(1)}
    local width, height = SettingsFrame:GetWidth(), SettingsFrame:GetHeight()
    SettingsFrame:Hide()
    if CloseAllMenus then pcall(CloseAllMenus) end
    SettingsFrame = nil
    themedElements = {}
    self:CreateSettingsPanel()
    if not SettingsFrame then return false end
    SettingsFrame.builtLook = LookNow()
    if width and height and width > 0 and height > 0 then SettingsFrame:SetSize(width, height) end
    if point[1] then
        SettingsFrame:ClearAllPoints()
        SettingsFrame:SetPoint(point[1], UIParent, point[3] or point[1], point[4] or 0, point[5] or 0)
    end
    if tab then self:SelectTab(tab) end
    if shown then SettingsFrame:Show() end
    return true
end

-- Re-apply every string and font in the settings window after a language
-- change. The sidebar labels are written once when the window is built, so
-- without this the window keeps the language it was opened in and the setting
-- looks like it did nothing. The tab content is rebuilt by re-selecting it.
function QM:RefreshSettingsStrings()
    if not SettingsFrame then return end

    local font = QM:GetFont()
    for _, tabData in ipairs(TABS) do
        local tab = SettingsFrame.tabs and SettingsFrame.tabs[tabData.id]
        if tab then
            tab.name:SetFont(font, FONT_SIZES.title, "")
            tab.name:SetText(L[tabData.nameKey])
            tab.desc:SetFont(font, FONT_SIZES.tiny, "")
            tab.desc:SetText(L[tabData.descKey])
        end
    end

    if SettingsFrame:IsShown() then
        QM:SelectTab(SettingsFrame.currentTab or "general")
    end
end

-- ============================================================================
-- Reset one tab
-- ============================================================================
-- Which settings a tab owns. A name is a whole section of the profile, a
-- dotted name one setting in it. Not in here: the language, the positions
-- and sizes of the windows (QUICK_ACTIONS resets those), what the addon
-- learned and the history.
QM.TAB_RESET = {
    general  = {"lockFrames", "loginMessage", "minimapButton.hide", "nameplates", "gamepad", "map.gamepadSafe",
                "sounds", "tooltips"},
    appearance = {"theme", "skin", "font", "animations", "windowAlpha",
                "tracker.displayMode", "tracker.windowStyle", "tracker.stageLayout", "tracker.ornaments",
                "tracker.fitHeight", "tracker.alpha", "tracker.showBorder", "tracker.strata", "tracker.fontSize",
                "tracker.textShadow", "tracker.textOutline",
                "map.pinScale", "map.pinAlpha", "map.symbolStyle", "map.questColors", "map.markGlow", "map.markGlowMinimap",
                "map.markStyle", "dialogue"},
    tracker  = {"tracker", "xpTracker.showBar", "filter.showDungeon", "filter.showRaid",
                "filter.showGroup", "filter.showPvP", "filter.showGray"},
    guide    = {"guide", "discovery"},
    arrow    = {"arrow", "flightTimes.enabled", "flightTimes.show", "auto.advanceWaypoint",
                "auto.prioritizeTurnIn", "auto.waypoint"},
    map      = {"map", "coordinates", "townsfolk", "filter.levelMin", "filter.levelMax", "filter.levelOffset",
                "filter.levelStyle", "arrow.mapWaypoint", "rareAlert"},
    social   = {"partySync", "announce"},
    stats    = {"questTimer", "xpTracker", "restedXP", "levelTime", "levelSplits", "reputation.enabled",
                "reputation.showInTracker"},
    -- 2.89.0: what moved from Statistics to the Helpers tab, reset there
    helpers  = {"reminders", "talentPlan", "characters.enabled"},
    auto     = {"auto", "targeting"},
    journal  = {"hub.enabled", "achievements.enabled", "achievements.announce", "diary"},
    advanced = {"performance", "debug"},
}

-- 3.21.0: a tab of two parts resets what both parts did
do
    local merged = {}
    for home, parts in pairs(QM.SETTINGS_TAB_PARTS) do
        local list = {}
        for _, part in ipairs(parts) do
            for _, entry in ipairs(QM.TAB_RESET[part] or {}) do list[#list + 1] = entry end
        end
        merged[home] = list
    end
    for home, list in pairs(merged) do QM.TAB_RESET[home] = list end
end

-- Kept when a whole section is reset: where a window is and how big it is, and the
-- guide's pause (a state, not a setting)
local RESET_KEEP = {point = true, relPoint = true, x = true, y = true, width = true, height = true, paused = true}

-- The settings of a section that another tab shows (2.41.0: the look's, on
-- Appearance): kept when the section's own tab is reset
local function LookKeys(section)
    local keep = {}
    for _, entry in ipairs(QM.TAB_RESET.appearance) do
        local s, key = entry:match("^([^.]+)%.(.+)$")
        if s == section then keep[key] = true end
    end
    return keep
end

local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = CopyValue(v) end
    return copy
end

local function ResetEntry(profile, defaults, entry)
    local section, key = entry:match("^([^.]+)%.(.+)$")
    if section then
        if type(profile[section]) ~= "table" then profile[section] = {} end
        local d = defaults[section]
        profile[section][key] = CopyValue(type(d) == "table" and d[key] or nil)
        return
    end
    local d = defaults[entry]
    if type(d) ~= "table" then
        profile[entry] = CopyValue(d)
        return
    end
    local current = profile[entry]
    if current == d then return end   -- no database: the defaults themselves
    if type(current) ~= "table" then
        current = {}
        profile[entry] = current
    end
    local look = LookKeys(entry)
    for k in pairs(current) do
        if not (RESET_KEEP[k] or look[k]) then current[k] = nil end
    end
    for k, v in pairs(d) do
        if not (RESET_KEEP[k] or look[k]) then current[k] = CopyValue(v) end
    end
end

-- What draws from the settings, asked again after a reset (each one only if it exists)
local RESET_REFRESH = {"UpdateTracker", "UpdateTrackerVisibility", "ApplyTrackerStrata", "UpdateArrowSettings",
    "UpdateArrowVisibility", "ApplyArrowStrata", "UpdateMapPinSettings", "UpdateMapPins", "UpdateMinimapPins",
    "UpdateCoordinateVisibility", "UpdateMinimapButton", "UpdateLockIcon", "UpdateNameplateVisibility",
    "UpdateInfoBar"}

-- Sets the settings of one tab back to the defaults; returns false for a tab with none
function QM:ResetTabSettings(tabId)
    local list = QM.TAB_RESET[tabId]
    local profile = QM.db and QM.db.profile
    local defaults = QM.DEFAULTS and QM.DEFAULTS.profile
    if not (list and profile and defaults) then return false end
    for _, entry in ipairs(list) do ResetEntry(profile, defaults, entry) end

    -- A design keeps its own copy of some tracker and guide values
    local Design = QM.Design
    if Design and Design.Active and tabId == "appearance" then
        -- the look's: back to what the design starts with
        local id = Design:Active()
        local store = id and profile.designs and profile.designs[id]
        local seed = id and Design.LIST and Design.LIST[id] and Design.LIST[id].defaults
        if store and type(store.tracker) == "table" then
            for key in pairs(LookKeys("tracker")) do
                store.tracker[key] = seed and seed.tracker and seed.tracker[key] or nil
            end
        end
    elseif Design and Design.Active and Design.Seed and (tabId == "tracker" or tabId == "guide") then
        local id = Design:Active()
        local store = id and profile.designs and profile.designs[id]
        if store then
            store[tabId] = {}
            store.seeded = nil
            Design:Seed(id)
        end
    end

    local function Call(name, ...)
        local f = QM[name]
        if type(f) == "function" then pcall(f, QM, ...) end
    end
    if tabId == "appearance" then
        Call("ApplyTheme", profile.theme or "gold")
        Call("ApplySkin", profile.skin or QM.DEFAULT_SKIN)
        Call("SetFontChoice", profile.font or "auto")
    end
    for _, name in ipairs(RESET_REFRESH) do Call(name) end
    if tabId == "guide" and QM.Guide and QM.Guide.Refresh then pcall(QM.Guide.Refresh, QM.Guide) end
    if tabId == "stats" and QM.Splits and QM.Splits.Refresh then pcall(QM.Splits.Refresh, QM.Splits) end
    return true
end

local function TabName(tabId)
    for _, tab in ipairs(TABS) do
        if tab.id == tabId then return L[tab.nameKey] or tabId end
    end
    return tabId
end

-- The card at the foot of a tab: a button that asks, then resets that tab
local function AddTabReset(tabId, content)
    if not QM.TAB_RESET[tabId] then return end
    local cards = content.qmCards or {}
    local last = cards[#cards]
    local y = -8
    if last then
        local _, _, _, _, lastY = last:GetPoint(1)
        y = (lastY or -8) - last:GetHeight() - 10
    end
    -- Not a setting to search for: it is on every tab
    local saved = collecting
    collecting = nil
    local card
    card, y = CreateCard(content, y, L["RESET"], "Interface\\Icons\\Spell_Nature_Reincarnation", 4 + 36)
    CreateButton(card.content, -4, L["RESET_TAB"], function()
        StaticPopup_Show("QUESTMASTER_RESET_TAB_CONFIRM", string.format(L["RESET_TAB_CONFIRM"], TabName(tabId)), nil, tabId)
    end, L["RESET_TAB_DESC"])
    collecting = saved
    content:SetHeight(math.max(content:GetHeight() or 0, math.abs(y) + 20))
end

-- ============================================================================
-- Tab Selection
-- ============================================================================

-- The function that builds each tab (looked up when asked: Routes\Options.lua loads later)
local function TabBuilders(self)
    local builders = {
        general = self.CreateGeneralTab,
        appearance = self.CreateAppearanceTab,
        tracker = self.CreateTrackerTab,
        guide = self.CreateGuideTab,
        -- Defined in Modules\Routes\Options.lua, which loads after this file
        routes = self.CreateRoutesTab,
        arrow = self.CreateArrowTab,
        map = self.CreateMapTab,
        social = self.CreateSocialTab,
        stats = self.CreateStatsTab,
        helpers = self.CreateHelpersTab,
        voice = self.CreateVoiceTab,
        journal = self.CreateJournalTab,
        auto = self.CreateAutomationTab,
        advanced = self.CreateAdvancedTab,
        credits = self.CreateCreditsTab,
    }
    -- 3.21.0: a tab of two parts builds both into its page (the cards are stacked again after)
    local merged = {}
    for home, parts in pairs(QM.SETTINGS_TAB_PARTS) do
        local list = {}
        for _, part in ipairs(parts) do list[#list + 1] = builders[part] end
        merged[home] = function(owner, content)
            for _, build in ipairs(list) do build(owner, content) end
        end
    end
    for home, build in pairs(merged) do builders[home] = build end
    return builders
end

function QM:SelectTab(tabId)
    if not SettingsFrame then return end
    -- The dashboard's numbers are in the journal since 2.30.0 (the Journal tab
    -- opens its pages; the Statistics tab was theirs from 2.17.0)
    if tabId == "dashboard" then tabId = "journal" end
    -- 3.21.0: an old tab's name: the tab it is part of, at its section
    local home = QM.SETTINGS_TAB_HOME[tabId]
    if home and tabId ~= "credits" then
        if PART_SECTION[tabId] then SettingsFrame.sectionOf[home] = PART_SECTION[tabId] end
        tabId = home
    end
    local lit = QM.SETTINGS_TAB_HOME[tabId] or tabId

    local changed = SettingsFrame.currentTab ~= tabId
    SettingsFrame.currentTab = tabId

    -- 2.89.0: one column or two, for this tab at this width (cards are built at the column's width)
    do
        local columns, width = ColumnsFor(SettingsFrame:GetWidth() or 0, tabId)
        COLUMNS, CONTENT_WIDTH = columns, width
        if QM.OptionsUI then QM.OptionsUI.CONTENT_WIDTH = CONTENT_WIDTH end
        if SettingsFrame.content then
            SettingsFrame.content:SetWidth(columns * CONTENT_WIDTH + (columns - 1) * COLUMN_GAP + 16)
        end
    end

    for id, tab in pairs(SettingsFrame.tabs) do
        if id == lit then
            TabBackground(tab, COLORS.sidebarActive[1], COLORS.sidebarActive[2], COLORS.sidebarActive[3], 1)
            tab.icon:SetDesaturated(false)
            if UI.IsAstral() then tab.icon:SetVertexColor(1, 1, 1)
            else tab.icon:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3]) end
            tab.name:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            tab.desc:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
            tab.indicator:Show()
            if changed and UI.IsAstral() then
                UI.FadeIn(tab.name, 0.18, 5)
                UI.TrackerSpark(tab, tab.icon)
            end
        else
            if tab.trackerSpark then UI.TrackerSpark(tab, nil) end
            TabBackground(tab, 0, 0, 0, 0)
            tab.icon:SetDesaturated(not UI.IsAstral())
            if UI.IsAstral() then tab.icon:SetVertexColor(0.85, 0.85, 0.85)
            else tab.icon:SetVertexColor(unpack(COLORS.textMuted)) end
            tab.name:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
            tab.desc:SetTextColor(unpack(COLORS.textMuted))
            tab.indicator:Hide()
        end
    end

    local content = SettingsFrame.content
    for _, child in pairs({content:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    for _, region in pairs({content:GetRegions()}) do region:Hide(); region:SetParent(nil) end
    content.qmCards = {}
    -- The page is the same frame for every tab: the Credits tab stacks itself
    -- (content.qmStack) and must not go on doing so for the tab after it. It did
    -- until 2.69.0: every card of the tab opened after Credits lay on the next.
    content.qmStack = nil

    local tabFuncs = TabBuilders(self)
    if tabFuncs[tabId] then tabFuncs[tabId](self, content) end
    AddTabReset(tabId, content)
    -- The tab's sections: one at a time (a menu bar above the cards)
    QM:ApplySections(tabId, content)
    RelayoutCards(content)
    if UI.IsAstral() and changed then
        local n = 0
        for _, card in ipairs(content.qmCards) do
            if card:IsShown() then
                UI.FadeIn(card, 0.19, 6, n * 0.035)
                n = n + 1
                if n == 4 then break end
            end
        end
        if n == 0 then UI.FadeIn(content, 0.18, 6) end
    elseif not UI.IsAstral() then
        UI.FadeIn(content, 0.18, 8)
    end
    local keep = SettingsFrame.keepScroll
    SettingsFrame.keepScroll = nil
    SettingsFrame.scrollFrame:SetVerticalScroll(keep or 0)
    if SettingsFrame.scrollBar then SettingsFrame.scrollBar:Refresh() end
end

-- ============================================================================
-- Search
-- ============================================================================
-- Which tabs hold settings (the others are views of data)
local SEARCH_TABS = {"general", "appearance", "voice", "tracker", "guide", "auto", "map", "journal", "stats", "advanced"}

-- Every setting with the tab and card it is in, as the tabs build them. Built
-- again when the language changed.
-- 2.44.0: away from the window. Each tab's builder fills a hidden page of its
-- own while the window keeps showing what it showed; one tab at a time, a frame
-- apart, from the moment the window opens (QM:PrepareSettingsIndex). It was
-- built by opening every tab in the window in turn at the first letter typed:
-- the game stood still, and when one of them failed the index was never kept -
-- every letter built them all again, nothing was found, and the page could
-- stay empty. A tab that fails now is left out; the rest are kept.
local indexPage
local function IndexPage()
    if not indexPage then
        indexPage = CreateFrame("Frame", nil, UIParent)
        indexPage:Hide()
    end
    for _, child in pairs({indexPage:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    indexPage.qmCards = {}
    indexPage.qmStack = nil
    indexPage:SetWidth(CONTENT_WIDTH + 16)
    return indexPage
end

-- One tab into the index being built (state: {items, names, next})
local function IndexNextTab(self, state)
    local id = SEARCH_TABS[state.next]
    state.next = state.next + 1
    local frame = SettingsFrame
    local builder = id and TabBuilders(self)[id]
    if not (builder and frame and frame.tabs and frame.tabs[id]) then return end
    -- IndexSetting names the tab the window says it is on
    local shown = frame.currentTab
    frame.currentTab = id
    collecting = state.items
    local ok, err = pcall(builder, self, IndexPage())
    collecting = nil
    frame.currentTab = shown
    if not ok then state.failed[#state.failed + 1] = id .. ": " .. tostring(err) end
    state.names[id] = frame.tabs[id].name and frame.tabs[id].name:GetText() or id
end

-- Ready (for this language)?
function QM:SettingsIndexReady()
    local index = self.settingsIndex
    return index ~= nil and index.locale == self.activeLocale
end

-- Built a tab a frame, in the background; `done` is called once it is there
function QM:PrepareSettingsIndex(done)
    if not SettingsFrame then return end
    if self:SettingsIndexReady() then
        if done then done() end
        return
    end
    local state = self.indexBuild
    if not state or state.locale ~= self.activeLocale then
        state = {items = {}, names = {}, failed = {}, next = 1, locale = self.activeLocale, waiting = {}}
        self.indexBuild = state
    end
    if done then state.waiting[#state.waiting + 1] = done end
    if state.running then return end
    state.running = true
    local function Step()
        if self.indexBuild ~= state then return end
        if state.next <= #SEARCH_TABS then
            IndexNextTab(self, state)
            C_Timer.After(0, Step)
            return
        end
        state.running = false
        self:BuildSettingsIndex()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, Step) else state.running = false; self:BuildSettingsIndex() end
end

-- Each item belongs to one locale-specific index. Fold its fields only once.
local function SearchFields(item)
    local function pair(a, b)
        return UI.SearchText((a or "") .. " " .. (b or ""))
    end
    return {pair(item.label, item.labelEn), pair(item.card, item.cardEn),
            pair(item.tabName, item.tabNameEn), pair(item.desc, item.descEn)}
end

function QM:BuildSettingsIndex()
    if not SettingsFrame then return nil end
    if self:SettingsIndexReady() then return self.settingsIndex end

    -- what the background build has done so far is kept; the rest now
    local state = self.indexBuild
    if not state or state.locale ~= self.activeLocale then
        state = {items = {}, names = {}, failed = {}, next = 1, locale = self.activeLocale, waiting = {}}
    end
    self.indexBuild = nil
    while state.next <= #SEARCH_TABS do IndexNextTab(self, state) end
    local items, names = state.items, state.names

    -- In a language other than English the English words find a setting too
    -- (a guide, a forum post or a friend names it in English): the value
    -- the language table holds for a key -> the English text of that key
    -- (the first key, in name order, when two keys share a text)
    local english
    local code = self.activeLocale
    local active, base = self.locales and self.locales[code], self.locales and self.locales.enUS
    if code and code ~= "enUS" and active and base then
        local keyOf = {}
        for key, value in pairs(active) do
            if type(value) == "string" and base[key] and (keyOf[value] == nil or key < keyOf[value]) then
                keyOf[value] = key
            end
        end
        english = function(text)
            local key = text and keyOf[text]
            return key and base[key] or nil
        end
    end
    local tabKey = {}
    for _, tab in ipairs(TABS) do tabKey[tab.id] = tab.nameKey end
    for _, item in ipairs(items) do
        item.tabName = names[item.tab]
        if english then
            item.labelEn = english(item.label)
            item.descEn = english(item.desc)
            item.cardEn = english(item.card)
            item.tabNameEn = base[tabKey[item.tab]]
        end
        item.searchFields = SearchFields(item)
    end
    self.settingsIndex = {items = items, locale = self.activeLocale, failed = state.failed}
    -- A tab that could not be built is said once, with its error - something to report
    if #state.failed > 0 and print then
        print(L["MSG_PREFIX"] .. " " .. string.format(L["SEARCH_TAB_FAILED"], tostring(state.failed[1]):sub(1, 160)))
    end
    for _, done in ipairs(state.waiting or {}) do pcall(done) end
    return self.settingsIndex
end

-- The settings that carry every word of the query (in the label, the card,
-- the tab or the description), the best first.
function QM:SearchSettings(query)
    local tokens = {}
    for token in UI.SearchText(query):gmatch("%S+") do tokens[#tokens + 1] = token end
    if #tokens == 0 then return {} end
    local index = self:BuildSettingsIndex()
    if not index then return {} end

    local found = {}
    for order, item in ipairs(index.items) do
        local label, card, tab, desc = unpack(item.searchFields)
        local score = 0
        for _, token in ipairs(tokens) do
            local part = 0
            if label:find(token, 1, true) then part = part + 4 end
            if card:find(token, 1, true) then part = part + 2 end
            if tab:find(token, 1, true) then part = part + 1 end
            if desc:find(token, 1, true) then part = part + 1 end
            if part == 0 then score = nil break end
            score = score + part
        end
        if score then found[#found + 1] = {item = item, score = score, order = order} end
    end
    table.sort(found, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.item.label == b.item.label then return a.order < b.order end
        return (a.item.label or "") < (b.item.label or "")
    end)
    return found
end

local SEARCH_ROWS, SEARCH_ROW_HEIGHT = 9, 36

local function SearchPopup()
    local popup = SettingsFrame.searchPopup
    if popup then return popup end
    popup = CreateFrame("Frame", nil, SettingsFrame)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetWidth(400)
    popup:SetPoint("TOPRIGHT", SettingsFrame.searchBox, "BOTTOMRIGHT", 0, -3)
    popup:EnableMouse(true)
    popup.surface = Rounded(popup, 6, COLORS.bgDarkest[1], COLORS.bgDarkest[2], COLORS.bgDarkest[3], 0.99, 0.2)
    if UI.IsAstral() then
        popup.surface:SetTexture(Icon("book_case"))
        popup.surface:SetColor(1, 1, 1, 1)
    end
    popup.rows = {}
    for n = 1, SEARCH_ROWS do
        local row = CreateFrame("Button", nil, popup)
        row:SetHeight(SEARCH_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 4, -4 - (n - 1) * SEARCH_ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", -4, -4 - (n - 1) * SEARCH_ROW_HEIGHT)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0)
        if UI.IsAstral() then
            row.glyph = row:CreateTexture(nil, "ARTWORK")
            row.glyph:SetSize(22, 22)
            row.glyph:SetPoint("LEFT", 7, 0)
        end
        row.label = row:CreateFontString(nil, "OVERLAY")
        row.label:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        row.label:SetPoint("TOPLEFT", row.glyph and 36 or 8, -5)
        row.label:SetPoint("TOPRIGHT", -8, -5)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row.label:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        row.path = row:CreateFontString(nil, "OVERLAY")
        row.path:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        row.path:SetPoint("BOTTOMLEFT", row.glyph and 36 or 8, 5)
        row.path:SetPoint("BOTTOMRIGHT", -8, 5)
        row.path:SetJustifyH("LEFT")
        row.path:SetWordWrap(false)
        row.path:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])
        row:SetScript("OnEnter", function(self)
            if self.item then self.hl:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.16) end
        end)
        row:SetScript("OnLeave", function(self)
            self.hl:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0)
        end)
        row:SetScript("OnClick", function(self)
            if self.item then
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                QM:OpenSetting(self.item)
            end
        end)
        popup.rows[n] = row
    end
    local footer = CreateFrame("Frame", nil, popup)
    footer:SetHeight(26)
    footer:SetPoint("BOTTOMLEFT", 6, 4)
    footer:SetPoint("BOTTOMRIGHT", -6, 4)
    local count = footer:CreateFontString(nil, "OVERLAY")
    count:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    count:SetPoint("CENTER")
    local function Pager(side, label, step)
        local button = UI.PlainButton(footer)
        button:SetSize(42, 22)
        UI.ClassicAction(button)
        button:SetPoint(side)
        button:SetText(label)
        button:SetScript("OnClick", function() popup:Page(step) end)
        return button
    end
    local prev, nextPage = Pager("LEFT", "<", -1), Pager("RIGHT", ">", 1)
    function popup:Page(step)
        local total = #self.results
        local last = math.max(0, math.ceil(total / SEARCH_ROWS) - 1)
        self.page = math.max(0, math.min(last, self.page + step))
        local offset = self.page * SEARCH_ROWS
        local shown = math.min(total - offset, SEARCH_ROWS)
        for n, row in ipairs(self.rows) do
            local entry = self.results[offset + n]
            row.item = entry and entry.item
            if row.glyph then
                local id = row.item and row.item.tab or "general"
                row.glyph:SetTexture(Icon("folio_" .. (QM.SETTINGS_TAB_HOME[id] or id)) or Icon("folio_general"))
                row.glyph:SetShown(entry ~= nil)
            end
            row.hl:SetColorTexture(0, 0, 0, 0)
            if entry then
                local item = entry.item
                row.label:SetText(item.label)
                local path = item.tabName or ""
                if item.card then path = path .. "  /  " .. item.card end
                row.path:SetText(path)
            elseif n == 1 then
                row.label:SetText(self.message)
                row.path:SetText("")
            end
            row:SetShown(n <= math.max(1, shown))
        end
        footer:SetShown(last > 0)
        if last > 0 then
            count:SetTextColor(unpack(COLORS.gold))
            count:SetText(string.format("%d - %d  /  %d", offset + 1, offset + shown, total))
            prev:SetEnabled(self.page > 0)
            nextPage:SetEnabled(self.page < last)
        end
        -- Keep the navigation buttons still on a partial final page.
        local height = last > 0 and SEARCH_ROWS or math.max(1, shown)
        self:SetHeight(8 + height * SEARCH_ROW_HEIGHT + (last > 0 and 26 or 0))
        self:Show()
    end
    popup:EnableMouseWheel(true)
    popup:SetScript("OnMouseWheel", function(self, delta) self:Page(delta > 0 and -1 or 1) end)
    popup:SetScript("OnLeave", function(self)
        if not SettingsFrame.searchBox:HasFocus() and not self:IsMouseOver() then self:Hide() end
    end)
    popup:Hide()
    SettingsFrame.searchPopup = popup
    return popup
end

-- The list under the box for what was typed
function QM:ShowSettingsSearch(query)
    if not (SettingsFrame and SettingsFrame.searchBox) then return end
    local text = (tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if text == "" then
        if SettingsFrame.searchPopup then SettingsFrame.searchPopup:Hide() end
        return
    end
    local popup = SearchPopup()
    popup.page = 0
    if not self:SettingsIndexReady() and C_Timer and C_Timer.After then
        popup.results, popup.message = {}, L["SEARCH_INDEXING"]
        popup:Page(0)
        if popup.waiting and popup.waiting == self.indexBuild then return end
        self:PrepareSettingsIndex(function()
            popup.waiting = nil
            local box = SettingsFrame and SettingsFrame.searchBox
            if box and box:HasFocus() then QM:ShowSettingsSearch(box:GetText()) end
        end)
        popup.waiting = self.indexBuild
        return
    end
    popup.results, popup.message = self:SearchSettings(text), L["SEARCH_NO_RESULT"]
    popup:Page(0)
end

-- Go to a setting: its tab, its card (unfolded, in its section) at the top
-- of the list, and a gold wash over the setting for a moment.
function QM:OpenSetting(item)
    if not (SettingsFrame and item and item.tab) then return end
    local frame = SettingsFrame
    if frame.searchPopup then frame.searchPopup:Hide() end
    if frame.searchBox then frame.searchBox:ClearFocus() end
    frame.keepScroll = nil
    self:SelectTab(item.tab)

    local content = frame.content
    local target
    for _, card in ipairs(content.qmCards or {}) do
        if card.title == item.card then target = card break end
    end
    if not target then return end

    if target.folded and target.SetFolded then target:SetFolded(false, true) end
    local sections = QM.SETTINGS_SECTIONS[item.tab]
    if sections and target.section then
        frame.sectionOf[item.tab] = target.section
        QM:ApplySections(item.tab, content)
    end
    RelayoutCards(content)
    local _, _, _, _, y = target:GetPoint(1)
    frame.scrollFrame:SetVerticalScroll(math.max(0, -(y or 0) - 6))
    if frame.scrollBar and frame.scrollBar.Refresh then frame.scrollBar:Refresh() end

    -- The setting itself: the row whose words are the label
    local function Words(widget)
        for _, region in ipairs({widget:GetRegions()}) do
            if region.GetText and region:GetText() == item.label then return true end
        end
        return false
    end
    for _, row in ipairs({target.content:GetChildren()}) do
        if Words(row) then
            local wash = row:CreateTexture(nil, "BACKGROUND", nil, -3)
            wash:SetPoint("TOPLEFT", -6, 4)
            wash:SetPoint("BOTTOMRIGHT", 6, -4)
            wash:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.25)
            if C_Timer and C_Timer.After then C_Timer.After(2.5, function() wash:Hide() end) end
            break
        end
    end
end

-- ============================================================================
-- Sections
-- ============================================================================
-- A tab with many cards is split into sections, shown one at a time through
-- a row of buttons above the cards. A card belongs to the section that lists
-- its title's locale key; one that no section names stays with the first, so
-- no card can go missing. Folding and sections only choose what is shown:
-- every card is still built, with every setting in it.
-- 2.30.0: every card is named (one that no section named fell into the first
-- one: the map's quest giver kinds sat under Coordinates), and the long tabs
-- without sections have theirs.
QM.SETTINGS_SECTIONS = {
    general = {
        {id = "basics", name = "SEC_BASICS", cards = {"SIMPLE_MODE", "MAIN_SETTINGS", "QUICK_ACTIONS", "INTRO_NEWS"}},
        {id = "hints",  name = "SEC_HINTS",  cards = {"SOUNDS", "TOOLTIPS", "NAMEPLATES"}},
        {id = "pad",    name = "SEC_CONTROLLER", cards = {"PAD_CARD", "RESET"}},
    },
    appearance = {
        {id = "design",  name = "SEC_LOOK",            cards = {"DESIGN_TITLE", "THEME"}},
        {id = "tracker", name = "TAB_TRACKER",         cards = {"TRACKER_APPEARANCE", "TRACKER_TEXT_CARD"}},
        {id = "map",     name = "TAB_MAP",             cards = {"MAP_LOOK_CARD"}},
        {id = "dialogue", name = "DIALOGUE_CARD",      cards = {"DIALOGUE_CARD"}},
        {id = "window",  name = "SEC_SETTINGS_WINDOW", cards = {"SETTINGS_WINDOW_CARD", "RESET"}},
    },
    tracker = {
        {id = "window", name = "SEC_WINDOW",  cards = {"QUEST_TRACKER"}},
        {id = "quests", name = "SEC_QUESTS",  cards = {"TRACKER_EACH_QUEST", "TRACKER_PROGRESS_CARD"}},
        {id = "list",   name = "SEC_LIST",    cards = {"TRACKER_FOLDING", "TRACKER_ORDER", "QUEST_FILTERS"}},
        {id = "info",   name = "SEC_INFOBAR", cards = {"INFO_BAR"}},
        {id = "extras", name = "SEC_EXTRAS",  cards = {"TRACKER_CLICKS", "TRACKER_EXTRAS", "RESET"}},
    },
    guide = {
        {id = "guide",   name = "SEC_GUIDE",   cards = {"GUIDE_TITLE", "GUIDE_FILTER_TITLE", "GUIDE_SKIPPED"}},
        {id = "learned", name = "SEC_LEARNED", cards = {"DISCOVERY_TITLE", "RESET"}},
    },
    auto = {
        {id = "quests",  name = "SEC_AUTO_QUESTS", cards = {"QUEST_AUTOMATION"}},
        {id = "npcs",    name = "SEC_AUTO_NPCS",   cards = {"NPC_AUTOMATION", "RESTOCK", "TARGETING", "RESET"}},
    },
    -- 3.21.0: the map and the arrow in one tab
    map = {
        {id = "arrow",     name = "SEC_ARROW",     cards = {"NAVIGATION_ARROW", "DISPLAY", "TARGET_LINE", "WAYPOINT_AUTO", "FLIGHT_TIMES", "WORLD_MARKER"}},
        {id = "marks",     name = "SEC_WORLDMAP",  cards = {"WORLD_MAP", "MAP_QUEST_MARKS", "MAP_CREATURES_CARD", "RARE_ALERT", "MAP_GROUP_TOMTOM"}},
        {id = "givers",    name = "SEC_GIVERS",    cards = {"MAP_GIVERS_CARD", "MAP_GIVER_KINDS"}},
        {id = "townsfolk", name = "SEC_TOWNSFOLK", cards = {"TOWNSFOLK", "TOWN_PROFESSION"}},
        {id = "minimap",   name = "SEC_MAP_MORE",  cards = {"MINIMAP_PINS", "COORDINATES", "QUEST_SEARCH", "MANUAL_WAYPOINT", "RESET"}},
    },
    -- 3.21.0: the statistics and the helpers in one tab
    stats = {
        {id = "tracking",  name = "SEC_TRACKING",       cards = {"QUEST_TIMER", "XP_PER_HOUR", "RESTED_XP", "LEVEL_TIME", "REPUTATION"}},
        {id = "stats",     name = "SEC_HISTORY",        cards = {"SPLITS_TITLE", "QUEST_STATISTICS"}},
        {id = "reminders", name = "SEC_HELP_REMINDERS", cards = {"REMINDERS"}},
        {id = "mentor",    name = "SEC_HELP_MENTOR",    cards = {"MENTOR_TITLE", "TALENT_PLAN", "GEAR_TITLE"}},
        {id = "account",   name = "SEC_HELP_ACCOUNT",   cards = {"INSTANCE_TITLE", "CHARS_TITLE", "RESET"}},
    },
    -- 3.21.0: the journal and the group in one tab
    journal = {
        {id = "journal",  name = "TAB_JOURNAL",   cards = {"JOURNAL_STATS_CARD", "HUB_CARD", "DIARY_CARD", "ACH_CARD"}},
        {id = "overview", name = "DASH_OVERVIEW", cards = {"DASH_OVERVIEW", "DASH_TOP_ZONES", "DASH_ZONES", "DASH_HISTORY"}},
        {id = "party",    name = "SEC_PARTY",     cards = {"PARTY_SYNC", "SOCIAL_REQUESTS"}},
        {id = "announce", name = "SEC_ANNOUNCE",  cards = {"QUEST_ANNOUNCEMENTS", "LEVEL_UP_ANNOUNCEMENTS", "RESET"}},
    },
    advanced = {
        {id = "system",   name = "SEC_SYSTEM",    cards = {"SUPPORT_TITLE", "JOURNEY_TITLE", "PERFORMANCE", "VERSION_CHECK", "CHECKS", "TAB_CREDITS"}},
        {id = "profiles", name = "SEC_PROFILES",  cards = {"PROFILES", "SETTINGS_TRANSFER"}},
        {id = "dev",      name = "SEC_DEVELOPER", cards = {"TT_IDS", "DEBUG_TOOLS", "MACRO_COMMANDS", "RESET"}},
    },
}

-- 3.21.0 (the author: "the most important first"): each tab opens at "Essentials" - the cards
-- most players come for, from whatever section they are in; the sections hold all the rest.
-- 3.22.0 (the author: "Essentials and Look are almost the same"): only on the two long tabs where
-- it gathers three cards from different sections. Everywhere else the first section already
-- begins with those cards, and a chip showing nearly the same page was one too many - those
-- tabs open at their first section again.
QM.SETTINGS_MAIN = {
    map        = {"NAVIGATION_ARROW", "MAP_QUEST_MARKS", "TOWNSFOLK"},
    stats      = {"QUEST_TIMER", "XP_PER_HOUR", "REMINDERS"},
}
local function IsMainCard(tabId, card)
    for _, key in ipairs(QM.SETTINGS_MAIN[tabId] or {}) do
        if L[key] and L[key] == card.title then return true end
    end
    return false
end
QM.SettingsIsMainCard = IsMainCard

-- Which section a card is in, by its (localized) title
local function SectionOfCard(sections, card)
    for _, section in ipairs(sections) do
        for _, key in ipairs(section.cards) do
            if L[key] and L[key] == card.title then return section.id end
        end
    end
    return sections[1].id
end

function QM:ApplySections(tabId, content)
    local frame = SettingsFrame
    if not frame then return end
    local bar = frame.sectionBar
    local sections = QM.SETTINGS_SECTIONS[tabId]
    local cards = content.qmCards or {}
    -- A tab with one section, or none: all its cards, no bar
    local function Place(withBar)
        local top = withBar and -36 or -6
        frame.scrollFrame:ClearAllPoints()
        frame.scrollFrame:SetPoint("TOPLEFT", frame.contentArea, "TOPLEFT", 6, top)
        frame.scrollFrame:SetPoint("BOTTOMRIGHT", frame.contentArea, "BOTTOMRIGHT", -16, 6)
    end
    if not sections or #sections < 2 or #cards == 0 then
        if bar then bar:Hide() end
        Place(false)
        return
    end
    Place(true)

    -- A card its tab left hidden on purpose stays hidden
    for _, card in ipairs(cards) do
        if card.builderHidden == nil then card.builderHidden = (card.IsShown and not card:IsShown()) and true or false end
    end

    -- The sections that have a card (a conditional card may be missing)
    local present, byId = {}, {}
    for _, card in ipairs(cards) do
        card.section = SectionOfCard(sections, card)
        byId[card.section] = (byId[card.section] or 0) + 1
    end
    for _, section in ipairs(sections) do
        if byId[section.id] then present[#present + 1] = section end
    end
    -- 3.21.0: the essentials first, where the tab has them
    local hasMain = false
    for _, card in ipairs(cards) do
        if not card.builderHidden and IsMainCard(tabId, card) then hasMain = true end
    end
    if hasMain and #present >= 2 then table.insert(present, 1, {id = "main", name = "SEC_MAIN"}) end
    if #present < 2 then
        bar:Hide()
        Place(false)
        for _, card in ipairs(cards) do card:SetShown(not card.builderHidden) end
        return
    end
    local current = frame.sectionOf[tabId]
    local valid = false
    for _, section in ipairs(present) do if section.id == current then valid = true end end
    if not valid then current = present[1].id; frame.sectionOf[tabId] = current end

    -- The buttons
    bar:Show()
    for _, chip in ipairs(bar.chips) do chip:Hide() end
    local x = 0
    for n, section in ipairs(present) do
        local chip = bar.chips[n]
        if not chip then
            chip = CreateFrame("Button", nil, bar)
            chip.pill = PillIn(chip, 20, "BACKGROUND")
            chip.text = chip:CreateFontString(nil, "OVERLAY")
            chip.text:SetFont(QM:GetFont(), FONT_SIZES.small, "")
            chip.text:SetPoint("CENTER")
            chip:SetScript("OnClick", function(self)
                CloseAllMenus()
                local changed = frame.sectionOf[frame.currentTab] ~= self.section
                frame.sectionOf[frame.currentTab] = self.section
                QM:ApplySections(frame.currentTab, frame.content)
                RelayoutCards(frame.content)
                if changed and UI.IsAstral() then UI.FadeIn(frame.content, 0.15, 5) end
                frame.scrollFrame:SetVerticalScroll(0)
                if frame.scrollBar then frame.scrollBar:Refresh() end
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)
            chip:SetScript("OnEnter", function(self)
                if self.section ~= frame.sectionOf[frame.currentTab] then
                    if UI.IsAstral() then self.pill:SetColor(1, 1, 1, 1) else self.pill:SetColor(InkA(0.14)) end
                end
            end)
            chip:SetScript("OnLeave", function(self)
                if self.section ~= frame.sectionOf[frame.currentTab] then
                    if UI.IsAstral() then self.pill:SetColor(1, 1, 1, 0.78) else self.pill:SetColor(InkA(0.07)) end
                end
            end)
            bar.chips[n] = chip
        end
        chip.section = section.id
        chip.text:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        chip.text:SetWidth(0)
        chip.text:SetText(L[section.name] or section.name)
        chip.natural = math.ceil(chip.text:GetStringWidth() or 40)
        if UI.IsAstral() then
            local active = section.id == current
            chip.pill:SetTexture(Icon(active and "book_tab" or "track_chapter"))
            chip.pill:SetColor(1, 1, 1, active and 1 or 0.78)
            chip.text:SetTextColor(1, 0.86, active and 0.35 or 0.64)
        elseif section.id == current then
            chip.pill:SetColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.9)
            chip.text:SetTextColor(0.08, 0.07, 0.04)
        else
            chip.pill:SetColor(InkA(0.07))
            chip.text:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])
        end
        chip:Show()
    end

    -- Side by side. Five sections in a long language (French, Russian) were wider
    -- than the bar (2.40.0): less padding first, then equal parts, the words cut short
    local count = #present
    local room = bar:GetWidth() or 0
    if room <= 0 then room = CONTENT_WIDTH end
    local words = 0
    for n = 1, count do words = words + bar.chips[n].natural end
    local pad, gap = 24, 6
    if words + count * pad + (count - 1) * gap > room then
        gap = 4
        pad = math.max(10, math.floor((room - words - (count - 1) * gap) / count))
    end
    local equal = (words + count * pad + (count - 1) * gap > room)
        and math.floor((room - (count - 1) * gap) / count) or nil
    x = 0
    for n = 1, count do
        local chip = bar.chips[n]
        local width = equal or (chip.natural + pad)
        chip.text:SetWidth(equal and (equal - 8) or 0)
        chip.text:SetWordWrap(false)
        chip:SetSize(width, 22)
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + width + gap
    end

    -- The cards of the section (the essentials: the main cards, whichever section is theirs)
    for _, card in ipairs(cards) do
        local wanted = (current == "main") and IsMainCard(tabId, card) or card.section == current
        card:SetShown(wanted and not card.builderHidden)
    end
end

-- The mouse was let go after dragging the window's size: remembered, the
-- cards drawn again at the new width, the place in the list kept
function QM:EndSettingsResize()
    local frame = SettingsFrame
    if not frame or not frame.sizing then return end
    frame.sizing = false
    frame:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(frame) end
    local width, height = frame:GetWidth(), frame:GetHeight()
    if QM.db and QM.db.global then
        QM.db.global.settingsWindow = {width = math.floor(width + 0.5), height = math.floor(height + 0.5)}
    end
    CONTENT_WIDTH = CardWidthFor(width)
    if QM.OptionsUI then QM.OptionsUI.CONTENT_WIDTH = CONTENT_WIDTH end
    frame.keepScroll = frame.scrollFrame:GetVerticalScroll()
    QM:SelectTab(frame.currentTab or "general")
end

-- ============================================================================
-- Tab Content Functions
-- ============================================================================

-- The languages for a dropdown. Each entry is shown in a font that can render
-- its own script; if the client has no such font, the Latin name stands in so
-- the list stays readable instead of showing boxes.
local function LanguageOptions()
    local languageOptions = {}
    for _, entry in ipairs(QM.SUPPORTED_LOCALES or {}) do
        local label, font = entry.label, nil
        if QM.LOCALE_FONTS and QM.LOCALE_FONTS[entry.code] then
            if QM.CanDisplayLocale and QM:CanDisplayLocale(entry.code) then
                font = QM:GetFontForLocale(entry.code)
            else
                label = entry.latin or entry.label
            end
        end
        table.insert(languageOptions, {value = entry.code, text = label, font = font})
    end
    return languageOptions
end

-- ============================================================================
-- Settings export and import (Modules\SettingsTransfer.lua)
-- ============================================================================
-- One window for both. Export fills it and selects everything; import starts
-- empty, checks what was pasted and says what applying it would do, and only
-- then offers to apply (which reloads the interface).

-- The link box: the address, selected, ready for Ctrl+C
local LinkWindow

function QM.ShowSocialLink(entry)
    if type(entry) ~= "table" or type(entry.url) ~= "string" or entry.url == "" then return end
    if LinkWindow and LinkWindow.builtLook ~= LookNow() then LinkWindow:Hide(); LinkWindow = nil end
    if not LinkWindow then
        local frame = CreateFrame("Frame", "QuestMasterLinkWindow", UIParent, "BackdropTemplate")
        frame:SetSize(460, 140)
        frame:SetPoint("CENTER", 0, 80)
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        frame:SetBackdrop(QM:GetBackdrop("panel"))
        frame:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0.98)
        frame:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        if UI.IsAstral() then frame.panel = UI.NineSlice(frame, Icon("book_case"), 12, nil, nil, "BORDER", 1) end
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:SetClampedToScreen(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        frame:Hide()

        frame.title = frame:CreateFontString(nil, "OVERLAY")
        frame.title:SetFont(QM:GetHeaderFont(), FONT_SIZES.title, "")
        frame.title:SetPoint("TOPLEFT", 16, -14)
        frame.title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

        frame.edit = QM.UI.InputBox(frame, "book_field")
        frame.edit:SetSize(410, 24)
        frame.edit:SetPoint("TOPLEFT", 22, -44)
        frame.edit:SetAutoFocus(false)
        frame.edit:SetFont(QM:GetFont(), 12, "")
        frame.edit:SetMaxLetters(0)
        -- The address stays what it is: typing in the box puts it back
        frame.edit:SetScript("OnTextChanged", function(self, byUser)
            if byUser and frame.url then
                self:SetText(frame.url)
                self:HighlightText()
            end
        end)
        frame.edit:SetScript("OnEscapePressed", function() frame:Hide() end)
        frame.edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        -- Copied: done
        frame.edit:SetScript("OnKeyUp", function(_, key)
            if key == "C" and IsControlKeyDown and IsControlKeyDown() then frame:Hide() end
        end)

        frame.hint = frame:CreateFontString(nil, "OVERLAY")
        frame.hint:SetFont(QM:GetFont(), FONT_SIZES.small, "")
        frame.hint:SetPoint("TOPLEFT", frame.edit, "BOTTOMLEFT", -4, -8)
        frame.hint:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
        frame.hint:SetJustifyH("LEFT")
        frame.hint:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

        frame.close = CreateFrame("Button", nil, frame, "BackdropTemplate")
        frame.close:SetSize(110, 24)
        frame.close:SetPoint("BOTTOMRIGHT", -16, 12)
        frame.close:SetBackdrop(QM:GetBackdrop("card"))
        frame.close:SetBackdropColor(COLORS.bgLight[1], COLORS.bgLight[2], COLORS.bgLight[3], 1)
        frame.close:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        frame.close.text = frame.close:CreateFontString(nil, "OVERLAY")
        frame.close.text:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
        frame.close.text:SetPoint("CENTER")
        frame.close.text:SetText(L["CLOSE"])
        frame.close.text:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        frame.close:SetScript("OnClick", function() frame:Hide() end)
        UI.ClassicAction(frame.close, frame.close.text)
        -- Wider for a long address (2.30.0)
        if QM.UI and QM.UI.MakeResizable then
            local function Lay(f, w) frame.edit:SetWidth(math.max(200, (w or 460) - 50)) end
            QM.UI.MakeResizable(frame, {key = "linkWindow", minW = 460, minH = 140, maxH = 260, onSize = Lay})
            Lay(frame, frame:GetWidth())
        end
        frame.builtLook = LookNow()
        LinkWindow = frame
    end
    LinkWindow.url = entry.url
    LinkWindow.title:SetText(L[entry.label] or entry.label or "")
    LinkWindow.hint:SetText(L["SOCIAL_LINK_HINT"])
    LinkWindow.edit:SetText(entry.url)
    LinkWindow:Show()
    LinkWindow.edit:SetFocus()
    LinkWindow.edit:HighlightText()
end

local SettingsWindow

local function BuildSettingsWindow()
    if SettingsWindow and SettingsWindow.builtLook == LookNow() then return SettingsWindow end
    if SettingsWindow then SettingsWindow:Hide() end
    local frame = CreateFrame("Frame", "QuestMasterSettingsTransfer", UIParent, "BackdropTemplate")
    frame:SetSize(560, 400)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop(QM:GetBackdrop("panel"))
    frame:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0.98)
    frame:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    if UI.IsAstral() then frame.panel = UI.NineSlice(frame, Icon("book_case"), 12, nil, nil, "BORDER", 1) end
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(QM:GetHeaderFont(), FONT_SIZES.title, "")
    frame.title:SetPoint("TOPLEFT", 14, -12)
    frame.title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    frame.hint = frame:CreateFontString(nil, "OVERLAY")
    frame.hint:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    frame.hint:SetPoint("TOPLEFT", 14, -34)
    frame.hint:SetPoint("TOPRIGHT", -14, -34)
    frame.hint:SetJustifyH("LEFT")
    frame.hint:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    -- A plain ScrollFrame with the slim bar of Modules\UIKit.lua, like the
    -- settings window itself (the Blizzard template draws badly on Forever)
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 14, -64)
    scroll:SetPoint("TOPRIGHT", -26, -64)
    scroll:SetHeight(210)
    if UI.IsAstral() then
        scroll.field = UI.NineSlice(scroll, Icon("book_field"), 8)
    end
    if QM.UI and QM.UI.AttachScrollBar then
        QM.UI.AttachScrollBar(scroll, {width = 5, gap = 5, color = {COLORS.gold[1], COLORS.gold[2], COLORS.gold[3]}})
    end

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    if UI.IsAstral() then edit:SetTextInsets(8, 8, 6, 6); edit:SetTextColor(1, 0.93, 0.76) end
    edit:SetAutoFocus(false)
    edit:SetFont(QM:GetFont(), 12, "")
    edit:SetWidth(500)
    edit:SetMaxLetters(0)
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    scroll:SetScrollChild(edit)
    frame.edit = edit

    frame.status = frame:CreateFontString(nil, "OVERLAY")
    frame.status:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    frame.status:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 2, -10)
    frame.status:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    frame.status:SetJustifyH("LEFT")
    frame.status:SetJustifyV("TOP")
    frame.status:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])

    local function Button(label, x, onClick)
        local button = CreateFrame("Button", nil, frame, "BackdropTemplate")
        button:SetSize(150, 24)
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
        UI.ClassicAction(button, button.text)
        return button
    end

    frame.checkButton = Button(L["SETTINGS_CHECK"], 14, function()
        local report = QM.SettingsTransfer.Inspect(frame.edit:GetText())
        frame.report = report
        if not report.ok then
            frame.status:SetText("|cFFF25959" .. string.format(L["SETTINGS_IMPORT_BAD"], tostring(report.error)) .. "|r")
            frame.applyButton:Hide()
            return
        end
        local text = string.format(L["SETTINGS_IMPORT_OK"], #report.accepted, tostring(report.version))
        if #report.rejected > 0 then
            text = text .. "\n|cFFFFAA00" .. string.format(L["SETTINGS_IMPORT_SKIPPED"], #report.rejected) .. "|r"
        end
        frame.status:SetText(text)
        if #report.accepted > 0 then frame.applyButton:Show() else frame.applyButton:Hide() end
    end)
    frame.applyButton = Button(L["SETTINGS_APPLY"], 174, function()
        -- 2.85.0: another text to paste (QM.ShowPasteText): its own taker says what came of it
        if frame.paste then
            local ok, message = frame.paste(frame.edit:GetText())
            frame.status:SetText(ok and tostring(message or "") or ("|cFFF25959" .. tostring(message or "") .. "|r"))
            if ok then frame.applyButton:Hide() end
            return
        end
        local applied = QM.SettingsTransfer.Apply(frame.report)
        frame.status:SetText(string.format(L["SETTINGS_IMPORTED"], applied))
        frame.applyButton:Hide()
        -- 2.79.3: shown at once, the reload asked for by itself (the game refused it in this click)
        if applied > 0 then
            if QM.RefreshConfigNow then pcall(QM.RefreshConfigNow, QM) end
            if QM.AskReload then QM:AskReload("SETTINGS_RELOAD_ASK") else ReloadUI() end
        end
    end)
    frame.closeButton = Button(L["CLOSE"], 396, function() frame:Hide() end)

    -- Bigger or smaller: the text box grows with the window (2.30.0)
    local function Lay(f, w, h)
        w, h = w or 560, h or 400
        edit:SetWidth(math.max(200, w - 60))
        scroll:SetHeight(math.max(120, h - 190))
    end
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(frame, {key = "settingsTransfer", minW = 560, minH = 400, onSize = Lay})
        Lay(frame, frame:GetWidth(), frame:GetHeight())
    end

    frame.builtLook = LookNow()
    SettingsWindow = frame
    return frame
end

local function ShowSettingsExport()
    local frame = BuildSettingsWindow()
    local text, count = QM.SettingsTransfer.Export()
    frame.title:SetText(L["SETTINGS_EXPORT"])
    frame.hint:SetText(L["SETTINGS_EXPORT_HINT"])
    frame.edit:SetText(text or "")
    frame.status:SetText(string.format(L["SETTINGS_EXPORTED"], count or 0))
    frame.checkButton:Hide()
    frame.applyButton:Hide()
    frame.report, frame.paste = nil, nil
    frame:Show()
    frame.edit:SetFocus()
    frame.edit:HighlightText()
end

local function ShowSettingsImport()
    local frame = BuildSettingsWindow()
    frame.title:SetText(L["SETTINGS_IMPORT"])
    frame.hint:SetText(L["SETTINGS_IMPORT_HINT"])
    frame.edit:SetText("")
    frame.status:SetText("")
    frame.checkButton:Show()
    frame.applyButton:Hide()
    frame.report, frame.paste = nil, nil
    frame:Show()
    frame.edit:SetFocus()
end

QM.ShowSettingsExport = ShowSettingsExport
QM.ShowSettingsImport = ShowSettingsImport

-- Any text in the same window: selected, to copy with Ctrl+C (2.67.0)
function QM.ShowCopyText(titleKey, text, count)
    local frame = BuildSettingsWindow()
    frame.title:SetText(L[titleKey] or tostring(titleKey))
    frame.hint:SetText(L["GUIDE_NOT_HERE_REPORT_HINT"])
    frame.edit:SetText(text ~= "" and text or L["REPORT_EMPTY"])
    frame.status:SetText(string.format(L["REPORT_LINES"], count or 0))
    frame.checkButton:Hide()
    frame.applyButton:Hide()
    frame.report, frame.paste = nil, nil
    frame:Show()
    frame.edit:SetFocus()
    frame.edit:HighlightText()
end

-- 2.85.0: a text to paste in the same window; taker(text) -> ok, what to say (the talent plan)
function QM.ShowPasteText(titleKey, hintKey, taker)
    local frame = BuildSettingsWindow()
    frame.title:SetText(L[titleKey] or tostring(titleKey))
    frame.hint:SetText(L[hintKey] or "")
    frame.edit:SetText("")
    frame.status:SetText("")
    frame.checkButton:Hide()
    frame.report, frame.paste = nil, taker
    frame.applyButton:Show()
    frame:Show()
    frame.edit:SetFocus()
end

-- The "Not here" report in the same window: selected, to copy with Ctrl+C
function QM.ShowNotHereReport()
    if not (QM.Guide and QM.Guide.NotHereReport) then return end
    local frame = BuildSettingsWindow()
    local text, count = QM.Guide:NotHereReport()
    frame.title:SetText(L["GUIDE_NOT_HERE_REPORT"])
    frame.hint:SetText(L["GUIDE_NOT_HERE_REPORT_HINT"])
    frame.edit:SetText(text or "")
    frame.status:SetText(string.format(L["GUIDE_NOT_HERE_COUNT"], count or 0))
    frame.checkButton:Hide()
    frame.applyButton:Hide()
    frame.report, frame.paste = nil, nil
    frame:Show()
    frame.edit:SetFocus()
    frame.edit:HighlightText()
end

-- A check or a list in the same window: what it found, to read and to copy
-- into a report (QM:CaptureReport in QuestMaster.lua takes what it says)
function QM.ShowReport(titleKey, fn, ...)
    local text, count = QM:CaptureReport(fn, ...)
    local frame = BuildSettingsWindow()
    frame.title:SetText(L[titleKey] or tostring(titleKey))
    frame.hint:SetText(L["REPORT_HINT"])
    frame.edit:SetText(text ~= "" and text or L["REPORT_EMPTY"])
    frame.status:SetText(string.format(L["REPORT_LINES"], count or 0))
    frame.checkButton:Hide()
    frame.applyButton:Hide()
    frame.report, frame.paste = nil, nil
    frame:Show()
    return text, count
end

-- ============================================================================
-- Dashboard Tab - Statistics Overview, Zone Progress, Quest History
-- ============================================================================

-- ============================================================================
-- Public Functions
-- ============================================================================

-- Options > AddOns > QuestMaster: one button that opens this window, for a
-- player who looks there (and no chat command needed). The game's own
-- settings are closed first, out of combat only.
function QM:RegisterBlizzardOptionsEntry()
    if self.blizzardEntry then return end
    local panel = CreateFrame("Frame")
    panel.name = "QuestMaster"
    local title = panel:CreateFontString(nil, "ARTWORK")
    title:SetFont(QM:GetHeaderFont(), 16, "")
    title:SetTextColor(QM.UI.Themed(1, 0.82, 0))
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("QuestMaster")
    local text = panel:CreateFontString(nil, "ARTWORK")
    text:SetFont(QM:GetFont(), 12, "")
    text:SetTextColor(1, 1, 1)
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    text:SetWidth(520)
    text:SetJustifyH("LEFT")
    text:SetText(L["BLIZZ_PANEL_TEXT"])
    local button = QM.UI.PlainButton(panel)
    button:SetSize(240, 26)
    button:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -14)
    button:SetText(L["BLIZZ_OPEN_SETTINGS"])
    button:SetScript("OnClick", function()
        if not (InCombatLockdown and InCombatLockdown()) then
            if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
            if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then HideUIPanel(InterfaceOptionsFrame) end
        end
        if not (SettingsFrame and SettingsFrame:IsShown()) then QM:ToggleSettings() end
    end)
    local ok = pcall(function()
        if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
            local category = Settings.RegisterCanvasLayoutCategory(panel, "QuestMaster")
            Settings.RegisterAddOnCategory(category)
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
        end
    end)
    self.blizzardEntry = ok and panel or false
end

function QM:ToggleSettings()
    if not QM.db or not QM.db.profile then
        print("|cFFFF0000QuestMaster:|r " .. L["MSG_SETTINGS_NOT_READY"])
        return
    end

    if not SettingsFrame then self:CreateSettingsPanel() end

    if SettingsFrame:IsShown() then
        SettingsFrame:Hide()
        CloseAllMenus()
        PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
    else
        SettingsFrame:Show()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    end
end

function QM:IsSettingsOpen()
    return SettingsFrame and SettingsFrame:IsShown()
end

function QM:InitializeOptions()
    -- No prompt after a language change any more: the windows on screen are
    -- rebuilt right away, and the choice is stored in the game's own settings
    -- file, so there is nothing left for a reload to accomplish.
    StaticPopupDialogs["QUESTMASTER_RESET_CONFIRM"] = {
        text = L["RESET_ALL_CONFIRM"],
        button1 = L["YES"],
        button2 = L["NO"],
        -- 2.76.0: back to the recommended settings (the starting profile), not the bare defaults
        OnAccept = function()
            if not (QM.ResetToStarterSettings and QM:ResetToStarterSettings()) then QM.db:ResetProfile() end
            -- 2.79.3: the reload asked for by itself, as after an import
            if QM.AskReload then QM:AskReload("RELOAD_NOW_ASK") else ReloadUI() end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    -- One tab: the question carries the tab's name; the tab's id comes in as the data
    StaticPopupDialogs["QUESTMASTER_RESET_TAB_CONFIRM"] = {
        text = "%s",
        button1 = L["YES"],
        button2 = L["NO"],
        OnAccept = function(_, tabId)
            if QM:ResetTabSettings(tabId) then
                print(L["MSG_PREFIX"] .. " " .. string.format(L["RESET_TAB_DONE"], TabName(tabId)))
                if QM.SelectTab then QM:SelectTab(tabId) end
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

function QM:ShowQuestHistoryWindow()
    print("|cFFFFD700QuestMaster:|r /qm history")
end

-- ============================================================================
-- Theme System Integration
-- ============================================================================

-- ApplyTheme has already updated the registered palette and any design overrides.
-- Keep it independent of currentTheme so changing designs cannot recolor other windows.
function QM:RefreshSettingsTheme()
    -- Update all stored themed elements
    for _, elem in ipairs(themedElements) do
        if elem.element and elem.element:IsObjectType("Texture") then
            if elem.type == "accent" then
                elem.element:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], elem.alpha or 0.5)
            elseif elem.type == "fill" then
                elem.element:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], elem.alpha or 0.85)
            end
        elseif elem.element and elem.element:IsObjectType("FontString") then
            if elem.type == "title" then
                elem.element:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            end
        elseif elem.element and elem.type == "sidebar" then
            -- Sidebar active state
            if elem.element.isActive then
                elem.element.bg:SetColorTexture(COLORS.gold[1] * 0.15, COLORS.gold[2] * 0.12, COLORS.gold[3] * 0.08, 1)
                elem.element.accent:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
                elem.element.text:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
            end
        end
    end

    -- Update header if exists
    if SettingsFrame and SettingsFrame.header then
        if SettingsFrame.header.accent then
            SettingsFrame.header.accent:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.7)
        end
        if SettingsFrame.header.accentTop then
            SettingsFrame.header.accentTop:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.3)
        end
    end
end

-- ============================================================================
-- Shared widget factory
-- ============================================================================
-- The widgets above are file-locals on purpose: nothing outside this file gets
-- to invent its own toggle. The tabs live in files of their own (Modules\Settings,
-- and Modules\Routes\Options.lua for Routes) and still have to look identical,
-- so they are handed the same functions rather than a copy of them. Same
-- colours, same spacing, same behaviour, one definition.

QM.OptionsUI = {
    -- for the tab builders in Modules\Settings (one file per tab since 2.18.0)
    Frame = function() return SettingsFrame end,
    CloseMenus = CloseAllMenus,
    LanguageOptions = LanguageOptions,
    RegisterThemedElement = RegisterThemedElement,
    RelayoutCards = RelayoutCards,
    COLORS = COLORS,
    FONT_SIZES = FONT_SIZES,
    CONTENT_WIDTH = CONTENT_WIDTH,
    Card = CreateCard,
    Toggle = CreateToggle,
    Slider = CreateSlider,
    Dropdown = CreateDropdown,
    Button = CreateButton,
    Input = CreateInput,
    TextDisplay = CreateTextDisplay,
}
