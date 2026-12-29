--[[
    QuestMaster stage layout (2.6.2)
    --------------------------------
    The tracker as the halloween mock-up draws it, top to bottom:

        header          title, quest count, settings, minimise; a line under it
        level line      "Level 8   91%   4,963 / 5,400" and one slim bar
        tabs            Guide | Quest log - they switch what the list shows
        the list        Guide:  "Step 1 of 17", the current stop as one
                                prominent card (who, how far, what to do there)
                                and "Then" with the stops after it
                        Quest log: the quests, as the tracker always listed them
        counters        "3 turn-ins - 9 active - 3 to pick up" (they are the
                        guide's filters, too)
        buttons         Back / Pause / Next
        statistics      folds out the numbers the level line no longer carries

    It is a way of laying the same things out, switched on by a design's look
    key `stage` (and off again by Settings > Tracker > "Tabs and footer
    layout"). Nothing here replaces data: the lines come from
    Guide:DisplayLines, the numbers from the tracker's own functions, and the
    list of quests is still drawn by Modules\QuestTracker.lua. Without a design
    that asks for it none of this runs and the tracker is what it was.

    Everything the old header carried (the hand-in arrow, the journal, the
    sort menu) is in the quest log tab's tool row; the guide's Skip, Navigate
    and Undo are on the step's line; the info bar's chips (XP per hour, rested,
    time on the level, zone, reputation) are in the statistics.
]]

local addonName, QM = ...
local L = QM.L
local UI = QM.UI

QM.Stage = QM.Stage or {}
local Stage = QM.Stage

local TAB_H, TOOLS_H, COUNT_H, NAV_H, STATS_H, GAP = 34, 24, 20, 34, 26, 4
local STEP_H, ROW_H, THEN_H = 22, 24, 22
local MIN_HEIGHT = 520
-- The end caps of the tab and button pictures: 40 of 256 pixels
local CAP_SHARE = 0.15625
local CAP_RATIO = 0.625     -- ... and on screen: 40 of the 64 pixels a state is high

local INK = {0.92, 0.89, 0.82}
local MUTED = {0.62, 0.61, 0.57}
local GREEN = {0.46, 0.79, 0.30}
local BLUE = {0.45, 0.70, 1.00}

-- ============================================================================
-- Small helpers
-- ============================================================================

local function Tracker() return QM.TrackerFrame end

local function Settings()
    if QM.TrackerSettings then return QM:TrackerSettings() or QM.db.profile.tracker end
    return QM.db.profile.tracker
end

local function FontSize() return math.max(9, tonumber(Settings().fontSize) or 11) end
local function Flags() return QM.TrackerTextFlags and QM:TrackerTextFlags() or "" end

local function Hex(c)
    return string.format("|cFF%02X%02X%02X", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function Grouped(n)
    n = math.floor(tonumber(n) or 0)
    local text = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (text:gsub("^,", ""))
end

local function Short(n)
    n = math.floor(tonumber(n) or 0)
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    return Grouped(n)
end

-- Capital letters, accents and Cyrillic included (string.upper leaves them
-- alone): "Después" -> "DESPUÉS", "Затем" -> "ЗАТЕМ"
local function Upper(text)
    text = tostring(text):upper()
    local function Bytes(first, last) return "([" .. string.char(first) .. "-" .. string.char(last) .. "])" end
    -- Latin-1 letters: UTF-8 195 + (160..190) -> 195 + (128..158); 247 is the
    -- division sign, no letter
    text = text:gsub(string.char(195) .. Bytes(160, 190), function(b)
        if b:byte() == 183 then return nil end
        return string.char(195, b:byte() - 32)
    end)
    -- Cyrillic: 208 + (176..191) -> 208 + (144..159); 209 + (128..143) ->
    -- 208 + (160..175); 209 + (144..159) -> 208 + (128..143)
    text = text:gsub(string.char(208) .. Bytes(176, 191), function(b) return string.char(208, b:byte() - 32) end)
    text = text:gsub(string.char(209) .. Bytes(128, 143), function(b) return string.char(208, b:byte() + 32) end)
    text = text:gsub(string.char(209) .. Bytes(144, 159), function(b) return string.char(208, b:byte() - 16) end)
    return text
end
Stage.Upper = Upper

-- A line of text, shadowed, truncating where it has no room
local function Label(parent, size, colour, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(QM:GetFont(), size, Flags())
    fs:SetTextColor(colour[1], colour[2], colour[3])
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9)
    return fs
end

local function Restyle(fs, size, colour)
    fs:SetFont(QM:GetFont(), size, Flags())
    if colour then fs:SetTextColor(colour[1], colour[2], colour[3]) end
end

local function Tint(texture, r, g, b, a)
    if UI.IconTint then UI.IconTint(texture, r, g, b, a) else texture:SetVertexColor(r, g, b, a or 1) end
end

local function GoldColour()
    local r, g, b = UI.Accent()
    return {r, g, b}
end

local function InCombatProtected()
    local f = Tracker()
    return InCombatLockdown and InCombatLockdown() and f and f.IsProtected and f:IsProtected()
end

-- ============================================================================
-- Is it on?
-- ============================================================================

-- Settings > Guide: Navigate and Skip as a row of their own (default: on)
-- Where Navigate, Skip and Back are (guide.actionBar, 2.43.0):
--   "guide"   in the guide's block, under its current stop (the default)
--   "foot"    a bar under the list (the default before)
--   "header"  the guide header's small buttons (false: the old "off")
-- The stage layout has them in its footer for any but "header".
function Stage.ActionPlace()
    local profile = QM.db and QM.db.profile
    local value = profile and profile.guide and profile.guide.actionBar
    if value == false or value == "header" then return "header" end
    if value == true or value == "foot" then return "foot" end
    return "guide"
end

function Stage.ActionBarOn()
    return Stage.ActionPlace() ~= "header"
end

-- Asked for by the design, not switched off, not the minimal window style
function Stage:Wanted()
    if not (QM.db and QM.db.profile) then return false end
    if not UI.Look("stage", false) then return false end
    if QM.db.profile.tracker.stageLayout == false then return false end
    return Settings().windowStyle ~= "minimal"
end

-- ... and drawn: not while the window is rolled up to its header
function Stage:Active()
    local f = Tracker()
    return self:Wanted() and f ~= nil and not f.minimized
end

function Stage:GuideAvailable()
    local guide = QM.Guide
    if not guide then return false end
    local settings = QM.GuideSettings and QM:GuideSettings() or (QM.db and QM.db.profile.guide) or {}
    return settings.enabled == true and settings.attachToTracker ~= false
end

-- "guide" or "questlog"
function Stage:Tab()
    if not self:GuideAvailable() then return "questlog" end
    return Settings().stageTab == "questlog" and "questlog" or "guide"
end

function Stage:SetTab(key)
    if key ~= "guide" and key ~= "questlog" then return end
    if self:Tab() == key then return end
    Settings().stageTab = key
    local f = Tracker()
    if f and f.scrollFrame then UI.SetScroll(f.scrollFrame, 0) end
    if QM.UpdateTracker then QM:UpdateTracker() end
    if QM.UpdateInfoBar then QM:UpdateInfoBar() end
end

-- ============================================================================
-- Atlas buttons: a tab or a button in four states, one under the other
-- ============================================================================

local function PlaceArt(b)
    local h = b:GetHeight() or 30
    local cap = b.plain and math.floor(h / 2) or math.floor(h * CAP_RATIO + 0.5)
    -- Always leave room for the centre on small square icon buttons.
    if UI.IsAstral() and b.def then cap = math.min(8, math.floor(h / 3)) end
    b.art.mid:ClearAllPoints()
    b.art.mid:SetPoint("TOPLEFT", b, "TOPLEFT", cap, 0)
    b.art.mid:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -cap, 0)
    b.art:SetCapWidth(cap)
end

local function Skin(b)
    if b.plain then
        -- No atlas of states: a pill in the accent colour, brighter under the mouse
        local r, g, bl = UI.Accent()
        local on = not (b.IsEnabled and not b:IsEnabled())
        local alpha = (not on) and 0.07 or (b.pressed and 0.5) or (b.over and 0.38) or 0.22
        local classic = UI.IsAstral() and b.def
        local primary = classic and b.def.key == "navigate"
        local path = UI.Icon(classic and (primary and "classic_button" or "classic_tool") or "pill")
        if b.art.path ~= path then b.art:SetTexture(path) end
        if classic then
            local light = not on and 0.50 or b.pressed and 0.67 or b.over and 1 or 0.91
            b.art:SetColor(light, light, light, 1)
        elseif on then
            b.art:SetColor(r, g, bl, alpha)
        else
            b.art:SetColor(1, 1, 1, alpha)
        end
        return
    end
    local row
    if b.IsEnabled and not b:IsEnabled() then row = 4
    elseif b.pressed then row = 3
    elseif b.active then row = 3
    elseif b.over then row = 2
    else row = 1 end
    b.art:SetRow(row, 4)
end

local function AtlasButton(parent, atlas, withIcon)
    local b = CreateFrame("Button", nil, parent)
    if atlas then
        b.art = UI.ThreeSlice(b, UI.ArtRef(atlas), "BACKGROUND", 0, CAP_SHARE)
        b.art:SetRow(1, 4)
    else
        b.plain = true
        b.art = UI.ThreeSlice(b, UI.ArtRef("pill"), "BACKGROUND", 1)
    end
    if withIcon then
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
    end
    b.text = Label(b, 12, INK, "CENTER")
    b:SetScript("OnSizeChanged", PlaceArt)
    b:SetScript("OnEnter", function(self)
        self.over = true
        if self.def and self.icon and UI.IsAstral() then
            UI.Pop(self.icon, 1.16)
            if self.def.key == "navigate" then UI.ClassicGleam(self) end
        end
        Skin(self)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local title, text = self.tip()
            if title then GameTooltip:AddLine(title, 1, 0.82, 0.3) end
            if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.88, true) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self.over, self.pressed = false, false
        Skin(self)
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseDown", function(self) self.pressed = true; Skin(self) end)
    b:SetScript("OnMouseUp", function(self) self.pressed = false; Skin(self) end)
    if QM.Gamepad and QM.Gamepad.Reach then QM.Gamepad.Reach(b, 4) end
    PlaceArt(b)
    if b.plain then Skin(b) end
    return b
end

-- Icon and words of a button, together in the middle (or the words alone)
local function SetLabel(b, text, size, colour, iconPath, iconAfter)
    Restyle(b.text, size, colour)
    b.text:SetText(text or "")
    b.text:ClearAllPoints()
    if b.icon then
        b.icon:ClearAllPoints()
        if iconPath then
            b.icon:SetTexture(iconPath)
            b.icon:SetSize(size + 4, size + 4)
            b.icon:Show()
            local w = (b.text:GetStringWidth() or 0)
            local total = w + (size + 4) + 6
            if text == nil or text == "" then
                b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
            elseif iconAfter then
                b.text:SetPoint("CENTER", b, "CENTER", -(size + 10) / 2, 0)
                b.icon:SetPoint("LEFT", b.text, "RIGHT", 6, 0)
            else
                b.text:SetPoint("CENTER", b, "CENTER", (size + 10) / 2, 0)
                b.icon:SetPoint("RIGHT", b.text, "LEFT", -6, 0)
            end
            return total
        end
        b.icon:Hide()
    end
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
end

-- ============================================================================
-- Navigate and Skip, big and always in view
-- ============================================================================
-- They were two small symbols in the guide's header - in the stage layout on
-- the step's line - and easy to overlook. Now a row of its own at the foot of
-- the window, with words: in the stage layout in its footer, in every other
-- layout on a bar under the list (Settings > Guide can switch that off; the
-- guide's own small buttons stay where they were).

local ACT_H = 30

-- atlas: the design's button picture, nil: a plain pill
local function MakeActions(parent, atlas)
    local row = {frame = CreateFrame("Frame", nil, parent), buttons = {}}
    row.frame:SetHeight(ACT_H)
    local defs = {
        {key = "navigate", icon = "navigate", word = "GUIDE_BTN_NAVIGATE",
         tip = function() return L["GUIDE_BTN_NAVIGATE"], L["NAVIGATE_NEXT_DESC"] end,
         click = function() QM:NavigateNext() end},
        {key = "skip", icon = "skip", word = "GUIDE_BTN_SKIP",
         tip = function() return L["GUIDE_SKIP"], L["GUIDE_SKIP_DESC"] end,
         click = function()
             local step = QM.Guide:Skip()
             if step then
                 print(string.format("%s %s |cFF888888(%s)|r", L["MSG_PREFIX"],
                     string.format(L["GUIDE_SKIPPED_ONE"], step.title or "?"), L["GUIDE_UNDO"]))
             end
         end},
        -- WoW Forever: the step leads to nobody (Guide:MarkNotHere) - skipped and kept for the report
        {key = "nothere", icon = "flag", word = "GUIDE_BTN_NOT_HERE",
         tip = function() return L["GUIDE_NOT_HERE"], L["GUIDE_NOT_HERE_DESC"] end,
         click = function() if QM.Guide and QM.Guide.NotHere then QM.Guide.SayNotHere(QM.Guide:NotHere()) end end},
        {key = "undo", icon = "undo", word = "GUIDE_BTN_UNDO",
         tip = function()
             local last = QM.Guide:GetSkipped()[1]
             if last then return L["GUIDE_UNDO"], string.format(L["GUIDE_UNDO_DESC"], last.title or ("[" .. last.questId .. "]")) end
             return L["GUIDE_UNDO"]
         end,
         click = function()
             local restored = QM.Guide:UndoLastSkip()
             if restored then
                 print(string.format("%s %s", L["MSG_PREFIX"],
                     string.format(L["GUIDE_RESTORED_ONE"], restored.title or ("[" .. restored.questId .. "]"))))
             end
         end},
    }
    for i, def in ipairs(defs) do
        local b = AtlasButton(row.frame, atlas, true)
        b.def, b.tip = def, def.tip
        b:SetHeight(ACT_H - 2)
        b:SetScript("OnClick", function() def.click() end)
        row.buttons[i] = b
    end
    return row
end

-- Words, symbols, widths, who is on: called whenever the row is drawn
local function RefreshActions(row, fs, bannerWidth, destinationWidth)
    fs = math.max(fs or 11, 11)
    local guide = QM.Guide
    local gold = GoldColour()
    local skipped = guide and guide:CountSkipped() > 0
    local step = guide and guide:CurrentStep()
    local notHere = guide and guide.ShowsNotHere and guide.ShowsNotHere()
    -- words: "Navigate", "Skip" beside the symbols; without, the symbols alone (the tooltips name them)
    local function Lay(mode)
        local x, previous, shown = 0, nil, 0
        for _, b in ipairs(row.buttons) do
            local key = b.def.key
            -- Back: once something was skipped; in the guide's block always (2.43.0),
            -- working once something was skipped
            local visible = (key ~= "undo" or skipped or row.alwaysBack) and (key ~= "nothere" or notHere)
            b:SetShown(visible and true or false)
            if visible then
                local words = mode == "all" or (mode == "primary" and key == "navigate")
                local colour = (key == "skip" or key == "nothere") and INK or gold
                if UI.IsAstral() then colour = key == "navigate" and {1, 0.87, 0.28} or {1, 0.9, 0.68} end
                local compact = UI.IsAstral() and bannerWidth
                local labelSize = compact and fs or fs + 1
                local labelWidth = SetLabel(b, words and L[b.def.word] or "", labelSize, colour, UI.Art(b.def.icon))
                if b.icon then Tint(b.icon, colour[1], colour[2], colour[3]) end
                b.text:SetAlpha(1)
                local height = compact and math.max(23, fs + 10) or ACT_H - 2
                local width
                if compact then
                    width = words and (math.ceil(labelWidth or b.text:GetStringWidth() or 40) + 16) or (height + 2)
                else
                    width = words and (math.ceil(b.text:GetStringWidth() or 40) + fs + 38) or (fs + 32)
                end
                b:SetSize(width, height)
                PlaceArt(b)
                b:ClearAllPoints()
                b:SetPoint("LEFT", previous or row.frame, previous and "RIGHT" or "LEFT", previous and 6 or 0, 0)
                -- Skipping needs a step to skip, going back a step skipped
                local enabled = ((key ~= "skip" and key ~= "nothere") or step ~= nil) and (key ~= "undo" or skipped)
                b:SetEnabled(enabled and true or false)
                b:SetAlpha(enabled and 1 or 0.45)
                Skin(b)
                x = x + width + (shown > 0 and 6 or 0)
                previous, shown = b, shown + 1
            end
        end
        return x
    end
    if bannerWidth then
        -- Keep at least a destination, its icon and a distance on the left.
        local textRoom = math.max(216, fs * 18, destinationWidth or 0)
        local x = Lay("primary")
        if x + textRoom + 24 > bannerWidth then
            if x + 20 <= bannerWidth and bannerWidth < textRoom + 158 then
                row.frame:SetWidth(x)
                return nil
            end
            x = Lay("icons")
        end
        row.frame:SetWidth(x)
        return x + textRoom + 24 <= bannerWidth and x + 24 or nil
    end
    local x = Lay("all")
    -- A fourth button ("Not here") on a narrow tracker: the symbols alone rather than past the edge
    local parent = row.frame.GetParent and row.frame:GetParent()
    local room = parent and parent.GetWidth and parent:GetWidth() or 0
    if type(room) == "number" and room > 60 and x > room - 8 then
        if UI.IsAstral() then x = Lay("primary") end
        if x > room - 8 then x = Lay("icons") end
    end
    row.frame:SetWidth(math.max(1, x))
end
-- The guide's block uses the same row (Guide.lua, "guide" place)
Stage.MakeActionRow, Stage.RefreshActionRow, Stage.ACTION_HEIGHT = MakeActions, RefreshActions, ACT_H

-- ============================================================================
-- The chrome: tabs, tool row, footer - built once, on the window's body
-- ============================================================================

local function Chevron(parent, anchor)
    local make = QM.Tracker and QM.Tracker.MakeChevron
    if make then return make(parent, anchor) end
    return nil
end

function Stage:Build()
    if self.chrome then return self.chrome end
    local f = Tracker()
    if not (f and f.body) then return nil end
    -- Frames under a protected window cannot be made in a fight; the layout is
    -- built when the next update comes outside one
    if InCombatProtected() then return nil end
    local body = f.body
    local c = {}

    -- ------------------------------------------------------------ tabs
    c.tabs = CreateFrame("Frame", nil, body)
    c.tabs:SetHeight(TAB_H)
    c.tabButtons = {}
    local defs = {
        {key = "guide", icon = "navigate", label = function() return L["GUIDE_TITLE"] end,
         tip = function() return L["GUIDE_TITLE"], L["STAGE_TAB_GUIDE_DESC"] end},
        {key = "questlog", icon = "quests", label = function() return L["STAGE_TAB_QUESTLOG"] end,
         tip = function() return L["STAGE_TAB_QUESTLOG"], L["STAGE_TAB_QUESTLOG_DESC"] end},
    }
    for i, def in ipairs(defs) do
        local b = AtlasButton(c.tabs, "tab_atlas", true)
        b.key, b.def = def.key, def
        b.tip = def.tip
        b:SetScript("OnClick", function() Stage:SetTab(def.key) end)
        if i == 1 then
            b:SetPoint("TOPLEFT", c.tabs, "TOPLEFT", 2, 0)
            b:SetPoint("BOTTOMRIGHT", c.tabs, "BOTTOM", -2, 0)
        else
            b:SetPoint("TOPLEFT", c.tabs, "TOP", 2, 0)
            b:SetPoint("BOTTOMRIGHT", c.tabs, "BOTTOMRIGHT", -2, 0)
        end
        c.tabButtons[def.key] = b
    end

    -- --------------------------------------------- the quest log's tool row
    -- What the header carried before: the hand-in arrow, the journal, the view
    -- and sort menu
    c.tools = CreateFrame("Frame", nil, body)
    c.tools:SetHeight(TOOLS_H)
    c.tools.sortText = Label(c.tools, 10, MUTED, "LEFT")
    c.tools.sortText:SetPoint("LEFT", c.tools, "LEFT", 6, 0)
    c.tools.turnIn = UI.HeaderButton(c.tools, UI.ArtRef("turnin"),
        L["NAVIGATE_TO_TURNIN"], L["NEAREST_COMPLETED_QUEST"], function() QM:NavigateToNearestTurnIn() end)
    c.tools.turnIn:SetPoint("RIGHT", c.tools, "RIGHT", -4, 0)
    c.tools.journal = UI.HeaderButton(c.tools, UI.ArtRef("quests"), L["JOURNAL"], L["HELP_JOURNAL"],
        function() if QM.Journal then QM.Journal:Toggle() end end)
    c.tools.journal:SetPoint("RIGHT", c.tools.turnIn, "LEFT", -2, 0)
    c.tools.sort = UI.HeaderButton(c.tools, UI.ArtRef("sort"), L["VIEW_MENU"], function()
        local current = Settings().sortBy or "distance"
        local names = setmetatable({}, {__index = function(_, key) return QM:SortName(key) end})
        return L["SORT_BY"] .. ": " .. (names[current] or current)
    end, function(s) QM:ShowViewMenu(s) end)
    c.tools.sort:SetPoint("RIGHT", c.tools.journal, "LEFT", -2, 0)
    c.tools.buttons = {c.tools.turnIn, c.tools.journal, c.tools.sort}

    -- ------------------------------------------------------------- footer
    c.footer = CreateFrame("Frame", nil, body)
    c.footer:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
    c.footer:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    c.footer:SetHeight(STATS_H)

    -- the counters: the guide's three filters, with their numbers
    c.counts = CreateFrame("Frame", nil, c.footer)
    c.counts:SetHeight(COUNT_H)
    c.countRow = CreateFrame("Frame", nil, c.counts)
    c.countRow:SetHeight(COUNT_H)
    c.countRow:SetPoint("CENTER", c.counts, "CENTER", 0, 0)
    c.countButtons = {}
    for i, filter in ipairs(QM.Guide and QM.Guide.FILTERS or {}) do
        local b = CreateFrame("Button", nil, c.countRow)
        b:SetHeight(COUNT_H)
        b.filter = filter
        b.text = Label(b, 11, INK, "CENTER")
        b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
        b:SetScript("OnClick", function(self)
            local guide = QM.Guide
            guide:SetKindShown(self.filter.key, not guide:IsKindShown(self.filter.key))
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(L[self.filter.label], 1, 0.82, 0.3)
            GameTooltip:AddLine(L[self.filter.desc], 0.85, 0.85, 0.88, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        c.countButtons[i] = b
        if i > 1 then
            local dot = Label(c.countRow, 11, MUTED, "CENTER")
            dot:SetText("\194\183")      -- a middle dot
            b.dotBefore = dot
        end
    end

    -- Back / Pause / Next
    c.nav = CreateFrame("Frame", nil, c.footer)
    c.nav:SetHeight(NAV_H)
    c.pause = AtlasButton(c.nav, "button_atlas", true)
    c.pause:SetSize(48, NAV_H)
    c.pause:SetPoint("CENTER", c.nav, "CENTER", 0, 0)
    c.pause:SetScript("OnClick", function()
        local guide = QM.Guide
        guide:SetPaused(not guide:IsPaused())
    end)
    c.pause.tip = function()
        if QM.Guide and QM.Guide:IsPaused() then return L["ROUTE_RESUME"], L["STAGE_RESUME_DESC"] end
        return L["ROUTE_PAUSE"], L["STAGE_PAUSE_DESC"]
    end
    c.back = AtlasButton(c.nav, "button_atlas", true)
    c.back:SetPoint("TOPLEFT", c.nav, "TOPLEFT", 4, 0)
    c.back:SetPoint("BOTTOMRIGHT", c.pause, "BOTTOMLEFT", -6, 0)
    c.back:SetScript("OnClick", function() QM.Guide:StepBy(-1) end)
    c.back.tip = function() return L["ROUTE_BACK"], L["STAGE_BACK_DESC"] end
    c.forward = AtlasButton(c.nav, "button_atlas", true)
    c.forward:SetPoint("TOPLEFT", c.pause, "TOPRIGHT", 6, 0)
    c.forward:SetPoint("BOTTOMRIGHT", c.nav, "BOTTOMRIGHT", -4, 0)
    c.forward:SetScript("OnClick", function() QM.Guide:StepBy(1) end)
    c.forward.tip = function() return L["TOUR_NEXT"], L["STAGE_NEXT_DESC"] end
    -- Navigate and Skip, big
    c.actions = MakeActions(c.footer, "button_atlas")

    -- the statistics: a bar that folds a panel out above it
    c.panel = CreateFrame("Frame", nil, c.footer)
    c.panel.plate = UI.NineSlice(c.panel, UI.ArtRef("card"), 10, nil, nil, "BACKGROUND", 0)
    c.panel.plate:SetColor(0, 0, 0, 0.45)
    c.panel.lines = {}
    c.stats = AtlasButton(c.footer, "button_atlas", true)
    c.stats:SetHeight(STATS_H)
    c.stats:SetScript("OnClick", function()
        if InCombatProtected() then return end
        local s = Settings()
        s.infoExpanded = not s.infoExpanded
        Stage:Refresh()
        if QM.UpdateInfoBar then QM:UpdateInfoBar() end
    end)
    c.stats.tip = function() return L["SEC_STATS"], L["INFO_CLICK_DETAILS"] end
    c.stats.chevron = Chevron(c.stats, c.stats)
    if c.stats.chevron then
        c.stats.chevronAnchor = CreateFrame("Frame", nil, c.stats)
        c.stats.chevronAnchor:SetSize(10, 10)
        c.stats.chevronAnchor:SetPoint("RIGHT", c.stats, "RIGHT", -16, 0)
    end

    -- ------------------------------------------------ the guide tab's content
    -- (made when first drawn, on the tracker's list)

    self.chrome = c
    return c
end

-- ============================================================================
-- Showing and hiding
-- ============================================================================

function Stage:Hide()
    local c = self.chrome
    if c then
        c.tabs:Hide(); c.tools:Hide(); c.footer:Hide()
    end
    if self.holder then self.holder:Hide() end
    -- the list goes back to where the plain layout has it
    local f = Tracker()
    if self.scrollMoved and f and f.scrollFrame and f.body then
        f.scrollFrame:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -8, 3)
        self.scrollMoved = false
    end
end

-- Where the list goes: between the tabs (or the tool row) and the footer
function Stage:PlaceScroll(scroll, below)
    if not (self:Active() and self.chrome and self.chrome.tabs:IsShown()) then return false end
    local c = self.chrome
    local top = (self:Tab() == "questlog") and c.tools or c.tabs
    scroll:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 2, -2)
    scroll:SetPoint("BOTTOMRIGHT", c.footer, "TOPRIGHT", -8, 4)
    self.scrollMoved = true
    return true
end

-- ---------------------------------------------------------------- the bar
-- Every layout but the stage one: Navigate and Skip on a bar under the list
-- (the stage layout has them in its footer)

function Stage:BarWanted()
    if self:Wanted() or Stage.ActionPlace() ~= "foot" then return false end
    local f = Tracker()
    if not f or f.minimized then return false end
    if not self:GuideAvailable() then return false end
    -- an imported route that is playing stands in for the guide
    local engine = QM.Routes and QM.Routes.Engine
    if engine and engine.IsActive then
        local ok, active = pcall(engine.IsActive, engine)
        local routes = QM.db and QM.db.profile and QM.db.profile.routes
        if ok and active and not (routes and routes.showInTracker == false) then return false end
    end
    return true
end

function Stage:PlainBar()
    local f = Tracker()
    if not (f and f.body and f.scrollFrame) then return end
    local wanted = self:BarWanted()
    local bar = self.bar
    if wanted and not bar then
        -- no new frame under a protected window in a fight
        if InCombatProtected() then return end
        bar = CreateFrame("Frame", nil, f.body)
        bar:SetHeight(ACT_H + 2)
        bar:SetPoint("BOTTOMLEFT", f.body, "BOTTOMLEFT", 2, 1)
        bar:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -2, 1)
        bar.actions = MakeActions(bar, nil)
        bar.actions.frame:SetPoint("CENTER", bar, "CENTER", 0, 0)
        self.bar = bar
    end
    if InCombatProtected() then return end
    if bar then bar:SetShown(wanted) end
    if wanted then RefreshActions(bar.actions, FontSize()) end
    if f.infoBar and not self:Active() then
        QM.Tracker.PlaceInfo(f, UI.IsAstral() and not f.minimized, bar)
    end
end

-- The window is tall enough for the tabs, the card and the footer
function Stage:SizeWindow()
    local f = Tracker()
    local profile = QM.db and QM.db.profile and QM.db.profile.tracker
    if not (f and profile) or profile.stageSized then return end
    profile.stageSized = true
    local s = Settings()
    if (tonumber(s.height) or 0) < MIN_HEIGHT then
        s.height = MIN_HEIGHT
        if (f:GetHeight() or 0) < MIN_HEIGHT and not InCombatProtected() then f:SetHeight(MIN_HEIGHT) end
    end
end

-- At the start of every tracker update: builds and shows the chrome (or puts
-- it away) and says which tab is on. nil: the plain layout.
function Stage:Prepare()
    if not self:Active() then
        self:Hide()
        self:PlainBar()
        return nil
    end
    self:PlainBar()      -- puts the plain bar away
    local c = self:Build()
    if not c then return nil end
    self:SizeWindow()
    c.tabs:Show()
    c.footer:Show()
    self:Refresh()
    return self:Tab()
end

-- Everything that follows the tab, the guide and the numbers: the tab states,
-- the tool row, the footer
function Stage:Refresh()
    local c = self.chrome
    if not (c and self:Active()) then return end
    -- Under a protected window nothing is moved in a fight
    if InCombatProtected() then return end
    local f = Tracker()
    local tab = self:Tab()
    local guideOn = self:GuideAvailable()
    local fs = FontSize()
    local gold = GoldColour()

    -- the tabs: under the level line, or at the top where it is hidden
    local info = f.infoBar
    c.tabs:ClearAllPoints()
    if info and info:IsShown() then
        c.tabs:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -2)
        c.tabs:SetPoint("TOPRIGHT", info, "BOTTOMRIGHT", 0, -2)
    else
        c.tabs:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -2)
        c.tabs:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", 0, -2)
    end
    for key, b in pairs(c.tabButtons) do
        b.active = (key == tab)
        local wanted = key == "questlog" or guideOn
        b:SetEnabled(wanted)
        local colour = b.active and gold or INK
        local icon = UI.Art(b.def.icon)
        SetLabel(b, b.def.label(), fs + 1, colour, icon)
        if b.icon then Tint(b.icon, colour[1], colour[2], colour[3]) end
        Skin(b)
    end

    -- the tool row of the quest log
    c.tools:ClearAllPoints()
    c.tools:SetPoint("TOPLEFT", c.tabs, "BOTTOMLEFT", 0, -2)
    c.tools:SetPoint("TOPRIGHT", c.tabs, "BOTTOMRIGHT", 0, -2)
    c.tools:SetShown(tab == "questlog")
    if tab == "questlog" then
        local names = setmetatable({}, {__index = function(_, key) return QM:SortName(key) end})
        local current = Settings().sortBy or "distance"
        Restyle(c.tools.sortText, math.max(9, fs - 1), MUTED)
        c.tools.sortText:SetText(L["SORT_BY"] .. ": " .. (names[current] or current))
    end

    self:RefreshFooter(tab)

    -- the list between them (UpdateInfoBar and the minimise code move it too)
    if f.scrollFrame then self:PlaceScroll(f.scrollFrame, tab == "questlog" and c.tools or c.tabs) end
end

-- ============================================================================
-- The footer
-- ============================================================================

-- What the statistics show: the details the level line used to fold out, and
-- the chips the info bar no longer carries
function Stage:StatsRows()
    local rows = QM.InfoPanelRows and QM:InfoPanelRows() or {}
    local extra = {}
    local x = QM.InfoBarXP and QM:InfoBarXP()
    if x and x.rested and x.rested > 0 then
        extra[#extra + 1] = {L["RESTED_XP"], "|cFF86A8FF" .. Short(x.rested) .. "|r"}
    end
    local p = QM.db and QM.db.profile
    if p and p.zoneProgress and p.zoneProgress.enabled and p.zoneProgress.showInTracker and QM.GetZoneProgress then
        local zone = GetRealZoneText and GetRealZoneText() or L["UNKNOWN"]
        local done, total = QM:GetZoneProgress(zone)
        if total and total > 0 then
            extra[#extra + 1] = {zone, string.format("%d/%d", done or 0, total)}
        end
    end
    if p and p.reputation and p.reputation.enabled and p.reputation.showInTracker
        and QM.GetTrackedReputations and QM.FormatReputation then
        for _, rep in ipairs(QM:GetTrackedReputations() or {}) do
            extra[#extra + 1] = {rep.name, QM:FormatReputation(rep)}
        end
    end
    for i = #extra, 1, -1 do table.insert(rows, 1, extra[i]) end
    return rows
end

local function PanelLines(c, rows, width)
    local fs = math.max(9, FontSize() - 1)
    local cols = width >= 300 and 2 or 1
    local colWidth = (width - 20 - (cols - 1) * 12) / cols
    local lineH = fs + 6
    for i, r in ipairs(rows) do
        local line = c.panel.lines[i]
        if not line then
            line = {label = Label(c.panel, fs, MUTED, "LEFT"), value = Label(c.panel, fs, INK, "RIGHT")}
            c.panel.lines[i] = line
        end
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local left = 10 + col * (colWidth + 12)
        local top = -(8 + row * lineH)
        Restyle(line.label, fs, MUTED)
        Restyle(line.value, fs, INK)
        line.value:SetText(r[2] or "-")
        line.label:SetText(r[1] or "")
        line.value:ClearAllPoints()
        line.value:SetPoint("TOPRIGHT", c.panel, "TOPLEFT", left + colWidth, top)
        line.label:ClearAllPoints()
        line.label:SetPoint("TOPLEFT", c.panel, "TOPLEFT", left, top)
        line.label:SetPoint("RIGHT", line.value, "LEFT", -6, 0)
        line.label:SetHeight(lineH)
        line.label:Show()
        line.value:Show()
    end
    for i = #rows + 1, #c.panel.lines do
        c.panel.lines[i].label:Hide()
        c.panel.lines[i].value:Hide()
    end
    return 16 + math.ceil(#rows / cols) * lineH
end

function Stage:RefreshFooter(tab)
    local c = self.chrome
    local f = Tracker()
    local guide = QM.Guide
    local fs = FontSize()
    local gold = GoldColour()
    local width = (f:GetWidth() or 360) - 2 * (UI.Look("frameInset", 3))
    -- Settings > Tracker > Info bar "Statistics in the tracker" (off): no statistics
    -- button and no panel in the footer; they are in the journal
    local statsOn = Settings().sessionStats == true
    local expanded = statsOn and Settings().infoExpanded and true or false

    -- ---- statistics
    c.stats:SetShown(statsOn)
    c.stats:ClearAllPoints()
    c.stats:SetPoint("BOTTOMLEFT", c.footer, "BOTTOMLEFT", 4, 0)
    c.stats:SetPoint("BOTTOMRIGHT", c.footer, "BOTTOMRIGHT", -4, 0)
    c.stats:SetHeight(STATS_H)
    Restyle(c.stats.text, fs, INK)
    c.stats.text:SetText(L["SEC_STATS"])
    c.stats.text:ClearAllPoints()
    c.stats.text:SetPoint("LEFT", c.stats, "LEFT", 46, 0)
    c.stats.text:SetJustifyH("LEFT")
    c.stats.icon:ClearAllPoints()
    c.stats.icon:SetPoint("LEFT", c.stats, "LEFT", 24, 0)
    c.stats.icon:SetSize(fs + 3, fs + 3)
    c.stats.icon:SetTexture(UI.Art("stats"))
    Tint(c.stats.icon, 1, 1, 1)
    c.stats.icon:Show()
    if c.stats.chevron and c.stats.chevronAnchor then
        c.stats.chevron.anchor = c.stats.chevronAnchor
        local make = QM.Tracker and QM.Tracker.SetChevron
        if make then make(c.stats.chevron, not expanded, 8, gold[1], gold[2], gold[3], 0.9) end
    end
    Skin(c.stats)

    local y = statsOn and (STATS_H + GAP) or 0
    -- ---- the folded-out panel
    local panelH = 0
    if expanded then
        panelH = PanelLines(c, self:StatsRows(), width)
        c.panel:ClearAllPoints()
        c.panel:SetPoint("BOTTOMLEFT", c.footer, "BOTTOMLEFT", 4, y)
        c.panel:SetPoint("BOTTOMRIGHT", c.footer, "BOTTOMRIGHT", -4, y)
        c.panel:SetHeight(panelH)
        c.panel:Show()
        y = y + panelH + GAP
    else
        c.panel:Hide()
    end

    -- ---- the guide's controls, on its tab only
    local guideTab = tab == "guide"
    local barOn = Stage.ActionBarOn()
    c.nav:SetShown(guideTab)
    c.actions.frame:SetShown(guideTab and barOn)
    c.counts:SetShown(guideTab)
    if guideTab then
        c.nav:ClearAllPoints()
        c.nav:SetPoint("BOTTOMLEFT", c.footer, "BOTTOMLEFT", 0, y)
        c.nav:SetPoint("BOTTOMRIGHT", c.footer, "BOTTOMRIGHT", 0, y)
        y = y + NAV_H + GAP

        if barOn then
            c.actions.frame:ClearAllPoints()
            c.actions.frame:SetPoint("BOTTOM", c.footer, "BOTTOM", 0, y)
            RefreshActions(c.actions, fs)
            y = y + ACT_H + GAP
        end

        local paused = guide:IsPaused()
        local canBack, canNext = guide:CanStep(-1), guide:CanStep(1)
        local accent = gold
        SetLabel(c.back, L["ROUTE_BACK"], fs + 1, accent, UI.Art("back"))
        SetLabel(c.forward, L["TOUR_NEXT"], fs + 1, accent, UI.Art("next"), true)
        SetLabel(c.pause, "", fs, accent, UI.Art(paused and "play" or "pause"))
        c.back:SetEnabled(canBack)
        c.forward:SetEnabled(canNext)
        for _, b in ipairs({c.back, c.forward, c.pause}) do
            local on = b:IsEnabled()
            Tint(b.icon, 1, 1, 1, on and 1 or 0.45)
            b.text:SetAlpha(on and 1 or 0.45)
            Skin(b)
        end

        c.counts:ClearAllPoints()
        c.counts:SetPoint("BOTTOMLEFT", c.footer, "BOTTOMLEFT", 0, y)
        c.counts:SetPoint("BOTTOMRIGHT", c.footer, "BOTTOMRIGHT", 0, y)
        y = y + COUNT_H + GAP
        self:RefreshCounters()
    end
    -- Never 0 (2.33.2): to the game a height of 0 is no height - the footer had no top edge,
    -- and the list, anchored to it, was not drawn (the quest log tab with the statistics
    -- off, the default since 2.30.0, stayed empty)
    c.footer:SetHeight(math.max(1, y))
end

-- "3 turn-ins - 9 active - 3 to pick up": the number in the kind's colour, the
-- words as the line's; a kind left out of the guide is dimmed (a click brings
-- it back)
local COUNT_KEYS = {ready = "STAGE_COUNT_READY", progress = "STAGE_COUNT_PROGRESS", accept = "STAGE_COUNT_ACCEPT"}
local COUNT_COLOURS = {ready = GREEN, accept = BLUE}

function Stage:RefreshCounters()
    local c = self.chrome
    local guide = QM.Guide
    local counts = guide.counts or {}
    local fs = math.max(10, FontSize())
    local x, previous = 0, nil
    for i, b in ipairs(c.countButtons) do
        local key = b.filter.key
        local n = counts[key] or 0
        -- "progress" is the theme's colour, asked for now and not when the file was loaded
        local colour = (key == "progress" and {UI.Accent()}) or COUNT_COLOURS[key] or INK
        local text = string.format(L[COUNT_KEYS[key]], n)
        text = text:gsub("(%d+)", Hex(colour) .. "%1|r" .. Hex(INK), 1)
        Restyle(b.text, fs, INK)
        b.text:SetText(Hex(INK) .. text .. "|r")
        local on = guide:IsKindShown(key)
        b.text:SetAlpha(on and 1 or 0.4)
        local w = math.ceil((b.text:GetStringWidth() or 40)) + 8
        b:SetWidth(w)
        b:ClearAllPoints()
        if b.dotBefore then
            b.dotBefore:ClearAllPoints()
            b.dotBefore:SetPoint("LEFT", previous, "RIGHT", 0, 0)
            b.dotBefore:SetWidth(14)
            b.dotBefore:Show()
            b:SetPoint("LEFT", b.dotBefore, "RIGHT", 0, 0)
            x = x + 14
        else
            b:SetPoint("LEFT", c.countRow, "LEFT", 0, 0)
        end
        x = x + w
        previous = b
    end
    c.countRow:SetWidth(math.max(1, x))
end

-- ============================================================================
-- The guide tab: "Step n of N", the card, "Then"
-- ============================================================================

local function Rule(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    UI.SetArt(line, "divider")
    line:SetHeight(8)
    return line
end

local function PaintRule(line)
    local c = UI.Look("sectionLine", {0.45, 0.31, 0.18, 0.75})
    line:SetVertexColor(c[1], c[2], c[3], c[4])
end

-- One clickable line of the list: symbol, words, distance
local function MakeRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.06)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.level = Label(row, 10, MUTED, "RIGHT")
    row.right = Label(row, 10, MUTED, "RIGHT")
    row.text = Label(row, 11, INK, "LEFT")
    row:SetScript("OnClick", function(self, button)
        -- a click goes where the plan goes: the stepping by hand is over
        QM.Guide.manualStop = nil
        QM.Guide.RowClick(self, button)
    end)
    row:SetScript("OnEnter", QM.Guide.RowEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- spec: line (a DisplayLines line), muted, accent
local function FillRow(row, line, o)
    local fs = FontSize()
    local guide = QM.Guide
    local gold = GoldColour()
    row.kind, row.step, row.stepIndex = line.kind, line.step, line.index
    row.place, row.stop = line.place, line.stop

    local texture = line.icon and guide.IconTexture(line.icon)
    row.icon:ClearAllPoints()
    if texture then
        row.icon:SetTexture(texture)
        row.icon:SetSize(fs + 3, fs + 3)
        row.icon:SetPoint("LEFT", row, "LEFT", o.indent or 8, 0)
        local r, g, b = 1, 1, 1
        if line.done then r, g, b = GREEN[1], GREEN[2], GREEN[3] end
        Tint(row.icon, r, g, b, o.muted and 0.75 or 1)
        row.icon:Show()
    else
        row.icon:Hide()
    end

    -- the distance on the right
    Restyle(row.right, math.max(9, fs - 1), o.accent and gold or MUTED)
    row.right:SetText(line.right or "")
    row.right:ClearAllPoints()
    row.right:SetPoint("RIGHT", row, "RIGHT", -8, 0)

    -- the quest's level, coloured by difficulty
    row.level:ClearAllPoints()
    local left = row.right
    if line.level and line.level > 0 then
        Restyle(row.level, math.max(9, fs - 1), MUTED)
        row.level:SetText(tostring(line.level))
        local r, g, b = guide.LevelColourOf(line.level)
        row.level:SetTextColor(r, g, b)
        row.level:SetPoint("RIGHT", row.right, "LEFT", (line.right and line.right ~= "") and -8 or 0, 0)
        row.level:SetWidth(18)
        row.level:Show()
        left = row.level
    else
        row.level:SetText("")
        row.level:Hide()
    end

    -- the words
    local text = line.title or line.text or ""
    if line.count then text = text .. "  " .. Hex(gold) .. line.count .. "|r" end
    if line.more and line.more > 0 then text = text .. "  " .. Hex(MUTED) .. "+" .. line.more .. "|r" end
    local colour = o.muted and {INK[1] * 0.82, INK[2] * 0.82, INK[3] * 0.82} or INK
    if line.done then colour = {GREEN[1] * 1.1, GREEN[2] * 1.1, GREEN[3] * 1.1} end
    Restyle(row.text, o.big and (fs + 1) or fs, colour)
    row.text:SetText(UI.ToneText and UI.ToneText(text) or text)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", texture and row.icon or row, texture and "RIGHT" or "LEFT", texture and 6 or (o.indent or 8), 0)
    row.text:SetPoint("RIGHT", left, "LEFT", -6, 0)
    row:Show()
end

-- What the stop is about, as the card's heading, and the symbol for it
local function ActionTitle(head, actions)
    local guide = QM.Guide
    local K = guide.Kinds
    local pick
    for _, line in ipairs(actions) do
        if line.kind == "action" and not line.done then pick = line break end
    end
    pick = pick or actions[1]
    local step = pick and pick.step
    if not step then return head.title or "", head.icon end
    if step.kind == K.TURNIN then return L["STAGE_ACT_TURNIN"], K.TURNIN end
    if step.kind == K.ACCEPT then return L["STAGE_ACT_ACCEPT"], K.ACCEPT end
    local quest = QM.activeQuests and QM.activeQuests[step.questId]
    local obj = quest and quest.objectives and quest.objectives[step.objIndex]
    local kind = obj and obj.type
    if kind == "monster" then return L["STAGE_ACT_KILL"], K.OBJECTIVE end
    if kind == "item" then return L["STAGE_ACT_COLLECT"], K.OBJECTIVE end
    if kind == "object" then return L["STAGE_ACT_OBJECT"], K.OBJECTIVE end
    return L["STAGE_ACT_GO"], K.OBJECTIVE
end

local function Holder(self, parent)
    local h = self.holder
    if h then
        if h:GetParent() ~= parent then h:SetParent(parent) end
        return h
    end
    h = CreateFrame("Frame", "QuestMasterStageBlock", parent)
    h.rows, h.thenRows = {}, {}

    -- "Step n of N"
    h.step = CreateFrame("Frame", nil, h)
    h.step.text = Label(h.step, 10, GoldColour(), "LEFT")
    h.step.text:SetPoint("LEFT", h.step, "LEFT", 4, 3)
    h.step.rule = Rule(h.step)
    h.step.rule:SetPoint("BOTTOMLEFT", h.step, "BOTTOMLEFT", 0, 0)
    h.step.rule:SetPoint("BOTTOMRIGHT", h.step, "BOTTOMRIGHT", 0, 0)

    -- the card
    -- A click on the card is a click on the stop: the arrow goes there
    local card = CreateFrame("Button", nil, h)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    card:SetScript("OnClick", function(self, button)
        QM.Guide.manualStop = nil
        QM.Guide.RowClick(self, button)
    end)
    card:SetScript("OnEnter", QM.Guide.RowEnter)
    card:SetScript("OnLeave", function() GameTooltip:Hide() end)
    card.plate = UI.NineSlice(card, UI.ArtRef("goal_plate"), 28, 0.25, 0.25, "BACKGROUND", 0)
    card.portrait = CreateFrame("Frame", nil, card)
    card.portrait:SetSize(46, 46)
    card.portrait:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    card.portrait.plate = UI.NineSlice(card.portrait, UI.ArtRef("card"), 10, nil, nil, "BACKGROUND", 1)
    card.portrait.plate:SetColor(0, 0, 0, 0.6)
    card.portrait.icon = card.portrait:CreateTexture(nil, "ARTWORK")
    card.portrait.icon:SetSize(28, 28)
    card.portrait.icon:SetPoint("CENTER")
    card.title = Label(card, 14, GoldColour(), "LEFT")
    card.subject = Label(card, 12, INK, "LEFT")
    card.dist = Label(card, 12, GoldColour(), "RIGHT")
    card.rule = Rule(card)
    card.rows = {}
    h.card = card

    -- "Then"
    h.after = CreateFrame("Frame", nil, h)
    h.after.text = Label(h.after, 10, GoldColour(), "LEFT")
    h.after.text:SetPoint("LEFT", h.after, "LEFT", 4, 3)
    h.after.rule = Rule(h.after)
    h.after.rule:SetPoint("BOTTOMLEFT", h.after, "BOTTOMLEFT", 0, 0)
    h.after.rule:SetPoint("BOTTOMRIGHT", h.after, "BOTTOMRIGHT", 0, 0)

    h.note = Label(h, 11, MUTED, "LEFT")
    h.note:SetWordWrap(true)
    self.holder = h
    return h
end

local function Row(pool, parent, i)
    local row = pool[i]
    if not row then
        row = MakeRow(parent)
        pool[i] = row
    end
    return row
end

function Stage:HideContent()
    if self.holder then self.holder:Hide() end
end

-- Drawn into the tracker's list at yOffset; returns the height it took
function Stage:Render(parent, yOffset)
    local guide = QM.Guide
    local h = Holder(self, parent)
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -(yOffset + 2))
    h:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, -(yOffset + 2))

    local fs = FontSize()
    local gold = GoldColour()
    local lines, stopNumber, stopCount = guide:DisplayLines()

    -- sort the lines into their places
    local head, doneLine
    local actions, nexts, extras = {}, {}, {}
    for _, line in ipairs(lines) do
        local kind = line.kind
        if (kind == "stop" or kind == "zone") and not head then head = line
        elseif kind == "action" or kind == "hub" then actions[#actions + 1] = line
        elseif kind == "next" then nexts[#nexts + 1] = line
        elseif kind == "done" then doneLine = line
        else extras[#extras + 1] = line end
    end

    local used = 0

    -- ---------------------------------------------------- "Step n of N"
    h.step:ClearAllPoints()
    h.step:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
    h.step:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, 0)
    h.step:SetHeight(STEP_H)
    local stepText
    if stopCount > 0 then
        stepText = string.format(L["STAGE_STEP_OF"], math.min(stopNumber or stopCount, stopCount), stopCount)
    else
        stepText = L["GUIDE_TITLE"]
    end
    stepText = Upper(stepText)
    if guide:IsPaused() then stepText = stepText .. "  " .. Hex(MUTED) .. Upper(L["ROUTE_PAUSED"]) .. "|r" end
    Restyle(h.step.text, math.max(9, fs - 1), gold)
    h.step.text:SetText(stepText)
    PaintRule(h.step.rule)
    h.step.text:ClearAllPoints()
    h.step.text:SetPoint("LEFT", h.step, "LEFT", 4, 3)
    h.step.text:SetPoint("RIGHT", h.step, "RIGHT", -4, 3)
    h.step:Show()
    used = STEP_H + 4

    -- --------------------------------------------------------- the card
    local card = h.card
    if head then
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -used)
        card:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -used)

        local title, icon
        if head.kind == "zone" then
            title, icon = head.title or "", "zone"
        else
            title, icon = ActionTitle(head, actions)
        end
        Restyle(card.title, fs + 3, gold)
        card.title:SetText(title)
        card.portrait.icon:SetTexture(guide.IconTexture(icon))
        Tint(card.portrait.icon, 1, 1, 1)
        Restyle(card.subject, fs + 1, INK)
        local subject = head.kind == "zone" and (head.sub and (L["LVL_PREFIX"] .. " " .. head.sub) or "") or head.title or ""
        if head.more and head.more > 0 then subject = subject .. "  " .. Hex(MUTED) .. "+" .. head.more .. "|r" end
        card.subject:SetText(subject)
        Restyle(card.dist, fs + 1, gold)
        card.dist:SetText(head.right or "")
        card.place, card.stop = head.place, head.stop
        card.kind, card.step, card.stepIndex = head.kind, head.step, head.index
        card.dist:ClearAllPoints()
        card.dist:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -22)
        card.title:ClearAllPoints()
        card.title:SetPoint("TOPLEFT", card.portrait, "TOPRIGHT", 10, -1)
        card.title:SetPoint("RIGHT", card.dist, "LEFT", -6, 0)
        card.subject:ClearAllPoints()
        card.subject:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -5)
        card.subject:SetPoint("RIGHT", card.dist, "LEFT", -6, 0)

        -- what is to be done there
        local y = 14 + 46 + 8
        card.rule:ClearAllPoints()
        card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -y)
        card.rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -y)
        PaintRule(card.rule)
        card.rule:SetShown(#actions > 0)
        y = y + 8
        for i, line in ipairs(actions) do
            local row = Row(card.rows, card, i)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -y)
            row:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -y)
            row:SetHeight(ROW_H - 2)
            FillRow(row, line, {accent = true})
            y = y + ROW_H - 2
        end
        for i = #actions + 1, #card.rows do card.rows[i]:Hide() end
        local cardH = y + 14
        card:SetHeight(cardH)
        card:Show()
        used = used + cardH + 6
    else
        card:Hide()
        -- nothing to do here: say so, in words
        local text = doneLine and doneLine.text
            or (guide:FilterActive() and L["GUIDE_FILTERED_EMPTY"]) or L["GUIDE_NO_STEPS"]
        Restyle(h.note, fs, MUTED)
        h.note:SetText(text)
        h.note:ClearAllPoints()
        h.note:SetPoint("TOPLEFT", h, "TOPLEFT", 6, -used)
        h.note:SetPoint("TOPRIGHT", h, "TOPRIGHT", -6, -used)
        h.note:SetHeight(fs * 3)
        used = used + fs * 3 + 6
    end
    if head then h.note:SetText("") end
    h.note:SetShown(head == nil)

    -- ------------------------------------------------------------ "Then"
    local nextCount = 0
    if #nexts > 0 then
        h.after:ClearAllPoints()
        h.after:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -used)
        h.after:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -used)
        h.after:SetHeight(THEN_H)
        Restyle(h.after.text, math.max(9, fs - 1), gold)
        h.after.text:SetText(Upper(L["DESIGN_SECTION_THEN"]))
        PaintRule(h.after.rule)
        h.after:Show()
        used = used + THEN_H + 2
        for i, line in ipairs(nexts) do
            local row = Row(h.thenRows, h, i)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", h, "TOPLEFT", 2, -used)
            row:SetPoint("TOPRIGHT", h, "TOPRIGHT", -2, -used)
            row:SetHeight(ROW_H)
            FillRow(row, line, {muted = true})
            used = used + ROW_H
            nextCount = i
        end
        used = used + 4
    else
        h.after:Hide()
    end
    for i = nextCount + 1, #h.thenRows do h.thenRows[i]:Hide() end

    -- ------------------------------------- notes: unplaced quests, the group
    local extraCount = 0
    for i, line in ipairs(extras) do
        local row = Row(h.rows, h, i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", h, "TOPLEFT", 2, -used)
        row:SetPoint("TOPRIGHT", h, "TOPRIGHT", -2, -used)
        row:SetHeight(ROW_H)
        line.title = line.title or line.text
        FillRow(row, line, {muted = true})
        used = used + ROW_H
        extraCount = i
    end
    for i = extraCount + 1, #h.rows do h.rows[i]:Hide() end

    h:SetHeight(used)
    h:Show()

    -- a new stop: the card slides in (not on the first draw)
    local key = head and (head.kind .. ":" .. tostring(head.index or "") .. ":" .. tostring(head.title or ""))
    if key and h.lastKey and h.lastKey ~= key and UI.FadeIn then UI.FadeIn(card, 0.22, 10) end
    h.lastKey = key

    if QM.ShowTip and stopCount > 0 then QM:ShowTip("guide", h.step) end
    return used + 2
end

-- The distances while the player walks: only the words, every second
function Stage:RefreshDistances()
    local h = self.holder
    if not (h and h:IsShown()) then return end
    local guide = QM.Guide
    local function Update(owner, fontString)
        local place = owner.place
        if not place then return false end
        if owner.stop then
            local x, y, mapId = guide:StopPlace(owner.stop)
            if x ~= place.x or y ~= place.y or mapId ~= place.mapId then
                guide:Refresh()
                return true
            end
        end
        local text = guide.DistanceOf(place.x, place.y, place.mapId) or ""
        if text ~= (fontString:GetText() or "") then fontString:SetText(text) end
        return false
    end
    if h.card:IsShown() and Update(h.card, h.card.dist) then return end
    for _, row in ipairs(h.thenRows) do
        if row:IsShown() and Update(row, row.right) then return end
    end
    for _, row in ipairs(h.rows) do
        if row:IsShown() and Update(row, row.right) then return end
    end
end

-- ============================================================================
-- What the level line keeps
-- ============================================================================

-- The info bar's chips: only a warning (bags, repair) stays beside the bar;
-- the rest is in the statistics
function Stage:FilterChips(list)
    local kept = {}
    for _, chip in ipairs(list or {}) do
        -- (3.7.0: and what is only reached here, the diary)
        if chip.warn or chip.keep then kept[#kept + 1] = chip end
    end
    return kept
end

-- The level line: "Level 8   91%   4,963 / 5,400"
function Stage:LevelLine(x)
    local gold = Hex(GoldColour())
    local pct = math.floor(x.xp / x.max * 100)
    return string.format("%s%s|r   %s%d%%|r   %s%s / %s|r", gold, string.format(L["INFO_LEVEL"], x.level),
        Hex(INK), pct, Hex(MUTED), Grouped(x.xp), Grouped(x.max))
end
