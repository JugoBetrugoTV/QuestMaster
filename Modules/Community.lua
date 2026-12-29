--[[
    QuestMaster community box
    -------------------------
    A small window at the start of the game that asks for what only the
    players can give: the feature they miss, the idea that would make the
    addon better. It points them to Discord and to the comments on
    GitHub, and tells them what they get for it - a permanent place in
    the credits on the news page - and what everyone gets: a better, more
    fun addon.

    When it shows: at the start of the game (not on a reload of the
    interface), a few seconds after login, never in combat, and not on top of
    the tour or the news page - it waits until they are closed. "Maybe later"
    closes it for now; "Don't show this again" switches it off for good
    (account-wide). It comes back through Settings > General, which has both
    the switch and a button to show it at once.

    The text is English on purpose: ideas and comments are collected in
    English, in one place both the author and the other players read.

    Where the links come from: Modules\Links.lua (Discord in QM.SocialLinks,
    the Wago and GitHub pages in QM.PageLinks). A tile whose link has no address is
    only a hint - no address is guessed.

    2.53.0: an ad for the voices on top of it (Media\voices_promo.tga). Its
    cross takes it away for good (account-wide; Settings > General has the
    switch). The button in the settings always shows it.

    2.55.0: the same picture (Community:PromoPicture) in the introduction, on
    the news page and in a tip (Modules\Onboarding.lua), for every player.

    2.56.0: a click lists the packs, each with its page
    (QM.PageLinks; Community:ShowVoiceLinks, also from a button in Settings >
    General). 2.57.0: all four for every player. 2.93.0: seven - places, books
    and bosses too.
]]

local addonName, QM = ...
local L = QM.L

QM.Community = QM.Community or {}
local Community = QM.Community

local WIDTH = 392
local PAD = 16
local HEADER = 82           -- the header band, from the top
local FOOT = 46             -- the foot: rule, buttons
local NAMES_VIEW = 46       -- how much of the names' list shows before it scrolls
local TILE_GAP = 6
local SHOW_DELAY = 7        -- seconds after login
local PROMO_ART = "Interface\\AddOns\\QuestMaster\\Media\\voices_promo"

local function UI() return QM.UI end
local function Icon(name) return QM.UI and QM.UI.Icon and QM.UI.Icon(name) or nil end

local function Gold()
    local c = QM.currentTheme and QM.currentTheme.accent
    if c then return c[1], c[2], c[3] end
    return 0.95, 0.78, 0.25
end

-- Account-wide: whether it comes at all
local function Store()
    local global = QM.db and QM.db.global
    if not global then return {} end
    global.community = global.community or {}
    return global.community
end

function Community:Enabled()
    return Store().off ~= true
end

function Community:SetEnabled(on)
    Store().off = (not on) or nil
    if not on then self:Hide() end
end

-- 2.53.0: the ad for the voices
function Community:PromoEnabled()
    return Store().promoOff ~= true
end

function Community:SetPromoEnabled(on)
    Store().promoOff = (not on) or nil
    if not on then self.promoShown = false end
    if self:IsShown() then self:Render() end
    -- everywhere else it shows
    local tour, tips = QM.Onboarding, QM.Tips
    if tour and tour.frame and tour.frame:IsShown() then tour:Render() end
    if not on and tips and tips.frame and tips.frame.id == "voices" then tips:Hide() end
end

-- ============================================================================
-- Pieces
-- ============================================================================

local fontStrings = {}

local function FontString(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(QM:GetFont(), size, "")
    fs:SetTextColor(r or 1, g or 1, b or 1)
    fontStrings[#fontStrings + 1] = {fs, size}
    return fs
end

-- A pill button, sized to its text: "primary" gold, otherwise a quiet one
local function PillButton(parent, primary, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(90, 24)
    if UI() and UI().ThreeSlice and Icon("pill") then
        b.pill = UI().ThreeSlice(b, Icon("pill"), "BACKGROUND")
        b.pill.mid:SetPoint("TOPLEFT", b, "TOPLEFT", 12, 0)
        b.pill.mid:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 0)
        b.pill:SetCapWidth(12)
    end
    b.text = FontString(b, 10)
    b.text:SetPoint("CENTER")
    local function Paint(hover)
        local r, g, bl = Gold()
        if b.pill and QM.UI.IsAstral() then
            b.pill:SetTexture(Icon((primary or b.selected) and "classic_button" or "classic_tool"))
            local light = hover and 1 or 0.87
            b.pill:SetColor(light, light, light, 1)
            b.text:SetTextColor(1, hover and 0.95 or 0.85, 0.49)
            return
        end
        if b.pill then b.pill:SetTexture(Icon("pill")) end
        if primary then
            if b.pill then b.pill:SetColor(r, g, bl, hover and 1 or 0.9) end
            b.text:SetTextColor(0.08, 0.07, 0.04)
        else
            if b.pill then b.pill:SetColor(1, 1, 1, hover and 0.15 or 0.08) end
            if hover then b.text:SetTextColor(r, g, bl) else b.text:SetTextColor(0.86, 0.87, 0.9) end
        end
    end
    function b:SetLabel(text)
        self.text:SetText(text or "")
        self:SetWidth(math.max(primary and 112 or 84, math.ceil((self.text:GetStringWidth() or 60) + 32)))
    end
    b.Paint = Paint
    Paint(false)
    b:SetScript("OnEnter", function() Paint(true); QM.UI.ClassicGleam(b) end)
    b:SetScript("OnLeave", function() Paint(false) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- A tile: a plate with the symbol, a title, a line; a chevron when it opens
-- something. `spec` = {icon, plate (a light plate under a coloured logo),
-- title, desc}.
local function BuildTile(f, spec)
    local tile = CreateFrame("Button", nil, f.body)
    if UI() and UI().NineSlice then
        tile.surface = UI().NineSlice(tile, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        tile.surface:SetColor(1, 1, 1, 0.04)
        tile.outline = UI().NineSlice(tile, Icon("border"), 8, nil, nil, "BORDER", 0)
        tile.outline:SetColor(1, 1, 1, 0.07)
    end
    local inlay = QM.UI.NineSlice(tile, QM.UI.ArtRef("classic_panel"), 9, nil, nil, "BACKGROUND", 1)
    inlay:SetAlpha(0.65)
    tile:HookScript("OnEnter", function(s) QM.UI.GuildFlash(s, s.ring) end)
    tile.ring = tile:CreateTexture(nil, "ARTWORK")
    tile.ring:SetTexture(Icon("ring"))
    tile.ring:SetSize(26, 26)
    tile.ring:SetPoint("TOPLEFT", tile, "TOPLEFT", 9, -9)
    if spec.plate and UI() and UI().NineSlice then
        -- The logos are drawn in their own colours: a light plate keeps a
        -- dark wordmark readable on the dark window
        local rect = CreateFrame("Frame", nil, tile)
        rect:SetSize(26, 26)
        rect:SetPoint("CENTER", tile.ring, "CENTER")
        if rect.EnableMouse then rect:EnableMouse(false) end
        tile.plate = UI().NineSlice(tile, Icon("card"), 7, nil, nil, "ARTWORK", 0, rect)
    end
    tile.icon = tile:CreateTexture(nil, "ARTWORK", nil, 1)
    tile.icon:SetSize(spec.plate and 16 or 13, spec.plate and 16 or 13)
    tile.icon:SetPoint("CENTER", tile.ring, "CENTER")
    tile.icon:SetTexture(Icon(spec.icon))
    tile.title = FontString(tile, 11, 0.96, 0.96, 0.98)
    tile.title:SetPoint("TOPLEFT", tile.ring, "TOPRIGHT", 10, 1)
    tile.title:SetJustifyH("LEFT")
    tile.title:SetWordWrap(false)
    tile.text = FontString(tile, 9.5, 0.7, 0.71, 0.76)
    tile.text:SetPoint("TOPLEFT", tile.title, "BOTTOMLEFT", 0, -3)
    tile.text:SetJustifyH("LEFT")
    tile.text:SetWordWrap(true)
    tile.text:SetSpacing(1)
    tile.chevron = FontString(tile, 14, 0.5, 0.51, 0.56)
    tile.chevron:SetPoint("RIGHT", tile, "RIGHT", -10, 1)
    tile.chevron:SetText(">")
    tile.spec = spec
    return tile
end

-- ============================================================================
-- The window
-- ============================================================================

local function CloseTile(entry)
    -- The link box of the settings window: the address, ready to copy
    if entry and QM.ShowSocialLink then QM.ShowSocialLink(entry) end
end

function Community:LinkFor(key)
    for _, list in ipairs({QM.SocialLinks or {}, QM.PageLinks or {}}) do
        for _, entry in ipairs(list) do
            if entry.key == key and type(entry.url) == "string" and entry.url ~= "" then return entry end
        end
    end
    return nil
end

-- 2.55.0: the picture, 2 : 1, for any window: a click lists the packs, its
-- cross takes it away everywhere. promo:Fit(width) sizes it, shows it and
-- returns its height. The art is only asked for then.
function Community:PromoPicture(parent)
    local promo = CreateFrame("Button", nil, parent)
    promo.art = promo:CreateTexture(nil, "ARTWORK")
    promo.art:SetAllPoints()
    if UI() and UI().NineSlice then
        promo.outline = UI().NineSlice(promo, Icon("border"), 8, nil, nil, "OVERLAY", 0)
    end
    promo:SetScript("OnEnter", function(s)
        local r, g, b = Gold()
        if s.outline then s.outline:SetColor(r, g, b, Community:LinkFor("voicesShared") and 0.9 or 0.32) end
    end)
    promo:SetScript("OnLeave", function(s)
        local r, g, b = Gold()
        if s.outline then s.outline:SetColor(r, g, b, 0.32) end
    end)
    promo:SetScript("OnClick", function() Community:ShowVoiceLinks() end)
    promo.hide = CreateFrame("Button", nil, promo)
    promo.hide:SetSize(20, 20)
    promo.hide:SetPoint("TOPRIGHT", -3, -3)
    promo.hide.back = promo.hide:CreateTexture(nil, "BACKGROUND")
    promo.hide.back:SetAllPoints()
    promo.hide.back:SetColorTexture(0, 0, 0, 0.55)
    for n = 1, 2 do
        local bar = promo.hide:CreateTexture(nil, "ARTWORK")
        bar:SetSize(10, 1.6)
        bar:SetPoint("CENTER")
        bar:SetColorTexture(0.85, 0.85, 0.88, 1)
        bar:SetRotation(math.rad(n == 1 and 45 or -45))
    end
    promo.hide:SetScript("OnClick", function() Community:SetPromoEnabled(false) end)
    promo.hide:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["VOICE_PROMO_HIDE"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    promo.hide:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function promo:Fit(width)
        local height = math.floor(width / 2 + 0.5)
        self:SetSize(width, height)
        self.art:SetTexture(PROMO_ART)
        local r, g, b = Gold()
        if self.outline then self.outline:SetColor(r, g, b, 0.32) end
        self:Show()
        return height
    end
    return promo
end

-- 2.57.0: all four packs, each a page of its own, whatever the character's
-- faction: a player may well play both
-- 2.93.0: and the three of stories (places, books, bosses)
local VOICE_PACKS = {"voicesAlliance", "voicesHorde", "voicesShared", "voicesGossip",
    "voicesPlaces", "voicesReadables", "voicesBosses"}

function Community:VoiceLinks()
    local list = {}
    for _, key in ipairs(VOICE_PACKS) do
        local entry = self:LinkFor(key)
        if entry then list[#list + 1] = entry end
    end
    return list
end

local LINKS_WIDTH = 340

-- A small list, under the place the link window opens (Modules\Options.lua):
-- it stays open, one pack's address after the other
function Community:BuildVoiceLinks()
    if self.linkList then return self.linkList end
    local w = CreateFrame("Frame", "QuestMasterVoiceLinks", UIParent)
    w:SetWidth(LINKS_WIDTH)
    w:SetPoint("TOP", UIParent, "CENTER", 0, 0)
    w:SetFrameStrata("FULLSCREEN_DIALOG")
    w:SetFrameLevel(140)
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(s) s:StartMoving() end)
    w:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end end)
    if UI() and UI().NineSlice then
        QM.UI.WindowTrim(w)
        QM.UI.GuildBand(w, 27, 5)
        w.surface = UI().NineSlice(w, Icon("card"), 12, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        w.surface:SetColor(r, g, b, 0.98)
        w.outline = UI().NineSlice(w, Icon("border"), 12, nil, nil, "BORDER", 0)
    end
    w.title = FontString(w, 13)
    w.title:SetPoint("TOPLEFT", PAD, -14)
    w.title:SetText("QuestMaster Voices")
    w.hint = FontString(w, 10, 0.74, 0.75, 0.8)
    w.hint:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -6)
    w.hint:SetWidth(LINKS_WIDTH - 2 * PAD)
    w.hint:SetJustifyH("LEFT")
    w.hint:SetWordWrap(true)
    w.rows = {}
    w.close = PillButton(w, false, function() w:Hide() end)
    w.close:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD + 4, 10)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterVoiceLinks") end
    w:Hide()
    self.linkList = w
    return w
end

-- false where no pack has an address
function Community:ShowVoiceLinks()
    local list = self:VoiceLinks()
    if #list == 0 then return false end
    local w = self:BuildVoiceLinks()
    local r, g, b = Gold()
    w.title:SetTextColor(r, g, b)
    if w.outline then w.outline:SetColor(r, g, b, 0.32) end
    w.hint:SetText(L["VOICE_LINKS_HINT"])
    local y = 14 + 16 + 6 + math.ceil(w.hint:GetStringHeight() or 26) + 10
    for n, entry in ipairs(list) do
        local row = w.rows[n]
        if not row then
            row = PillButton(w, false, function(s) CloseTile(s.entry) end)
            w.rows[n] = row
        end
        row.entry = entry
        row:SetLabel(L[entry.label])
        row:SetWidth(LINKS_WIDTH - 2 * PAD)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -y)
        row:Show()
        y = y + 24 + 6
    end
    for n = #list + 1, #w.rows do w.rows[n]:Hide() end
    w.close:SetLabel(L["CLOSE"])
    w:SetHeight(y + 4 + 24 + 10)
    w:Show()
    return true
end

function Community:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "QuestMasterCommunity", UIParent)
    f:SetSize(WIDTH, 360)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(110)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); if QM.NotUserPlaced then QM.NotUserPlaced(s) end end)

    -- Glass with a soft shadow, like the tracker and the tour
    if UI() and UI().NineSlice then
        f.surface = UI().NineSlice(f, Icon("card"), 12, nil, nil, "BACKGROUND", 0)
        local r, g, b = 0.035, 0.038, 0.048
        if QM.SkinColor then r, g, b = QM:SkinColor("bgDarkest") end
        f.surface:SetColor(r * 0.86, g * 0.86, b * 0.86, 0.98)
        if UI().WindowSurface then UI().WindowSurface(f.surface, r * 0.86, g * 0.86, b * 0.86, 0.98, nil, "card") end
        f.outline = UI().NineSlice(f, Icon("border"), 12, nil, nil, "BORDER", 0)
        local shadow = CreateFrame("Frame", nil, f)
        shadow:SetPoint("TOPLEFT", f, "TOPLEFT", -22, 22)
        shadow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 22, -22)
        shadow:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
        if shadow.EnableMouse then shadow:EnableMouse(false) end
        f.shadow = UI().NineSlice(shadow, Icon("shadow"), 36, nil, nil, "BACKGROUND", 0)
        f.shadow:SetColor(0, 0, 0, 0.7)
    end

    -- A gold wash fading down the header, and a gold line along the top edge
    f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.wash:SetTexture(Icon("gradient"))
    f.wash:SetPoint("TOPLEFT", 2, -2)
    f.wash:SetPoint("TOPRIGHT", -2, -2)
    f.wash:SetHeight(HEADER)
    QM.UI.WindowTrim(f, 14)
    QM.UI.Horizon(f, HEADER - 4, 0.42)
    QM.UI.GuildBand(f, 29, 5)
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(2)
    f.line:SetPoint("TOPLEFT", 14, -1)
    f.line:SetPoint("TOPRIGHT", -14, -1)

    -- Top row: the logo, "QuestMaster"; the cross
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(18, 18)
    f.logo:SetPoint("TOPLEFT", PAD - 4, -14)
    QM.UI.SetArt(f.logo, "logo")
    f.brand = FontString(f, 12)
    f.brand:SetPoint("LEFT", f.logo, "RIGHT", 7, 0)
    f.brand:SetText("QuestMaster")

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(24, 24)
    f.close:SetPoint("TOPRIGHT", -12, -10)
    for n = 1, 2 do
        local bar = f.close:CreateTexture(nil, "ARTWORK")
        bar:SetSize(11, 1.6)
        bar:SetPoint("CENTER")
        bar:SetColorTexture(0.6, 0.6, 0.64, 1)
        bar:SetRotation(math.rad(n == 1 and 45 or -45))
        f.close[n] = bar
    end
    f.close:SetScript("OnClick", function() Community:Hide() end)
    f.close:SetScript("OnEnter", function(s)
        for n = 1, 2 do s[n]:SetColorTexture(1, 1, 1, 1) end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["COMMUNITY_LATER"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.close:SetScript("OnLeave", function(s)
        for n = 1, 2 do s[n]:SetColorTexture(0.6, 0.6, 0.64, 1) end
        GameTooltip:Hide()
    end)

    -- The hero: a glowing ring with a spark, the chapter, the title
    f.hero = CreateFrame("Frame", nil, f)
    f.hero:SetPoint("TOPLEFT", PAD, -34)
    f.hero:SetPoint("TOPRIGHT", -PAD, -34)
    f.hero:SetHeight(HEADER - 34)
    f.glow = f.hero:CreateTexture(nil, "BACKGROUND")
    f.glow:SetTexture(Icon("glow"))
    f.glow:SetSize(84, 84)
    f.ring = f.hero:CreateTexture(nil, "ARTWORK")
    f.ring:SetTexture(Icon("ring"))
    f.ring:SetSize(38, 38)
    f.ring:SetPoint("LEFT", f.hero, "LEFT", 0, 0)
    f.glow:SetPoint("CENTER", f.ring, "CENTER")
    f.heroIcon = f.hero:CreateTexture(nil, "ARTWORK", nil, 1)
    f.heroIcon:SetSize(20, 20)
    f.heroIcon:SetPoint("CENTER", f.ring, "CENTER")
    f.heroIcon:SetTexture(Icon("spark"))
    f:HookScript("OnShow", function() QM.UI.GuildFlash(f.hero, f.heroIcon) end)
    f.chapter = FontString(f.hero, 9)
    f.chapter:SetPoint("TOPLEFT", f.ring, "TOPRIGHT", 12, -2)
    f.title = FontString(f.hero, 14)
    f.title:SetPoint("TOPLEFT", f.chapter, "BOTTOMLEFT", 0, -3)
    f.title:SetPoint("RIGHT", f.hero, "RIGHT", 0, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetTexture(Icon("divider"))
    f.rule:SetHeight(8)
    f.rule:SetPoint("TOPLEFT", 14, -HEADER)
    f.rule:SetPoint("TOPRIGHT", -14, -HEADER)
    f.rule:SetVertexColor(1, 1, 1, 0.14)

    -- The body
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(HEADER + 14))
    f.body:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(HEADER + 14))
    f.body:SetHeight(200)

    f.intro = FontString(f.body, 10, 0.8, 0.81, 0.85)
    f.intro:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, 0)
    f.intro:SetWidth(WIDTH - 2 * PAD)
    f.intro:SetJustifyH("LEFT")
    f.intro:SetWordWrap(true)
    f.intro:SetSpacing(2)

    -- 2.53.0: the ad for the voices, above the text (RenderPromo)
    f.promo = self:PromoPicture(f.body)
    f.promo:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, 0)
    f.promoNote = FontString(f.body, 9, 0.62, 0.63, 0.68)
    f.promoNote:SetJustifyH("LEFT")
    f.promoNote:SetWordWrap(true)

    -- The three tiles: Discord, GitHub (3.24.0), the credits
    f.tiles = {
        BuildTile(f, {key = "discord", icon = "discord", plate = true,
            title = "COMMUNITY_DISCORD_TITLE", desc = "COMMUNITY_DISCORD_DESC"}),
        BuildTile(f, {key = "github", icon = "note",
            title = "COMMUNITY_GITHUB_TITLE", desc = "COMMUNITY_GITHUB_DESC"}),
        BuildTile(f, {key = "credits", icon = "party",
            title = "COMMUNITY_CREDITS_TITLE", desc = "COMMUNITY_CREDITS_DESC"}),
    }
    for _, tile in ipairs(f.tiles) do
        tile:SetScript("OnEnter", function(s)
            if not s.clickable then return end
            local r, g, b = Gold()
            if s.surface then s.surface:SetColor(1, 1, 1, 0.08) end
            if s.outline then s.outline:SetColor(r, g, b, 0.55) end
            s.chevron:SetTextColor(r, g, b)
        end)
        tile:SetScript("OnLeave", function(s)
            if s.surface then s.surface:SetColor(1, 1, 1, 0.04) end
            if s.outline then s.outline:SetColor(1, 1, 1, 0.07) end
            s.chevron:SetTextColor(0.5, 0.51, 0.56)
        end)
        tile:SetScript("OnClick", function(s)
            if s.clickable and s.entry then CloseTile(s.entry) end
        end)
    end

    -- Who is in the credits already: the names, in gold, in a quiet inset
    f.thanks = CreateFrame("Frame", nil, f.body)
    if UI() and UI().NineSlice then
        f.thanks.surface = UI().NineSlice(f.thanks, Icon("card"), 8, nil, nil, "BACKGROUND", 0)
        f.thanks.surface:SetColor(1, 1, 1, 0.025)
    end
    f.thanks.label = FontString(f.thanks, 8.5, 0.55, 0.56, 0.6)
    f.thanks.label:SetPoint("TOPLEFT", f.thanks, "TOPLEFT", 10, -8)
    -- A plain scroll view with the slim bar of the UI kit: the list of names
    -- grows with every helper, the box does not
    f.thanks.scroll = CreateFrame("ScrollFrame", nil, f.thanks)
    f.thanks.scroll:SetPoint("TOPLEFT", f.thanks.label, "BOTTOMLEFT", 0, -4)
    f.thanks.scroll:SetSize(WIDTH - 2 * PAD - 30, NAMES_VIEW)
    f.thanks.child = CreateFrame("Frame", nil, f.thanks.scroll)
    f.thanks.child:SetSize(WIDTH - 2 * PAD - 30, NAMES_VIEW)
    f.thanks.scroll:SetScrollChild(f.thanks.child)
    f.thanks.names = FontString(f.thanks.child, 9.5, Gold())
    f.thanks.names:SetPoint("TOPLEFT", f.thanks.child, "TOPLEFT", 0, 0)
    f.thanks.names:SetWidth(WIDTH - 2 * PAD - 30)
    f.thanks.names:SetJustifyH("LEFT")
    f.thanks.names:SetWordWrap(true)
    f.thanks.names:SetSpacing(1)
    if UI() and UI().AttachScrollBar then
        f.thanks.bar = UI().AttachScrollBar(f.thanks.scroll, {width = 3, gap = 4, color = {Gold()}})
    end

    -- The foot
    f.footRule = f:CreateTexture(nil, "ARTWORK")
    f.footRule:SetHeight(1)
    f.footRule:SetPoint("BOTTOMLEFT", 14, FOOT)
    f.footRule:SetPoint("BOTTOMRIGHT", -14, FOOT)
    f.footRule:SetColorTexture(1, 1, 1, 0.06)

    f.never = CreateFrame("Button", nil, f)
    f.never:SetSize(150, 22)
    f.never:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 13)
    f.never.text = FontString(f.never, 9.5, 0.55, 0.56, 0.6)
    f.never.text:SetPoint("LEFT")
    f.never:SetScript("OnClick", function()
        Community:SetEnabled(false)
        print(L["MSG_PREFIX"] .. " " .. L["COMMUNITY_OFF_NOTE"])
    end)
    f.never:SetScript("OnEnter", function(s) local r, g, b = Gold(); s.text:SetTextColor(r, g, b) end)
    f.never:SetScript("OnLeave", function(s) s.text:SetTextColor(0.55, 0.56, 0.6) end)

    f.join = PillButton(f, true, function()
        CloseTile(Community:LinkFor("discord"))
    end)
    f.join:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD + 4, 9)
    f.later = PillButton(f, false, function() Community:Hide() end)
    f.later:SetPoint("RIGHT", f.join, "LEFT", -8, 0)

    -- Escape closes it, like any window - for now
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestMasterCommunity") end
    -- Wider with the grip (its height is always what the text needs)
    if QM.UI and QM.UI.MakeResizable then
        QM.UI.MakeResizable(f, {key = "community", minW = WIDTH, minH = 200, onSize = function()
            if Community.frame and Community.frame:IsShown() then Community:Render() end
        end})
    end

    f:Hide()
    self.frame = f
    return f
end

-- The ad, as wide as the text, with what the picture does not say under it:
-- the height it takes (0 without it)
function Community:RenderPromo(innerWidth)
    local f = self.frame
    if not self.promoShown then
        f.promo:Hide()
        f.promoNote:Hide()
        return 0
    end
    local height = f.promo:Fit(innerWidth)
    f.promoNote:ClearAllPoints()
    f.promoNote:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -(height + 6))
    f.promoNote:SetWidth(innerWidth)
    f.promoNote:SetText(L["VOICE_PROMO_NOTE"])
    f.promoNote:Show()
    return height + 6 + math.ceil(f.promoNote:GetStringHeight() or 24) + 12
end

-- Texts, colours and the height the content needs
function Community:Render()
    local f = self:Build()
    local r, g, b = Gold()
    local font = QM:GetFont()
    if self.font ~= font then
        self.font = font
        for _, entry in ipairs(fontStrings) do entry[1]:SetFont(font, entry[2], "") end
    end

    f.line:SetColorTexture(r, g, b, 0.9)
    f.wash:SetVertexColor(r, g, b, 0.16)
    if f.outline then f.outline:SetColor(r, g, b, 0.32) end
    f.glow:SetVertexColor(r, g, b, 0.55)
    f.ring:SetVertexColor(r, g, b, 1)
    if QM.UI.IsAstral() then
        f.ring:Hide()
        f.heroIcon:SetSize(39, 39)
        f.heroIcon:SetTexture(Icon("guild_shield"))
        f.heroIcon:SetVertexColor(1, 1, 1)
    else
        f.ring:Show()
        f.heroIcon:SetSize(20, 20)
        f.heroIcon:SetTexture(Icon("spark"))
        f.heroIcon:SetVertexColor(r, g, b)
    end
    f.chapter:SetText(L["COMMUNITY_CHAPTER"])
    f.chapter:SetTextColor(r, g, b)
    f.title:SetText(L["COMMUNITY_TITLE"])

    f.intro:SetText(L["COMMUNITY_TEXT"])
    local y = math.ceil(f.intro:GetStringHeight() or 30) + 14

    -- the window can be made wider (2.30.0): the text takes the width it has
    local innerWidth = math.max(WIDTH, math.floor((f:GetWidth() or WIDTH) + 0.5)) - 2 * PAD
    f.intro:SetWidth(innerWidth)
    local promoHeight = self:RenderPromo(innerWidth)
    f.intro:ClearAllPoints()
    f.intro:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -promoHeight)
    y = y + promoHeight
    if f.thanks and f.thanks.scroll then
        f.thanks.scroll:SetWidth(innerWidth - 30)
        f.thanks.child:SetWidth(innerWidth - 30)
        f.thanks.names:SetWidth(innerWidth - 30)
    end
    for _, tile in ipairs(f.tiles) do
        local spec = tile.spec
        local entry = (spec.key == "discord" or spec.key == "github") and self:LinkFor(spec.key) or nil
        tile.entry = entry
        tile.clickable = entry ~= nil
        if tile.clickable then tile.chevron:Show() else tile.chevron:Hide() end
        tile.title:SetText(L[spec.title])
        tile.text:SetText(L[spec.desc])
        local rightRoom = tile.clickable and 28 or 10
        local textWidth = innerWidth - 9 - 26 - 10 - rightRoom
        tile.title:SetWidth(textWidth)
        tile.text:SetWidth(textWidth)
        local height = math.max(42, math.ceil(9 + 13 + 3 + (tile.text:GetStringHeight() or 14) + 9))
        tile:SetSize(innerWidth, height)
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -y)
        if spec.plate then
            tile.icon:SetVertexColor(1, 1, 1)
            if tile.plate then
                tile.plate:SetColor(0.93, 0.94, 0.97, 1)
            end
            tile.ring:SetVertexColor(1, 1, 1, 0.5)
        else
            tile.icon:SetVertexColor(r, g, b)
            tile.ring:SetVertexColor(r, g, b, 0.9)
        end
        if tile.surface then tile.surface:SetColor(1, 1, 1, 0.04) end
        if tile.outline then tile.outline:SetColor(1, 1, 1, 0.07) end
        tile.chevron:SetTextColor(0.5, 0.51, 0.56)
        tile:Show()
        y = y + height + TILE_GAP
    end

    -- The names: the whole list, in the order they were added. Gold names
    -- with a dot between them.
    local names = {}
    for _, helper in ipairs(QM.HELPERS or {}) do names[#names + 1] = helper.name end
    f.thanks:ClearAllPoints()
    f.thanks:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -(y + 4))
    if #names > 0 then
        f.thanks.label:SetText(string.format(L["COMMUNITY_THANKS"], #names))
        f.thanks.names:SetTextColor(r, g, b)
        f.thanks.names:SetText(table.concat(names, "  \194\183  "))
        -- The whole list as high as it is; the view is what fits
        local listHeight = math.ceil(f.thanks.names:GetStringHeight() or 14)
        local view = math.min(listHeight, NAMES_VIEW)
        f.thanks.child:SetSize(innerWidth - 30, listHeight)
        f.thanks.names:SetWidth(innerWidth - 30)
        f.thanks.scroll:SetSize(innerWidth - 30, view)
        f.thanks.scroll:SetVerticalScroll(0)
        if f.thanks.bar and f.thanks.bar.Refresh then f.thanks.bar:Refresh() end
        local height = math.ceil(8 + (f.thanks.label:GetStringHeight() or 10) + 4 + view + 9)
        f.thanks:SetSize(innerWidth, height)
        f.thanks:Show()
        y = y + 4 + height
    else
        f.thanks:Hide()
    end

    f.never.text:SetText(L["COMMUNITY_NEVER"])
    f.never:SetWidth(math.max(120, math.ceil((f.never.text:GetStringWidth() or 100)) + 6))
    f.join:SetLabel(L["COMMUNITY_JOIN"])
    f.later:SetLabel(L["COMMUNITY_LATER"])
    -- No address for Discord (not set in Modules\Links.lua): nothing to join
    if self:LinkFor("discord") then f.join:Show() else f.join:Hide() end

    f.body:SetHeight(y)
    local total = HEADER + 14 + y + 16 + FOOT
    f:SetHeight(total)
    local screen = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    local scale = 1
    if type(screen) == "number" and screen > 0 and total > screen * 0.9 then scale = (screen * 0.9) / total end
    f:SetScale(scale)
    self.pageHeight = total
end

-- asked: from the settings' button, which always shows the ad
function Community:Show(asked)
    local f = self:Build()
    self.promoShown = asked == true or self:PromoEnabled()
    self:Render()
    self.shownThisSession = true
    f:Show()
    if UI() then
        if UI().FadeIn then
            UI().FadeIn(f, 0.3, 0)
            if self.promoShown then UI().FadeIn(f.promo, 0.3, 0, 0.05) end
            -- The tiles one after the other
            for n, tile in ipairs(f.tiles) do UI().FadeIn(tile, 0.3, 14, 0.12 + 0.09 * n) end
            UI().FadeIn(f.thanks, 0.3, 0, 0.5)
        end
        if UI().Breathe then UI().Breathe(f.glow, 0.45) end
    end
    return true
end

function Community:Hide()
    local f = self.frame
    if f and f:IsShown() then f:Hide() end
    if UI() and UI().StopBreathe and f then UI().StopBreathe(f.glow) end
end

function Community:IsShown()
    return self.frame and self.frame:IsShown() or false
end

-- ============================================================================
-- When it comes
-- ============================================================================

-- The tour or the news page is up (or about to be): the box waits for them
local function TourBusy()
    local Tour = QM.Onboarding
    if not Tour then return false end
    if Tour.frame and Tour.frame:IsShown() then return true end
    if Tour.active then return true end
    -- Due at login and not up yet (a moment after login, or held back by a fight)
    if not Tour.loginDone and Tour.LoginPlan and Tour:LoginPlan() then return true end
    return false
end

function Community:TryShow()
    if self.shownThisSession or not self:Enabled() then return end
    if self:IsShown() then return end
    if InCombatLockdown and InCombatLockdown() then
        if C_Timer and C_Timer.After then C_Timer.After(5, function() Community:TryShow() end) end
        return
    end
    if TourBusy() then
        -- Onboarding calls TourHidden when it closes
        self.waiting = true
        return
    end
    self:Show()
end

-- The tour (or the news page) closed
function Community:TourHidden()
    if not self.waiting then return end
    self.waiting = false
    if C_Timer and C_Timer.After then
        C_Timer.After(1.2, function() Community:TryShow() end)
    else
        self:TryShow()
    end
end

-- The first time the world loads in this session. On a reload of the
-- interface the box stays away: it is for the start of the game.
function Community:OnWorldEntered(isInitialLogin, isReloadingUi)
    if self.handled then return end
    self.handled = true
    if isReloadingUi then return end
    if not self:Enabled() then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(SHOW_DELAY, function() Community:TryShow() end)
    else
        self:TryShow()
    end
end

function QM:ShowCommunity()
    return Community:Show(true)
end

function QM:InitializeCommunity()
    if Community.initialized then return end
    Community.initialized = true
    if not Community:Enabled() then return end
    local watcher = CreateFrame("Frame")
    Community.watcher = watcher
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:SetScript("OnEvent", function(self, _, isInitialLogin, isReloadingUi)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        Community:OnWorldEntered(isInitialLogin, isReloadingUi)
    end)
    -- The event was missed (the addon came up after it): do not stay silent
    if C_Timer and C_Timer.After then
        C_Timer.After(20, function()
            if not Community.handled then Community:OnWorldEntered(true, false) end
        end)
    end
end
