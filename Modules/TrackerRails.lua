--[[
    QuestMaster - the tracker's side rails (3.9.0)

    Two columns outside the tracker window, moving with it: on the left the
    tools that sat as small symbols in the header (the journal, the diary, the
    stories, the achievements, the routes, the hand-in, the view, the style,
    the tour), on the right the info chips that sat in a row under the level
    bar ("5 ready", the rested XP, the time, the trainer, the zone, the diary).
    Each a symbol and a word; each rail folds in with its arrow, and stays as
    it was left.

    Settings > Tracker "Buttons and info beside the window" (tracker.rails, on)
    switches back to the header and the row of chips as before. The settings
    and the minimise button stay in the header always.

    A rail with no room beside the window (a tracker at the screen's edge)
    goes to the other side, beside the other rail.
]]

local addonName, QM = ...
local L = QM.L

local Rails = {}
QM.Rails = Rails

local GAP = 4            -- between the window and a rail, and between two rails
local ROW_GAP = 3
local PAD = 4            -- inside a rail's card
local MIN_W, MAX_W = 84, 150          -- a rail of short rows (symbol beside the word)
local HANDLE_W, HANDLE_H = 22, 72     -- 3.10.0: the handle that folds a rail, half-way down the window
Rails.HANDLES = false                 -- 3.12.2: off - the switches are in the tracker's header
local TILE_MIN, TILE_MAX = 50, 78     -- 3.9.1: a rail of tall tiles: narrow, the word under the symbol
local ARROW = 18

local function UI() return QM.UI end
local function Settings()
    if QM.TrackerSettings then
        local ok, t = pcall(QM.TrackerSettings, QM)
        if ok and type(t) == "table" then return t end
    end
    local p = QM.db and QM.db.profile
    p.tracker = p.tracker or {}
    return p.tracker
end
local function Combat() return InCombatLockdown and InCombatLockdown() end
local function Font() return QM.GetFont and QM:GetFont() or "Fonts\\FRIZQT__.TTF" end
local function Flags() return QM.TrackerTextFlags and QM:TrackerTextFlags() or "" end
local function FontSize() return math.max(10, tonumber(Settings().fontSize) or 9) end
local function Tone(r, g, b, a)
    if UI() and UI().Tone then return UI().Tone(r, g, b, a) end
    return r, g, b, a
end
local function Ink()
    if UI() and UI().Ink then return UI().Ink() end
    return 1, 1, 1
end
local function Accent()
    if UI() and UI().Accent then return UI().Accent() end
    return 0.95, 0.78, 0.25
end
local function Art(name)
    if UI() and UI().Art then return UI().Art(name) end
    return nil
end
local function Minimal()
    return Settings().windowStyle == "minimal"
end
local function Surface()
    if QM.Design and QM.Design.Surface then
        local ok, r, g, b = pcall(QM.Design.Surface, QM.Design)
        if ok and r then return r, g, b end
    end
    if QM.SkinColor then
        local ok, r, g, b = pcall(QM.SkinColor, QM, "bgDarkest")
        if ok and r then return r, g, b end
    end
    return 0.035, 0.038, 0.048
end

-- 3.17.2 (the author: "the addon should come the way the player wants it"): the tracker's layout as one
-- choice - in the onboarding and Settings > Tracker. "rails": the tools and the chips beside the window, the
-- quest items in their bar (since 3.9.0); "classic": as before 3.9.0, all of it in the window. The item bar
-- is made at login, so changing it asks for a reload.
-- 3.21.0 (the author: "move the side rails into the header, with drop-down menus"): "menus", the default -
-- the window alone, a calm header with a "More" menu for the tools, the info bar one line until opened.
-- tracker.layout holds the choice; without one, a player who chose the old layout (tracker.rails = false)
-- keeps it, everyone else gets the menus.
Rails.LAYOUTS = {menus = true, rails = true, classic = true}
function Rails:Layout()
    local t = Settings()
    if Rails.LAYOUTS[t.layout] then return t.layout end
    return t.rails == false and "classic" or "menus"
end

-- The side rails are there only in their own layout
function Rails:Active()
    return self:Layout() == "rails"
end

function Rails:SetLayout(kind)
    if not Rails.LAYOUTS[kind] then return false end
    local t = Settings()
    local classic = kind == "classic"
    local barBefore = t.itemBar ~= false
    t.layout = kind
    t.rails = not classic        -- (what a copy before 3.21.0 reads)
    t.itemBar = not classic
    if QM.UpdateTrackerLayout then QM:UpdateTrackerLayout() end
    if QM.UpdateInfoBar then QM:UpdateInfoBar() end
    if self.Refresh then self:Refresh() end
    if barBefore ~= (t.itemBar ~= false) and QM.ItemBar and QM.ItemBar.AskReload then QM.ItemBar:AskReload() end
    return true
end

-- 3.21.0: folded until the player opens them (the switches beside the title)
function Rails:IsOpen(side)
    local t = Settings()
    if side == "left" then return t.railLeftOpen == true end
    return t.railRightOpen == true
end

function Rails:SetOpen(side, open)
    local t = Settings()
    if side == "left" then t.railLeftOpen = open and true or false else t.railRightOpen = open and true or false end
    self:Refresh()
end

-- ============================================================================
-- What the left rail holds
-- ============================================================================

local function OpenSettingsAt(tab)
    if not (_G.SettingsFrame and _G.SettingsFrame:IsShown()) and QM.ToggleSettings then QM:ToggleSettings() end
    if QM.SelectTab then QM:SelectTab(tab) end
end

-- {id, icon, label key, tooltip key, run(button), shown()}
Rails.TOOLS = {
    {id = "journal", icon = "quests", label = "RAIL_JOURNAL", tip = "HUB_BUTTON_DESC",
        run = function() if QM.Journal then QM.Journal:Toggle() end end,
        shown = function() return QM.Journal ~= nil end},
    {id = "diary", icon = "note", label = "DIARY_TITLE", tip = "DIARY_BUTTON_DESC",
        run = function() if QM.OpenDiaryFromTracker then QM:OpenDiaryFromTracker() end end,
        shown = function() return QM.Diary ~= nil end},
    {id = "stories", icon = "svc_book", label = "HUB_SECTION_STORIES", tip = "STORIES_BUTTON_DESC",
        run = function() if QM.OpenStoriesFromTracker then QM:OpenStoriesFromTracker() end end,
        shown = function() return QM.Compendium ~= nil and QM.Hub ~= nil end},
    {id = "achievements", icon = "done", label = "ACH_CARD", tip = "RAIL_ACHIEVEMENTS_DESC",
        run = function() if QM.Hub and QM.Hub.Show then QM.Hub:Show("achievements") end end,
        shown = function() return QM.Achievements ~= nil and QM.Hub ~= nil end},
    {id = "routes", icon = "chain", label = "TAB_ROUTES", tip = "RAIL_ROUTES_DESC",
        run = function() OpenSettingsAt("routes") end,
        shown = function() return QM.Routes ~= nil end},
    {id = "turnin", icon = "turnin", label = "RAIL_TURNIN", tip = "NEAREST_COMPLETED_QUEST",
        run = function() if QM.NavigateToNearestTurnIn then QM:NavigateToNearestTurnIn() end end},
    {id = "view", icon = "sort", label = "RAIL_VIEW", tip = "VIEW_MENU",
        run = function(button) if QM.ShowViewMenu then QM:ShowViewMenu(button) end end},
    {id = "style", icon = "brush", label = "RAIL_STYLE", tip = "WINDOW_STYLE",
        run = function() if QM.ToggleWindowStyle then QM:ToggleWindowStyle() end end},
    -- 3.11.0: only while there are quests worth little (Modules\QuestCleanup.lua)
    {id = "cleanup", icon = "abandon", label = "RAIL_CLEANUP", tip = "CLEANUP_OPEN_DESC",
        run = function() if QM.QuestCleanup then QM.QuestCleanup:Toggle() end end,
        shown = function() return QM.QuestCleanup ~= nil and QM.QuestCleanup:Count() > 0 end},
    {id = "tour", icon = "help", label = "RAIL_TOUR", tip = "RAIL_TOUR_DESC",
        run = function() if QM.ShowOnboarding then QM:ShowOnboarding(1) end end,
        shown = function() return QM.Onboarding ~= nil end},
}

-- 3.21.0: the header's "More" menu (the menus layout) - the tools the header has no button for
Rails.IN_HEADER = {journal = true, turnin = true, view = true}
function Rails:MenuItems()
    local items = {{text = L["HEADER_MORE"], isTitle = true}}
    local UIKit = UI()
    local header = UIKit and UIKit.IsAstral() and QM.TrackerFrame and QM.TrackerFrame.header
    for _, tool in ipairs(self:Tools()) do
        local hidden = header and
            ((tool.id == "turnin" and not header.turnInBtn:IsShown())
            or (tool.id == "journal" and not header.journalBtn:IsShown())
            or (tool.id == "view" and not header.sortBtn:IsShown()))
        if hidden or not Rails.IN_HEADER[tool.id] then
            local run = tool.run
            items[#items + 1] = {text = L[tool.label] or tool.label,
                iconPath = UIKit and UIKit.Art and UIKit.Art(tool.icon) or nil,
                func = function() pcall(run) end}
        end
    end
    return items
end

function Rails:ShowMenu(anchor)
    if not QM.ShowContextMenu then return false end
    -- a second click on the button closes it
    local menu = QM.contextMenu
    if menu and menu:IsShown() and menu.moreMenu and anchor and menu.anchor == anchor then
        menu:Hide()
        return false
    end
    QM:ShowContextMenu(function() return Rails:MenuItems() end, anchor)
    if QM.contextMenu then QM.contextMenu.moreMenu = true; QM.contextMenu.viewMenu = nil end
    return true
end

-- The tools shown now
function Rails:Tools()
    local list = {}
    for _, tool in ipairs(self.TOOLS) do
        local ok, on = true, true
        if tool.shown then ok, on = pcall(tool.shown) end
        if ok and on then list[#list + 1] = tool end
    end
    return list
end

-- The right rail's chips: what the info bar would have shown (QM:InfoBarChips)
function Rails:SetInfo(list)
    self.info = list or {}
    self:Refresh()
end

-- ============================================================================
-- Where the rails go: beside the window, or both on one side where the screen
-- has no room on the other. Positions are in the window's own scale.
-- ============================================================================

-- Returns the side for the left rail and the right rail ("left"/"right") and
-- whether a rail stands outside the other (the second column on that side)
function Rails.Sides(left, right, screen, leftW, rightW)
    local roomLeft = (left or 0) >= leftW + GAP
    local roomRight = (screen or 0) - (right or 0) >= rightW + GAP
    if roomLeft and roomRight then return "left", "right", false end
    if roomLeft and (left or 0) >= leftW + rightW + 2 * GAP then return "left", "left", true end
    if roomRight and (screen or 0) - (right or 0) >= leftW + rightW + 2 * GAP then return "right", "right", true end
    -- (not room for both on either side: each where it was meant to be, the screen's edge keeps it in)
    return "left", "right", false
end

-- ============================================================================
-- The frames
-- ============================================================================

local function MakeRow(rail)
    local row = CreateFrame("Button", nil, rail)
    row:SetHeight(20)
    -- 3.9.1: a tile with round corners and a hairline (the window's own card art)
    if UI() and UI().NineSlice and UI().Icon and UI().Icon("card") then
        row.bg = UI().NineSlice(row, UI().Icon("card"), 8, nil, nil, "BACKGROUND", 1)
        if UI().Icon("border") then row.edge = UI().NineSlice(row, UI().Icon("border"), 8, nil, nil, "BORDER", 1) end
    else
        local tex = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        tex:SetAllPoints()
        row.bg = {tex = tex, SetColor = function(self, r, g, b, a) self.tex:SetColorTexture(r, g, b, a) end}
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.text = row:CreateFontString(nil, "OVERLAY")
    row.text:SetFont(Font(), FontSize(), Flags())
    row.text:SetJustifyH("LEFT")
    if row.text.SetWordWrap then row.text:SetWordWrap(false) end
    row.lit = row:CreateTexture(nil, "HIGHLIGHT")
    row.lit:SetAllPoints()
    row.lit:SetColorTexture(1, 1, 1, 0.06)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(s)
        if s.run then pcall(s.run, s) end
    end)
    row:SetScript("OnEnter", function(s)
        if not GameTooltip then return end
        -- 3.10.0: each its own tooltip - what it shows, what it is, what a click does (the
        -- right rail showed the info bar's one big tooltip on every tile)
        GameTooltip:SetOwner(s, s.side == "left" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
        GameTooltip:AddLine(s.title or "", 1, 1, 1)
        if s.body and s.body ~= "" then GameTooltip:AddLine(s.body, 0.85, 0.85, 0.88, true) end
        if s.hint and s.hint ~= "" then
            local ar, ag, ab = Accent()
            GameTooltip:AddLine(s.hint, ar, ag, ab, true)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return row
end

local function MakeRail(parent, side)
    local rail = CreateFrame("Frame", nil, parent)
    rail.side = side
    rail:SetSize(MIN_W, 40)
    rail:SetClampedToScreen(true)
    if UI() and UI().NineSlice and UI().Icon and UI().Icon("card") then
        UI().WindowTrim(rail, 9)
        rail.card = UI().NineSlice(rail, UI().Icon("card"), 10, nil, nil, "BACKGROUND", 0)
        if UI().Icon("border") then
            rail.outline = UI().NineSlice(rail, UI().Icon("border"), 10, nil, nil, "BORDER", 0)
        end
    else
        rail.card = rail:CreateTexture(nil, "BACKGROUND")
        rail.card:SetAllPoints()
    end
    rail.rows = {}
    -- 3.10.0: the handle that folds it in and out - a real button, half-way down the window
    -- (the small arrow in the rail's corner was not seen). A child of the window, so it stays
    -- when the rail is folded away.
    local handle = CreateFrame("Button", nil, parent)
    handle:SetSize(HANDLE_W, HANDLE_H)
    if handle.SetFrameLevel and parent.GetFrameLevel then handle:SetFrameLevel((parent:GetFrameLevel() or 1) + 5) end
    if UI() and UI().NineSlice and UI().Icon and UI().Icon("card") then
        handle.card = UI().NineSlice(handle, UI().Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        if UI().Icon("border") then handle.edge = UI().NineSlice(handle, UI().Icon("border"), 8, nil, nil, "BORDER", 0) end
    else
        handle.card = handle:CreateTexture(nil, "BACKGROUND")
        handle.card:SetAllPoints()
    end
    handle.text = handle:CreateFontString(nil, "OVERLAY")
    handle.text:SetFont(Font(), 20, "OUTLINE")
    handle.text:SetPoint("CENTER", 1, 0)
    handle.lit = handle:CreateTexture(nil, "HIGHLIGHT")
    handle.lit:SetAllPoints()
    handle.lit:SetColorTexture(1, 1, 1, 0.12)
    handle:SetScript("OnClick", function() Rails:SetOpen(side, not Rails:IsOpen(side)) end)
    handle:SetScript("OnEnter", function(s)
        if not GameTooltip then return end
        GameTooltip:SetOwner(s, side == "left" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
        GameTooltip:AddLine(Rails:IsOpen(side) and L["RAIL_FOLD"] or L["RAIL_UNFOLD"], 1, 1, 1)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    rail.handle = handle
    -- (the old name, for what asks for it)
    rail.arrow = handle
    return rail
end

-- Built once, beside the tracker (QM:InitializeTracker calls it)
function Rails:Attach(tracker)
    if not (tracker and CreateFrame) then return false end
    if self.tracker == tracker and self.left then return true end
    self.tracker = tracker
    self.left = MakeRail(tracker, "left")
    self.right = MakeRail(tracker, "right")
    -- a move or a new size: the rails may have to change sides
    if tracker.HookScript then
        tracker:HookScript("OnDragStop", function() Rails:Refresh() end)
        tracker:HookScript("OnSizeChanged", function() Rails:Refresh() end)
        tracker:HookScript("OnShow", function() Rails:Refresh() end)
    end
    self:Refresh()
    return true
end

-- ============================================================================
-- Drawing
-- ============================================================================

local function Paint(rail)
    local r, g, b = Surface()
    if rail.qmTrim then rail.qmTrim:SetShown(not Minimal()) end
    local alpha = Minimal() and 0 or math.max(0.55, math.min(1, tonumber(Settings().alpha) or 0.9))
    if rail.card then
        if rail.card.SetColor then rail.card:SetColor(r, g, b, alpha)
        elseif rail.card.SetColorTexture then rail.card:SetColorTexture(r, g, b, alpha) end
    end
    if rail.outline and rail.outline.SetColor then
        local ir, ig, ib = Ink()
        rail.outline:SetColor(ir, ig, ib, Minimal() and 0 or 0.12)
    end
    local ar, ag, ab = Accent()
    local handle = rail.handle
    handle.text:SetTextColor(ar, ag, ab)
    if handle.card then
        if handle.card.SetColor then handle.card:SetColor(r, g, b, 0.96)
        elseif handle.card.SetColorTexture then handle.card:SetColorTexture(r, g, b, 0.96) end
    end
    if handle.edge and handle.edge.SetColor then handle.edge:SetColor(ar, ag, ab, 0.7) end
end

-- 3.9.1: a button is a tile as tall as its share of the window's height; tall enough, the
-- symbol stands big above the word, else beside it
local TALL = 40

-- A row's words and colours (the size comes later); returns the width it wants
local function FillRow(row, icon, text, r, g, b, kind)
    local fs = FontSize()
    row.icon:SetTexture(Art(icon))
    row.icon:SetVertexColor(Tone(r or 1, g or 1, b or 1))
    row.text:SetFont(Font(), fs, Flags())
    local shown = text or ""
    if UI() and UI().ToneText then shown = UI().ToneText(shown) end
    row.text:SetText(shown)
    row.text:SetTextColor(Tone(0.92, 0.92, 0.94))
    if row.bg and row.bg.SetColor then
        if kind == "warn" then row.bg:SetColor(1, 0.45, 0.15, 0.18)
        elseif kind == "ready" then local ar, ag, ab = Accent(); row.bg:SetColor(ar, ag, ab, 0.14)
        else local ir, ig, ib = Ink(); row.bg:SetColor(ir, ig, ib, Minimal() and 0.14 or 0.07) end
    end
    if row.edge and row.edge.SetColor then
        local ir, ig, ib = Ink()
        if kind == "warn" then row.edge:SetColor(1, 0.45, 0.15, 0.35)
        elseif kind == "ready" then local ar, ag, ab = Accent(); row.edge:SetColor(ar, ag, ab, 0.3)
        else row.edge:SetColor(ir, ig, ib, 0.1) end
    end
    row:Show()
    -- the words' width (on one line)
    return math.ceil(row.text:GetStringWidth() or 30)
end

-- The tile's height decides its inside
local function ShapeRow(row, h, width)
    local fs = FontSize()
    row:SetSize(width, h)
    row.icon:ClearAllPoints()
    row.text:ClearAllPoints()
    if h >= TALL then
        -- a narrow tile: a long word goes on to a second line rather than making the rail wide
        local size = math.floor(math.min(28, math.max(14, h * 0.34)))
        row.text:SetFont(Font(), fs, Flags())
        row.text:SetWidth(width - 6)
        if row.text.SetWordWrap then row.text:SetWordWrap(true) end
        if row.text.SetMaxLines then row.text:SetMaxLines(2) end
        row.text:SetJustifyH("CENTER")
        row.icon:SetSize(size, size)
        local textH = row.text.GetStringHeight and (row.text:GetStringHeight() or fs) or fs
        row.icon:SetPoint("CENTER", row, "CENTER", 0, (textH + 4) / 2)
        row.text:SetPoint("TOP", row.icon, "BOTTOM", 0, -4)
    else
        if row.text.SetWordWrap then row.text:SetWordWrap(false) end
        if row.text.SetMaxLines then row.text:SetMaxLines(1) end
        local size = math.max(10, fs)
        row.icon:SetSize(size, size)
        row.icon:SetPoint("LEFT", row, "LEFT", 7, 0)
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.text:SetJustifyH("LEFT")
    end
end
Rails.TALL = TALL

-- The rows of one rail: {icon, text, r, g, b, kind, run, title, hint, hintFor}. 3.9.1: as tall
-- as the window (`fullH`), the buttons sharing it; a short window (minimised): as tall as needed
local function Draw(rail, items, open, fullH)
    Paint(rail)
    -- the buttons' height first: it decides between tall tiles and short rows, and with it the width
    -- (3.10.0: no arrow in the rail any more - its handle sits outside it)
    local top = PAD
    local n = #items
    local minH = math.max(20, FontSize() + 10)
    local rowH = math.max(minH, math.floor(((fullH or 0) - top - PAD - (math.max(1, n) - 1) * ROW_GAP) / math.max(1, n)))
    local tall = rowH >= TALL
    local words = 0
    for i, item in ipairs(open and items or {}) do
        local row = rail.rows[i]
        if not row then row = MakeRow(rail); rail.rows[i] = row end
        row.side, row.run, row.title, row.hint, row.body = rail.side, item.run, item.title, item.hint, item.body
        words = math.max(words, FillRow(row, item.icon, item.text, item.r, item.g, item.b, item.kind))
    end
    for i = (open and #items or 0) + 1, #rail.rows do rail.rows[i]:Hide() end
    local width
    if tall then
        -- 3.9.1: narrow - the word under the symbol, a long one on two lines
        width = math.max(TILE_MIN, math.min(TILE_MAX, words + 10)) + 2 * PAD
    else
        width = math.max(MIN_W, math.min(MAX_W, 7 + math.max(10, FontSize()) + 5 + words + 10)) + 2 * PAD
    end
    if not open or #items == 0 then
        -- folded: the rail goes, its handle stays beside the window
        rail.folded = true
        return HANDLE_W
    end
    rail.folded = nil
    local y = -top
    for i = 1, n do
        local row = rail.rows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", rail, "TOPLEFT", PAD, y)
        ShapeRow(row, rowH, width - 2 * PAD)
        y = y - rowH - ROW_GAP
    end
    rail:SetSize(width, math.max(fullH or 0, -y + PAD - ROW_GAP))
    return width
end

-- The arrow's sign: it points the way the rail folds (towards the window when
-- open, away from it when folded)
local function ArrowSign(placedOn, open)
    if placedOn == "left" then return open and ">" or "<" end
    return open and "<" or ">"
end

function Rails:LeftItems()
    local items = {}
    local ir, ig, ib = 0.78, 0.79, 0.84
    for _, tool in ipairs(self:Tools()) do
        local label = L[tool.label] or tool.label
        items[#items + 1] = {icon = tool.icon, text = label, r = ir, g = ig, b = ib, run = tool.run,
            title = label, hint = tool.tip and L[tool.tip] or nil}
    end
    return items
end

function Rails:RightItems()
    local items = {}
    for _, spec in ipairs(self.info or {}) do
        local kind = spec.warn and "warn" or (spec.ready and "ready" or nil)
        items[#items + 1] = {icon = spec.icon, text = spec.short or spec.text, r = spec.r, g = spec.g, b = spec.b, kind = kind,
            run = spec.action or function() if QM.ToggleInfoDetails then QM:ToggleInfoDetails() end end,
            title = Rails.Plain(spec.text or spec.short), body = Rails.ChipText(spec),
            hint = spec.hint or (not spec.action and L["INFO_CLICK_DETAILS"]) or nil}
    end
    return items
end

-- A text without its colour codes
function Rails.Plain(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- 3.10.0: what a chip is, by its symbol (a warning says it itself)
Rails.CHIP_TIPS = {xp = "RAIL_TIP_XP", turnin = "RAIL_TIP_TURNIN", rested = "RAIL_TIP_RESTED", time = "RAIL_TIP_TIME",
    flag = "RAIL_TIP_FLAG", zone = "RAIL_TIP_ZONE", note = "RAIL_TIP_DIARY"}
function Rails.ChipText(spec)
    if spec.warn then return nil end
    local key = Rails.CHIP_TIPS[spec.icon]
    return key and L[key] or nil
end

function Rails:Refresh()
    local tracker, left, right = self.tracker, self.left, self.right
    if not (tracker and left and right) then return false end
    -- 3.12.0: also in a fight - the rails and their handles are no protected frames, only
    -- anchored to the window (allowed); the window's own size is not touched here
    self.pending = nil
    if not self:Active() or not tracker:IsShown() then
        left:Hide()
        right:Hide()
        left.handle:Hide()
        right.handle:Hide()
        return false
    end
    local leftItems, rightItems = self:LeftItems(), self:RightItems()
    local leftOpen, rightOpen = self:IsOpen("left"), self:IsOpen("right")

    -- measured as they would be drawn, then placed
    left.placedOn, right.placedOn = left.placedOn or "left", right.placedOn or "right"
    -- 3.9.1: both as tall as the window
    local fullH = tracker.GetHeight and tracker:GetHeight() or 0
    local lw = Draw(left, leftItems, leftOpen, fullH)
    local rw = Draw(right, rightItems, rightOpen, fullH)
    local screen = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 0
    local scale = (UIParent and UIParent.GetEffectiveScale and tracker.GetEffectiveScale)
        and (UIParent:GetEffectiveScale() / math.max(0.01, tracker:GetEffectiveScale())) or 1
    local lSide, rSide, stacked = Rails.Sides(tracker:GetLeft() or 0, tracker:GetRight() or 0, screen * scale, lw, rw)
    local moved = lSide ~= left.placedOn or rSide ~= right.placedOn
    left.placedOn, right.placedOn = lSide, rSide
    if moved then
        -- the arrow's corner follows the side: drawn once more
        Draw(left, leftItems, leftOpen, fullH)
        Draw(right, rightItems, rightOpen, fullH)
    end

    local function Place(rail, sideOf, outside, inner)
        rail:ClearAllPoints()
        if sideOf == "left" then
            if outside then rail:SetPoint("TOPRIGHT", inner, "TOPLEFT", -GAP, 0)
            else rail:SetPoint("TOPRIGHT", tracker, "TOPLEFT", -GAP, 0) end
        else
            if outside then rail:SetPoint("TOPLEFT", inner, "TOPRIGHT", GAP, 0)
            else rail:SetPoint("TOPLEFT", tracker, "TOPRIGHT", GAP, 0) end
        end
    end
    Place(left, lSide, false)
    -- (the info outside the tools - or at the window when the tools are folded away)
    local outside = stacked and leftOpen
    if outside then Place(right, rSide, true, left) else Place(right, rSide, false) end

    -- the rails: shown when open; folded, only their handle
    left:SetShown(leftOpen and #leftItems > 0)
    local rightThere = #rightItems > 0
    right:SetShown(rightOpen and rightThere)

    -- 3.10.0: the handles, half-way down the window - at the outer edge of an open rail, at the
    -- window's edge for a folded one (two on one side: one above the other)
    local function Handle(rail, sideOf, distance, y)
        local handle = rail.handle
        -- 3.12.2: the switches are in the tracker's header now; the handles beside the window are gone
        if not Rails.HANDLES then handle:Hide() return end
        handle:ClearAllPoints()
        if sideOf == "left" then handle:SetPoint("RIGHT", tracker, "LEFT", -(distance - 2), y)
        else handle:SetPoint("LEFT", tracker, "RIGHT", distance - 2, y) end
        handle.text:SetText(ArrowSign(sideOf, Rails:IsOpen(rail.side)))
        handle:Show()
    end
    local lDist = leftOpen and (GAP + lw) or GAP
    local rDist = rightOpen and (GAP + rw) or GAP
    if outside then rDist = rDist + GAP + lw end
    local spread = stacked and (HANDLE_H / 2 + 4) or 0
    Handle(left, lSide, lDist, spread)
    if rightThere then Handle(right, rSide, rDist, -spread) else right.handle:Hide() end
    return true
end

-- After a fight: what waited
function Rails:AfterCombat()
    if self.pending then self:Refresh() end
end

if CreateFrame then
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("PLAYER_REGEN_ENABLED")
    watch:SetScript("OnEvent", function() pcall(Rails.AfterCombat, Rails) end)
end
