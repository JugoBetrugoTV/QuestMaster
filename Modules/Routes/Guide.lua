--[[
    QuestMaster Routes - "How to write a route"
    -------------------------------------------
    A guide in the game for someone who wants to write a route and has never
    seen the editor: thirteen short chapters, a list on the left, the text on
    the right, Back and Next below. It is opened from the Routes tab, from the
    route editor and with /qm route guide.

    The texts are in the language files (HOWTO_1 .. HOWTO_13, titles HOWTO_T1 ..
    HOWTO_T13). Wherever a text names a button or a field it writes {KEY} with
    the locale key of that label, and the key is replaced by the label as the
    game shows it in the chosen language, in gold - so the guide can never name a
    button differently from the button itself.

    The window holds no state but the chapter being read.
]]

local addonName, QM = ...
-- The colour theme's accent (2.66.0): gold on the default theme, as ever
local function AccentCode() return QM.UI and QM.UI.AccentCode and QM.UI.AccentCode() or "|cFFFFD700" end
-- Throwaway values stay in this file: writing the global "_" taints
local _
local L = QM.L

QM.Routes = QM.Routes or {}
local Routes = QM.Routes

local HowTo = {}
Routes.HowTo = HowTo

local COUNT = 13
HowTo.CHAPTERS = {}
for n = 1, COUNT do
    HowTo.CHAPTERS[n] = {title = "HOWTO_T" .. n, text = "HOWTO_" .. n}
end

local WIDTH, HEIGHT = 720, 520
local LIST_W = 196
local PAD = 12

local Frame
local current = 1

-- {KEY} -> the label of that key, in gold. A key the language does not have stays as written.
function HowTo.Expand(text)
    text = tostring(text or "")
    return (text:gsub("{([%u%d_]+)}", function(key)
        local label = L[key]
        if type(label) == "string" and label ~= key then
            return AccentCode() .. label .. "|r"
        end
        return key
    end))
end

function HowTo:ChapterTitle(n)
    local entry = self.CHAPTERS[n]
    return entry and L[entry.title] or ""
end

function HowTo:ChapterText(n)
    local entry = self.CHAPTERS[n]
    return entry and self.Expand(L[entry.text]) or ""
end

local function Palette()
    local UI = QM.OptionsUI
    return (UI and UI.COLORS) or {
        bgDark = {0.07, 0.07, 0.09}, gold = {1, 0.82, 0}, border = {0.3, 0.3, 0.35},
        textWhite = {0.95, 0.95, 0.97}, textGray = {0.75, 0.76, 0.8}, textMuted = {0.5, 0.5, 0.55},
    }, (UI and UI.FONT_SIZES) or {large = 14, normal = 11, small = 10}
end

-- A flat button: dark, a hairline, gold under the mouse
local function MakeButton(parent, width, height, text, onClick)
    local COLORS = Palette()
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width, height)
    button:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    button.label = button:CreateFontString(nil, "OVERLAY")
    button.label:SetFont(QM:GetFont(), 11, "")
    button.label:SetPoint("LEFT", 8, 0)
    button.label:SetPoint("RIGHT", -8, 0)
    button.label:SetJustifyH("LEFT")
    button.label:SetWordWrap(false)
    button.label:SetText(text or "")
    local plate = QM.UI.NineSlice(button, QM.UI.ArtRef("classic_zone"), 7, nil, nil, "BACKGROUND", 2)
    function button:Paint(selected, hover)
        plate:SetAlpha(selected and 1 or hover and 0.72 or 0.32)
        if selected then
            self:SetBackdropColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.16)
            self:SetBackdropBorderColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 0.7)
            self.label:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        else
            self:SetBackdropColor(1, 1, 1, hover and 0.09 or 0.04)
            self:SetBackdropBorderColor(1, 1, 1, hover and 0.3 or 0.1)
            self.label:SetTextColor(COLORS.textWhite[1], COLORS.textWhite[2], COLORS.textWhite[3])
        end
    end
    button:SetScript("OnEnter", function(self) self.hover = true; self:Paint(self.selected, true) end)
    button:SetScript("OnLeave", function(self) self.hover = false; self:Paint(self.selected, false) end)
    button:SetScript("OnClick", onClick)
    button:Paint(false, false)
    return button
end

local function Build()
    if Frame then return Frame end
    local COLORS, FONT_SIZES = Palette()

    local frame = CreateFrame("Frame", "QuestMasterRouteHowTo", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    if QM.GetBackdrop then frame:SetBackdrop(QM:GetBackdrop("panel")) end
    QM.UI.WindowTrim(frame)
    frame:SetBackdropColor(COLORS.bgDark[1], COLORS.bgDark[2], COLORS.bgDark[3], 0.98)
    frame:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    frame:Hide()
    -- Escape closes it
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterRouteHowTo") end

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(QM:GetHeaderFont(), FONT_SIZES.large, "")
    QM.UI.GuildBand(frame, 27, 4)
    QM.UI.GuildBadge(frame, "guild_quill", 25, 10, 5)
    frame.title:SetPoint("TOPLEFT", 41, -11)
    frame.title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    local close = QM.UI.CloseButton(frame)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() HowTo:Hide() end)

    -- The chapters, down the left
    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", PAD, -40)
    frame.list:SetSize(LIST_W, HEIGHT - 40 - PAD - 34)
    frame.buttons = {}
    for n = 1, COUNT do
        local button = MakeButton(frame.list, LIST_W, 24, "", function() HowTo:Select(n) end)
        button:SetPoint("TOPLEFT", 0, -(n - 1) * 26)
        button.chapter = n
        frame.buttons[n] = button
    end

    -- The text, on the right
    local scroll = QM.UI.ScrollFrame(frame, "QuestMasterRouteHowToScroll")
    scroll:SetPoint("TOPLEFT", PAD + LIST_W + 14, -40)
    scroll:SetPoint("BOTTOMRIGHT", -PAD - 24, PAD + 34)
    frame.scroll = scroll
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - LIST_W - 2 * PAD - 50, 10)
    scroll:SetScrollChild(content)
    frame.content = content

    frame.heading = content:CreateFontString(nil, "OVERLAY")
    frame.heading:SetFont(QM:GetHeaderFont(), FONT_SIZES.large, "")
    frame.heading:SetPoint("TOPLEFT", 0, 0)
    frame.heading:SetWidth(content:GetWidth())
    frame.heading:SetJustifyH("LEFT")
    frame.heading:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    frame.body = content:CreateFontString(nil, "OVERLAY")
    frame.body:SetFont(QM:GetFont(), FONT_SIZES.normal, "")
    frame.body:SetPoint("TOPLEFT", frame.heading, "BOTTOMLEFT", 0, -10)
    frame.body:SetWidth(content:GetWidth())
    frame.body:SetJustifyH("LEFT")
    frame.body:SetJustifyV("TOP")
    frame.body:SetSpacing(3)
    frame.body:SetTextColor(COLORS.textGray[1], COLORS.textGray[2], COLORS.textGray[3])

    -- Back and Next, and where the reader is
    frame.back = MakeButton(frame, 90, 24, L["ROUTE_BACK"], function() HowTo:Select(current - 1) end)
    frame.back:SetPoint("BOTTOMLEFT", PAD + LIST_W + 14, PAD)
    frame.back.label:SetJustifyH("CENTER")
    frame.forward = MakeButton(frame, 90, 24, L["TOUR_NEXT"], function() HowTo:Select(current + 1) end)
    frame.forward:SetPoint("BOTTOMRIGHT", -PAD - 24, PAD)
    frame.forward.label:SetJustifyH("CENTER")
    frame.counter = frame:CreateFontString(nil, "OVERLAY")
    frame.counter:SetFont(QM:GetFont(), FONT_SIZES.small, "")
    frame.counter:SetPoint("BOTTOM", frame.scroll, "BOTTOM", 0, -30)
    frame.counter:SetTextColor(COLORS.textMuted[1], COLORS.textMuted[2], COLORS.textMuted[3])

    -- Bigger or smaller: the chapter's text is wrapped to the new width (2.30.0)
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(frame, {key = "routeHowTo", minW = WIDTH, minH = HEIGHT, onSize = function(f, w, h)
            local width = math.max(200, (w or WIDTH) - LIST_W - 2 * PAD - 50)
            content:SetWidth(width)
            f.heading:SetWidth(width)
            f.body:SetWidth(width)
            f.list:SetHeight(math.max(100, (h or HEIGHT) - 40 - PAD - 34))
            if Frame then HowTo:Draw() end
        end})
    end

    Frame = frame
    return frame
end

-- The chapter as the language says it, in the window
function HowTo:Draw()
    local frame = Build()
    local COLORS = Palette()
    frame.title:SetText(L["HOWTO_TITLE"])
    for n, button in ipairs(frame.buttons) do
        button.label:SetText(n .. ".  " .. self:ChapterTitle(n))
        button.selected = (n == current)
        button:Paint(button.selected, button.hover)
    end
    frame.heading:SetText(self:ChapterTitle(current))
    if frame.lastChapter ~= current and QM.UI.IsAstral() then
        QM.UI.FadeIn(frame.content, 0.18, 5)
        QM.UI.ClassicGleam(frame.buttons[current])
    end
    frame.lastChapter = current
    frame.body:SetText(self:ChapterText(current))
    local height = (frame.heading:GetStringHeight() or 20) + 10 + (frame.body:GetStringHeight() or 0) + 20
    frame.content:SetHeight(math.max(height, 40))
    frame.scroll:SetVerticalScroll(0)
    frame.counter:SetText(string.format(L["HOWTO_COUNTER"], current, COUNT))
    frame.back.label:SetText(L["ROUTE_BACK"])
    frame.forward.label:SetText(L["TOUR_NEXT"])
    frame.back:SetShown(current > 1)
    frame.forward:SetShown(current < COUNT)
end

function HowTo:Select(n)
    n = tonumber(n) or 1
    current = math.max(1, math.min(COUNT, math.floor(n)))
    if Frame then self:Draw() end
end

function HowTo:Show(chapter)
    if chapter then current = math.max(1, math.min(COUNT, math.floor(tonumber(chapter) or 1))) end
    local frame = Build()
    self:Draw()
    frame:Show()
end

function HowTo:Hide()
    if Frame then Frame:Hide() end
end

function HowTo:Toggle(chapter)
    if Frame and Frame:IsShown() then self:Hide() else self:Show(chapter) end
end

function HowTo:IsShown()
    return Frame ~= nil and Frame:IsShown()
end

function HowTo:Current()
    return current
end
