--[[
    QuestMaster Settings - Credits tab
    ----------------------------------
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

-- The history as a list, newest version first; what has no version number
-- (the pointer to CHANGELOG.md) stays at the end. Returns the text and how many
-- versions it holds.
local function NewestFirst(text)
    local blocks, tail = {}, {}
    for block in (text .. "\n\n"):gmatch("(.-)\n\n") do
        local a, b, c = block:match("^|cFFFFD700v(%d+)%.(%d+)%.?(%d*)")
        if a then
            blocks[#blocks + 1] = {text = block, order = #blocks,
                key = tonumber(a) * 1000000 + tonumber(b) * 1000 + (tonumber(c) or 0)}
        elseif block ~= "" then
            tail[#tail + 1] = block
        end
    end
    table.sort(blocks, function(x, y)
        if x.key ~= y.key then return x.key > y.key end
        return x.order < y.order
    end)
    local out = {}
    for _, block in ipairs(blocks) do out[#out + 1] = block.text end
    for _, block in ipairs(tail) do out[#out + 1] = block end
    return table.concat(out, "\n\n"), #blocks
end

function QM:CreateCreditsTab(content)
    local UI = QM.UI
    local width = Kit.CONTENT_WIDTH

    -- 2.68.0: the page is a stack of frames (the hero, then the cards), each with the
    -- height it needs. It stacks itself, and RelayoutCards asks it to (content.qmStack):
    -- a card folded by its header gives its room back, and the hero is no card.
    local stack = {}
    local function Add(frame, height)
        local entry = {frame = frame, height = height}
        stack[#stack + 1] = entry
        return entry
    end
    local function Stack()
        local y = -8
        for _, entry in ipairs(stack) do
            local frame = entry.frame
            local height = frame.folded and 36 or entry.height
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", 8, y)
            frame:SetHeight(height)
            y = y - height - 10
        end
        content:SetHeight(math.abs(y) + 20)
    end
    content.qmStack = Stack

    -- A rounded surface and its hairline, like the cards have
    local function Plate(frame, radius, r, g, b, a, outline)
        local surface = UI.NineSlice(frame, UI.Icon("card"), radius, nil, nil, "BACKGROUND", 0)
        surface:SetColor(r, g, b, a)
        local edge
        if outline then
            edge = UI.NineSlice(frame, UI.Icon("border"), radius, nil, nil, "BORDER", 0)
            edge:SetColor(1, 1, 1, outline)
        end
        return surface, edge
    end
    local function Text(parent, size, r, g, b, header)
        local fs = parent:CreateFontString(nil, "OVERLAY")
        fs:SetFont(header and QM:GetHeaderFont() or QM:GetFont(), size, "")
        fs:SetTextColor(r, g, b)
        fs:SetJustifyH("LEFT")
        return fs
    end
    -- What a text measures once it has its width; never less than a line, and never
    -- nothing where the client has not laid it out yet
    local function Measured(fs, least)
        return math.max(least or 0, math.ceil(fs:GetStringHeight() or 0))
    end

    -- A card with a body of its own: build(area, width) returns the height it used
    local function Card(title, build)
        local card = CreateCard(content, -8, title, nil, 10)
        local used = build(card.content, card.contentWidth)
        local height = used + 44                      -- CreateCard adds 44 for the header
        card:SetHeight(height)
        return card, Add(card, height)
    end

    -- ===== ADDON INFO =====
    local ar, ag, ab = UI.Accent()
    local hero = CreateFrame("Frame", nil, content)
    hero:SetSize(width, 130)
    local back = Plate(hero, 10, 1, 1, 1, 0.035, 0.08)
    if UI.IsAstral() then
        back:SetTexture(UI.Icon("classic_panel"))
        back:SetColor(1, 1, 1, 1)
    end

    -- the theme's colour as a wash from the top, and a glow behind the logo
    local wash = hero:CreateTexture(nil, "BACKGROUND", nil, 2)
    wash:SetTexture(UI.Icon("gradient"))
    wash:SetPoint("TOPLEFT", 2, -2)
    wash:SetPoint("TOPRIGHT", -2, -2)
    wash:SetHeight(90)
    wash:SetVertexColor(ar, ag, ab, 0.12)

    local logo = hero:CreateTexture(nil, "ARTWORK")
    logo:SetSize(72, UI.IsAstral() and 36 or 72)
    logo:SetPoint("TOPLEFT", 22, -22)
    logo:SetTexture(UI.Icon(UI.IsAstral() and "classic_crest" or "logo"))
    local glow = hero:CreateTexture(nil, "BACKGROUND", nil, 3)
    glow:SetTexture(UI.Icon("glow"))
    glow:SetSize(150, 150)
    glow:SetPoint("CENTER", logo, "CENTER", 0, 0)
    glow:SetVertexColor(ar, ag, ab, 0.35)

    local name = Text(hero, 26, 1, 1, 1, true)
    name:SetPoint("TOPLEFT", logo, "TOPRIGHT", 20, -2)
    name:SetText(UI.IsAstral() and "|cFFFFD154QuestMaster|r" or UI.AccentCode() .. "Quest|r|cFFFFFFFFMaster|r")

    -- the version, as a small plate in the theme's colour; the edition beside it.
    -- The version is the TOC's own, never a fixed text (it said 1.3 for a long time)
    local chip = CreateFrame("Frame", nil, hero)
    chip:SetHeight(20)
    Plate(chip, 6, ar, ag, ab, 0.16, 0.5)
    local version = Text(chip, 10.5, 1, 1, 1)
    version:SetPoint("CENTER", 0, 0)
    version:SetText(string.format(L["CREDITS_VERSION"], QM.version or "?"))
    chip:SetWidth(math.ceil(version:GetStringWidth() or 60) + 18)
    chip:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -6)
    local edition = Text(hero, 10.5, 0.55, 0.56, 0.6)
    edition:SetPoint("LEFT", chip, "RIGHT", 10, 0)
    edition:SetText(L["CREDITS_EDITION"])

    local description = Text(hero, 11, 0.72, 0.73, 0.78)
    description:SetWidth(width - 22 - 72 - 20 - 22)
    description:SetSpacing(2)
    description:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", 0, -10)
    description:SetText(L["CREDITS_DESCRIPTION"])
    Add(hero, math.max(124, 108 + Measured(description, 14)))

    -- ===== DEVELOPER =====
    -- Where the author and the community are: each one a button that shows the link to
    -- copy (an addon cannot open a browser). The logos are drawn in their own colours, so
    -- they sit on a light disc: a dark wordmark is lost on a dark window.
    local function Links()
        local list = {}
        for _, entry in ipairs(QM.SocialLinks or {}) do
            if type(entry.url) == "string" and entry.url ~= "" and UI.Icon(entry.icon) then
                list[#list + 1] = {entry = entry, icon = entry.icon, label = L[entry.label] or entry.label,
                    tip = entry.desc and L[entry.desc] or nil}
            end
        end
        -- 3.24.0: where to download (Wago) and where to report a bug (GitHub)
        local PAGES = {wago = {"LINK_WAGO_TIP", {1, 0.55, 0.2}}, github = {"LINK_GITHUB_TIP", {0.75, 0.78, 0.85}}}
        for _, entry in ipairs(QM.PageLinks or {}) do
            local page = PAGES[entry.key]
            if page and type(entry.url) == "string" and entry.url ~= "" then
                list[#list + 1] = {entry = entry, icon = "link", tint = page[2], label = L[entry.label] or entry.label,
                    tip = L[page[1]]}
            end
        end
        return list
    end
    -- the buttons in rows that wrap at the width; returns the height they take
    local function LinkRow(area, top, list, rowWidth)
        local x, row = 8, 0
        for _, link in ipairs(list) do
            local button = CreateFrame("Button", nil, area)
            local label = Text(button, 11, 0.92, 0.92, 0.95)
            label:SetText(link.label)
            local buttonWidth = 8 + 22 + 8 + math.ceil(label:GetStringWidth() or 60) + 14
            button:SetSize(buttonWidth, 30)
            if x > 8 and x + buttonWidth > 8 + rowWidth then x, row = 8, row + 1 end
            button:SetPoint("TOPLEFT", area, "TOPLEFT", x, top - row * 36)
            x = x + buttonWidth + 8
            local surface, edge = Plate(button, 6, 1, 1, 1, 0.07, 0.12)
            local disc = button:CreateTexture(nil, "ARTWORK")
            disc:SetTexture(UI.Icon("disc"))
            disc:SetSize(22, 22)
            disc:SetPoint("LEFT", 8, 0)
            disc:SetVertexColor(0.93, 0.94, 0.97, 0.95)
            local icon = button:CreateTexture(nil, "ARTWORK", nil, 1)
            icon:SetTexture(UI.Icon(link.icon))
            icon:SetSize(16, 16)
            icon:SetPoint("CENTER", disc, "CENTER", 0, 0)
            if link.tint then icon:SetVertexColor(link.tint[1], link.tint[2], link.tint[3]) end
            label:SetPoint("LEFT", disc, "RIGHT", 8, 0)
            button:SetScript("OnEnter", function(self)
                local r, g, b = UI.Accent()
                surface:SetColor(r, g, b, 0.18)
                edge:SetColor(r, g, b, 0.6)
                label:SetTextColor(r, g, b)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:AddLine(link.label, r, g, b)
                    if link.tip then GameTooltip:AddLine(link.tip, 0.85, 0.85, 0.88, true) end
                    GameTooltip:AddLine(L["SOCIAL_LINK_CLICK"], 0.6, 0.6, 0.65)
                    GameTooltip:Show()
                end
            end)
            button:SetScript("OnLeave", function()
                surface:SetColor(1, 1, 1, 0.07)
                edge:SetColor(1, 1, 1, 0.12)
                label:SetTextColor(0.92, 0.92, 0.95)
                if GameTooltip then GameTooltip:Hide() end
            end)
            button:SetScript("OnClick", function()
                if QM.ShowSocialLink then QM.ShowSocialLink(link.entry) end
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)
            UI.ClassicAction(button, label)
        end
        return (row + 1) * 36 - 6
    end

    Card(L["DEVELOPER"], function(area, w)
        local author = Text(area, 16, 1, 1, 1, true)
        author:SetPoint("TOPLEFT", 8, -8)
        author:SetText("|cFF00FF00JugoBetrugoTV|r")
        local bio = Text(area, 10, 0.62, 0.63, 0.68)
        bio:SetPoint("TOPLEFT", 8, -34)
        bio:SetWidth(w - 16)
        bio:SetSpacing(2)
        bio:SetText(L["DEVELOPER_BIO"])
        local top = 34 + Measured(bio, 14) + 14
        local list = Links()
        if #list == 0 then return top end
        return top + LinkRow(area, -top, list, w - 16) + 8
    end)

    -- ===== SPECIAL THANKS =====
    Card(L["SPECIAL_THANKS"], function(area, w)
        local message = Text(area, 11, 0.88, 0.89, 0.92)
        message:SetPoint("TOPLEFT", 8, -8)
        message:SetWidth(w - 16)
        message:SetSpacing(2)
        message:SetText(L["THANKS_MESSAGE"])
        local used = 8 + Measured(message, 14) + 10
        -- 2.48.0: whose voices read the quests (Modules\Voice.lua)
        local voices = Text(area, 10, 0.62, 0.63, 0.68)
        voices:SetPoint("TOPLEFT", 8, -used)
        voices:SetWidth(w - 16)
        voices:SetSpacing(2)
        -- 2.90.0: the places' stories (CC BY-SA 4.0 asks for the attribution)
        voices:SetText(L["THANKS_VOICES"] .. "\n" .. L["THANKS_PLACES"] .. "\n" .. L["THANKS_READABLES"] .. "\n" .. L["THANKS_BOSSES"] .. "\n" .. L["THANKS_SHORTEST_PATH"]
            -- 2.94.0: pfQuest's discs on the map (MIT asks for the notice: Licenses\pfQuest-MIT.txt)
            .. "\n" .. L["THANKS_PFQUEST"])
        return used + Measured(voices, 14) + 8
    end)

    -- ===== HELPERS =====
    -- Everyone who found, reported, tested or asked for something (Modules\Links.lua: the
    -- list only grows). They were on the news page of the tour only. Two columns where the
    -- window is wide enough.
    Card(L["CREDITS_HELPERS"], function(area, w)
        local intro = Text(area, 10, 0.62, 0.63, 0.68)
        intro:SetPoint("TOPLEFT", 8, -8)
        intro:SetWidth(w - 16)
        intro:SetSpacing(2)
        intro:SetText(L["CREDITS_HELPERS_INTRO"])
        local top = 8 + Measured(intro, 14) + 14
        local columns = w >= 520 and 2 or 1
        local gap = 14
        local columnWidth = math.floor((w - 16 - (columns - 1) * gap) / columns)
        local rowHeight = 0
        for i, helper in ipairs(QM.HELPERS or {}) do
            local column = (i - 1) % columns
            if column == 0 and i > 1 then top, rowHeight = top + rowHeight + 10, 0 end
            local x = 8 + column * (columnWidth + gap)
            local who = Text(area, 11, ar, ag, ab)
            who:SetPoint("TOPLEFT", x, -top)
            who:SetWidth(columnWidth)
            who:SetWordWrap(false)
            who:SetText(helper.name)
            local what = Text(area, 10, 0.68, 0.69, 0.74)
            what:SetPoint("TOPLEFT", x, -(top + 16))
            what:SetWidth(columnWidth)
            what:SetSpacing(1)
            what:SetText(L[helper.what] or "")
            rowHeight = math.max(rowHeight, 16 + Measured(what, 12))
        end
        return top + rowHeight + 8
    end)

    -- ===== BUILT WITH =====
    Card(L["CREDITS_BUILT_WITH"], function(area, w)
        local libraries = Text(area, 10, 0.72, 0.73, 0.78)
        libraries:SetPoint("TOPLEFT", 8, -8)
        libraries:SetWidth(w - 16)
        libraries:SetSpacing(2)
        libraries:SetText(L["CREDITS_LIBS"])
        local used = 8 + Measured(libraries, 14) + 10
        local data = Text(area, 10, 0.72, 0.73, 0.78)
        data:SetPoint("TOPLEFT", 8, -used)
        data:SetWidth(w - 16)
        data:SetSpacing(2)
        data:SetText(L["CREDITS_DATA"])
        return used + Measured(data, 14) + 8
    end)

    local card, cy
    local changelogEntry

    -- ===== CHANGELOG =====
    card = CreateCard(content, -8, L["CHANGELOG"], nil, 420)
    changelogEntry = Add(card, 420 + 44)
    cy = -4

    local changelogText = card.content:CreateFontString(nil, "OVERLAY")
    changelogText:SetFont(QM:GetFont(), 9, "")
    changelogText:SetPoint("TOPLEFT", 8, cy)
    changelogText:SetWidth(card.contentWidth - 16)
    changelogText:SetJustifyH("LEFT")
    changelogText:SetSpacing(2)
    -- This version's changes: the same list as on the news page, in the
    -- language chosen (English where a text is missing - the language table
    -- is filled from English first). Earlier versions are history, in English.
    local current = ""
    do
        local Tour = QM.Onboarding
        if Tour and Tour.CHANGES then
            local lines = {"|cFFFFD700v" .. tostring(Tour.NEWS_ID) .. "|r |cFF888888- " .. L["CL_TITLE"] .. "|r"}
            for _, item in ipairs(Tour.CHANGES) do
                local mark = item[1] == "fix" and "|cFFFF8800*|r" or "|cFF00FF00+|r"
                lines[#lines + 1] = "  " .. mark .. " " .. (L[item[2]] or "")
            end
            current = table.concat(lines, "\n") .. "\n\n"
        end
    end
    local changelogBody = current .. (
        "|cFFFFD700v2.60.0|r |cFF888888- Fresh data for launch|r\n" ..
        "  |cFF00FF00+|r WoW Forever's data updated to QuestieDB 1.0.10\n\n" ..
        "|cFFFFD700v2.61.0|r |cFF888888- Rare and tidy|r\n" ..
        "  |cFF00FF00+|r A silver mark for rare creatures; the version list shows this version first\n\n" ..
        "|cFFFFD700v2.62.0|r |cFF888888- Our own look|r\n" ..
        "  |cFF00FF00+|r QuestMaster's own buttons, fields, crosses, scroll bars and icons instead of Blizzard's\n\n" ..
        "|cFFFFD700v2.63.0|r |cFF888888- Focus and recipes|r\n" ..
        "  |cFF00FF00+|r A focus button on quests; followed recipes in the tracker\n\n" ..
        "|cFFFFD700v2.64.0|r |cFF888888- Codex and dungeons|r\n" ..
        "  |cFF00FF00+|r The Class Codex and the Dungeon Journal in the all-in-one window\n\n" ..
        "|cFFFFD700v2.65.0|r |cFF888888- A tidier tour|r\n" ..
        "  |cFFFF8800*|r The tour: one window size, long chapters scroll, nothing lies over the text\n\n" ..
        "|cFFFFD700v2.66.0|r |cFF888888- One look everywhere|r\n" ..
        "  |cFF00FF00+|r Your colour theme and font in every window\n\n" ..
        "|cFFFFD700v2.67.0|r |cFF888888- Tell us|r\n" ..
        "  |cFF00FF00+|r Report a problem, share what was learned, group progress for members without QuestMaster\n\n" ..
        "|cFFFFD700v2.68.0|r |cFF888888- A page worth reading|r\n" ..
        "  |cFF00FF00+|r A new Credits page: the links as buttons, everyone who helped, what QuestMaster is built with\n\n" ..
        "|cFFFFD700v2.69.0|r |cFF888888- A good start|r\n" ..
        "  |cFF00FF00+|r A tuned starting profile for new installations, the nearest quest first, Skip moves the arrow on\n\n" ..
        "|cFFFFD700v2.70.0|r |cFF888888- Out of the way|r\n" ..
        "  |cFF00FF00+|r The game's own tracker made invisible and watched, so it cannot stay behind QuestMaster's\n\n" ..
        "|cFFFFD700v2.71.0|r |cFF888888- Spread the word|r\n" ..
        "  |cFF00FF00+|r The quest as a link in every quest line, and (via QuestMaster) at the end of the lines to the group\n\n" ..
        "|cFFFFD700v2.72.0|r |cFF888888- Counted right|r\n" ..
        "  |cFF00FF00+|r Objective counts keep up with the game's own; on WoW Forever the level-up /me line waits for your next click\n\n" ..
        "|cFFFFD700v2.73.0|r |cFF888888- Any way there|r\n" ..
        "  |cFF00FF00+|r Plan journeys with Shortest Path Forever, /way as TomTom reads it, a sound on arrival\n\n" ..
        "|cFFFFD700v2.74.0|r |cFF888888- Side by side|r\n" ..
        "  |cFFFF9A3C*|r Shortest Path journeys and the world marker no longer get in each other's way; a key binding and /qm spf\n\n" ..
        "|cFFFFD700v2.74.1|r |cFF888888- Means it|r\n" ..
        "  |cFFFF9A3C*|r The news page stays off when switched off, also after an update\n\n" ..
        "|cFFFFD700v2.74.2|r |cFF888888- No false trail|r\n" ..
        "  |cFFFF9A3C*|r An objective without a known place no longer points back to the quest giver\n\n" ..
        "|cFFFFD700v2.75.0|r |cFF888888- Every zone counts|r\n" ..
        "  |cFFFF9A3C*|r Zone progress counts what the game says is done; the group mark counts every member\n\n" ..
        "|cFFFFD700v2.76.0|r |cFF888888- Fresh start, more to earn|r\n" ..
        "  Reset all settings to the recommended ones; over 200 new achievements\n\n" ..
        "|cFFFFD700v2.76.1|r |cFF888888- Where the controller focus goes|r\n" ..
        "  Controller: the game's focus reaches only the game's tracker - a hint and a button to show it\n\n" ..
        "|cFFFFD700v2.76.2|r |cFF888888- Icons that hold their size|r\n" ..
        "  OpenMap: QuestMaster's map icons keep their size at every zoom of the stitched map\n\n" ..
        "|cFFFFD700v2.77.0|r |cFF888888- Read along|r\n" ..
        "  Quests read aloud: the bar shows the text being read, small, to read along\n\n" ..
        "|cFFFFD700v2.77.1|r |cFF888888- All objectives together|r\n" ..
        "  Tracker: a quest with several objectives lists them all together on its card\n\n" ..
        "|cFFFFD700v2.77.2|r |cFF888888- The clock of deliveries|r\n" ..
        "  Timed quests: a delivery ready from the start shows its countdown, in the tracker and its tooltip\n\n" ..
        "|cFFFFD700v2.78.0|r |cFF888888- A line to the target|r\n" ..
        "  New: a dotted line to the arrow's target on the minimap and the world map\n\n" ..
        "|cFFFFD700v2.78.1|r |cFF888888- The clock in the guide|r\n" ..
        "  Timed quests: a countdown under the guide's tab, and the timer check says why the tracker shows none\n\n" ..
        "|cFFFFD700v2.79.0|r |cFF888888- A marker that keeps up|r\n" ..
        "  World marker: it no longer stands still on a navigation frame the game let go; a light runs up its beam\n\n" ..
        "|cFFFFD700v2.79.1|r |cFF888888- One place for the ding|r\n" ..
        "  Level-up announcement: one place - automatic is the group's chat, alone the emote\n\n" ..
        "|cFFFFD700v2.79.2|r |cFF888888- The marker at the right height|r\n" ..
        "  World marker: for quests in the log it follows the game's own navigation, with the real height\n\n" ..
        "|cFFFFD700v2.79.3|r |cFF888888- One profile, one place|r\n" ..
        "  Profiles: one place for the shared profile on every character; import and profile copy reload on their own\n\n" ..
        "|cFFFFD700v2.79.4|r |cFF888888- The tracker stays put|r\n" ..
        "  Tracker: only your own move writes its place; after login it goes back to it\n\n" ..
        "|cFFFFD700v2.79.5|r |cFF888888- Seven reports|r\n" ..
        "  Voice text error, corpse arrow, combat waypoint, quest XP from the game, map line on top, group names\n\n" ..
        "|cFFFFD700v2.79.6|r |cFF888888- Window opacity|r\n" ..
        "  Appearance: Window opacity for the settings, journal, hub, community window and dashboard\n\n" ..
        "|cFFFFD700v2.79.7|r |cFF888888- The line on the map|r\n" ..
        "  World map: the dotted line on the level of the map's pins, on the map's own canvas\n\n" ..
        "|cFFFFD700v2.79.8|r |cFF888888- Solid at 100%|r\n" ..
        "  Window opacity: 100% is solid now; not moved, the windows keep their glass\n\n" ..
        "|cFFFFD700v2.79.9|r |cFF888888- The ding arrives|r\n" ..
        "  Level-up announcement sent straight away, says why when it cannot, test button\n\n" ..
        "") .. (
        "|cFFFFD700v2.80.0|r |cFF888888- What hides the objectives|r\n" ..
        "  Check the map icons names every switch that hides the quest objectives\n\n" ..
        "|cFFFFD700v2.80.1|r |cFF888888- A fresh start|r\n" ..
        "  New installations start with the author's settings of today\n\n" ..
        "|cFFFFD700v2.80.2|r |cFF888888- The guide in a dungeon|r\n" ..
        "  In a dungeon the guide stays on the zone you came from\n\n" ..
        "|cFFFFD700v2.81.0|r |cFF888888- Like Questie, but better|r\n" ..
        "  Group chat like Questie: a star and QuestMaster in front, each objective reached on its own line\n\n" ..
        "|cFFFFD700v2.82.0|r |cFF888888- Quest items kept safe|r\n" ..
        "  Sold a quest item: buy it back? The delete question names the quest; junk selling leaves them\n\n" ..
        "|cFFFFD700v2.83.0|r |cFF888888- Rare alert|r\n" ..
        "  A rare near you: a card with its level, distance and Set waypoint, a sound and a chat line\n\n" ..
        "|cFFFFD700v2.84.0|r |cFF888888- Before the dungeon|r\n" ..
        "  Near a dungeon: the quests for it still to pick up outside, with the arrow to the nearest giver\n\n" ..
        "|cFFFFD700v2.85.0|r |cFF888888- Your own talent plan|r\n" ..
        "  Record your talent order, share it, and see the next pick marked\n\n" ..
        "|cFFFFD700v2.86.0|r |cFF888888- Three small helpers|r\n" ..
        "  Quest items marked in the bags, a breath warning, and corpse or spirit healer\n\n" ..
        "|cFFFFD700v2.87.0|r |cFF888888- Counted, stocked, marked|r\n" ..
        "  Instance counter, restock at the merchant, and WoW Forever's own quests marked\n\n" ..
        "|cFFFFD700v2.88.0|r |cFF888888- Every zone, every character|r\n" ..
        "  Zone levels on the continent map, and every character of the account\n\n" ..
        "|cFFFFD700v2.89.0|r |cFF888888- Settings, tidied up|r\n" ..
        "  The voices and helpers have tabs of their own; two columns in a wide window\n\n" ..
        "|cFFFFD700v2.90.0|r |cFF888888- Places read aloud|r\n" ..
        "  When you discover a zone or area, its story is read; the world map shows it beside the zone\n\n" ..
        "|cFFFFD700v2.91.0|r |cFF888888- Books read aloud|r\n" ..
        "  Books, notes, letters and plaques are read page after page as you open them\n\n" ..
        "|cFFFFD700v2.92.0|r |cFF888888- Bosses' stories|r\n" ..
        "  Defeat a dungeon, raid or world boss and its story is read after the fight\n\n" ..
        "|cFFFFD700v2.93.0|r |cFF888888- All the voices in one place|r\n" ..
        "  The three story packs in every list of voice packs, the voice check says which are installed, and a tip for books\n\n" ..
        "|cFFFFD700v2.93.1|r |cFF888888- New names for the story packs|r\n" ..
        "  The three story packs are now Zone Lore, Books & Letters and Boss Legends\n\n" ..
        "|cFFFFD700v2.94.0|r |cFF888888- Discs on the map|r\n" ..
        "  pfQuest's discs for the objective marks; a new installation starts with the medallions\n\n" ..
        "|cFFFFD700v2.95.0|r |cFF888888- Your journey, as a route|r\n" ..
        "  The way you go, recorded in the background; a route of it for your other characters, friends and the community\n\n" ..
        "|cFFFFD700v2.96.0|r |cFF888888- A dialogue window of our own|r\n" ..
        "  QuestMaster's own window for NPCs and quests: text as it is read, keys, route, best price and upgrades marked\n\n" ..
        "|cFFFFD700v2.97.0|r |cFF888888- The talk as a scene|r\n" ..
        "  The dialogue window can fade the rest of the screen and bring the camera closer, each when chosen\n\n" ..
        "|cFFFFD700v2.98.0|r |cFF888888- A parchment scroll|r\n" ..
        "  The dialogue window as a parchment scroll of QuestMaster's own art; books and letters open in it too\n\n" ..
        "|cFFFFD700v2.99.0|r |cFF888888- Places on parchment|r\n" ..
        "  The places' stories beside the world map on the same parchment scroll as the dialogue window\n\n" ..
        "|cFFFFD700v3.0.0|r |cFF888888- Subtitles|r\n" ..
        "  The voice bar follows the spoken words - bosses word by word - on parchment like the dialogue window\n\n" ..
        "|cFFFFD700v3.1.0|r |cFF888888- The compendium|r\n" ..
        "  Every story heard - places, books, bosses - in the hub window, to read and hear again\n\n" ..
        "|cFFFFD700v3.1.1|r |cFF888888- The dialogue window for everyone|r\n" ..
        "  Walking away from a talking NPC no longer leaves the interface half seen; the dialogue window is on by default\n\n" ..
        "|cFFFFD700v3.2.0|r |cFF888888- With a controller|r\n" ..
        "  The dialogue window with a controller: A, B, X, Y, the d-pad and the shoulders\n\n" ..
        "|cFFFFD700v3.3.0|r |cFF888888- The cinematic camera|r\n" ..
        "  During a talk the camera comes over your shoulder, you and the NPC in the picture; dungeon quests grouped as the quest log does\n\n" ..
        "|cFFFFD700v3.4.0|r |cFF888888- The diary|r\n" ..
        "  What happens to your character, day by day, as a book on parchment - days, people, dungeons, deaths, loot\n\n" ..
        "|cFFFFD700v3.5.0|r |cFF888888- One look for everything|r\n" ..
        "  The design is the one switch: parchment by default, dark as before, or leather, fantasy, Halloween\n\n" ..
        "|cFFFFD700v3.6.0|r |cFF888888- The settings in the one look|r\n" ..
        "  The settings window on parchment by default, dark or in a design's colours when chosen\n\n" ..
        "|cFFFFD700v3.6.1|r |cFF888888- Diary fix for Retail 12.0|r\n" ..
        "  Retail 12.0: the diary no longer asks for the forbidden combat log; the settings window rebuilt only on a real design change\n\n" ..
        "|cFFFFD700v3.7.0|r |cFF888888- Dark again, and the diary in the tracker|r\n" ..
        "  Dark the default for every window again; the diary as a black book, in the tracker's bar and header; the stories in the header\n\n" ..
        "|cFFFFD700v3.8.0|r |cFF888888- The tour knows the new things|r\n" ..
        "  Four new tour chapters: the dialogue window, the stories, the diary and the journey recorder\n\n" ..
        "|cFFFFD700v3.9.0|r |cFF888888- Buttons and info beside the tracker|r\n" ..
        "  Tools on the left, info on the right of the tracker; the dialogue window, the diary and the voice bar on parchment again\n\n" ..
        "|cFFFFD700v3.9.1|r |cFF888888- Tall, narrow rails|r\n" ..
        "  The side rails as tall as the tracker: tall, narrow tiles, the symbol above the word\n\n" ..
        "|cFFFFD700v3.10.0|r |cFF888888- The diary keeps everything|r\n" ..
        "  The diary keeps everything: quests by name, places, skills, gold, reputation, duels, rares, battlegrounds, players seen; notes\n\n" ..
        "") .. (
        "|cFFFFD700v3.11.0|r |cFF888888- More from Spoken, Social Diary and Polestar|r\n" ..
        "  Heard lately, marks and reunions in the diary, other players' requests, a quest log clean-up\n\n" ..
        "|cFFFFD700v3.12.0|r |cFF888888- The whole map, and a free tracker|r\n" ..
        "  The world map without fog of war; the quest items in their own bar - the tracker free in a fight\n\n" ..
        "|cFFFFD700v3.12.1|r |cFF888888- Clear quests in the dialogue|r\n" ..
        "  The dialogue's quests say what they are; tooltips over the window; \"Layout as before\"\n\n" ..
        "|cFFFFD700v3.12.2|r |cFF888888- Forever fixes, switches in the header|r\n" ..
        "  WoW Forever: no error at login, in the run report or the map position; sharing says to use the game's log; rail switches in the header\n\n" ..
        "|cFFFFD700v3.12.3|r |cFF888888- Menus that fit the screen|r\n" ..
        "  The tracker's right-click menus open where there is room - upwards near the bottom of the screen\n\n" ..
        "|cFFFFD700v3.12.4|r |cFF888888- A real cinematic camera|r\n" ..
        "  The talk's camera turns to the one spoken to, closer and from beside the character; the game's camera warning no longer flashes up\n\n" ..
        "|cFFFFD700v3.12.5|r |cFF888888- The camera, tested|r\n" ..
        "  The talk's camera tilts down too; \"Test the camera\" shows in the chat what the game made of it\n\n" ..
        "|cFFFFD700v3.13.0|r |cFF888888- While you're here|r\n" ..
        "  Quests close by on a card; loot a group member needs; the diary's way, chain ends, witnesses, firsts; the speaker's face\n\n" ..
        "|cFFFFD700v3.14.0|r |cFF888888- Your days as a story|r\n" ..
        "  The diary's new first chapter: each time you play, told scene by scene, with the zone's map and your way\n\n" ..
        "|cFFFFD700v3.14.1|r |cFF888888- Rewards that can be chosen|r\n" ..
        "  Reward clicks are the window's again (not the action bars'); gear comparison on rewards; no camera in and out at hand-ins\n\n" ..
        "|cFFFFD700v3.14.2|r |cFF888888- The camera left alone|r\n" ..
        "  A third camera choice, Unchanged: the camera not touched at all during a talk\n\n" ..
        "|cFFFFD700v3.15.0|r |cFF888888- Switches on the window|r\n" ..
        "  A gear on the dialogue window switches the faded interface and the camera; the voice bar can be dark; the highest quest level; a focus fix\n\n" ..
        "|cFFFFD700v3.15.1|r |cFF888888- The scene only when wanted|r\n" ..
        "  Fading the interface and moving the camera in the dialogue window are off by default; switch them on with the window's gear\n\n" ..
        "|cFFFFD700v3.15.2|r |cFF888888- Quiet chat|r\n" ..
        "  One switch for the quest lines in your own chat; a quest accepted automatically is said once\n\n" ..
        "|cFFFFD700v3.15.3|r |cFF888888- Lines in a fight|r\n" ..
        "  A quest line sent in a fight on the newer game no longer causes an error; the dotted line shows on OpenMap's map; the arrow's off switch asks once about the marker and the pin\n\n" ..
        "|cFFFFD700v3.16.0|r |cFF888888- A diary that tells|r\n" ..
        "  Every talk, fight and find told as a diary tells it, in the first person; the map with numbered stops, stains, crosses and signs\n\n" ..
        "|cFFFFD700v3.17.0|r |cFF888888- The face of the voice|r\n" ..
        "  The diary tells which task a fight was for, how long a quest took, revenge; the map as a worn old map; the speaker's head over the voice bar; the arrow on another continent\n\n" ..
        "|cFFFFD700v3.17.1|r |cFF888888- No more crashes at quest givers|r\n" ..
        "  No 3D model over the voice bar (client crashes at quest givers); nameplate counters in WoW Forever's own zones; 'While you're here' keeps quiet after one was put away\n\n" ..
        "|cFFFFD700v3.17.2|r |cFF888888- Your layout from the start|r\n" ..
        "  The onboarding's chapter Tracker begins with the choice of the layout (beside the window or as before)\n\n" ..
        "|cFFFFD700v3.18.0|r |cFF888888- All in one window|r\n" ..
        "  The diary in the journal window under Stories (story with map, days, people, seen); the voice bar's face round, also when a line is heard again\n\n" ..
        "|cFFFFD700v3.19.0|r |cFF888888- The chain before the quest|r\n" ..
        "  Quest givers of quests that need another quest first in a colour of your choice; their tooltip names the quest before and where the chain begins\n\n" ..
        "|cFFFFD700v3.20.0|r |cFF888888- Only the quests|r\n" ..
        "  Simple mode: one switch keeps only the quests (tracker, quest marks, arrow) and turns the rest off; switched off, every setting comes back\n\n" ..
        "|cFFFFD700v3.21.0|r |cFF888888- A calmer window|r\n" ..
        "  The tracker's tools in a 'More' menu in its header, the info bar one line until opened; eleven settings tabs instead of fifteen\n\n" ..
        "|cFFFFD700v3.22.0|r |cFF888888- The map of your day|r\n" ..
        "  The story's map drawn right: the zone instead of the continent, its explored areas, never blurred; 'Essentials' only where it gathers from several sections\n\n" ..
        "|cFFFFD700v3.22.1|r |cFF888888- The map of your day|r\n" ..
        "  WoW Forever: opening a map with very many quest givers no longer runs past the game's time limit for a script\n\n" ..
        "|cFFFFD700v3.23.0|r |cFF888888- Fresh data for WoW Forever|r\n" ..
        "  WoW Forever: the newest quest data (QuestieDB 1.1.6) with the XP measured in the game and its own drop chances\n\n" ..
        "|cFFFFD700v3.24.0|r |cFF888888- Now on Wago and GitHub|r\n" ..
        "  QuestMaster has moved: downloads and updates on Wago, bug reports and ideas on GitHub or Discord\n\n" ..
        "|cFFFFD700v3.24.1|r |cFF888888- No old download site|r\n" ..
        "  The QuestMaster Voices picture and the texts no longer name the old download site\n\n" ..
        "|cFFFFD700v3.25.0|r |cFF888888- Voices on GitHub|r\n" ..
        "  QuestMaster Voices download from GitHub for now; the Focus layout switch also works in the designs that start with it\n\n" ..
        "|cFFFFD700v3.26.0|r |cFF888888- New quest data|r\n" ..
        "  WoW Forever's quest data from QuestieDB 1.1.7; 102 quests Forever does not have no longer offered\n\n" ..
        "|cFFFFD700v3.27.0|r |cFF888888- Pet food and anvils|r\n" ..
        "  Pet food vendors and crafting stations on the map, event vendors only during their event, tracker order Latest accepted, the whole tracker fading\n\n" ..
        "|cFFFFD700v3.28.0|r |cFF888888- Ammo for your weapon|r\n" ..
        "  Ammunition vendors for the weapon in hand, newer data for WoW Forever, related quest items protected, Chinese names for Titan Reforged\n\n" ..
        "|cFFFFD700v3.29.0|r |cFF888888- Quests in your loot|r\n" ..
        "  Quests an item starts on the world map, the hovered quest's marks glow, a sound for items that start quests, the zones' own order in the tracker, QuestieDB 1.1.9\n\n" ..
        "|cFFFFD700v2.6.3|r |cFF888888- Text on a click|r\n" ..
        "  |cFF00FF00+|r The quest text opens and closes with a click\n" ..
        "  |cFF00FF00+|r Big Navigate and Skip at the foot\n" ..
        "  |cFF00FF00+|r Hide a quest giver's quest on the map\n\n" ..
        -- 2.75.0: a new group, the ".." chain stays far from Lua's limit (test_reports)
        "") .. (
        "|cFFFFD700v2.9.2|r |cFF888888- Nothing resized in a fight|r\n" ..
        "  |cFFFF8800*|r No blocked call while fighting\n\n" ..
        "|cFFFFD700v2.59.0|r |cFF888888- Ready for launch|r\n" ..
        "  |cFFFF8800*|r Statistics as text and waypoints by coordinates work again; no blocked action from the game's tracker in a fight\n\n" ..
        "|cFFFFD700v2.58.0|r |cFF888888- A better tour|r\n" ..
        "  |cFF00FF00+|r The tour: a list of all chapters, it goes on where you closed it, and four new chapters\n\n" ..
        "|cFFFFD700v2.57.0|r |cFF888888- All four voice packs|r\n" ..
        "  |cFF00FF00+|r The list of voice packs shows all four on every character\n\n" ..
        "|cFFFFD700v2.56.0|r |cFF888888- Where the voices are|r\n" ..
        "  |cFFFF8800*|r The pages of the voice packs: a list from the picture and from a button in the settings\n\n" ..
        "|cFFFFD700v2.55.0|r |cFF888888- Voices you can see|r\n" ..
        "  |cFFFF8800*|r The picture for QuestMaster Voices in the introduction, on the news page and in a tip\n\n" ..
        "|cFFFFD700v2.54.0|r |cFF888888- Read aloud from the start|r\n" ..
        "  |cFFFF8800*|r Reading quests aloud is on until the player switches it off\n\n" ..
        "|cFFFFD700v2.53.0|r |cFF888888- Stop reading. Start listening.|r\n" ..
        "  |cFF00FF00+|r A picture for QuestMaster Voices in the box at the start of the game\n\n" ..
        "|cFFFFD700v2.52.0|r |cFF888888- Read when spoken to|r\n" ..
        "  |cFF00FF00+|r A quest giver's list reads its first quest, no click needed\n\n" ..
        "|cFFFFD700v2.51.0|r |cFF888888- Voices on by themselves|r\n" ..
        "  |cFFFF8800*|r Installed voice packs switch the voice on (it stayed off, nothing was read)\n\n" ..
        "|cFFFFD700v2.50.0|r |cFF888888- NPCs that talk|r\n" ..
        "  |cFF00FF00+|r NPC talk read aloud (QuestMaster Voices: Gossip), how often in the settings\n\n" ..
        "|cFFFFD700v2.49.0|r |cFF888888- Voices that fit in|r\n" ..
        "  |cFF00FF00+|r The voice's bar, the game's NPC voices muted meanwhile, offers not taken go quiet\n\n" ..
        "|cFFFFD700v2.48.0|r |cFF888888- Quests read aloud|r\n" ..
        "  |cFF00FF00+|r The quest giver speaks the quest's text (voice packs QuestMaster Voices, from Spoken)\n\n" ..
        "|cFFFFD700v2.47.0|r |cFF888888- A tidier tracker|r\n" ..
        "  |cFFFF8800*|r No info chip alone on a line; the quest count explains itself; Then before the preview\n\n" ..
        "|cFFFFD700v2.46.0|r |cFF888888- Headers you see|r\n" ..
        "  |cFFFF8800*|r The tracker's headers in their own colour; the guide's buttons in the middle\n\n" ..
        "|cFFFFD700v2.45.0|r |cFF888888- A map you can click|r\n" ..
        "  |cFFFF8800*|r The marks' opacity and size take effect; a continent can be clicked into again\n\n" ..
        "|cFFFFD700v2.44.0|r |cFF888888- Search without the wait|r\n" ..
        "  |cFFFF8800*|r The settings search no longer stops the game and finds again\n\n" ..
        "|cFFFFD700v2.43.0|r |cFF888888- From your screenshots|r\n" ..
        "  |cFF55DD55+|r Navigate, Skip and Back in the guide; the guide's other zones; the level as a medal; details as tiles\n\n" ..
        "|cFFFFD700v2.42.0|r |cFF888888- Dense tracker|r\n" ..
        "  |cFF55DD55+|r A denser tracker layout as the default; Roomy and Minimal stay to choose\n\n" ..
        "|cFFFFD700v2.41.0|r |cFF888888- Compact settings|r\n" ..
        "  |cFF55DD55+|r Compact rows in the settings, descriptions under the mouse; a new Appearance tab\n\n" ..
        "|cFFFFD700v2.40.0|r |cFF888888- Tidy settings|r\n" ..
        "  |cFF55DD55+|r Tracker and map settings in small cards, one subject each; sub-options under their switch\n\n" ..
        "|cFFFFD700v2.39.5|r |cFF888888- Wells and dailies|r\n" ..
        "  |cFF55DD55+|r Mists' daily quest groups, the Isle of Quel'Danas' phases, moonwells on the map\n\n" ..
        "|cFFFFD700v2.39.4|r |cFF888888- On patrol|r\n" ..
        "  |cFF55DD55+|r Patrol paths draw at last - on the map, dotted on the minimap, lit on hover; tracker sorts by zone and progress\n\n" ..
        "|cFFFFD700v2.39.3|r |cFF888888- Counted right|r\n" ..
        "  |cFF55DD55+|r Nameplates and tooltips count the right objective; elite marks, patrols and targeting know every creature\n\n" ..
        "|cFFFFD700v2.39.2|r |cFF888888- Every creature counts|r\n" ..
        "  |cFF55DD55+|r Quests where several creatures count for one objective get map marks and the arrow; died in a dungeon, the arrow leads to its entrance\n\n" ..
        "|cFFFFD700v2.39.1|r |cFF888888- Back to the corpse|r\n" ..
        "  |cFF55DD55+|r Corpse waypoint: the arrow stays on your corpse until you are alive again\n\n" ..
        "|cFFFFD700v2.39.0|r |cFF888888- The whole map|r\n" ..
        "  |cFF55DD55+|r World map: quest marks on the continent map; your group's progress in the marks' tooltips (Name: 3/15)\n\n" ..
        "|cFFFFD700v2.38.0|r |cFF888888- At a glance|r\n" ..
        "  |cFF55DD55+|r Tracker: a coloured symbol for each quest kind - kill, collect, use, explore, talk, escort\n\n" ..
        "|cFFFFD700v2.37.0|r |cFF888888- Better gear|r\n" ..
        "  |cFF55DD55+|r Gear help: upgrades in your bags by stat weights, on tooltips, the info bar and its own page\n\n" ..
        "|cFFFFD700v2.36.1|r |cFF888888- Only what is there|r\n" ..
        "  |cFFFF8800*|r The Scourge Invasion's quests are no longer offered while the event does not run\n\n" ..
        "|cFFFFD700v2.36.0|r |cFF888888- What to do next|r\n" ..
        "  |cFF55DD55+|r Mentor: class trainer, talent points and mount gold on the info bar and in the statistics window\n\n" ..
        "|cFFFFD700v2.35.0|r |cFF888888- Where the time went|r\n" ..
        "  |cFF55DD55+|r Run report: what each second of a run went on, per level and per route step\n\n" ..
        "|cFFFFD700v2.34.1|r |cFF888888- Where the switch is wanted|r\n" ..
        "  |cFF55DD55+|r One quest open at a time in the View and sort menu and in the introduction\n\n" ..
        "|cFFFFD700v2.34.0|r |cFF888888- Switches that work together|r\n" ..
        "  |cFF55DD55+|r Info bar chips on by default; a switch that needs another one turns it on\n\n" ..
        "|cFFFFD700v2.33.3|r |cFF888888- Every setting checked|r\n" ..
        "  |cFF55DD55+|r The pause key of the automation and a chat line for a finished objective in the settings\n\n" ..
        "|cFFFFD700v2.33.2|r |cFF888888- The quest log tab is back|r\n" ..
        "  |cFFFF8800*|r Designs with tabs: the Quest log tab was empty with the statistics off\n\n" ..
        "|cFFFFD700v2.33.1|r |cFF888888- Menus that close|r\n" ..
        "  |cFFFF8800*|r View and sort closes with a second click, a click beside it or Escape; one quest open while the guide leads\n\n" ..
        "|cFFFFD700v2.33.0|r |cFF888888- One quest at a time|r\n" ..
        "  |cFF55DD55+|r A left-click opens a quest and folds the one before, names with more room, no coordinates beside guide stops\n\n" ..
        "|cFFFFD700v2.32.0|r |cFF888888- Clearer at a glance|r\n" ..
        "  |cFF55DD55+|r No quest name twice in the guide, empty filters dimmed, the XP said once, distances in km\n\n" ..
        "|cFFFFD700v2.31.0|r |cFF888888- What a quest gives|r\n" ..
        "  |cFF55DD55+|r XP and gold of each quest, the selected quest underlaid, names in their difficulty's colour\n\n" ..
        "|cFFFFD700v2.30.0|r |cFF888888- Tidy and resizable|r\n" ..
        "  |cFF55DD55+|r Statistics in the journal, every window resizable, the settings in groups\n\n" ..
        "|cFFFFD700v2.29.0|r |cFF888888- Professions and Titan|r\n" ..
        "  |cFF55DD55+|r Profession specialization quests, Titan Reforged, the other faction's mailboxes left out\n\n" ..
        "|cFFFFD700v2.28.0|r |cFF888888- More from QuestieDB|r\n" ..
        "  |cFF55DD55+|r Corrections by faction, class and race; Season of Discovery's own quests; sub-zones\n\n" ..
        "|cFFFFD700v2.27.0|r |cFF888888- More from Questie|r\n" ..
        "  |cFF55DD55+|r The Darkmoon Faire's people where the Faire is, Mists' phases, dailies of the day\n\n" ..
        "|cFFFFD700v2.26.0|r |cFF888888- All in one|r\n" ..
        "  |cFF55DD55+|r One window for the journal, the statistics and the achievements\n\n" ..
        "|cFFFFD700v2.25.0|r |cFF888888- More achievements|r\n" ..
        "  |cFF55DD55+|r World events, flights, group quests, gold; a toast for each new one\n\n" ..
        "|cFFFFD700v2.24.0|r |cFF888888- Achievements|r\n" ..
        "  |cFF55DD55+|r More than a hundred of QuestMaster's own, with points and a journal page\n\n" ..
        "|cFFFFD700v2.23.0|r |cFF888888- Profiles|r\n" ..
        "  |cFF55DD55+|r Every character can keep its own settings and look\n\n" ..
        "|cFFFFD700v2.22.0|r |cFF888888- From Questie, for Forever|r\n" ..
        "  |cFF55DD55+|r Forever trainers, the journal in dungeons, a Wowhead link, buffs counted\n\n" ..
        "|cFFFFD700v2.21.0|r |cFF888888- Questie 12.3 everywhere|r\n" ..
        "  |cFF55DD55+|r QuestieDB 1.0.8 for every version; TBC offers the Zul'Aman quests\n\n" ..
        "|cFFFFD700v2.20.0|r |cFF888888- WoW Forever's names and places|r\n" ..
        "  |cFF55DD55+|r Forever: names in your language, Hyjal and sub-zones, four dungeon doors\n" ..
        "  |cFFFF8800*|r Forever: quest givers in four redrawn zones where they stand\n\n" ..
        "|cFFFFD700v2.19.0|r |cFF888888- WoW Forever, after Questie 12.3|r\n" ..
        "  |cFF55DD55+|r Forever: QuestieDB 1.0.8, the game's grey and colours, the calendar's Faire\n\n" ..
        "|cFFFFD700v2.18.0|r |cFF888888- Housekeeping, and an easier Studio|r\n" ..
        "  |cFF55DD55+|r Studio: several steps at once, drag, pick a place on the world map\n\n" ..
        "|cFFFFD700v2.17.0|r |cFF888888- Everything in the settings|r\n" ..
        "  |cFF55DD55+|r A button for every check and list; the settings tidied up\n\n" ..
        "|cFFFFD700v2.16.0|r |cFF888888- One route editor|r\n" ..
        "  |cFF55DD55+|r The Route Studio does everything; an export copies whole again\n\n" ..
        "|cFFFFD700v2.15.0|r |cFF888888- Route Studio|r\n" ..
        "  |cFF55DD55+|r A route editor in three panes; steps that finish on selling, repairing, buying\n\n" ..
        "") .. (
        "|cFFFFD700v2.14.2|r |cFF888888- Minimap pins of another zone|r\n" ..
        "  |cFFFF8800*|r Quest marks of another zone no longer follow you on the minimap\n\n" ..
        "|cFFFFD700v2.14.1|r |cFF888888- Housekeeping|r\n" ..
        "  |cFFFF8800*|r A slowdown on the map, the minimised tracker, sound names, tests\n\n" ..
        "|cFFFFD700v2.14.0|r |cFF888888- Eight more from Questie|r\n" ..
        "  |cFF00FF00+|r NPC window symbols, quest links, sounds, VoiceOver, factions\n\n" ..
        "|cFFFFD700v2.13.0|r |cFF888888- Breadcrumbs, announces, glow|r\n" ..
        "  |cFF00FF00+|r Breadcrumb warning, abandon and item announces, glow, route steps told\n\n" ..
        "|cFFFFD700v2.12.0|r |cFF888888- Five more from Questie|r\n" ..
        "  |cFF00FF00+|r Group objectives, givers by kind, TomTom, XP and IDs in tooltips\n\n" ..
        "|cFFFFD700v2.11.0|r |cFF888888- What Questie and RestedXP do|r\n" ..
        "  |cFF00FF00+|r Gamepad map tooltips, version check, no double tooltip lines\n\n" ..
        "|cFFFFD700v2.10.2|r |cFF888888- The game's marker on the NPC|r\n" ..
        "  |cFFFF8800*|r Hand-ins follow the game's marker on its map; new: Not here\n\n" ..
        "|cFFFFD700v2.10.1|r |cFF888888- Scrolling in a fight|r\n" ..
        "  |cFFFF8800*|r The tracker list no longer scrolls while it is protected\n\n" ..
        "|cFFFFD700v2.10.0|r |cFF888888- The guide checked against RestedXP's|r\n" ..
        "  |cFFFF8800*|r A handed-in quest is not offered again; a full count is done\n\n" ..
        "|cFFFFD700v2.9.9|r |cFF888888- The map opened without tainting it|r\n" ..
        "  |cFFFF8800*|r No more blocked map in combat after opening the log\n\n" ..
        "|cFFFFD700v2.9.8|r |cFF888888- The game's own markers|r\n" ..
        "  |cFFFF8800*|r Hand-ins and quest givers follow the game's markers\n\n" ..
        "|cFFFFD700v2.9.7|r |cFF888888- Controller support made dependable|r\n" ..
        "  |cFFFF8800*|r What counts as the gamepad mode; Controller mode switch\n\n" ..
        "|cFFFFD700v2.9.6|r |cFF888888- Fixes from the comments|r\n" ..
        "  |cFFFF8800*|r Marker, arrow, minimap pins, controller message\n\n" ..
        "|cFFFFD700v2.9.5|r |cFF888888- How to write a route, in the game|r\n" ..
        "  |cFF00FF00+|r A guide to writing your own route\n\n" ..
        "|cFFFFD700v2.9.4|r |cFF888888- Marker range, late objectives|r\n" ..
        "  |cFF00FF00+|r Hide the world marker within a distance\n\n" ..
        "|cFFFFD700v2.9.3|r |cFF888888- A click opens the quest|r\n" ..
        "  |cFFFF8800*|r Quest text at once, quests open on a click\n\n" ..
        "|cFFFFD700v2.9.1|r |cFF888888- Tracker tidied up|r\n" ..
        "  |cFF00FF00+|r Quests you are not on start folded\n\n" ..
        "|cFFFFD700v2.9.0|r |cFF888888- Focus layout|r\n" ..
        "  |cFF00FF00+|r The goal as a card, the rest as lines\n\n" ..
        "|cFFFFD700v2.8.4|r |cFF888888- Settings the window was missing|r\n" ..
        "  |cFF00FF00+|r 14 more settings in the window\n\n" ..
        "|cFFFFD700v2.8.3|r |cFF888888- Settings tidied|r\n" ..
        "  |cFF00FF00+|r Reset per tab, search in English, reload buttons\n\n" ..
        "|cFFFFD700v2.8.2|r |cFF888888- A switch in the game|r\n" ..
        "  |cFF00FF00+|r Yards or meters with one click\n\n" ..
        "|cFFFFD700v2.8.1|r |cFF888888- Meters|r\n" ..
        "  |cFF00FF00+|r Distances in meters as well as yards\n\n" ..
        "|cFFFFD700v2.8.0|r |cFF888888- Medallions|r\n" ..
        "  |cFF00FF00+|r Round, hand-painted map symbols\n\n" ..
        "|cFFFFD700v2.7.5|r |cFF888888- More like the game|r\n" ..
        "  |cFF00FF00+|r The game's own look for the map symbols\n\n" ..
        "|cFFFFD700v2.7.4|r |cFF888888- Our own symbols|r\n" ..
        "  |cFF00FF00+|r Drawn symbols for quest givers and services\n\n" ..
        "|cFFFFD700v2.7.3|r |cFF888888- What the players wrote|r\n" ..
        "  |cFFFF8800*|r Flight timer stops after landing, one symbol\n" ..
        "     per place, profession trainers one by one\n\n" ..
        "|cFFFFD700v2.7.2|r |cFF888888- Settings that do what they say|r\n" ..
        "  |cFFFF8800*|r The mark size slider sizes, it does not move\n" ..
        "  |cFF00FF00+|r Quick settings in the tour\n\n" ..
        "|cFFFFD700v2.7.1|r |cFF888888- A mark is never invisible|r\n" ..
        "  |cFFFF8800*|r Map: a coloured dot behind every mark\n\n" ..
        "|cFFFFD700v2.7.0|r |cFF888888- Axe, bag, gear|r\n" ..
        "  |cFF00FF00+|r Map: an axe, a bag or a gear for each\n" ..
        "     objective, each quest in its own colour\n\n" ..
        "|cFFFFD700v2.6.13|r |cFF888888- Marks above the areas|r\n" ..
        "  |cFFFF8800*|r Map: marks no longer washed out by the\n" ..
        "     glow of the quest areas\n\n" ..
        "|cFFFFD700v2.6.12|r |cFF888888- Drawn, but not seen|r\n" ..
        "  |cFF00FF00+|r Map icon check: are the marks on the screen\n\n" ..
        "|cFFFFD700v2.6.11|r |cFF888888- Every quest on its own|r\n" ..
        "  |cFFFF8800*|r Map: an error in one quest no longer\n" ..
        "     leaves the quests after it without marks\n\n" ..
        "|cFFFFD700v2.6.10|r |cFF888888- Spread like Questie's|r\n" ..
        "  |cFFFF8800*|r Map: marks spread, none within 2 percent\n" ..
        "     of another; the arrow goes round them\n\n" ..
        "|cFFFFD700v2.6.9|r |cFF888888- The data was not loaded|r\n" ..
        "  |cFFFF8800*|r WoW Forever: its data is loaded from\n" ..
        "     every TOC that can run on Forever\n\n" ..
        -- A new group: one ".." chain stops loading at about 200 parts (each version adds two)
        "") .. (
        "|cFFFFD700v2.6.8|r |cFF888888- Forever's own data|r\n" ..
        "  |cFFFF8800*|r WoW Forever: its own quests, creatures\n" ..
        "     and items are in the database\n\n" ..
        "|cFFFFD700v2.6.7|r |cFF888888- The marks themselves|r\n" ..
        "  |cFFFF8800*|r Map: own drawings for the marks, every creature\n" ..
        "  |cFF00FF00+|r Settings > Map > Check the map icons\n\n" ..
        "|cFFFFD700v2.6.6|r |cFF888888- Every place|r\n" ..
        "  |cFF00FF00+|r Every place of an objective on the map\n" ..
        "  |cFF00FF00+|r The arrow goes round every place\n\n" ..
        "|cFFFFD700v2.6.5|r |cFF888888- Icons on the map|r\n" ..
        "  |cFFFF8800*|r Map icons: QuestMaster places them itself\n" ..
        "     where the library shows none\n" ..
        "  |cFF00FF00+|r Quest-done announcement with a quest link\n\n" ..
        "|cFFFFD700v2.6.4|r |cFF888888- Our own look stays|r\n" ..
        "  |cFFFF8800*|r World marker: no errors from secret numbers\n" ..
        "  |cFF00FF00+|r The designs are advertised, none is forced\n\n" ..
        "|cFFFFD700v2.6.2|r |cFF888888- The layout of the mock-up|r\n" ..
        "  |cFF00FF00+|r Hallow's End: tabs, the step as one card,\n" ..
        "     Back / Pause / Next, statistics folded away\n" ..
        "  |cFFFF8800*|r The design's world marker and arrow\n\n" ..
        "|cFFFFD700v2.6.1|r |cFF888888- Every quest giver|r\n" ..
        "  |cFF00FF00+|r Map: quests you cannot take yet, in grey\n" ..
        "  |cFFFF8800*|r Map: no quest giver stays missing for good\n\n" ..
        "|cFFFFD700v2.6.0|r |cFF888888- Hallow's End|r\n" ..
        "  |cFF00FF00+|r New design: a cursed quest book with a frame\n" ..
        "     of wood, bones and thorns, ornaments, ghost light\n\n" ..
        "|cFFFFD700v2.5.18|r |cFF888888- Calmer tracker|r\n" ..
        "  |cFFFF8800*|r Hand-ins of unfinished quests are not listed\n" ..
        "  |cFFFF8800*|r One switch for the quest text; the journal\n" ..
        "     layout starts open; less work on the minimap\n\n" ..
        "|cFFFFD700v2.5.17|r |cFF888888- A line the game refuses|r\n" ..
        "  |cFFFF8800*|r The level-up line waits for the end of combat\n" ..
        "     and leaves a chat type alone that the game refuses\n\n" ..
        "|cFFFFD700v2.5.16|r |cFF888888- Macros, zone, trainers|r\n" ..
        "  |cFF00FF00+|r /qm nearest, turnin, next, prev, clear ... for\n" ..
        "     macros and wheel menus\n" ..
        "  |cFF00FF00+|r The zone on the navigation arrow\n" ..
        "  |cFF00FF00+|r Profession trainers: choose a profession\n\n" ..
        "|cFFFFD700v2.5.15|r |cFF888888- In the settings|r\n" ..
        "  |cFF00FF00+|r Steps passed over, quests a route is done\n" ..
        "     with and measured flights are listed in the settings\n\n" ..
        "|cFFFFD700v2.5.14|r |cFF888888- Skip, clean up, fly|r\n" ..
        "  |cFF00FF00+|r Routes: pass over grey quests and quests that\n" ..
        "     are out of reach (off until you switch it on)\n" ..
        "  |cFF00FF00+|r Quests the route is done with are named\n" ..
        "  |cFF00FF00+|r Flight times: time left, duration on the map\n\n" ..
        "|cFFFFD700v2.5.13|r |cFF888888- The game says no|r\n" ..
        "  |cFFFF8800*|r Show on Map and Open in Quest Log in the gamepad\n" ..
        "     mode no longer set off \"action forbidden\"\n" ..
        "  |cFF00FF00+|r Profession trainer and auction house in the\n" ..
        "     nearest list\n\n" ..
        "|cFFFFD700v2.5.12|r |cFF888888- Controller and menus|r\n" ..
        "  |cFFFF8800*|r Show on Map and Link in Chat in the gamepad\n" ..
        "     mode; blocked calls are named in chat\n\n" ..
        "|cFFFFD700v2.5.11|r |cFF888888- Search and layers|r\n" ..
        "  |cFF00FF00+|r A search box in the settings window\n" ..
        "  |cFF00FF00+|r A window layer for the navigation arrow\n\n" ..
        "|cFFFFD700v2.5.10|r |cFF888888- Stays cleared|r\n" ..
        "  |cFFFF8800*|r A cleared marker stays cleared after /reload\n" ..
        "     and a new login\n\n" ..
        "|cFFFFD700v2.5.9|r |cFF888888- Outline and clearing|r\n" ..
        "  |cFF00FF00+|r An outline around the tracker's writing\n" ..
        "  |cFFFF8800*|r Clearing the marker also clears the game's\n" ..
        "     map pin and the marker in the world\n\n" ..
        "|cFFFFD700v2.5.8|r |cFF888888- Timed first|r\n" ..
        "  |cFF00FF00+|r Timed quests first, a warning at 60 s, the\n" ..
        "     daily reset, route condition questFailed\n" ..
        "  |cFFFF8800*|r Daily and weekly quests on WoW Forever\n\n" ..
        "|cFFFFD700v2.5.7|r |cFF888888- Ask the game|r\n" ..
        "  |cFFFF8800*|r A failed quest is no longer listed as ready\n" ..
        "     to hand in\n" ..
        "  |cFF00FF00+|r Warning before a timed quest runs out\n" ..
        "  |cFF00FF00+|r Items that start a quest are listed\n\n" ..
        "|cFFFFD700v2.5.6|r |cFF888888- Countdown on Forever|r\n" ..
        "  |cFFFF8800*|r Timed quests show their countdown on WoW\n" ..
        "     Forever (the tracker asked the wrong call)\n\n" ..
        "|cFFFFD700v2.5.5|r |cFF888888- Find the arrow|r\n" ..
        "  |cFF00FF00+|r The arrow in the tracker can also be switched\n" ..
        "     on under Settings > Navigation\n\n" ..
        "") .. (
        "|cFFFFD700v2.5.4|r |cFF888888- Controller|r\n" ..
        "  |cFF00FF00+|r Larger click areas for the gamepad cursor\n" ..
        "  |cFF00FF00+|r Key bindings: quest menu, show on map, open in\n" ..
        "     quest log, world marker\n" ..
        "  |cFF00FF00+|r Controller card in the settings\n" ..
        "  |cFFFF8800*|r The credits show the real version\n\n" ..
        "|cFFFFD700v2.5.3|r |cFF888888- Gamepad and the world map|r\n" ..
        "  |cFFFF8800*|r Opening the world map in the gamepad mode no\n" ..
        "     longer ends in \"action blocked\"\n" ..
        "  |cFF00FF00+|r Switch: Gamepad-safe world map (Settings > World map)\n\n" ..
        "|cFFFFD700v2.5.2|r |cFF888888- Designs, light and timers|r\n" ..
        "  |cFF00FF00+|r Timed quests show their countdown in the tracker\n" ..
        "  |cFF00FF00+|r A coin on the quest reward that sells for the most\n" ..
        "  |cFF00FF00+|r World marker: a beam of light, a ring on the\n" ..
        "     ground, a pin head\n" ..
        "  |cFF00FF00+|r Navigation arrow inside the tracker\n" ..
        "     (Settings > Tracker > Info bar)\n" ..
        "  |cFF00FF00+|r New symbols and a new logo for the standard look\n" ..
        "  |cFF00FF00+|r Time of arrival under the marker's distance\n" ..
        "  |cFF00FF00+|r Switch for a shadow behind the tracker's writing\n" ..
        "  |cFF00FF00+|r A key binding and a right-click on the map pin\n" ..
        "     clear the marker - it stays cleared\n" ..
        "  |cFF00FF00+|r Switch for the waypoint pin on the map\n" ..
        "  |cFFFF8800*|r Hide / roll up in combat works during a fight\n" ..
        "  |cFFFF8800*|r Tooltips open away from the screen edge\n\n" ..
        "|cFFFFD700v2.5.1|r |cFF888888- Tracker & route fixes|r\n" ..
        "  |cFF00FF00+|r Ctrl+click a quest opens the quest log with its\n" ..
        "     map (or every click, or never)\n" ..
        "  |cFF00FF00+|r Click-to-complete box beside the tracker\n" ..
        "  |cFF00FF00+|r Window layer for the tracker\n" ..
        "  |cFF00FF00+|r Calmer map: tracked quests only, objectives\n" ..
        "     within a distance, pins faded under you\n" ..
        "  |cFF00FF00+|r Dungeon and raid entrances, meeting stones with\n" ..
        "     their dungeon; objectives inside a dungeon point at\n" ..
        "     its entrance\n" ..
        "  |cFF00FF00+|r Choose which available quests to show by level\n" ..
        "  |cFF00FF00+|r Three new designs (Settings > General > Design)\n" ..
        "  |cFF00FF00+|r Settings window: resizable, sections, foldable cards\n" ..
        "  |cFF00FF00+|r A small box at game start asks for your ideas\n" ..
        "  |cFF00FF00+|r Guide: choose turn in / in progress / pick up\n" ..
        "     (chips in the tracker's guide block)\n" ..
        "  |cFFFF8800*|r Quest items work from the tracker again\n" ..
        "  |cFF00FF00+|r Quests an NPC does not give here are left\n" ..
        "     off the map (learned at the NPC)\n" ..

        "  |cFF00FF00+|r Twitch, Discord and PayPal links at the top of\n" ..
        "     the settings; Escape closes the settings\n" ..
        "  |cFF00FF00+|r Hand-in pins open the quest log, own map\n" ..
        "     waypoints are kept, tooltips name the click modes\n" ..
        "  |cFF00FF00+|r Tracker: no sizing grip while locked, height\n" ..
        "     fits the list, full quest text for the focused quest\n" ..
        "  |cFF00FF00+|r Glass or minimal window from a button in the\n" ..
        "     tracker's header\n" ..
        "  |cFF00FF00+|r Export and import your settings as text\n" ..
        "     (Options -> Advanced)\n" ..
        "  |cFF00FF00+|r Imported route packages can be removed\n" ..
        "  |cFFFF8800*|r Tracker distances follow you without the map\n" ..
        "  |cFFFF8800*|r Routes keep the arrow and move on after a quest\n" ..
        "  |cFF00AAFFo|r Thanks to SushiCode (QuestMasterCompanion) and\n" ..
        "     the Questie project - /qm news shows the page again\n\n" ..
        "|cFFFFD700v2.5.0|r |cFF888888- Routes & Forever fixes|r\n" ..
        "  |cFF00FF00+|r Route packages: import a route as text, play it\n" ..
        "     in the tracker, take updates without losing progress\n" ..
        "  |cFF00FF00+|r Route editor for authors, test runs that never\n" ..
        "     touch your real progress (Options -> Routes)\n" ..
        "  |cFF00FF00+|r New tracker window - fixes minimise/restore\n" ..
        "     leaving it empty\n" ..
        "  |cFF00FF00+|r New tracker and settings design, own scroll\n" ..
        "     bars (fixes the blue strip and stray |||r on Forever)\n" ..
        "  |cFF00FF00+|r Tracker overhaul: turn-in NPC line, group by\n" ..
        "     zone, font up to 30, many display fixes\n" ..
        "  |cFF00FF00+|r Targeting macro and raid markers (Automation)\n" ..
        "  |cFF00FF00+|r Level splits: game time per level, compared\n" ..
        "     with another run (/qm splits)\n" ..
        "  |cFF00FF00+|r NPC errands: sell junk, repair, skip gossip,\n" ..
        "     train, and bind/fly when the route says so (all off\n" ..
        "     by default - Options -> Automation)\n" ..
        "  |cFFFF8800*|r Fixed the tracker not showing progress or\n" ..
        "     \"turn in\" on WoW Forever\n" ..
        "  |cFFFF8800*|r Fixed right-clicking the arrow on WoW Forever:\n" ..
        "     the menu errored every frame and could not be closed\n" ..
        "  |cFFFF8800*|r Fixed rested XP showing +50% - it is +100%\n" ..
        "  |cFFFF8800*|r Fixed this changelog running over the card below\n" ..
        "  |cFF00AAFFo|r /qm pin <questId> shows where a pin goes and why;\n" ..
        "     /qm db reports which map library copy is running\n" ..
        "  |cFF00AAFFo|r Checked on WoW Forever 1.60.1.70009\n\n" ..
        "") .. (
        "|cFFFFD700v2.4.0|r |cFF888888- Guide & WoW Forever|r\n" ..
        "  |cFF00FF00+|r Learns quests the database does not have from\n" ..
        "     the client itself - Forever's own quest lines get an\n" ..
        "     arrow, pins and guide steps (/qm learned)\n" ..
        "  |cFFFF8800*|r The addon now ships in English - the client\n" ..
        "     language is one click away in Options -> General\n" ..
        "  |cFF00FF00+|r Guide sits at the bottom of the quest tracker,\n" ..
        "     and skipping a quest can be undone again\n" ..
        "  |cFF00FF00+|r Step-by-step guide, generated from our own\n" ..
        "     database - accept, objectives, turn in, in walking\n" ..
        "     order (Options -> Guide, or /qm guide)\n" ..
        "  |cFF00FF00+|r Runs on WoW Forever (\"Camelot\", 1.60.1) - own\n" ..
        "     manifest, own client detection, Vanilla map data\n" ..
        "  |cFFFF8800*|r Fixed every quest log read erroring on Forever:\n" ..
        "     it only has C_QuestLog, not the classic functions\n" ..
        "  |cFF00FF00+|r /qm api shows which quest log API your client has\n" ..
        "  |cFF00FF00+|r /qm lang <code> sets the language from chat, and a\n" ..
        "     language change now offers the reload it needs\n" ..
        "  |cFFFF8800*|r Fixed ABGESCHLOSSEN/ЗАВЕРШЕНО being written across\n" ..
        "     the quest name - only English ever fitted the old space\n" ..
        "  |cFFFF8800*|r Fixed resizing the tracker undoing the font size\n" ..
        "  |cFFFF8800*|r Fixed map coordinates being converted against the\n" ..
        "     retail world map on Forever (every pin and the arrow)\n" ..
        "  |cFFFF8800*|r Fixed missing window backgrounds and borders in\n" ..
        "     both skins (broken texture paths)\n" ..
        "  |cFFFF8800*|r Fixed the world map coordinates never showing up\n" ..
        "  |cFF00AAFFo|r /qm db now also reports the client build and warns\n" ..
        "     that Forever's new content has no location data yet\n" ..
        "  |cFF00AAFFo|r Warns when your client loaded the database of a\n" ..
        "     different game version instead of staying silent\n\n" ..
        "|cFFFFD700v2.3.0|r |cFF888888- Accuracy & Memory|r\n" ..
        "  |cFF00FF00+|r Quest giver (!) pins now work - they never did\n" ..
        "  |cFF00FF00+|r Quest icons with progress above mob nameplates\n" ..
        "  |cFF00FF00+|r Quest chain position, coordinates, minimap pins\n" ..
        "  |cFFFF8800*|r Availability now checks pre-quests, exclusives,\n" ..
        "     reputation and professions\n" ..
        "  |cFFFF8800*|r Fixed quests hidden for Undead / Blood Elf /\n" ..
        "     Draenei / Death Knight / Monk\n" ..
        "  |cFFFF8800*|r Freed up to 27 MB of RAM held after loading\n" ..
        "  |cFFFF8800*|r Fixed Party Sync error spam\n\n" ..
        "|cFFFFD700v2.2.0|r |cFF888888- Maintenance & Localization|r\n" ..
        "  |cFF00FF00+|r Language selection - pick the UI language yourself\n" ..
        "  |cFF00FF00+|r All 9 languages complete (486 strings each)\n" ..
        "  |cFF00FF00+|r /qm db diagnostics, Season of Discovery detection\n" ..
        "  |cFFFF8800*|r Fixed arrow pointing at the wrong zone (map IDs\n" ..
        "     differ per client - TBC Outland was fully broken)\n" ..
        "  |cFFFF8800*|r Fixed error spam on Classic/SoD (missing strings)\n" ..
        "  |cFFFF8800*|r Fixed Cyrillic/CJK showing as boxes (font per language)\n" ..
        "  |cFFFF8800*|r Fixed duplicate dungeon headers in the tracker\n\n" ..
        "|cFFFFD700v2.1.0|r |cFF888888- Visual Refresh|r\n" ..
        "  |cFF00FF00+|r Brand-new custom navigation arrow with smooth\n" ..
        "     rotation, drop shadow and float animation\n" ..
        "  |cFF00AAFFo|r Unified darker palette across Tracker, Dashboard\n" ..
        "     and Settings; crisper text and borders\n\n" ..
        "|cFFFFD700v2.0.0|r |cFF888888- All-in-One|r\n" ..
        "  |cFF00FF00+|r Multi-expansion support (Classic, TBC, Wrath, MoP)\n" ..
        "  |cFF00FF00+|r Statistics Dashboard, Party Sync, Quest Item Buttons\n" ..
        "  |cFF00FF00+|r Floating Objective Frame, modular Tracker\n\n" ..
        "|cFFFFD700v1.3|r |cFF888888- Localization & Fixes|r\n" ..
        "  |cFF00FF00+|r Complete localization (DE, FR, ES, RU, PT)\n" ..
        "  |cFF00FF00+|r Quest Statistics/Search/Waypoint in Settings\n\n" ..
        "|cFFFFD700v1.2|r |cFF888888- Theme System & Tracking|r\n" ..
        "  |cFF00FF00+|r 10 color themes for UI customization\n" ..
        "  |cFF00FF00+|r XP/Hour, Rested XP, Level Time trackers\n" ..
        "  |cFF00FF00+|r Bag/Repair reminders, Zone progress\n" ..
        "  |cFF00FF00+|r Reputation tracker, Quest notes, NPC patrols\n\n" ..
        "|cFFFFD700v1.1|r |cFF888888- UI Improvements|r\n" ..
        "  |cFF00FF00+|r Info bar with combined status display\n" ..
        "  |cFF00FF00+|r Quest timer for individual quests\n" ..
        "  |cFF00AAFFo|r Redesigned tracker with premium styling\n\n" ..
        "|cFFFFD700v1.0|r |cFF888888- Initial Release|r\n" ..
        "  |cFF00FF00+|r Navigation arrow with distance & ETA\n" ..
        "  |cFF00FF00+|r Quest tracker with zone grouping\n" ..
        "  |cFF00FF00+|r World map pins, Quest automation\n" ..
        "  |cFF00FF00+|r Comprehensive TBC quest database\n\n" ..
        "|cFF666666Full changelog: CHANGELOG.md|r"
    )
    -- 2.61.0: this version's lines, and the earlier ones behind a button, newest
    -- first. All of them used to stand under this version's heading.
    local older, olderCount = NewestFirst(changelogBody:sub(#current + 1))
    -- the headings in the theme's colour (2.66.0)
    older = older:gsub("|cFFFFD700", QM.UI.AccentCode())
    current = current:gsub("|cFFFFD700", QM.UI.AccentCode())
    changelogText:SetText((current:gsub("%s+$", "")))

    local function Lines(text) return select(2, text:gsub("\n", "")) + 1 end
    -- The measured height where the client reports one, and never less than the
    -- line count says: a font string not laid out yet can report too little
    local shownHeight = math.max(Lines(current) * 11 + 4, (changelogText:GetStringHeight() or 0) + 4)

    local olderHead = card.content:CreateFontString(nil, "OVERLAY")
    olderHead:SetFont(QM:GetFont(), 9, "")
    olderHead:SetPoint("TOPLEFT", 8, -(shownHeight + 36))
    olderHead:SetText("|cFF888888" .. L["T3_CL_OLDER"] .. "|r")

    local olderText = card.content:CreateFontString(nil, "OVERLAY")
    olderText:SetFont(QM:GetFont(), 9, "")
    olderText:SetPoint("TOPLEFT", 8, -(shownHeight + 52))
    olderText:SetWidth(card.contentWidth - 16)
    olderText:SetJustifyH("LEFT")
    olderText:SetSpacing(2)
    olderText:SetText(older)

    local olderButton
    local function ShowOlder()
        local open = QM.creditsOlderOpen == true
        olderHead:SetShown(open)
        olderText:SetShown(open)
        olderButton.label:SetText(string.format(L[open and "CL_OLDER_HIDE" or "CL_OLDER_SHOW"], olderCount))
        local height = shownHeight + 36
        if open then
            height = shownHeight + 52 + math.max(Lines(older) * 11 + 12, (olderText:GetStringHeight() or 0) + 12)
        end
        changelogEntry.height = height + 44          -- CreateCard adds 44 for the header
        Stack()
    end
    cy, olderButton = CreateButton(card.content, -shownHeight, string.format(L["CL_OLDER_SHOW"], olderCount), function()
        QM.creditsOlderOpen = not QM.creditsOlderOpen
        ShowOlder()
    end)
    ShowOlder()
end

